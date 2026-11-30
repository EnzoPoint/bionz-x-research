#!/usr/bin/env python3
"""Generate mods/wifisync/wifisync_hook_profiles.h from mods/wifisync/hook_profiles/*.json.

Each JSON file is a suspend-hook profile written by tools/wifisync_hook_profile.py: the
addresses, lengths and FNV-1a hashes of the im.elf ranges WiFiSync checks before it
redirects im.elf's open/close GOT words, for one im.elf build. The header holds them as one
table; the mod uses the first profile whose ranges hash the same in the running im.elf.

    python -m tools.research.wifisync_hook_header           # rewrite the header
    python -m tools.research.wifisync_hook_header --check   # exit 1 if a profile is invalid
                                                            # or the header is not up to date

Every 32-bit word of the table stays below 0x10000 or is an im.elf address below
0x04000000: tools/research/pack_mod_v2.py relocates words that look like library addresses
of the reference layout, and would otherwise rewrite a hash. Hashes are therefore stored as
two 16-bit halves. No firmware byte is ever written: a profile that carries a long hex run
outside its SHA-256 is refused.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROFILES = ROOT / "mods" / "wifisync" / "hook_profiles"
HEADER = ROOT / "mods" / "wifisync" / "wifisync_hook_profiles.h"

SCHEMA = "wifisync-hook-profile/1"
RANGE_NAMES = ("suspend_fn", "path", "open_plt", "close_plt")
MAX_RANGE = 4096
IM_ADDR_LIMIT = 0x04000000        # below the lowest library of the reference layouts
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$")
HEX32_RE = re.compile(r"^0x[0-9a-f]{8}$")
LONG_HEX_RE = re.compile(r"[0-9a-fA-F]{24,}")
TOP_KEYS = {"schema", "id", "label", "targets", "im_elf", "log_id", "ranges", "got", "evidence",
            "tool", "method", "also_seen_on"}


class ProfileError(ValueError):
    pass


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


def validate(p: dict, name: str) -> dict:
    """Check one profile; return the values the header needs."""
    if not isinstance(p, dict):
        raise ProfileError(f"{name}: not a JSON object")
    extra = set(p) - TOP_KEYS
    if extra:
        raise ProfileError(f"{name}: unknown keys {sorted(extra)}")
    if p.get("schema") != SCHEMA:
        raise ProfileError(f"{name}: schema must be {SCHEMA!r}")
    if not isinstance(p.get("id"), str) or not ID_RE.match(p["id"]):
        raise ProfileError(f"{name}: bad id {p.get('id')!r}")
    if Path(name).stem != p["id"]:
        raise ProfileError(f"{name}: the file name must be {p['id']}.json")
    if not isinstance(p.get("label"), str) or not 0 < len(p["label"]) <= 120 or "*/" in p["label"]:
        raise ProfileError(f"{name}: label must be 1 to 120 characters, without '*/'")
    if not isinstance(p.get("targets"), list) or not all(
            isinstance(t, str) and re.match(r"^[a-z0-9_]{1,32}$", t) for t in p["targets"]):
        raise ProfileError(f"{name}: targets must be a list of build target names")
    for where, s in _strings(p):
        if where == ".im_elf.sha256":
            continue
        if LONG_HEX_RE.search(s):
            raise ProfileError(f"{name}{where}: long hex run: a profile carries no firmware bytes")
    im = p.get("im_elf")
    if not isinstance(im, dict) or not re.match(r"^[0-9a-f]{64}$", str(im.get("sha256", ""))) \
            or not isinstance(im.get("size"), int) or im["size"] <= 0:
        raise ProfileError(f"{name}: im_elf needs size and sha256")
    if p.get("log_id") != int(im["sha256"][:8], 16):
        raise ProfileError(f"{name}: log_id must be the first 4 bytes of the im.elf SHA-256")
    ranges = p.get("ranges")
    if not isinstance(ranges, list) or [r.get("name") for r in ranges] != list(RANGE_NAMES):
        raise ProfileError(f"{name}: ranges must be {', '.join(RANGE_NAMES)}, in that order")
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
    got = p.get("got")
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
    return {"id": p["id"], "label": p["label"], "sha256": im["sha256"], "size": im["size"],
            "log_id": p["log_id"], "ranges": out, "got": gots}


def load_profiles(directory: Path = PROFILES) -> list[dict]:
    files = sorted(directory.glob("*.json"))
    if not files:
        raise ProfileError(f"no profile in {directory}")
    out, seen = [], {}
    for f in files:
        try:
            p = json.loads(f.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise ProfileError(f"{f.name}: {exc}") from exc
        v = validate(p, f.name)
        key = (tuple(v["ranges"]), tuple(v["got"]))
        if key in seen:
            raise ProfileError(f"{f.name}: same ranges and GOT words as {seen[key]}; add the build "
                               f"to that profile's also_seen_on instead")
        seen[key] = f.name
        out.append(v)
    return out


def render(profiles: list[dict]) -> str:
    lines = [
        "/* Generated by tools/research/wifisync_hook_header.py from the JSON files in",
        " * mods/wifisync/hook_profiles/ (one per im.elf build).",
        " * Do not edit: change or add a profile (docs/WIFISYNC_PORTING.md), then run",
        " *   python -m tools.research.wifisync_hook_header",
        " * Hashes are FNV-1a 32 in two 16-bit halves, so that no word of this table looks like a",
        " * library address to tools/research/pack_mod_v2.py. */",
        "#ifndef WIFISYNC_HOOK_PROFILES_H",
        "#define WIFISYNC_HOOK_PROFILES_H",
        "",
        "#include <stdint.h>",
        "",
        "/* The byte ranges of a profile, in this order. */",
        "#define WS_HOOK_FN        0u   /* the function that writes /sys/power/state */",
        "#define WS_HOOK_PATH      1u   /* its \"/sys/power/state\" string, NUL included */",
        "#define WS_HOOK_OPEN_PLT  2u   /* the open@plt stub it calls */",
        "#define WS_HOOK_CLOSE_PLT 3u   /* the close@plt stub it calls */",
        "#define WS_HOOK_RANGES    4u",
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
        "static const ws_hook_profile ws_hook_profiles[] = {",
    ]
    for n, p in enumerate(profiles, 1):
        lines.append(f"    /* {n}. {p['id']}: {p['label']}")
        lines.append(f"     *    im.elf {p['size']} bytes, SHA-256 {p['sha256']} */")
        lines.append(f"    {{ 0x{p['log_id'] & 0xFFFF:04x}u, 0x{p['log_id'] >> 16:04x}u, {{")
        for (addr, n_, h), name in zip(p["ranges"], RANGE_NAMES):
            lines.append(f"        {{ 0x{addr:08x}u, {n_:4d}u, 0x{h & 0xFFFF:04x}u, 0x{h >> 16:04x}u }},"
                         f"   /* {name} */")
        lines.append(f"      }}, 0x{p['got'][0]:08x}u, 0x{p['got'][1]:08x}u }},")
    lines += ["};", "", "#endif", ""]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--profiles", type=Path, default=PROFILES)
    ap.add_argument("--out", type=Path, default=HEADER)
    ap.add_argument("--check", action="store_true", help="validate and compare, write nothing")
    args = ap.parse_args(argv)
    try:
        profiles = load_profiles(args.profiles)
    except ProfileError as exc:
        print(f"hook profiles: {exc}", file=sys.stderr)
        return 1
    text = render(profiles)
    if args.check:
        current = args.out.read_text(encoding="utf-8") if args.out.is_file() else ""
        if current != text:
            print(f"{args.out} is not up to date with {args.profiles}: run "
                  "python -m tools.research.wifisync_hook_header", file=sys.stderr)
            return 1
        print(f"hook profiles ok: {len(profiles)} profile(s), header up to date")
        return 0
    args.out.write_text(text, encoding="utf-8")
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
