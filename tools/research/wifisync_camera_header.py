#!/usr/bin/env python3
"""Generate mods/wifisync/wifisync_camera_profiles.h from mods/wifisync/camera_profiles/*.json.

Each JSON file is a camera profile written by tools/wifisync_hook_profile.py (analyze): for one
body and firmware build, the body code (from the root file system's version.txt) and the two
library fingerprints WiFiSync matches at ON, the capture hook site in libmpr.so, the six Fsys
entry points of libInfraFsys.so, the suspend-hook ranges of im.elf (when that build has them)
and what /status reports. The header holds them as one table, in file name order: the mod uses
the first profile whose body and libraries are the running ones, and refuses ON when none is.
Two bodies may share library fingerprints (the ILCE-6100 and ILCE-6400 8.2.6.0 do): the body
code tells them apart. It also lists one capture trampoline per profile for
mods/wifisync/wifisync_hook.S.

    python -m tools.research.wifisync_camera_header           # rewrite the header
    python -m tools.research.wifisync_camera_header --check   # exit 1 if a profile is invalid
                                                              # or the header is not up to date

tools/research/pack_mod_v2.py relocates every word of the mod's literal data that looks like a
library address of the reference layout. Hashes and the camera_id are therefore stored as two
16-bit halves, and every word of the table is checked against the layout's library ranges;
the two words of each trampoline are the only ones meant to be relocated (per profile, both
inside libmpr.so: the address of the literal word ConPutWriteStill's "ldr r1" reads, and where
to resume). No firmware byte is ever written: a profile that carries a long hex run outside
its SHA-256 fields is refused.
"""
from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.research.pack_mod_v2 import read_layout  # noqa: E402

PROFILES = ROOT / "mods" / "wifisync" / "camera_profiles"
HEADER = ROOT / "mods" / "wifisync" / "wifisync_camera_profiles.h"
LAYOUT = ROOT / "tools" / "native_camera" / "mlv2" / "reference_layout_ilce6400.txt"

SCHEMA = "wifisync-camera-profile/1"
RANGE_NAMES = ("suspend_fn", "path", "open_plt", "close_plt")
FSYS_KEYS = ("open", "read", "close", "stat", "find_first", "find_next")
FSYS_SYMBOLS = ("Fsys_Open", "Fsys_Read", "Fsys_Close", "Fsys_Stat", "Fsys_FindFirst", "Fsys_FindNext")
# Site names shared with tools/fw_profiles (profiles/<id>.json, "sites").
FSYS_SITES = ("WiFiSync.FSYS_OPEN", "WiFiSync.FSYS_READ", "WiFiSync.FSYS_CLOSE", "WiFiSync.FSYS_STAT",
              "WiFiSync.FSYS_FINDFIRST", "WiFiSync.FSYS_FINDNEXT")
CON_PUT_SITE = "WiFiSync.CON_PUT"
CON_PUT = "_ZNK10MprMonCtrl16ConPutWriteStillEPN5MprIf13Cb_WriteStillE"
# The 12 bytes wifisync_hook.S replays (tools/wifisync_hook_profile.py CON_PUT_REPLAY): every
# profile's capture site must hash to this, or its trampoline would replay other instructions.
CON_PUT_REPLAY = bytes.fromhex("2de9f0410d4600af04464049")
RESUME_FROM_HOOK = 0x0C            # the trampoline resumes after the 12 replaced bytes
# Where the replayed "ldr r1, [pc, #imm8 * 4]" (bytes 10 and 11) reads its word, from the
# start of the 12 bytes: Align(0x0A + 4, 4) + imm8 * 4 = 0x10C. The trampoline loads the word
# from there in the running library, so it gets what the original instruction gets.
LITERAL_FROM_HOOK = ((0x0A + 4) & ~3) + CON_PUT_REPLAY[10] * 4
MAX_RANGE = 4096
IM_ADDR_LIMIT = 0x04000000         # below the lowest library of the reference layouts
# The C table's strings and their sizes; "model" is the profile's identity.body.
STRINGS = (("id", 24), ("target", 16), ("build", 8), ("model", 12), ("firmware", 8), ("nvram", 48))
# The body's radio file (under /usr/share/network/nvram) that ap.sh loads unless wifisync.cfg
# names one; the ILCE-6400's when a profile does not say.
DEFAULT_NVRAM = "high/bcm4339_H_14.txt"
NVRAM_RE = re.compile(r"^(?!/)(?!.*\.\.)[A-Za-z0-9._/-]{1,47}$")
PROFILE_BYTES = sum(n for _, n in STRINGS) + 4 * (2 + 1 + 3 + 3 + 4 + 4 * len(FSYS_KEYS) + 1 + 20)
# The root file system's /version.txt, e.g. "38111_03.2019052701": the digits before "_" name
# the body (38111 ILCE-6400, 38115 ILCE-6100, 38117 ILCE-6400A), the rest the build. The mod
# reads it at ON and uses a profile only on its own body.
SYSTEM_VERSION_RE = re.compile(r"^([0-9]{1,7})_[0-9A-Za-z.]{1,24}$")
SUSPEND_OFFSET = PROFILE_BYTES - 4 * 20
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,22}$")
TARGET_RE = re.compile(r"^[a-z0-9_]{1,15}$")
HEX32_RE = re.compile(r"^0x[0-9a-f]{8}$")
SHA_RE = re.compile(r"^[0-9a-f]{64}$")
LONG_HEX_RE = re.compile(r"[0-9a-fA-F]{24,}")
TOP_KEYS = {"schema", "id", "label", "identity", "camera_id", "radio", "files", "sites",
            "suspend_hook", "notes", "also_seen_on", "tool", "method"}
SUSPEND_KEYS = {"im_elf", "log_id", "ranges", "got", "evidence"}


class ProfileError(ValueError):
    pass


def fnv1a32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def _strings(value, path=""):
    if isinstance(value, str):
        yield path, value
    elif isinstance(value, dict):
        for k, v in value.items():
            yield from _strings(v, f"{path}.{k}")
    elif isinstance(value, list):
        for i, v in enumerate(value):
            yield from _strings(v, f"{path}[{i}]")


def _hex32(value, where: str) -> int:
    if not isinstance(value, str) or not HEX32_RE.match(value):
        raise ProfileError(f"{where}: expected 0x followed by 8 lowercase hex digits, got {value!r}")
    return int(value, 16)


def _text(value, where: str, limit: int) -> str:
    if not isinstance(value, str) or not 0 < len(value) <= limit or not value.isprintable() \
            or any(c in value for c in '"\\') or "*/" in value or not value.isascii():
        raise ProfileError(f"{where}: 1 to {limit} printable ASCII characters, no quote or backslash")
    return value


def _dict(value, where: str, keys: set, optional: set = frozenset()) -> dict:
    if not isinstance(value, dict):
        raise ProfileError(f"{where}: not a JSON object")
    missing, extra = keys - set(value), set(value) - keys - optional
    if missing or extra:
        raise ProfileError(f"{where}: " + ("missing keys " + str(sorted(missing)) if missing else "")
                           + (" " if missing and extra else "")
                           + ("unknown keys " + str(sorted(extra)) if extra else ""))
    return value


def _site(value, where: str, lib: str, symbol: str, limit: int, part: str) -> tuple[int, int, int]:
    """One site of the profile: (offset, length, FNV-1a) of the bytes checked there."""
    extra = {"literal_word"} if part == "patch" else set()
    v = _dict(value, where, {"lib", "value", "found_by", "symbol", part} | extra)
    if v["lib"] != lib or v["symbol"] != symbol:
        raise ProfileError(f"{where}: lib must be {lib} and symbol {symbol}")
    if not isinstance(v["found_by"], list) or not v["found_by"] or not all(
            isinstance(x, str) and x for x in v["found_by"]):
        raise ProfileError(f"{where}.found_by: a list of methods (name, signature, pinned...)")
    off = _hex32(v["value"], f"{where}.value")
    c = _dict(v[part], f"{where}.{part}", {"len", "fnv1a32"})
    n = c["len"]
    if not isinstance(n, int) or not 0 < n <= 64:
        raise ProfileError(f"{where}.{part}.len: 1..64")
    if off + n > limit:
        raise ProfileError(f"{where}: offset {off:#x} + {n} is past the end of {lib} ({limit} bytes)")
    return off, n, _hex32(c["fnv1a32"], f"{where}.{part}.fnv1a32")


def validate_suspend(s, name: str) -> dict:
    """The im.elf section of a profile (the rules of the former hook profiles)."""
    s = _dict(s, f"{name} suspend_hook", SUSPEND_KEYS)
    im = s["im_elf"]
    if not isinstance(im, dict) or not SHA_RE.match(str(im.get("sha256", ""))) \
            or not isinstance(im.get("size"), int) or im["size"] <= 0:
        raise ProfileError(f"{name}: suspend_hook.im_elf needs size and sha256")
    if s["log_id"] != int(im["sha256"][:8], 16):
        raise ProfileError(f"{name}: log_id must be the first 4 bytes of the im.elf SHA-256")
    ranges = s["ranges"]
    if not isinstance(ranges, list) or [r.get("name") for r in ranges] != list(RANGE_NAMES):
        raise ProfileError(f"{name}: suspend_hook.ranges must be {', '.join(RANGE_NAMES)}, in that order")
    out = []
    for r in ranges:
        addr = _hex32(r.get("addr"), f"{name} {r['name']}.addr")
        n = r.get("len")
        if not isinstance(n, int) or not 0 < n <= MAX_RANGE:
            raise ProfileError(f"{name} {r['name']}.len: 1..{MAX_RANGE}")
        if addr + n > IM_ADDR_LIMIT:
            raise ProfileError(f"{name} {r['name']}: im.elf address {addr:#x} is not below {IM_ADDR_LIMIT:#x}")
        out.append((addr, n, _hex32(r.get("fnv1a32"), f"{name} {r['name']}.fnv1a32")))
    if out[1][1] != 17:
        raise ProfileError(f"{name} path.len must be 17 ('/sys/power/state' and its NUL)")
    got = s["got"]
    if not isinstance(got, dict):
        raise ProfileError(f"{name}: got needs open and close")
    gots = []
    for k in ("open", "close"):
        a = _hex32(got.get(k), f"{name} got.{k}")
        if a & 3 or a >= IM_ADDR_LIMIT:
            raise ProfileError(f"{name} got.{k}: an aligned im.elf address below {IM_ADDR_LIMIT:#x}")
        gots.append(a)
    if gots[0] == gots[1]:
        raise ProfileError(f"{name}: the two GOT words are the same")
    return {"sha256": im["sha256"], "size": im["size"], "log_id": s["log_id"], "ranges": out, "got": gots}


def validate(p: dict, name: str) -> dict:
    """Check one camera profile; return the values the header needs."""
    p = _dict(p, name, TOP_KEYS - {"notes", "also_seen_on", "radio"}, {"notes", "also_seen_on", "radio"})
    if p["schema"] != SCHEMA:
        raise ProfileError(f"{name}: schema must be {SCHEMA!r}")
    if not isinstance(p["id"], str) or not ID_RE.match(p["id"]):
        raise ProfileError(f"{name}: bad id {p['id']!r} (letters, digits, '.', '_', '-'; 23 at most)")
    if Path(name).stem != p["id"]:
        raise ProfileError(f"{name}: the file name must be {p['id']}.json")
    if not isinstance(p["label"], str) or not 0 < len(p["label"]) <= 120 or "*/" in p["label"]:
        raise ProfileError(f"{name}: label must be 1 to 120 characters, without '*/'")
    for where, s in _strings(p):
        if where.endswith(".sha256"):
            continue
        if LONG_HEX_RE.search(s):
            raise ProfileError(f"{name}{where}: long hex run: a profile carries no firmware bytes")
    ident = _dict(p["identity"], f"{name} identity", {"body", "firmware", "build", "target", "system_version"})
    m = SYSTEM_VERSION_RE.match(ident["system_version"]) if isinstance(ident["system_version"], str) else None
    if not m:
        raise ProfileError(f"{name} identity.system_version: the root file system's version.txt, "
                           "digits, '_', then the build (e.g. 38111_03.2019052701)")
    body_code = int(m.group(1))
    status = {"model": _text(ident["body"], f"{name} identity.body", 11),
              "firmware": _text(ident["firmware"], f"{name} identity.firmware", 7),
              "build": _text(ident["build"], f"{name} identity.build", 7),
              "target": _text(ident["target"], f"{name} identity.target", 15)}
    if not TARGET_RE.match(status["target"]):
        raise ProfileError(f"{name} identity.target: lowercase letters, digits and '_'")
    camera_id = _hex32(p["camera_id"], f"{name} camera_id")
    radio = _dict(p.get("radio", {"nvram": DEFAULT_NVRAM}), f"{name} radio", {"nvram"})
    if not isinstance(radio["nvram"], str) or not NVRAM_RE.match(radio["nvram"]):
        raise ProfileError(f"{name} radio.nvram: a relative path under /usr/share/network/nvram, letters, digits, "
                           "'.', '_', '-', '/', 47 at most, no '..'")
    files = p["files"]
    if not isinstance(files, dict) or not {"libmpr.so", "libInfraFsys.so"} <= set(files):
        raise ProfileError(f"{name} files: needs libmpr.so and libInfraFsys.so")
    prints = {}
    for lib, v in files.items():
        need = {"size", "sha256", "fnv1a32_first_4096"} if lib in ("libmpr.so", "libInfraFsys.so") else {"size", "sha256"}
        v = _dict(v, f"{name} files.{lib}", need)
        if not isinstance(v["size"], int) or not 0 < v["size"] < IM_ADDR_LIMIT:
            raise ProfileError(f"{name} files.{lib}.size: a size below {IM_ADDR_LIMIT:#x}")
        if v["sha256"] is not None and not SHA_RE.match(str(v["sha256"])):
            raise ProfileError(f"{name} files.{lib}.sha256: 64 lowercase hex digits, or null when the file is not at hand")
        if "fnv1a32_first_4096" in need:
            if v["size"] < 4096:
                raise ProfileError(f"{name} files.{lib}.size: 4096 bytes at least")
            prints[lib] = (v["size"], _hex32(v["fnv1a32_first_4096"], f"{name} files.{lib}.fnv1a32_first_4096"))
    sites = _dict(p["sites"], f"{name} sites", {CON_PUT_SITE, *FSYS_SITES})
    cap = sites[CON_PUT_SITE]
    capture = _site(cap, f"{name} {CON_PUT_SITE}", "libmpr.so", CON_PUT, prints["libmpr.so"][0], "patch")
    if capture[0] & 3 or capture[1] != 12 or capture[2] != fnv1a32(CON_PUT_REPLAY):
        raise ProfileError(f"{name} {CON_PUT_SITE}: 12 bytes at a 4-byte aligned offset, hashing as the "
                           "instructions wifisync_hook.S replays (another start needs its own trampoline)")
    literal = _hex32(cap.get("literal_word"), f"{name} {CON_PUT_SITE}.literal_word")
    literal_at = capture[0] + LITERAL_FROM_HOOK
    if literal_at + 4 > prints["libmpr.so"][0]:
        raise ProfileError(f"{name} {CON_PUT_SITE}: the literal word at {literal_at:#x} is past the end "
                           "of libmpr.so")
    fns = [_site(sites[site], f"{name} {site}", "libInfraFsys.so", sym, prints["libInfraFsys.so"][0], "identity")
           for site, sym in zip(FSYS_SITES, FSYS_SYMBOLS)]
    suspend = None if p["suspend_hook"] is None else validate_suspend(p["suspend_hook"], name)
    return {"id": p["id"], "label": p["label"], **status, "nvram": radio["nvram"],
            "camera_id": camera_id, "body_code": body_code,
            "mpr": prints["libmpr.so"], "fsys_print": prints["libInfraFsys.so"],
            "capture": capture, "literal": literal, "fsys": fns, "suspend": suspend}


def mpr_reference(layout: Path = LAYOUT) -> tuple[int, int, dict]:
    ranges = read_layout(layout)
    if "libmpr.so" not in ranges:
        raise ProfileError(f"{layout}: no libmpr.so mapping")
    lo, hi = ranges["libmpr.so"]
    return lo, hi, ranges


def resume_word(v: dict, ref_base: int) -> int:
    return ref_base + v["capture"][0] + RESUME_FROM_HOOK + 1


def literal_address(v: dict, ref_base: int) -> int:
    """Where ConPutWriteStill's literal word sits in the reference layout (no Thumb bit: data)."""
    return ref_base + v["capture"][0] + LITERAL_FROM_HOOK


def trampoline_words(v: dict, ref_base: int) -> list[int]:
    """The two words of a profile's trampoline, both relocated by the live libmpr.so base."""
    return [literal_address(v, ref_base), resume_word(v, ref_base)]


def _halves(x: int) -> list[int]:
    return [x & 0xFFFF, x >> 16]


def table_words(v: dict) -> tuple[bytes, list[int]]:
    """One ws_camera_profile as the C compiler lays it out: the string bytes, then the words."""
    raw = b"".join(v[k].encode().ljust(n, b"\0") for k, n in STRINGS)
    words = _halves(v["camera_id"]) + [v["body_code"]]
    for size, fnv in (v["mpr"], v["fsys_print"]):
        words += [size, *_halves(fnv)]
    for off, n, h in [v["capture"], *v["fsys"]]:
        words += [off, n, *_halves(h)]
    s = v["suspend"]
    if s is None:
        words += [0] * 21
    else:
        words += [1, *_halves(s["log_id"])]
        for addr, n, h in s["ranges"]:
            words += [addr, n, *_halves(h)]
        words += s["got"]
    return raw, words


def table_bytes(profiles: list[dict]) -> bytes:
    out = b""
    for v in profiles:
        raw, words = table_words(v)
        out += raw + struct.pack(f"<{len(words)}I", *words)
    return out


def load_profiles(directory: Path = PROFILES, layout: Path = LAYOUT) -> list[dict]:
    files = sorted(directory.glob("*.json"))
    if not files:
        raise ProfileError(f"no profile in {directory}")
    ref_lo, ref_hi, ranges = mpr_reference(layout)
    out, seen, ids = [], {}, {}
    for f in files:
        try:
            p = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise ProfileError(f"{f.name}: {exc}") from exc
        v = validate(p, f.name)
        key = (v["mpr"], v["fsys_print"], v["body_code"])
        if key in seen:
            raise ProfileError(f"{f.name}: the same libraries and body as {seen[key]} (the first would always "
                               "win); add the build to that profile's also_seen_on instead")
        seen[key] = f.name
        if v["camera_id"] in ids:
            raise ProfileError(f"{f.name}: camera_id {v['camera_id']:#010x} is {ids[v['camera_id']]}'s too: "
                               "the phone tells bodies apart by it")
        ids[v["camera_id"]] = f.name
        for what, word in zip(("literal address", "resume word"), trampoline_words(v, ref_lo)):
            if not ref_lo <= word < ref_hi:
                raise ProfileError(f"{f.name}: {what} {word:#x} is outside libmpr.so in {layout.name}: "
                                   "pack_mod_v2 would not relocate it")
        raw, words = table_words(v)
        all_words = list(struct.unpack(f"<{len(raw) // 4}I", raw)) + words
        for w in all_words:
            lib = next((n for n, (lo, hi) in ranges.items() if lo <= w < hi), None)
            if lib is not None:
                raise ProfileError(f"{f.name}: table word {w:#010x} looks like a {lib} address of {layout.name}: "
                                   "pack_mod_v2 would relocate it")
        out.append(v)
    return out


def _c_str(s: str) -> str:
    return '"' + s + '"'


def render(profiles: list[dict], layout: Path = LAYOUT) -> str:
    ref_lo, _, _ = mpr_reference(layout)
    n = len(profiles)
    lines = [
        "/* Generated by tools/research/wifisync_camera_header.py from the JSON files in",
        " * mods/wifisync/camera_profiles/ (one per body and firmware build).",
        " * Do not edit: change or add a profile (docs/WIFISYNC_PORTING.md), then run",
        " *   python -m tools.research.wifisync_camera_header",
        " * At ON the mod uses the first profile of the running body (body_code, from /version.txt)",
        " * whose libmpr.so and libInfraFsys.so have the running files' size and FNV-1a of their",
        " * first 4096 bytes; with none it refuses ON. Hashes and the",
        " * camera_id are FNV-1a 32 / 32-bit values in two 16-bit halves, so that no word of this",
        " * table looks like a library address to tools/research/pack_mod_v2.py. */",
        "#ifndef WIFISYNC_CAMERA_PROFILES_H",
        "#define WIFISYNC_CAMERA_PROFILES_H",
        "",
        "#ifdef __ASSEMBLER__",
        "/* One capture trampoline per profile, in table order (wifisync_hook.S): the address of the",
        " * word that ConPutWriteStill's \"ldr r1, [pc, #0x100]\" reads (offset + 0x10C), and where to",
        " * resume (offset + 0x0C, Thumb bit set), both from libmpr.so's base in",
        f" * tools/native_camera/mlv2/{layout.name} ({ref_lo:#010x}). pack_mod_v2 lists",
        " * both words for relocation by the live libmpr.so base. */",
        "#define WS_CAPTURE_TRAMPOLINES \\",
    ]
    for i, v in enumerate(profiles):
        sep = " ; \\" if i + 1 < n else ""
        lines.append(f"    WS_CAPTURE_TRAMPOLINE {i}, 0x{literal_address(v, ref_lo):08x}, "
                     f"0x{resume_word(v, ref_lo):08x}{sep}")
    lines.append("/* Offsets of the trampolines from ws_capture_hooks, in table order. */")
    lines.append("#define WS_CAPTURE_OFFSETS \\")
    for i in range(n):
        sep = " ; \\" if i + 1 < n else ""
        lines.append(f"    .word ws_capture_hook_{i} - ws_capture_hooks{sep}")
    lines += [
        "#else",
        "#include <stdint.h>",
        "",
        f"#define WS_CAMERA_PROFILE_COUNT {n}u",
        "",
        "/* The byte ranges of a suspend-hook section, in this order. */",
        "#define WS_HOOK_FN        0u   /* the function that writes /sys/power/state */",
        "#define WS_HOOK_PATH      1u   /* its \"/sys/power/state\" string, NUL included */",
        "#define WS_HOOK_OPEN_PLT  2u   /* the open@plt stub it calls */",
        "#define WS_HOOK_CLOSE_PLT 3u   /* the close@plt stub it calls */",
        "#define WS_HOOK_RANGES    4u",
        "",
        "/* The Fsys entry points of a profile, in this order. */",
        "#define WS_FSYS_OPEN       0u",
        "#define WS_FSYS_READ       1u",
        "#define WS_FSYS_CLOSE      2u",
        "#define WS_FSYS_STAT       3u",
        "#define WS_FSYS_FINDFIRST  4u",
        "#define WS_FSYS_FINDNEXT   5u",
        "#define WS_FSYS_FNS        6u",
        "",
        "typedef struct {",
        "    uint32_t addr, len;         /* im.elf virtual address and length */",
        "    uint32_t fnv_lo, fnv_hi;    /* FNV-1a 32 of those bytes, low and high 16 bits */",
        "} ws_hook_range;",
        "",
        "typedef struct {",
        "    uint32_t id_lo, id_hi;      /* first 4 bytes of the im.elf SHA-256 (log: hook_profile) */",
        "    ws_hook_range range[WS_HOOK_RANGES];",
        "    uint32_t open_got, close_got;   /* im.elf GOT words of open and close */",
        "} ws_hook_profile;",
        "",
        "typedef struct {",
        "    uint32_t len;               /* file size in bytes */",
        "    uint32_t fnv_lo, fnv_hi;    /* FNV-1a 32 of the first 4096 bytes */",
        "} ws_lib_print;",
        "",
        "typedef struct {",
        "    uint32_t off, len;          /* offset from the library's load base, bytes checked there */",
        "    uint32_t fnv_lo, fnv_hi;    /* FNV-1a 32 of those bytes */",
        "} ws_lib_code;",
        "",
        "typedef struct {",
        "    char     id[24];            /* camera_profiles/<id>.json; /status camera_profile */",
        "    char     target[16];        /* /status target, build, model and firmware */",
        "    char     build[8];",
        "    char     model[12];",
        "    char     firmware[8];",
        "    char     nvram[48];         /* the body's radio file for ap.sh, unless wifisync.cfg names one */",
        "    uint32_t camera_id_lo, camera_id_hi;   /* /status camera_id */",
        "    uint32_t body_code;         /* /version.txt up to its \"_\" (38111 ILCE-6400, 38117 ILCE-6400A) */",
        "    ws_lib_print mpr;           /* /usr/lib/libmpr.so */",
        "    ws_lib_print fsys;          /* /usr/lib/libInfraFsys.so */",
        "    ws_lib_code capture;        /* MprMonCtrl::ConPutWriteStill: the 12 bytes the capture hook replaces */",
        "    ws_lib_code fsys_fn[WS_FSYS_FNS];   /* Fsys_Open, Read, Close, Stat, FindFirst, FindNext */",
        "    uint32_t has_suspend;       /* 1: suspend is this build's im.elf section, 0: none */",
        "    ws_hook_profile suspend;",
        "} ws_camera_profile;",
        "",
        f"_Static_assert(sizeof(ws_camera_profile) == {PROFILE_BYTES}u, "
        "\"tools/research/wifisync_camera_header.py PROFILE_BYTES\");",
        "",
        "static const ws_camera_profile ws_camera_profiles[WS_CAMERA_PROFILE_COUNT] = {",
    ]

    def h(x: int) -> str:
        return f"0x{x & 0xFFFF:04x}u, 0x{x >> 16:04x}u"

    for i, v in enumerate(profiles):
        lines.append(f"    /* {i}. {v['id']}: {v['label']} */")
        lines.append(f"    {{ {_c_str(v['id'])}, {_c_str(v['target'])}, {_c_str(v['build'])}, "
                     f"{_c_str(v['model'])}, {_c_str(v['firmware'])},")
        lines.append(f"      {_c_str(v['nvram'])},")
        lines.append(f"      {h(v['camera_id'])}, {v['body_code']}u,")
        lines.append(f"      {{ {v['mpr'][0]}u, {h(v['mpr'][1])} }},   /* libmpr.so */")
        lines.append(f"      {{ {v['fsys_print'][0]}u, {h(v['fsys_print'][1])} }},   /* libInfraFsys.so */")
        off, n_, hh = v["capture"]
        lines.append(f"      {{ 0x{off:08x}u, {n_:2d}u, {h(hh)} }},   /* ConPutWriteStill */")
        lines.append("      {")
        for (off, n_, hh), sym in zip(v["fsys"], FSYS_SYMBOLS):
            lines.append(f"        {{ 0x{off:08x}u, {n_:2d}u, {h(hh)} }},   /* {sym} */")
        lines.append("      },")
        s = v["suspend"]
        if s is None:
            lines.append("      0u, { 0u, 0u, { { 0u, 0u, 0u, 0u } }, 0u, 0u } },   /* no suspend-hook section */")
        else:
            lines.append(f"      1u, {{ {h(s['log_id'])}, {{   /* im.elf {s['size']} bytes, SHA-256 {s['sha256'][:16]}... */")
            for (addr, n_, hh), name in zip(s["ranges"], RANGE_NAMES):
                lines.append(f"        {{ 0x{addr:08x}u, {n_:4d}u, {h(hh)} }},   /* {name} */")
            lines.append(f"      }}, 0x{s['got'][0]:08x}u, 0x{s['got'][1]:08x}u }} }},")
    lines += ["};", "#endif", "", "#endif", ""]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--profiles", type=Path, default=PROFILES)
    ap.add_argument("--out", type=Path, default=HEADER)
    ap.add_argument("--layout", type=Path, default=LAYOUT, help=argparse.SUPPRESS)
    ap.add_argument("--check", action="store_true", help="validate and compare, write nothing")
    args = ap.parse_args(argv)
    try:
        profiles = load_profiles(args.profiles, args.layout)
        text = render(profiles, args.layout)
    except ProfileError as exc:
        print(f"camera profiles: {exc}", file=sys.stderr)
        return 1
    if args.check:
        current = args.out.read_text(encoding="utf-8") if args.out.is_file() else ""
        if current != text:
            print(f"{args.out} is not up to date with {args.profiles}: run "
                  "python -m tools.research.wifisync_camera_header", file=sys.stderr)
            return 1
        print(f"camera profiles ok: {len(profiles)} profile(s), header up to date")
        return 0
    args.out.write_text(text, encoding="utf-8")
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
