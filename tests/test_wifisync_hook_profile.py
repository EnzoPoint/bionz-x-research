"""WiFiSync camera profiles: the profile tool (im.elf suspend hook, libraries, full camera
profiles), the header generator, and the committed profiles.

Offline and read-only. Firmware files are used when present: the folders listed in
WIFISYNC_FIRMWARE_DIRS (os.pathsep-separated: an extracted /usr tree, a flat folder or an
unpacked Sony updater), and the public ILCE-6400 2.00 (8.2.5.7) updater tree unpacked at
firmware/extracted_a6400. They are found by the SHA-256 their profile records; the tests that
need them are skipped otherwise. Every other case runs on small ARM ELF images built here, so
no firmware byte is needed or kept.
"""
from __future__ import annotations

import contextlib
import hashlib
import io
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

from tools import wifisync_hook_profile as hp
from tools.research import wifisync_camera_header as hh

ROOT = Path(__file__).resolve().parents[1]
LEGACY_USR = ROOT / "firmware/extracted_a6400/firmware.tar_unpacked/0700_part_image/dev/nflasha15_unpacked"
PROFILES = ROOT / "mods/wifisync/camera_profiles"
PROFILE_8257 = PROFILES / "ilce6400-fw200-8257.json"
PROFILE_8260 = PROFILES / "ilce6400-fw200-8260.json"
PROFILE_6400A = PROFILES / "ilce6400a-fw101-8276.json"


def _firmware_dirs() -> list[Path]:
    dirs = [Path(d) for d in os.environ.get("WIFISYNC_FIRMWARE_DIRS", "").split(os.pathsep) if d]
    return [d for d in dirs + [LEGACY_USR] if d.is_dir()]


def firmware_of(profile: Path) -> dict | None:
    """The firmware folder files of a committed profile (matched by SHA-256), or None."""
    prof = json.loads(profile.read_text(encoding="utf-8"))
    want = prof["files"]["libmpr.so"]["sha256"]
    for d in _firmware_dirs():
        files = hp.firmware_files(d)
        if files["libmpr.so"] and hashlib.sha256(files["libmpr.so"].read_bytes()).hexdigest() == want:
            return {"dir": d, **files}
    return None


FW_8257 = firmware_of(PROFILE_8257)
FW_8260 = firmware_of(PROFILE_8260)
FW_6400A = firmware_of(PROFILE_6400A)
PUBLIC_IM_ELF = FW_8257["im.elf"] if FW_8257 else LEGACY_USR / "bin/im.elf"

UPM = 0x0092014F


# ------------------------------------------------------------ synthetic im.elf

def t_bl(va: int, target: int, blx: bool) -> bytes:
    """Thumb BL (to Thumb) or BLX (to ARM) from va to target."""
    off = target - (((va + 4) & ~3) if blx else (va + 4))
    s, i1, i2 = (off >> 24) & 1, (off >> 23) & 1, (off >> 22) & 1
    j1, j2 = (~i1 ^ s) & 1, (~i2 ^ s) & 1
    imm11 = (off >> 1) & (0x7FE if blx else 0x7FF)
    hw1 = 0xF000 | s << 10 | ((off >> 12) & 0x3FF)
    hw2 = 0xC000 | j1 << 13 | (0 if blx else 0x1000) | j2 << 11 | imm11
    return struct.pack("<HH", hw1, hw2)


class Thumb:
    """A tiny Thumb assembler: 16-bit ops, BL/BLX, LDR literal with a pool at the end."""

    def __init__(self, va: int):
        self.va, self.code, self.fix, self.pool = va, bytearray(), [], []

    @property
    def here(self) -> int:
        return self.va + len(self.code)

    def h(self, *hws: int) -> "Thumb":
        for hw in hws:
            self.code += struct.pack("<H", hw)
        return self

    def call(self, target: int, blx: bool) -> "Thumb":
        self.code += t_bl(self.here, target, blx)
        return self

    def ldr(self, rd: int, value: int) -> "Thumb":
        self.fix.append((len(self.code), rd, len(self.pool)))
        self.pool.append(value)
        return self.h(0)

    def finish(self) -> bytes:
        if len(self.code) % 4:
            self.h(0xBF00)                                   # nop to align the pool
        base = self.here
        for off, rd, k in self.fix:
            lit = base + 4 * k
            imm = (lit - ((self.va + off + 4) & ~3)) // 4
            assert 0 <= imm < 256
            struct.pack_into("<H", self.code, off, 0x4800 | rd << 8 | imm)
        for v in self.pool:
            self.code += struct.pack("<I", v & 0xFFFFFFFF)
        return bytes(self.code)


def movw(rd: int, imm16: int) -> tuple[int, int]:
    return (0xF240 | ((imm16 >> 11) & 1) << 10 | (imm16 >> 12),
            ((imm16 >> 8) & 7) << 12 | rd << 8 | (imm16 & 0xFF))


def build_im_elf(extra: str | None = None, errno: bool = False, relro: bool = False,
                 et_dyn: bool = False, rodata_pointer: bool = False, writer: str = "im.elf") -> tuple[bytes, dict]:
    """A non-PIE ARM ELF shaped like im.elf: PLT stubs for open/write/close through
    R_ARM_JUMP_SLOT GOT words, one suspend function and its upm caller, .ARM.exidx."""
    TEXT, RODATA, EXIDX, GOT = 0x8240, 0x8400, 0x8480, 0x10500
    names = ["open", "write", "close"] + (["__errno_location"] if errno else [])
    dynstr = b"\0" + b"".join(n.encode() + b"\0" for n in names)
    dynsym = bytes(16)
    for n in names:
        dynsym += struct.pack("<IIIBBH", dynstr.index(n.encode() + b"\0"), 0, 0, 0x12, 0, 0)
    got_slot = {n: GOT + 12 + 4 * i for i, n in enumerate(names[:3])}
    rel_plt = b"".join(struct.pack("<II", got_slot[n], (i + 1) << 8 | 22) for i, n in enumerate(names[:3]))
    plt = bytearray(struct.pack("<5I", 0xE52DE004, 0xE59FE004, 0xE08FE00E, 0xE5BEF008, 0))
    stub = {}
    for n in names[:3]:
        va = 0x8200 + len(plt)
        diff = got_slot[n] - (va + 8)
        assert 0 <= diff >> 12 <= 0xFF
        plt += struct.pack("<3I", 0xE28FC600, 0xE28CCA00 | (diff >> 12), 0xE5BCF000 | (diff & 0xFFF))
        stub[n] = va
    strings = {"path": RODATA, "warm": RODATA + 17, "mem": RODATA + 22, "shell": RODATA + 26}
    rodata = bytearray(b"/sys/power/state\0warm\0mem\0" + b"echo mem > /sys/power/state\0")
    if writer == "elsewhere":                  # no '/sys/power/state' in this im.elf at all
        rodata = rodata.replace(b"state", b"stale")
    if rodata_pointer:
        rodata += bytes(-len(rodata) % 4) + struct.pack("<I", strings["path"])

    fn = Thumb(TEXT)
    opened = strings["mem"] if writer == "unused" else strings["path"]   # "unused": the string stays unread
    fn.h(0xB510).ldr(0, opened).call(stub["open"], True).h(0x4604)
    fn.ldr(1, strings["warm"]).h(0x2204, 0x4620).call(stub["write"], True)
    fn.ldr(1, strings["mem"]).h(0x2203, 0x4620).call(stub["write"], True)
    fn.h(0x4620).call(stub["close"], True).h(0xBD10)
    fn_code = fn.finish()
    fn_end = TEXT + len(fn_code)
    caller = Thumb(fn_end)
    caller.h(0xB510, 0x4603).ldr(2, UPM).h(0x4293, 0xD101, 0x2001).call(TEXT, False).h(0xBD10)
    caller_code = caller.finish()
    funcs = [TEXT, fn_end]
    text = bytearray(fn_code + caller_code)
    extra_va = TEXT + len(text)
    if extra:
        x = Thumb(extra_va)
        x.h(0xB500)
        if extra == "ldr":
            x.ldr(0, strings["path"])
        elif extra == "movw":
            x.h(*movw(0, strings["path"]))
        elif extra == "addpc":
            add_va = x.here + 2
            x.ldr(0, strings["path"] - (add_va + 4)).h(0x4478)    # ldr r0, =k; add r0, pc
        elif extra == "shell":
            x.ldr(0, strings["shell"])
        x.h(0xBD00)
        text += x.finish()
        funcs.append(extra_va)
    exidx = b"".join(struct.pack("<II", (f - (EXIDX + 8 * i)) & 0x7FFFFFFF, 1) for i, f in enumerate(funcs))

    image = bytearray(0x500)
    def put(va, blob):
        image[va - 0x8000:va - 0x8000 + len(blob)] = blob
    put(0x8100, dynsym)
    put(0x8180, dynstr)
    put(0x81C0, rel_plt)
    put(0x8200, plt)
    put(TEXT, text)
    put(RODATA, rodata)
    put(EXIDX, exidx)
    assert TEXT + len(text) <= RODATA and EXIDX + len(exidx) <= 0x8500
    got = struct.pack("<3I", 0, 0, 0) + b"".join(struct.pack("<I", 0x8200) for _ in range(3))
    image += got
    shstr = b"\0.dynsym\0.dynstr\0.rel.plt\0.plt\0.text\0.rodata\0.ARM.exidx\0.got\0.shstrtab\0"

    def sh(name, typ, flags, addr, off, size, link=0, entsize=0):
        return struct.pack("<10I", shstr.index(name.encode() + b"\0") if name else 0, typ, flags, addr,
                           off, size, link, 0, 4, entsize)
    shstr_off = len(image)
    image += shstr
    image += bytes(-len(image) % 4)
    shoff = len(image)
    shdrs = [sh("", 0, 0, 0, 0, 0),
             sh(".dynsym", 11, 2, 0x8100, 0x100, len(dynsym), 2, 16),
             sh(".dynstr", 3, 2, 0x8180, 0x180, len(dynstr)),
             sh(".rel.plt", 9, 2, 0x81C0, 0x1C0, len(rel_plt), 1, 8),
             sh(".plt", 1, 6, 0x8200, 0x200, len(plt)),
             sh(".text", 1, 6, TEXT, TEXT - 0x8000, len(text)),
             sh(".rodata", 1, 2, RODATA, RODATA - 0x8000, len(rodata)),
             sh(".ARM.exidx", 0x70000001, 0x82, EXIDX, EXIDX - 0x8000, len(exidx), 5),
             sh(".got", 1, 3, GOT, 0x500, len(got)),
             sh(".shstrtab", 3, 0, 0, shstr_off, len(shstr))]
    image += b"".join(shdrs)
    phdrs = [struct.pack("<8I", 1, 0, 0x8000, 0x8000, 0x500, 0x500, 5, 0x1000),
             struct.pack("<8I", 1, 0x500, GOT, GOT, len(got), len(got), 6, 0x1000)]
    if relro:
        phdrs.append(struct.pack("<8I", 0x6474E552, 0x500, GOT, GOT, len(got), len(got), 4, 1))
    struct.pack_into(f"<{len(b''.join(phdrs))}s", image, 0x34, b"".join(phdrs))
    ident = b"\x7fELF\x01\x01\x01" + bytes(9)
    struct.pack_into("<16sHHIIIIIHHHHHH", image, 0, ident, 3 if et_dyn else 2, 40, 1, TEXT | 1, 0x34,
                     shoff, 0x5000002, 52, 32, len(phdrs), 40, len(shdrs), len(shdrs) - 1)
    facts = {"fn": TEXT, "fn_len": len(fn_code), "path": strings["path"], "open_plt": stub["open"],
             "close_plt": stub["close"], "open_got": got_slot["open"], "close_got": got_slot["close"],
             "caller_fn": fn_end, "extra": extra_va if extra else None}
    return bytes(image), facts


def analyze_bytes(data: bytes, **kw) -> hp.Analysis:
    return hp.analyze(hp.Image(data), kw.pop("ident", "synthetic"), kw.pop("label", "synthetic"),
                      kw.pop("targets", []))


class TestSyntheticImElf(unittest.TestCase):
    """The proof and its refusals, on images built here."""

    def test_profile_of_a_well_formed_image(self):
        data, f = build_im_elf()
        p = analyze_bytes(data).profile
        r = {x["name"]: x for x in p["ranges"]}
        self.assertEqual(int(r["suspend_fn"]["addr"], 16), f["fn"])
        self.assertEqual(r["suspend_fn"]["len"], f["fn_len"])
        self.assertEqual((int(r["path"]["addr"], 16), r["path"]["len"]), (f["path"], 17))
        self.assertEqual((int(r["open_plt"]["addr"], 16), r["open_plt"]["len"]), (f["open_plt"], 12))
        self.assertEqual(int(r["close_plt"]["addr"], 16), f["close_plt"])
        self.assertEqual(p["got"], {"open": hp.hx(f["open_got"]), "close": hp.hx(f["close_got"])})
        self.assertEqual(p["evidence"]["caller"]["message"], hp.hx(UPM))
        self.assertEqual(p["evidence"]["caller"]["function"], hp.hx(f["caller_fn"]))
        self.assertEqual(p["evidence"]["written"], ["warm", "mem"])
        for x in p["ranges"]:
            o = int(x["addr"], 16) - 0x8000
            self.assertEqual(x["fnv1a32"], hp.hx(hp.fnv1a32(data[o:o + x["len"]])))

    def test_profile_holds_no_firmware_bytes(self):
        data, _ = build_im_elf()
        text = json.dumps(analyze_bytes(data).profile)
        for x in analyze_bytes(data).profile["ranges"]:
            o = int(x["addr"], 16) - 0x8000
            self.assertNotIn(data[o:o + 4].hex(), text.replace(hashlib.sha256(data).hexdigest(), ""))

    def test_second_user_of_the_path_is_refused(self):
        for how in ("ldr", "movw", "addpc"):
            with self.subTest(how=how):
                data, f = build_im_elf(extra=how)
                with self.assertRaisesRegex(hp.AnalysisError, "more than one function"):
                    analyze_bytes(data)

    def test_shell_command_writing_the_file_is_refused(self):
        data, _ = build_im_elf(extra="shell")
        with self.assertRaisesRegex(hp.AnalysisError, "another string containing 'power/state'"):
            analyze_bytes(data)

    def test_pointer_to_the_path_in_data_is_refused(self):
        data, _ = build_im_elf(rodata_pointer=True)
        with self.assertRaisesRegex(hp.AnalysisError, "pointer table"):
            analyze_bytes(data)

    def test_errno_import_is_refused(self):
        data, _ = build_im_elf(errno=True)
        with self.assertRaisesRegex(hp.AnalysisError, "errno"):
            analyze_bytes(data)

    def test_got_under_relro_is_refused(self):
        data, _ = build_im_elf(relro=True)
        with self.assertRaisesRegex(hp.AnalysisError, "RELRO"):
            analyze_bytes(data)

    def test_pie_is_refused(self):
        data, _ = build_im_elf(et_dyn=True)
        with self.assertRaisesRegex(hp.AnalysisError, "ET_EXEC"):
            analyze_bytes(data)

    def test_check_and_verify(self):
        data, f = build_im_elf()
        with tempfile.TemporaryDirectory() as tmp:
            prof = analyze_bytes(data, ident="synthetic-1").profile
            camera = {"id": "synthetic-1", "suspend_hook": {k: prof[k] for k in hp.SUSPEND_KEYS}}
            (Path(tmp) / "synthetic-1.json").write_text(json.dumps(camera))
            res = hp.check_existing(hp.Image(data), Path(tmp))
            self.assertTrue(res[0]["match"] and res[0]["same_file"])
            changed = bytearray(data)
            changed[f["fn"] - 0x8000 + 2] ^= 0x01
            res = hp.check_existing(hp.Image(bytes(changed)), Path(tmp))
            self.assertFalse(res[0]["match"])
            self.assertEqual([k for k, ok in res[0]["ranges"].items() if not ok], ["suspend_fn"])
            checks = dict((n, ok) for n, ok, _ in hp.verify(prof, hp.Image(data)))
            self.assertTrue(all(checks.values()), checks)
            checks = dict((n, ok) for n, ok, _ in hp.verify(prof, hp.Image(bytes(changed))))
            self.assertFalse(checks["range_suspend_fn_fnv"])

    def test_writer_not_in_this_im_elf(self):
        for writer, why in (("elsewhere", "no '/sys/power/state' string"),
                            ("unused", "no instruction loads")):
            with self.subTest(writer=writer):
                data, _ = build_im_elf(writer=writer)
                with self.assertRaises(hp.AnalysisError) as cm:
                    analyze_bytes(data)
                self.assertIn(why, str(cm.exception))
                self.assertIn("not in this im.elf", str(cm.exception))
                with tempfile.TemporaryDirectory() as tmp:
                    im = Path(tmp) / "im.elf"
                    im.write_bytes(data)
                    out = io.StringIO()
                    with contextlib.redirect_stdout(out):
                        self.assertEqual(hp.main(["check", str(im)]), 1)
                    self.assertEqual(out.getvalue().count("NO PROFILE:"), 1, out.getvalue())
                    self.assertIn(why, out.getvalue())

    def test_unreadable_inputs_end_with_a_message(self):
        with tempfile.TemporaryDirectory() as tmp:
            junk = Path(tmp) / "im.elf"
            junk.write_bytes(b"not an elf")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(hp.main(["check", str(junk)]), 2)
                self.assertEqual(hp.main(["analyze", str(Path(tmp) / "missing"), "--id", "x", "--label", "x"]), 2)
            self.assertEqual(out.getvalue().count("cannot read the input"), 2)
            (Path(tmp) / "libmpr.so").write_bytes(b"\x7fELF" + bytes(10))
            rep = hp.fingerprint_libs(Path(tmp))
            self.assertIn("error", rep["libraries"]["libmpr.so"])

    def test_damaged_images_are_refused_not_crashed(self):
        data, _ = build_im_elf()
        damaged = [data[:n] for n in range(0, len(data), 97)]
        for off, fmt in ((0x1C, "<I"), (0x20, "<I"), (0x2C, "<H"), (0x30, "<H")):
            b = bytearray(data)
            struct.pack_into(fmt, b, off, 0xFFFF)
            damaged.append(bytes(b))
        b = bytearray(data)                          # .text claiming 1 GiB
        shoff = struct.unpack_from("<I", data, 0x20)[0]
        struct.pack_into("<I", b, shoff + 5 * 40 + 20, 0x40000000)
        damaged.append(bytes(b))
        for blob in damaged:
            try:
                img = hp.Image(blob)
                hp.check_existing(img)
                hp.analyze(img, "x", "x", [])
            except (hp.AnalysisError, ValueError, struct.error, IndexError):
                pass

    def test_cli_check_exit_codes(self):
        data, _ = build_im_elf()
        with tempfile.TemporaryDirectory() as tmp:
            im = Path(tmp) / "im.elf"
            im.write_bytes(data)
            prof_dir = Path(tmp) / "profiles"
            prof_dir.mkdir()
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(hp.main(["check", str(im), "--profiles", str(prof_dir)]), 1)
                # A camera profile needs the two libraries as well.
                self.assertEqual(hp.main(["analyze", str(im), "--id", "synthetic-1", "--label", "test",
                                          "--model", "M", "--firmware", "1", "--build", "1", "--target", "t",
                                          "--out", str(prof_dir / "synthetic-1.json")]), 1)
                self.assertFalse((prof_dir / "synthetic-1.json").exists())
                sec = analyze_bytes(data).profile
                (prof_dir / "synthetic-1.json").write_text(json.dumps(
                    {"id": "synthetic-1", "suspend_hook": {k: sec[k] for k in hp.SUSPEND_KEYS}}))
                self.assertEqual(hp.main(["check", str(im), "--profiles", str(prof_dir)]), 0)
                self.assertEqual(hp.main(["verify", str(prof_dir / "synthetic-1.json"), str(im)]), 1)
            self.assertIn("NO PROFILE: libmpr.so not found", out.getvalue())
            self.assertIn("hook_profile", out.getvalue())
            self.assertIn("PASS suspend_analysis_reproduces_profile", out.getvalue())
            self.assertIn("FAIL libmpr.so_present", out.getvalue())


@unittest.skipUnless(os.environ.get("WIFISYNC_EXTRA_IM_ELF"), "set WIFISYNC_EXTRA_IM_ELF to an im.elf to try")
class TestExtraImElf(unittest.TestCase):
    """Any other im.elf at hand (another build or body): a profile, or a clear refusal."""

    def test_profile_or_clear_refusal(self):
        img = hp.Image.from_file(Path(os.environ["WIFISYNC_EXTRA_IM_ELF"]))
        try:
            prof = hp.analyze(img, "extra", "extra", []).profile
        except hp.AnalysisError as exc:
            self.assertTrue(str(exc))
            return
        checks = dict((n, ok) for n, ok, _ in hp.verify(prof, img))
        self.assertTrue(all(checks.values()), checks)
        # A committed profile of this very file must be what the tool makes of it.
        for f in sorted(PROFILES.glob("*.json")):
            committed = json.loads(f.read_text(encoding="utf-8"))["suspend_hook"]
            if committed and committed["im_elf"]["sha256"] == prof["im_elf"]["sha256"]:
                for key in hp.SUSPEND_KEYS:
                    self.assertEqual(committed[key], prof[key], f"{f.name}: {key}")


@unittest.skipUnless(PUBLIC_IM_ELF.is_file(), "public 8.2.5.7 im.elf not found (WIFISYNC_FIRMWARE_DIRS)")
class TestPublicImElf(unittest.TestCase):
    """The ILCE-6400 2.00 (8.2.5.7) im.elf from Sony's public updater."""

    @classmethod
    def setUpClass(cls):
        cls.img = hp.Image.from_file(PUBLIC_IM_ELF)
        cls.res = hp.analyze(cls.img, "ilce6400-fw200-8257",
                             "ILCE-6400 FW 2.00, Sony CE Linux 8.2.5.7 (Sony public updater)",
                             ["ilce_6400_8257"])

    def test_reproduces_the_constants_the_mod_pinned(self):
        p = self.res.profile
        got = [(x["name"], int(x["addr"], 16), x["len"]) for x in p["ranges"]]
        self.assertEqual(got, [("suspend_fn", 0x93D8, 0x5C), ("path", 0xBF5E, 17),
                               ("open_plt", 0x8E6C, 12), ("close_plt", 0x9024, 12)])
        self.assertEqual(p["got"], {"open": "0x00014c20", "close": "0x00014cac"})
        self.assertEqual(p["evidence"]["caller"], {"call_site": "0x00009c60", "function": "0x00009a5c",
                                                   "case": "0x00009c48", "message": "0x0092014f"})
        self.assertEqual(p["evidence"]["written"], ["warm", "mem"])
        self.assertEqual(p["evidence"]["direct_callers"], 1)
        self.assertEqual(p["evidence"]["function_pointers"], 0)

    def test_hashes_equal_the_bytes_the_mod_compared_before_profiles(self):
        # FNV-1a of the byte strings wifisync_mod.c held at 2467f6ce (same_code arguments).
        want = {"suspend_fn": "0x30bc56df", "path": "0xed5e4459", "open_plt": "0x379a950d",
                "close_plt": "0xfcd32f4e"}
        self.assertEqual({x["name"]: x["fnv1a32"] for x in self.res.profile["ranges"]}, want)

    def test_committed_suspend_section_is_the_tool_output(self):
        committed = json.loads(PROFILE_8257.read_text(encoding="utf-8"))["suspend_hook"]
        self.assertEqual(committed, {k: json.loads(json.dumps(self.res.profile))[k] for k in hp.SUSPEND_KEYS})

    def test_check_finds_the_committed_profile(self):
        res = hp.check_existing(self.img)
        self.assertTrue(any(r["match"] and r["id"] == "ilce6400-fw200-8257" for r in res))

    def test_decoder_agrees_with_capstone(self):
        try:
            from capstone import CS_ARCH_ARM, CS_MODE_THUMB, Cs
        except ImportError:
            self.skipTest("capstone not installed")
        md = Cs(CS_ARCH_ARM, CS_MODE_THUMB)
        for lo, hi in ((0x93D8, 0x9434), (0x9A5C, 0x9D90)):
            for ins in hp.sweep(self.img, lo, hi):
                cs = next(md.disasm(self.img.read(ins.va, ins.size), ins.va), None)
                self.assertIsNotNone(cs, hex(ins.va))
                self.assertEqual(cs.size, ins.size, hex(ins.va))
                if ins.kind in ("bl", "blx"):
                    self.assertEqual(int(cs.op_str.lstrip("#"), 16), ins.value, hex(ins.va))
                if ins.kind == "ldr_lit" and cs.mnemonic.startswith("ldr"):
                    self.assertIn("pc", cs.op_str, hex(ins.va))


# The values the single-target builds pinned in wifisync_mod.c and wifisync_hook.S (TARGET
# ilce_6400_8257 and ilce_6400, poc/wifisync-final-6): the committed profiles must hold the
# same ones, so that each build is checked and hooked exactly as before.
PINNED_BEFORE = {
    "ilce6400-fw200-8257": {"mpr": (12740352, "0x7a4ed0d1"), "fsys": (411548, "0x61e41f02"),
                            "con_put": "0x008791a4", "literal": "0x00b2d17c", "camera_id": "0xa6e41f02",
                            "target": "ilce_6400_8257", "build": "8.2.5.7"},
    "ilce6400-fw200-8260": {"mpr": (12665872, "0x409f7b77"), "fsys": (411504, "0xe1c5b626"),
                            "con_put": "0x00869d24", "literal": "0x00b1b624", "camera_id": "0xa6c5b626",
                            "target": "ilce_6400", "build": "8.2.6.0"},
}
FSYS_BEFORE = {"open": 0x1BF84, "read": 0x18588, "close": 0x18388, "stat": 0x1A544,
               "find_first": 0x19478, "find_next": 0x19634}


class TestCommittedProfiles(unittest.TestCase):
    def test_the_6400_builds_keep_their_pinned_values(self):
        for pid, pin in PINNED_BEFORE.items():
            p = json.loads((PROFILES / f"{pid}.json").read_text(encoding="utf-8"))
            with self.subTest(pid=pid):
                lm, lf = p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"]
                self.assertEqual((lm["size"], lm["fnv1a32_first_4096"]), pin["mpr"])
                self.assertEqual((lf["size"], lf["fnv1a32_first_4096"]), pin["fsys"])
                cap = p["sites"][hp.CON_PUT_SITE]
                self.assertEqual(cap["value"], pin["con_put"])
                self.assertEqual(cap["literal_word"], pin["literal"])
                self.assertEqual(p["camera_id"], pin["camera_id"])
                self.assertEqual((p["identity"]["target"], p["identity"]["build"], p["identity"]["body"],
                                  p["identity"]["firmware"]), (pin["target"], pin["build"], "ILCE-6400", "2.00"))
                fsys = {k: p["sites"][site] for k, site in hp.FSYS_SITES.items()}
                self.assertEqual({k: int(v["value"], 16) for k, v in fsys.items()}, FSYS_BEFORE)
                # The identity bytes fsys_resolve() compared before profiles, now as length + FNV-1a.
                self.assertEqual({k: (v["identity"]["len"], v["identity"]["fnv1a32"]) for k, v in fsys.items()},
                                 {k: (len(b), hp.hx(hp.fnv1a32(b))) for k, b in hp.FSYS_IDENTITY.items()})
                self.assertEqual(cap["patch"], {"len": 12, "fnv1a32": hp.hx(hp.fnv1a32(hp.CON_PUT_REPLAY))})

    def test_the_6400a_values_of_the_portability_study(self):
        p = json.loads(PROFILE_6400A.read_text(encoding="utf-8"))
        lm, lf = p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"]
        self.assertEqual((lm["size"], lm["fnv1a32_first_4096"]), (12666664, "0xb8343b5e"))
        self.assertEqual((lf["size"], lf["fnv1a32_first_4096"]), (411536, "0x70bb59f6"))
        cap = p["sites"][hp.CON_PUT_SITE]
        self.assertEqual((cap["value"], cap["literal_word"]),
                         ("0x00869f18", "0x00b1b8cc"))
        self.assertEqual({k: int(p["sites"][site]["value"], 16) - FSYS_BEFORE[k] for k, site in hp.FSYS_SITES.items()},
                         {k: 0x60 for k in FSYS_BEFORE})
        r = {x["name"]: int(x["addr"], 16) for x in p["suspend_hook"]["ranges"]}
        self.assertEqual((r["suspend_fn"], r["path"], r["open_plt"], r["close_plt"]),
                         (0x9548, 0xC22E, 0x912C, 0x90E4))
        self.assertEqual(p["suspend_hook"]["got"], {"open": "0x000151e8", "close": "0x000151d0"})
        self.assertEqual(p["identity"], {"body": "ILCE-6400A", "firmware": "1.01", "build": "8.2.7.6",
                                         "target": "ilce_6400a", "system_version": "38117_03.2026041003"})
        self.assertEqual(p["camera_id"], hp.hx(hp.camera_id_of(0x70BB59F6, 38117)))
        self.assertEqual(p["camera_id"], "0xa67af9ef")
        self.assertEqual(p["radio"], {"nvram": "high/bcm4339_H_14.txt"})

    def test_camera_id_tells_bodies_apart(self):
        # The ILCE-6400 values stay those of the single-build packages; bodies that share its
        # libInfraFsys.so (the ILCE-6100 and ILCE-7RM3A have the 8.2.6.0 one) get their own.
        fnv = 0xE1C5B626
        ids = {b: hp.camera_id_of(fnv, b) for b in (38111, 38115, 37161, 38117)}
        self.assertEqual(ids[38111], 0xA6C5B626)
        self.assertEqual(hp.camera_id_of(0x61E41F02), 0xA6E41F02)
        self.assertEqual(len(set(ids.values())), len(ids), {b: hex(v) for b, v in ids.items()})

    def test_library_match_is_first_match(self):
        profiles = hp.load_camera_profiles()
        p = json.loads(PROFILE_8257.read_text(encoding="utf-8"))
        self.assertEqual(hp.library_match(profiles, p["files"]["libmpr.so"],
                                          p["files"]["libInfraFsys.so"]), "ilce6400-fw200-8257")
        other = dict(p["files"]["libmpr.so"], size=1)
        self.assertIsNone(hp.library_match(profiles, other, p["files"]["libInfraFsys.so"]))

    def test_former_target_values_still_readable(self):
        # tools/fw_profiles read the per-target #defines and prologues of wifisync_mod.c: the
        # same names now come from the profiles.
        pins = hp.pinned_targets()
        self.assertEqual(pins["ilce_6400_8257"]["LIBMPR_LEN"], 12740352)
        self.assertEqual(pins["ilce_6400"]["LIBMPR_LEN"], 12665872)
        self.assertEqual(pins["ilce_6400a"]["MPR_CON_PUT_WS_OFF"], 0x869F18)
        self.assertEqual(pins["ilce_6400"]["FSY_OPEN_OFF"], pins["ilce_6400_8257"]["FSY_OPEN_OFF"])
        self.assertEqual(set(hp.pinned_prologues()), {"open", "read", "close", "stat", "find_first",
                                                     "find_next", "con_put"})

    def test_field_names_shared_with_fw_profiles(self):
        for f in sorted(PROFILES.glob("*.json")):
            p = json.loads(f.read_text(encoding="utf-8"))
            with self.subTest(profile=f.name):
                self.assertTrue({"body", "firmware", "build"} <= set(p["identity"]))
                self.assertTrue(all({"size", "sha256"} <= set(v) for v in p["files"].values()))
                self.assertEqual(set(p["sites"]), set(hp.CAMERA_SITES))
                for name, site in p["sites"].items():
                    self.assertTrue({"lib", "value", "found_by"} <= set(site), name)
                    self.assertIsInstance(site["found_by"], list)


@unittest.skipUnless(FW_8257 or FW_8260 or FW_6400A,
                     "no firmware folder of a committed profile (WIFISYNC_FIRMWARE_DIRS)")
class TestCameraProfilesFromFirmware(unittest.TestCase):
    """analyze reproduces each committed profile from its firmware files; verify passes."""

    CASES = (
        (FW_8257, PROFILE_8257, {"target": "ilce_6400_8257", "body": "ILCE-6400", "firmware": "2.00",
                                 "build": "8.2.5.7"}),
        (FW_8260, PROFILE_8260, {"target": "ilce_6400", "body": "ILCE-6400", "firmware": "2.00",
                                 "build": "8.2.6.0"}),
        (FW_6400A, PROFILE_6400A, {"target": "ilce_6400a", "body": "ILCE-6400A", "firmware": "1.01",
                                   "build": "8.2.7.6"}),
    )

    def test_analyze_reproduces_and_verify_passes(self):
        for fw, path, status in self.CASES:
            if fw is None:
                continue
            committed = json.loads(path.read_text(encoding="utf-8"))
            with self.subTest(profile=path.name):
                # A folder without the root file system's version.txt gives it as the option.
                given = dict(status, system_version=None if fw.get("version.txt") else
                             committed["identity"]["system_version"])
                res = hp.analyze_camera(fw, committed["id"], committed["label"], given)
                made = json.loads(json.dumps(res.profile))
                self.assertEqual({k: v for k, v in made.items() if k != "notes"},
                                 {k: v for k, v in committed.items() if k != "notes"})
                self.assertFalse([r for r in res.report if r.startswith("REVIEW")], res.report)
                checks = [c for c in hp.verify_camera(committed, fw)
                          if fw.get("version.txt") or c[0] != "version.txt_present"]
                self.assertTrue(all(ok for _, ok, _ in checks), [c for c in checks if not c[1]])
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    self.assertEqual(hp.main(["check", "--firmware-dir", str(fw["dir"])]), 0, out.getvalue())
                self.assertIn(f"LIBRARIES MATCH {committed['id']}", out.getvalue())
                self.assertIn(f"MATCH {committed['id']} suspend hook", out.getvalue())

    def test_8260_suspend_section_has_the_8257_ranges(self):
        a = json.loads(PROFILE_8257.read_text(encoding="utf-8"))["suspend_hook"]
        b = json.loads(PROFILE_8260.read_text(encoding="utf-8"))["suspend_hook"]
        self.assertEqual((a["ranges"], a["got"]), (b["ranges"], b["got"]))
        self.assertNotEqual(a["im_elf"]["sha256"], b["im_elf"]["sha256"])

    def test_a_changed_library_fails_verify(self):
        fw, path, _ = next(c for c in self.CASES if c[0] is not None)
        committed = json.loads(path.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as tmp:
            data = bytearray(fw["libInfraFsys.so"].read_bytes())
            off = int(committed["sites"]["WiFiSync.FSYS_STAT"]["value"], 16)
            data[off + 1] ^= 0x01
            (Path(tmp) / "libInfraFsys.so").write_bytes(bytes(data))
            checks = dict((n, ok) for n, ok, _ in hp.verify_camera(
                committed, {**fw, "libInfraFsys.so": Path(tmp) / "libInfraFsys.so"}))
        self.assertFalse(checks["fsys"])
        self.assertFalse(checks["libInfraFsys.so_sha256"])
        self.assertTrue(checks["capture_hook"])

    def test_libraries_report(self):
        fw, path, _ = next(c for c in self.CASES if c[0] is not None)
        rep = hp.fingerprint_libs(fw["dir"], ROOT / "tools/native_camera/mlv2/reference_layout_ilce6400.txt")
        committed = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(rep["profile_match"], committed["id"])
        self.assertEqual({**rep["libraries"]["libmpr.so"]["sites"], **rep["libraries"]["libInfraFsys.so"]["sites"]},
                         committed["sites"])
        self.assertEqual(rep["layout"]["ConPutWriteStill"],
                         hp.hx(0x07144000 + int(committed["sites"][hp.CON_PUT_SITE]["value"], 16)))
        self.assertEqual(rep["review"], [])


@unittest.skipUnless(FW_8257 is not None and FW_8257["libmpr.so"].parent.name == "lib",
                     "public 8.2.5.7 /usr tree not found (WIFISYNC_FIRMWARE_DIRS)")
class TestLibraries(unittest.TestCase):
    def test_public_libraries_are_the_8257_profile(self):
        usr = FW_8257["libmpr.so"].parent.parent
        rep = hp.fingerprint_libs(usr, ROOT / "tools/native_camera/mlv2/reference_layout_ilce6400.txt")
        self.assertEqual(rep["profile_match"], "ilce6400-fw200-8257")
        self.assertEqual(rep["layout"]["ConPutWriteStill"], "0x079bd1a4")
        self.assertEqual(rep["layout"]["trampoline resume"], "0x079bd1b1")
        self.assertEqual(rep["layout"]["trampoline literal"], "0x079bd2b0")
        con = rep["libraries"]["libmpr.so"]["sites"][hp.CON_PUT_SITE]
        self.assertEqual((con["found_by"], con["literal_word"]), (["name"], "0x00b2d17c"))
        fsys = rep["libraries"]["libInfraFsys.so"]["sites"]
        self.assertTrue(all(v["found_by"] == ["name"] for v in fsys.values()))
        self.assertTrue(all(v is not None for v in rep["wifi_files"].values()), rep["wifi_files"])
        self.assertEqual(rep["ap_tools"]["wpa_cli"], "/usr/bin/wpa_cli")
        self.assertEqual(rep["review"], [])
        self.assertIn("the six Fsys entries are at the ilce6400-fw200-8257 offsets", rep["notes"])


class TestResolver(unittest.TestCase):
    """Exported name first, then the pinned bytes (unique match only); doubtful cases said."""

    @classmethod
    def setUpClass(cls):
        cls.data, cls.f = build_im_elf()
        cls.elf = hp.Elf32Image(cls.data)
        o = cls.f["fn"] - 0x8000
        cls.head = cls.data[o:o + 6]

    def test_pattern_unique_found_and_flagged_for_review(self):
        r = hp.resolve(self.elf, self.data, {}, "Fsys_Open", self.head)
        self.assertEqual((r["offset"], r["identity_as_pinned"]), (hp.hx(self.f["fn"]), True))
        self.assertIn("confirm by disassembly", r["review"])

    def test_pattern_with_a_wildcard(self):
        changed = bytes([self.head[0], self.head[1] ^ 0xFF]) + self.head[2:]
        self.assertEqual(hp.find_pattern(self.elf, self.data, changed, frozenset({1})), [self.f["fn"]])
        self.assertEqual(hp.find_pattern(self.elf, self.data, changed), [])

    def test_ambiguous_or_absent_pattern_is_not_guessed(self):
        r = hp.resolve(self.elf, self.data, {}, "x", b"\x10\xb5")          # push {r4, lr}: twice
        self.assertIsNone(r["offset"])
        self.assertIn("not chosen", r["review"])
        r = hp.resolve(self.elf, self.data, {}, "x", b"\xde\xad\xbe\xef\x00\x11")
        self.assertIsNone(r["offset"])
        self.assertIn("not in the library", r["review"])

    def test_exported_name_wins_and_its_identity_is_checked(self):
        from tools.research.elf32_lite import ElfSymbol
        dyn = {"x": ElfSymbol("x", self.f["fn"] | 1, 92, "T", "dynsym")}
        r = hp.resolve(self.elf, self.data, dyn, "x", self.head)
        self.assertEqual((r["found_by"], r["identity_as_pinned"]), ("exported name", True))
        self.assertNotIn("review", r)
        r = hp.resolve(self.elf, self.data, dyn, "x", b"\x00" * 6)
        self.assertFalse(r["identity_as_pinned"])
        self.assertIn("by hand", r["review"])

    def test_ap_tools_need_a_tree(self):
        with tempfile.TemporaryDirectory() as tmp:
            rep = hp.fingerprint_libs(Path(tmp))
            self.assertIsInstance(rep["ap_tools"], str)
            self.assertFalse(any("wpa_cli" in r for r in rep["review"]))
            (Path(tmp) / "sbin").mkdir()
            (Path(tmp) / "sbin/dhcpd").write_bytes(b"")
            rep = hp.fingerprint_libs(Path(tmp), root=Path(tmp))
            self.assertEqual(rep["ap_tools"]["dhcpd"], "/usr/sbin/dhcpd")
            self.assertTrue(any(r.startswith("wpa_cli not found") for r in rep["review"]))


class TestHeaderGenerator(unittest.TestCase):
    def run_main(self, *argv) -> int:
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return hh.main(list(argv))

    def test_committed_header_is_up_to_date(self):
        self.assertEqual(self.run_main("--check"), 0)

    def test_stale_header_fails_the_check(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "h.h"
            out.write_text(hh.render(hh.load_profiles()).replace("0x000093d8u", "0x000093dau"))
            self.assertEqual(self.run_main("--out", str(out), "--check"), 1)
            self.assertEqual(self.run_main("--out", str(out)), 0)
            self.assertEqual(self.run_main("--out", str(out), "--check"), 0)

    def _bad(self, mutate, name="ilce6400-fw200-8257.json") -> str:
        p = json.loads(PROFILE_8257.read_text(encoding="utf-8"))
        mutate(p)
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / name).write_text(json.dumps(p))
            with self.assertRaises(hh.ProfileError) as cm:
                hh.load_profiles(Path(tmp))
        return str(cm.exception)

    def test_invalid_profiles_are_refused(self):
        sus = lambda f: (lambda p: f(p["suspend_hook"]))   # noqa: E731
        self.assertIn("firmware bytes", self._bad(lambda p: p.update(label="b0b541f20101" * 4)))
        self.assertIn("file name", self._bad(lambda p: None, "other.json"))
        self.assertIn("log_id", self._bad(sus(lambda s: s.update(log_id=1))))
        self.assertIn("order", self._bad(sus(lambda s: s["ranges"].reverse())))
        self.assertIn("unknown keys", self._bad(lambda p: p.update(bytes="00")))
        self.assertIn("below", self._bad(sus(lambda s: s["ranges"][0].update(addr="0x07144000"))))
        self.assertIn("GOT", self._bad(sus(lambda s: s["got"].update(close=s["got"]["open"]))))
        cap = lambda f: (lambda p: f(p["sites"]["WiFiSync.CON_PUT"]))   # noqa: E731
        self.assertIn("replays", self._bad(cap(lambda c: c["patch"].update(fnv1a32="0x12345678"))))
        self.assertIn("replays", self._bad(cap(lambda c: c.update(value="0x008791a6"))))
        self.assertIn("past the end", self._bad(lambda p: p["sites"]["WiFiSync.FSYS_OPEN"].update(value="0x00100000")))
        # The 12 bytes fit, the word their "ldr r1" reads (+0x10C) does not: 12740352 is 0xC26700.
        self.assertIn("the literal word", self._bad(cap(lambda c: c.update(value="0x00c26600"))))
        self.assertIn("outside libmpr.so", self._bad(lambda p: p["sites"]["WiFiSync.CON_PUT"].update(value="0x00f00000")
                                                     or p["files"]["libmpr.so"].update(size=0x01000000)))
        self.assertIn("printable", self._bad(lambda p: p["identity"].update(body="ILCE-6400-WITH-A-LONG-NAME")))
        self.assertIn("Fsys_Open", self._bad(lambda p: p["sites"]["WiFiSync.FSYS_OPEN"].update(symbol="Fsys_Read")))
        self.assertIn("missing keys", self._bad(lambda p: p["sites"].pop("WiFiSync.FSYS_STAT")))
        self.assertIn("found_by", self._bad(lambda p: p["sites"]["WiFiSync.FSYS_OPEN"].update(found_by="name")))
        self.assertIn("missing keys", self._bad(lambda p: p.pop("camera_id")))

    def test_duplicate_libraries_are_refused(self):
        p = json.loads(PROFILE_8257.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / f"{p['id']}.json").write_text(json.dumps(p))
            q = dict(p, id="copy")
            (Path(tmp) / "copy.json").write_text(json.dumps(q))
            with self.assertRaisesRegex(hh.ProfileError, "also_seen_on"):
                hh.load_profiles(Path(tmp))

    def test_same_libraries_on_another_body_are_another_profile(self):
        # The ILCE-6100 8.2.6.0 has the ILCE-6400 8.2.6.0 library fingerprints: a profile of
        # its own is allowed, told apart by the body code of version.txt.
        p = json.loads(PROFILE_8260.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / f"{p['id']}.json").write_text(json.dumps(p))
            q = json.loads(json.dumps(p))
            q["id"] = "ilce6100-test"
            q["identity"].update(body="ILCE-6100", target="ilce_6100", system_version="38115_03.2021040601")
            q["camera_id"] = hp.hx(hp.camera_id_of(int(p["files"]["libInfraFsys.so"]["fnv1a32_first_4096"], 16), 38115))
            (Path(tmp) / "ilce6100-test.json").write_text(json.dumps(q))
            vals = hh.load_profiles(Path(tmp))
        self.assertEqual([v["body_code"] for v in vals], [38115, 38111])
        self.assertEqual(hp.library_match([q, p], p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"], 38111),
                         p["id"])
        self.assertEqual(hp.library_match([q, p], p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"], 38115),
                         "ilce6100-test")
        self.assertIsNone(hp.library_match([p], p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"], 38115))

    def test_camera_id_and_radio_checked(self):
        p = json.loads(PROFILE_8257.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / f"{p['id']}.json").write_text(json.dumps(p))
            q = json.loads(json.dumps(p))
            q["id"] = "other-body"
            q["identity"]["system_version"] = "38115_03.2021040601"
            (Path(tmp) / "other-body.json").write_text(json.dumps(q))
            with self.assertRaisesRegex(hh.ProfileError, "camera_id"):
                hh.load_profiles(Path(tmp))
        self.assertIn("radio.nvram", self._bad(lambda p: p.update(radio={"nvram": "../../etc/x"})))
        self.assertIn("radio.nvram", self._bad(lambda p: p.update(radio={"nvram": "/usr/x"})))
        self.assertIn("radio.nvram", self._bad(lambda p: p.update(radio={"nvram": "a b"})))
        q = json.loads(PROFILE_8257.read_text(encoding="utf-8"))
        q.pop("radio")
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / f"{q['id']}.json").write_text(json.dumps(q))
            self.assertEqual(hh.load_profiles(Path(tmp))[0]["nvram"], "high/bcm4339_H_14.txt")

    def test_system_version_is_required_and_parsed(self):
        self.assertIn("system_version", self._bad(lambda p: p["identity"].pop("system_version")))
        self.assertIn("version.txt", self._bad(lambda p: p["identity"].update(system_version="ILCE-6400")))
        self.assertEqual(hp.body_code_of("38117_03.2026041003"), 38117)
        with tempfile.TemporaryDirectory() as tmp:
            v = Path(tmp) / "version.txt"
            for text, want in ((b"38111_03.2019052701", "38111_03.2019052701"),
                               (b"38111_03.2019052701\n", "38111_03.2019052701"), (b"garbage", None)):
                v.write_bytes(text)
                self.assertEqual(hp.system_version({"version.txt": v}), want)
            self.assertEqual(hp.firmware_files(Path(tmp))["version.txt"], v)

    def test_table_words_never_look_like_library_addresses(self):
        _, _, ranges = hh.mpr_reference()
        for v in hh.load_profiles():
            raw, words = hh.table_words(v)
            self.assertEqual(len(raw) + 4 * len(words), hh.PROFILE_BYTES)
            every = list(struct.unpack(f"<{len(raw) // 4}I", raw)) + words
            self.assertFalse([w for w in every if any(lo <= w < hi for lo, hi in ranges.values())], v["id"])
            # The two words of its trampoline are the ones meant to be relocated, by libmpr.so.
            lo, hi = ranges["libmpr.so"]
            self.assertEqual(hh.trampoline_words(v, lo), [lo + v["capture"][0] + 0x10C, lo + v["capture"][0] + 0x0D])
            self.assertTrue(all(lo <= w < hi for w in hh.trampoline_words(v, lo)), v["id"])

    def test_table_order_and_trampolines(self):
        vals = hh.load_profiles()
        self.assertEqual([v["id"] for v in vals], sorted(v["id"] for v in vals))
        text = hh.render(vals)
        for i, v in enumerate(vals):
            self.assertIn(f"WS_CAPTURE_TRAMPOLINE {i}, 0x{0x07144000 + v['capture'][0] + 0x10C:08x}, "
                          f"0x{0x07144000 + v['capture'][0] + 0x0D:08x}", text)
            self.assertIn(f".word ws_capture_hook_{i} - ws_capture_hooks", text)


@unittest.skipUnless(shutil.which("mke2fs") and (shutil.which("debugfs") or any(
    Path(c).is_file() for c in hp.DEBUGFS_CANDIDATES)), "mke2fs and debugfs (e2fsprogs) not installed")
class TestFromDump(unittest.TestCase):
    def test_reads_im_elf_from_an_ext2_image_without_changing_it(self):
        data, _ = build_im_elf()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "usr"
            (root / "bin").mkdir(parents=True)
            (root / "bin/im.elf").write_bytes(data)
            img = Path(tmp) / "nflasha15.bin"
            subprocess.run(["mke2fs", "-q", "-t", "ext2", "-d", str(root), str(img), "1M"], check=True)
            before = hashlib.sha256(img.read_bytes()).hexdigest()
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                rc = hp.main(["check", "--from-dump", str(img)])
            self.assertEqual(rc, 1, out.getvalue())                      # no profile has this im.elf
            self.assertIn(hashlib.sha256(data).hexdigest(), out.getvalue())
            self.assertEqual(hashlib.sha256(img.read_bytes()).hexdigest(), before)


if __name__ == "__main__":
    unittest.main()
