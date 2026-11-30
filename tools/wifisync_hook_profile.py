#!/usr/bin/env python3
"""WiFiSync camera profile: find, in one firmware, every value the mod depends on.

WiFiSync runs on several bodies and firmware builds from one package: at ON it fingerprints
the running libmpr.so and libInfraFsys.so (size and FNV-1a of the first 4096 bytes) and uses
the first *camera profile* (mods/wifisync/camera_profiles/<id>.json) that has them. A
profile holds, for one body and build:

- the two library fingerprints, and the camera_id, target, model, firmware and build that
  /status reports;
- MprMonCtrl::ConPutWriteStill in libmpr.so (offset, FNV-1a of the 12 bytes the capture
  hook replaces, the raw word its ldr r1 reads), found by exported name, else by pattern;
- the six Fsys entry points in libInfraFsys.so (offset, FNV-1a of the bytes checked at each),
  by exported name;
- the suspend hook in im.elf, when that build has one: WiFiSync stops its Wi-Fi before the
  camera sleeps by redirecting two of im.elf's GOT words (``open`` and ``close``) to its own
  functions. That is only safe on an im.elf where one function opens "/sys/power/state",
  writes to it and closes it, through the PLT stubs of those two words; this tool proves
  that and records addresses, lengths and FNV-1a hashes of every byte range the mod checks
  before it touches the GOT.

A profile carries no firmware code bytes, so it can be published; the files it comes from
must not be. mods/wifisync/wifisync_camera_profiles.h is generated from the profiles by
tools/research/wifisync_camera_header.py.

Read-only. Standard library only (plus ``tools/research/elf32_lite.py``). The files are
parsed as data and never executed.

Usage (from the repository root):

    # step 1: does an existing profile already fit this firmware? (writes nothing)
    python tools/wifisync_hook_profile.py check --firmware-dir DIR   (or: IM_ELF, --from-dump nflasha15.bin)

    # a camera profile from a firmware folder (an extracted /usr tree with bin/im.elf and
    # lib/*.so, a flat folder, or an unpacked Sony updater)
    python tools/wifisync_hook_profile.py analyze --firmware-dir DIR --id ID --label "TEXT" \\
        --model ILCE-6400A --firmware 1.01 --build 8.2.7.6 --target ilce_6400a \\
        [--out mods/wifisync/camera_profiles/ID.json]

    # straight from a read-only nflasha15 partition dump (ext2, needs debugfs)
    python tools/wifisync_hook_profile.py analyze --from-dump nflasha15.bin --id ID ...

    # check a profile against firmware files (exit 1 on any difference)
    python tools/wifisync_hook_profile.py verify mods/wifisync/camera_profiles/ID.json --firmware-dir DIR

    # the library values alone, the profile they match, and the Wi-Fi files of a /usr tree
    python tools/wifisync_hook_profile.py libs DIR_WITH_libmpr.so_AND_libInfraFsys.so

See docs/WIFISYNC_PORTING.md.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tools.research.elf32_lite import Elf32Image, is_thumb32, thumb_bl_target  # noqa: E402

TOOL_VERSION = 2
SCHEMA = "wifisync-hook-profile/1"          # analyze(): the im.elf suspend-hook section
CAMERA_SCHEMA = "wifisync-camera-profile/1"
PATH_TEXT = b"/sys/power/state"
UPM_SUSPEND_MESSAGE = 0x0092014F          # upm "suspend allowed" (README, E0799)
R_ARM_JUMP_SLOT = 22
PT_LOAD, PT_GNU_RELRO = 1, 0x6474E552
PF_W = 2
ET_EXEC, EM_ARM = 2, 40
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$")
TARGET_RE = re.compile(r"^[a-z0-9_]{1,32}$")

METHOD = (
    "Every occurrence of the bytes 'power/state' in the file is listed; the candidates are "
    "the NUL-terminated '/sys/power/state' strings inside a loaded segment.",
    "References to a candidate address S are searched exhaustively in all loaded bytes and "
    "all executable sections: (1) every 32-bit little-endian word equal to S at any byte "
    "offset of a loaded segment; (2) a Thumb decode at every 2-byte offset (superset "
    "disassembly): LDR/LDRD literal whose word is S, ADR (16- and 32-bit), MOVW (+MOVT), "
    "MOV.W/MVN immediates, and ADD Rd, PC; (3) an ARM decode at every 4-byte offset: LDR/LDRD "
    "literal, ADR (ADD/SUB Rd, PC, #imm), MOVW (+MOVT), MOV/MVN immediates, and ADD Rd, PC, Rm.",
    "An ADD Rd, PC is resolved from the LDR literal or MOVW/MOVT that sets Rd in the 12 "
    "instructions before it; when none is found, the constant it would need (S - PC) is "
    "searched as a word at every byte offset and as a MOVW immediate: absent means the add "
    "cannot reach S.",
    "Every hit must sit in one function, the suspend function, whose bounds come from "
    ".ARM.exidx (start of its entry to the start of the next). A hit elsewhere that is not "
    "on an instruction boundary of a linear sweep of its function is listed as a superset "
    "artefact; any other hit means the function is not the only one and no profile is "
    "written.",
    "The suspend function is swept linearly (literal-pool words referenced by its own PC "
    "loads are skipped). S must be loaded into r0 and open@plt called next, with no branch, "
    "call or other write to r0 in between; write@plt and close@plt must follow.",
    "PLT stubs are decoded (add ip, pc, #a; add ip, ip, #b; ldr pc, [ip, #c]!, optional "
    "Thumb veneer bx pc; nop): the GOT word they jump through must be the R_ARM_JUMP_SLOT "
    "of the same symbol in .rel.plt.",
    "Callers of the suspend function: Thumb BL and ARM BLX at every offset, words equal to "
    "its address with the Thumb bit. The upm message of each direct call is the literal "
    "compared (LDR rA, =M; CMP rB, rA) closest before it.",
    "Each range the mod checks is hashed with 32-bit FNV-1a, the hash the mod computes at ON. "
    "The profile holds addresses, lengths and hashes only, never firmware bytes.",
)


NOT_FOUND = ("the function WiFiSync hooks (the one that writes /sys/power/state) is not in this "
             "im.elf. On this build another program or a library may write the file, or im.elf "
             "reaches it in a way the hook cannot follow. No profile can be made, so the mod "
             "cannot use its suspend hook on this build (docs/WIFISYNC_PORTING.md, 'When the "
             "writer is not found').")


class AnalysisError(Exception):
    """The im.elf does not fit the hook; the message says why."""


def fnv1a32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


def hx(v: int) -> str:
    return f"0x{v:08x}"


def _ror(v: int, r: int) -> int:
    r &= 31
    return ((v >> r) | (v << (32 - r))) & 0xFFFFFFFF if r else v


def thumb_expand_imm(imm12: int) -> int | None:
    if (imm12 >> 10) == 0:
        b = imm12 & 0xFF
        kind = (imm12 >> 8) & 3
        if kind == 0:
            return b
        if b == 0:
            return None
        return (b << 16 | b, b << 24 | b << 8, b << 24 | b << 16 | b << 8 | b)[kind - 1]
    return _ror(0x80 | (imm12 & 0x7F), imm12 >> 7)


def arm_expand_imm(imm12: int) -> int:
    return _ror(imm12 & 0xFF, 2 * (imm12 >> 8))


# ----------------------------------------------------------------- the image

class Image:
    """A loaded view of one ARM ELF32 executable: file-backed bytes by virtual address."""

    def __init__(self, data: bytes, path: Path | None = None):
        self.data = data
        self.path = path
        self.elf = Elf32Image(data, path)
        if self.elf.e_machine != EM_ARM:
            raise AnalysisError(f"not an ARM ELF (e_machine {self.elf.e_machine})")
        self.loads = [s for s in self.elf.segments if s.p_type == PT_LOAD]
        if not self.loads:
            raise AnalysisError("no PT_LOAD segment")
        # Executable sections, cut to the bytes the file really holds, so that a damaged
        # header can neither send a scan past the end of the file nor make it endless.
        backed = [(s.p_vaddr, s.p_vaddr + max(0, min(s.p_filesz, len(data) - s.p_offset)))
                  for s in self.loads]
        self.exec_ranges = []
        for sec in self.elf.sections:
            if (sec.sh_flags & 0x6) != 0x6 or sec.sh_type == 8 or not sec.sh_size:
                continue
            for lo, hi in backed:
                a, b = max(lo, sec.sh_addr), min(hi, sec.sh_addr + sec.sh_size)
                if a < b:
                    self.exec_ranges.append((a, b, sec.name))

    @classmethod
    def from_file(cls, path: Path) -> "Image":
        return cls(Path(path).read_bytes(), Path(path))

    def off(self, va: int, n: int = 1) -> int | None:
        for s in self.loads:
            o = s.p_offset + va - s.p_vaddr
            if s.p_vaddr <= va and va + n <= s.p_vaddr + s.p_filesz and o + n <= len(self.data):
                return o
        return None

    def read(self, va: int, n: int) -> bytes | None:
        o = self.off(va, n)
        return None if o is None else self.data[o:o + n]

    def u16(self, va: int) -> int | None:
        b = self.read(va, 2)
        return None if b is None else struct.unpack("<H", b)[0]

    def u32(self, va: int) -> int | None:
        b = self.read(va, 4)
        return None if b is None else struct.unpack("<I", b)[0]

    def cstr(self, va: int, limit: int = 64) -> bytes | None:
        o = self.off(va)
        if o is None:
            return None
        end = self.data.find(b"\0", o, o + limit)
        return None if end < 0 else self.data[o:end]

    def section_at(self, va: int) -> str:
        for s in self.elf.sections:
            if s.sh_addr and s.sh_addr <= va < s.sh_addr + s.sh_size:
                return s.name
        return "?"

    def loaded_bytes(self):
        """(vaddr, bytes) of the file-backed part of every PT_LOAD."""
        for s in self.loads:
            yield s.p_vaddr, self.data[s.p_offset:s.p_offset + s.p_filesz]

    def word_hits(self, value: int) -> list[int]:
        """Addresses of every 4-byte little-endian ``value`` in loaded bytes, any alignment."""
        pat = struct.pack("<I", value & 0xFFFFFFFF)
        hits = []
        for base, blob in self.loaded_bytes():
            i = blob.find(pat)
            while i >= 0:
                hits.append(base + i)
                i = blob.find(pat, i + 1)
        return hits

    def is_writable(self, va: int, n: int = 4) -> bool:
        return any(s.p_vaddr <= va and va + n <= s.p_vaddr + s.p_memsz and s.p_flags & PF_W
                   for s in self.loads)

    def relro_covers(self, va: int) -> bool:
        return any(s.p_type == PT_GNU_RELRO and s.p_vaddr <= va < s.p_vaddr + s.p_memsz
                   for s in self.elf.segments)

    def exidx_starts(self) -> list[int]:
        sec = self.elf.section(".ARM.exidx")
        if sec is None or not sec.sh_size:
            return []
        blob = self.elf.section_bytes(sec)
        out = set()
        for i in range(0, len(blob) - 7, 8):
            w0 = struct.unpack_from("<I", blob, i)[0] & 0x7FFFFFFF
            if w0 & 0x40000000:
                w0 -= 0x80000000
            out.add((sec.sh_addr + i + w0) & 0xFFFFFFFF)
        return sorted(out)

    def function_bounds(self, va: int) -> tuple[int, int, str] | None:
        starts = self.exidx_starts()
        text_end = max((hi for lo, hi, _ in self.exec_ranges if lo <= va < hi), default=None)
        if not starts or text_end is None:
            return None
        prev = [s for s in starts if s <= va]
        if not prev:
            return None
        nxt = [s for s in starts if s > va]
        return prev[-1], min(nxt[0] if nxt else text_end, text_end), ".ARM.exidx"

    def dynsym_names(self) -> set[str]:
        return {s.name for s in self.elf._read_symtab_entries(".dynsym", "dynsym") if s.name}


# --------------------------------------------------------- Thumb decoding

@dataclass
class Insn:
    va: int
    size: int
    hw1: int
    hw2: int = 0
    kind: str = "other"          # ldr_lit, ldrd_lit, adr, movw, movt, mov_imm, add_pc, bl, blx,
    rd: int | None = None        # branch, cmp_reg, cmp_imm, return, other
    rn: int | None = None
    value: int | None = None     # loaded/computed constant, call target
    lit: int | None = None       # literal word address of a PC load
    writes: frozenset | None = None   # registers written, None = unknown


def decode_thumb(img: Image, va: int) -> Insn | None:
    hw1 = img.u16(va)
    if hw1 is None:
        return None
    if is_thumb32(hw1):
        hw2 = img.u16(va + 2)
        if hw2 is None:
            return None
        return _thumb32(img, va, hw1, hw2)
    return _thumb16(img, va, hw1)


def _thumb16(img: Image, va: int, hw: int) -> Insn:
    i = Insn(va, 2, hw)
    pc4 = (va + 4) & ~3
    top5 = hw >> 11
    if top5 == 0b01001:                                    # LDR Rt, [pc, #imm8*4]
        i.kind, i.rd, i.lit = "ldr_lit", (hw >> 8) & 7, pc4 + (hw & 0xFF) * 4
        i.value = img.u32(i.lit)
        i.writes = frozenset({i.rd})
    elif top5 == 0b10100:                                  # ADR Rd, label
        i.kind, i.rd, i.value = "adr", (hw >> 8) & 7, pc4 + (hw & 0xFF) * 4
        i.writes = frozenset({i.rd})
    elif (hw & 0xFF78) == 0x4478:                          # ADD Rdn, PC
        i.kind, i.rd = "add_pc", ((hw >> 4) & 8) | (hw & 7)
        i.writes = frozenset({i.rd})
    elif (hw & 0xFFC0) == 0x4280:                          # CMP Rn, Rm (low)
        i.kind, i.rn, i.rd = "cmp_reg", hw & 7, (hw >> 3) & 7
        i.writes = frozenset()
    elif (hw & 0xFF00) == 0x4500:                          # CMP Rn, Rm (high)
        i.kind, i.rn, i.rd = "cmp_reg", ((hw >> 4) & 8) | (hw & 7), (hw >> 3) & 0xF
        i.writes = frozenset()
    elif top5 == 0b00101:                                  # CMP Rn, #imm8
        i.kind, i.rn, i.value = "cmp_imm", (hw >> 8) & 7, hw & 0xFF
        i.writes = frozenset()
    elif (hw & 0xFF87) == 0x4700:                          # BX Rm / BLX Rm
        if hw & 0x80:
            i.kind, i.writes = "blx_reg", frozenset({14})
        else:
            i.kind, i.writes = ("return" if ((hw >> 3) & 0xF) == 14 else "branch"), frozenset()
    elif (hw & 0xFF00) == 0xBD00:                          # POP {..., pc}
        i.kind, i.writes = "return", frozenset(r for r in range(8) if hw >> r & 1)
    elif (hw & 0xF000) == 0xD000 and (hw >> 8) & 0xF < 0xE:  # B<cond>
        off = (hw & 0xFF) - (0x100 if hw & 0x80 else 0)
        i.kind, i.value, i.writes = "branch", va + 4 + off * 2, frozenset()
    elif top5 == 0b11100:                                  # B
        off = (hw & 0x7FF) - (0x800 if hw & 0x400 else 0)
        i.kind, i.value, i.writes = "branch", va + 4 + off * 2, frozenset()
    elif (hw & 0xF500) == 0xB100:                          # CBZ/CBNZ
        i.kind, i.value = "branch", va + 4 + ((((hw >> 9) & 1) << 6) | (((hw >> 3) & 0x1F) << 1))
        i.writes = frozenset()
    else:
        i.writes = _thumb16_writes(hw)
    return i


def _thumb16_writes(hw: int) -> frozenset | None:
    """Registers a 16-bit Thumb instruction writes; None when not modelled."""
    top = hw >> 10
    if (hw >> 13) == 0b000:                                # LSL/LSR/ASR imm, ADD/SUB reg/imm3
        return frozenset({hw & 7})
    if (hw >> 13) == 0b001:                                # MOV/ADD/SUB imm8 (CMP decoded before)
        return frozenset({(hw >> 8) & 7})
    if top == 0b010000:                                    # data processing
        op = (hw >> 6) & 0xF
        return frozenset() if op in (8, 10, 11) else frozenset({hw & 7})   # TST, CMP, CMN
    if top == 0b010001:                                    # special data (not CMP, BX)
        op = (hw >> 8) & 3
        if op in (0, 2):
            return frozenset({((hw >> 4) & 8) | (hw & 7)})
    if (hw >> 12) in (0b0101, 0b0110, 0b0111, 0b1000):     # load/store reg/imm
        load = (hw >> 11) & 1 if (hw >> 12) != 0b0101 else ((hw >> 9) & 7) >= 3
        return frozenset({hw & 7}) if load else frozenset()
    if (hw >> 12) == 0b1001:                               # LDR/STR sp-relative
        return frozenset({(hw >> 8) & 7}) if (hw >> 11) & 1 else frozenset()
    if (hw >> 11) == 0b10101:                              # ADD Rd, sp, #imm
        return frozenset({(hw >> 8) & 7})
    if (hw & 0xFF00) == 0xB000:                            # ADD/SUB sp, #imm
        return frozenset({13})
    if (hw & 0xFF0F) == 0xBF00:                            # NOP and other hints (IT stays unknown)
        return frozenset()
    if (hw & 0xFE00) == 0xB400:                            # PUSH
        return frozenset({13})
    if (hw & 0xFE00) == 0xBC00:                            # POP without pc
        return frozenset({13} | {r for r in range(8) if hw >> r & 1})
    if (hw & 0xFF00) == 0xB200 or (hw & 0xFFC0) in (0xBA00, 0xBA40, 0xBAC0):  # extend, REV
        return frozenset({hw & 7})
    if (hw >> 11) == 0b11000:                              # STM
        return frozenset({(hw >> 8) & 7})
    if (hw >> 11) == 0b11001:                              # LDM
        return frozenset({(hw >> 8) & 7} | {r for r in range(8) if hw >> r & 1})
    return None


def _thumb32(img: Image, va: int, hw1: int, hw2: int) -> Insn:
    i = Insn(va, 4, hw1, hw2)
    pc4 = (va + 4) & ~3
    if (hw1 & 0xF800) == 0xF000 and (hw2 & 0xC000) == 0xC000:   # BL / BLX imm
        t = thumb_bl_target(struct.pack("<HH", hw1, hw2), 0, va)
        if t is not None:
            i.kind, i.value = ("bl" if hw2 & 0x1000 else "blx"), t & ~1
            i.writes = frozenset({0, 1, 2, 3, 12, 14})
            return i
    if (hw1 & 0xF800) == 0xF000 and (hw2 & 0xD000) in (0x8000, 0x9000):  # B<c>.W / B.W
        i.kind, i.writes = "branch", frozenset()
        return i
    if (hw1 & 0xFF7F) == 0xF85F:                           # LDR.W Rt, [pc, #+-imm12]
        i.kind, i.rd = "ldr_lit", hw2 >> 12
        i.lit = pc4 + (hw2 & 0xFFF) if hw1 & 0x80 else pc4 - (hw2 & 0xFFF)
        i.value = img.u32(i.lit)
        i.writes = frozenset({i.rd})
        return i
    if (hw1 & 0xFF7F) == 0xE95F:                           # LDRD Rt, Rt2, [pc, #+-imm8*4]
        i.kind, i.rd, i.rn = "ldrd_lit", hw2 >> 12, (hw2 >> 8) & 0xF
        i.lit = pc4 + (hw2 & 0xFF) * 4 if hw1 & 0x80 else pc4 - (hw2 & 0xFF) * 4
        i.writes = frozenset({i.rd, i.rn})
        return i
    imm12 = ((hw1 >> 10) & 1) << 11 | ((hw2 >> 12) & 7) << 8 | (hw2 & 0xFF)
    rd = (hw2 >> 8) & 0xF
    if hw2 & 0x8000 == 0:
        if (hw1 & 0xFBFF) == 0xF20F:                       # ADDW Rd, PC (ADR.W)
            i.kind, i.rd, i.value, i.writes = "adr", rd, pc4 + imm12, frozenset({rd})
            return i
        if (hw1 & 0xFBFF) == 0xF2AF:                       # SUBW Rd, PC (ADR.W)
            i.kind, i.rd, i.value, i.writes = "adr", rd, pc4 - imm12, frozenset({rd})
            return i
        if (hw1 & 0xFBF0) in (0xF240, 0xF2C0):             # MOVW / MOVT
            i.kind = "movw" if (hw1 & 0xFBF0) == 0xF240 else "movt"
            i.rd, i.value = rd, (hw1 & 0xF) << 12 | imm12
            i.writes = frozenset({rd})
            return i
        if (hw1 & 0xFBEF) in (0xF04F, 0xF06F):             # MOV.W / MVN immediate
            v = thumb_expand_imm(imm12)
            if v is not None:
                i.kind, i.rd = "mov_imm", rd
                i.value = v if (hw1 & 0xFBEF) == 0xF04F else (~v & 0xFFFFFFFF)
                i.writes = frozenset({rd})
                return i
        if (hw1 & 0xF800) == 0xF000:                       # data processing imm
            op = (hw1 >> 4) & 0x1F
            i.writes = frozenset() if rd == 15 and op & 1 else frozenset({rd})
            return i
    if (hw1 & 0xFE00) == 0xEA00 or (hw1 & 0xFF00) == 0xFA00:       # data processing reg
        i.writes = frozenset() if rd == 15 else frozenset({rd})
        return i
    if (hw1 & 0xFE10) == 0xF810 and (hw1 & 0xF) != 0xF:            # LDR*/PLD imm/reg
        rt = hw2 >> 12
        i.writes = frozenset() if rt == 15 else frozenset({rt})
        return i
    if (hw1 & 0xFE10) == 0xF800:                                   # STR*
        i.writes = frozenset()
        return i
    if (hw1 & 0xFFD0) in (0xE890, 0xE910):                         # LDM.W / LDMDB
        regs = {r for r in range(16) if hw2 >> r & 1}
        if 15 in regs:
            i.kind = "return"
        i.writes = frozenset(regs | {hw1 & 0xF})
        return i
    if (hw1 & 0xFE50) == 0xE840:                                   # STRD / STM family
        i.writes = frozenset({hw1 & 0xF})
        return i
    return i


def sweep(img: Image, start: int, end: int) -> list[Insn]:
    """Linear Thumb sweep of [start, end), skipping literal words its own PC loads use."""
    out: list[Insn] = []
    lits: set[int] = set()
    va = start
    while va < end:
        if va in lits:
            va += 2
            continue
        ins = decode_thumb(img, va)
        if ins is None:
            break
        if ins.lit is not None and start <= ins.lit < end:
            n = 8 if ins.kind == "ldrd_lit" else 4
            lits.update(range(ins.lit & ~1, ins.lit + n, 2))
        out.append(ins)
        va += ins.size
    return out


# ------------------------------------------------------- reference search

@dataclass
class Ref:
    kind: str
    va: int          # where the reference is (instruction or data word)
    detail: str = ""
    lit: int | None = None
    rd: int | None = None


def _add_pc_resolve(img: Image, va: int, rd: int, pc: int) -> int | None:
    """Value of ``rd + pc`` from an LDR literal / MOVW(+MOVT) of rd in the 12
    instructions before va (any decode chain that ends exactly at va)."""
    for back in range(2, 26, 2):
        chain, a = [], va - back
        while a < va:
            ins = decode_thumb(img, a)
            if ins is None:
                break
            chain.append(ins)
            a += ins.size
        if a != va:
            continue
        lo = hi = None
        for ins in chain:
            if ins.rd == rd and ins.kind == "ldr_lit" and ins.value is not None:
                lo, hi = ins.value, None
            elif ins.rd == rd and ins.kind == "movw":
                lo, hi = ins.value, 0
            elif ins.rd == rd and ins.kind == "movt" and lo is not None:
                hi = ins.value
            elif ins.writes is None or rd in ins.writes:
                lo = hi = None
        if lo is not None:
            v = lo if hi is None else (lo & 0xFFFF) | (hi << 16)
            return (v + pc) & 0xFFFFFFFF
    return None


def _constant_sources(img: Image, value: int, movw_index: dict[int, list[int]]) -> list[str]:
    out = [f"word at {hx(a)}" for a in img.word_hits(value)]
    out += [f"movw at {hx(a)}" for a in movw_index.get(value & 0xFFFF, [])]
    return out


def find_refs(img: Image, target: int) -> tuple[list[Ref], dict]:
    """All references to ``target`` (see METHOD); also counts for the report."""
    refs: list[Ref] = []
    stats = {"words_scanned_bytes": sum(len(b) for _, b in img.loaded_bytes()),
             "thumb_offsets": 0, "arm_offsets": 0, "add_pc_thumb": 0, "add_pc_arm": 0,
             "add_pc_resolved_elsewhere": 0, "add_pc_unreachable": 0}
    for a in img.word_hits(target):
        refs.append(Ref("data_word", a, img.section_at(a)))
    movw_index: dict[int, list[int]] = {}
    add_pcs: list[tuple[int, int, int, str]] = []
    for lo, hi, _name in img.exec_ranges:
        for va in range(lo & ~1, hi - 1, 2):                    # Thumb superset
            stats["thumb_offsets"] += 1
            ins = decode_thumb(img, va)
            if ins is None:
                continue
            if ins.kind == "movw":
                movw_index.setdefault(ins.value, []).append(va)
            if ins.kind == "ldr_lit" and ins.value == target:
                refs.append(Ref("thumb_ldr_literal", va, lit=ins.lit, rd=ins.rd))
            elif ins.kind == "ldrd_lit" and target in (img.u32(ins.lit), img.u32(ins.lit + 4)):
                refs.append(Ref("thumb_ldrd_literal", va, lit=ins.lit, rd=ins.rd))
            elif ins.kind in ("adr", "mov_imm") and ins.value == target:
                refs.append(Ref(f"thumb_{ins.kind}", va, rd=ins.rd))
            elif ins.kind == "movw" and ins.value == target & 0xFFFF:
                if target >> 16 == 0:
                    refs.append(Ref("thumb_movw", va, rd=ins.rd))
                else:
                    for b in range(va - 32, va + 34, 2):
                        m = decode_thumb(img, b)
                        if m and m.kind == "movt" and m.rd == ins.rd and m.value == target >> 16:
                            refs.append(Ref("thumb_movw_movt", va, f"movt at {hx(b)}", rd=ins.rd))
                            break
            elif ins.kind == "add_pc":
                add_pcs.append((va, ins.rd, va + 4, "thumb"))
        for va in range((lo + 3) & ~3, hi - 3, 4):              # ARM superset
            stats["arm_offsets"] += 1
            w = img.u32(va)
            if w is None or w >> 28 == 0xF:
                continue
            pc8 = va + 8
            rd = (w >> 12) & 0xF
            if (w & 0x0F7F0000) == 0x051F0000:                  # LDR Rt, [pc, #+-imm12]
                lit = pc8 + (w & 0xFFF) if w & 0x00800000 else pc8 - (w & 0xFFF)
                if img.u32(lit) == target:
                    refs.append(Ref("arm_ldr_literal", va, lit=lit, rd=rd))
            elif (w & 0x0F7F00F0) == 0x014F00D0:                # LDRD literal
                imm = (w >> 4) & 0xF0 | (w & 0xF)
                lit = pc8 + imm if w & 0x00800000 else pc8 - imm
                if target in (img.u32(lit), img.u32(lit + 4)):
                    refs.append(Ref("arm_ldrd_literal", va, lit=lit, rd=rd))
            elif (w & 0x0FFF0000) in (0x028F0000, 0x024F0000):  # ADR
                v = arm_expand_imm(w & 0xFFF)
                if ((pc8 + v) if (w & 0x0FFF0000) == 0x028F0000 else (pc8 - v)) & 0xFFFFFFFF == target:
                    refs.append(Ref("arm_adr", va, rd=rd))
            elif (w & 0x0FF00000) in (0x03000000, 0x03400000):  # MOVW / MOVT
                imm16 = (w >> 4) & 0xF000 | (w & 0xFFF)
                if (w & 0x0FF00000) == 0x03000000:
                    movw_index.setdefault(imm16, []).append(va)
                    if imm16 == target & 0xFFFF and target >> 16 == 0:
                        refs.append(Ref("arm_movw", va, rd=rd))
                    elif imm16 == target & 0xFFFF:
                        for b in range(va - 32, va + 36, 4):
                            m = img.u32(b)
                            if m is not None and (m & 0x0FF00000) == 0x03400000 and \
                                    (m >> 12) & 0xF == rd and ((m >> 4) & 0xF000 | (m & 0xFFF)) == target >> 16:
                                refs.append(Ref("arm_movw_movt", va, f"movt at {hx(b)}", rd=rd))
                                break
            elif (w & 0x0FEF0000) in (0x03A00000, 0x03E00000):  # MOV / MVN imm
                v = arm_expand_imm(w & 0xFFF)
                if (v if (w & 0x0FEF0000) == 0x03A00000 else ~v & 0xFFFFFFFF) == target:
                    refs.append(Ref("arm_mov_imm", va, rd=rd))
            elif (w & 0x0FEF0010) == 0x008F0000:                # ADD Rd, PC, Rm
                add_pcs.append((va, w & 0xF, pc8, "arm"))
    for va, rd, pc, mode in add_pcs:
        stats[f"add_pc_{mode}"] += 1
        if mode == "thumb":
            v = _add_pc_resolve(img, va, rd, pc)
        else:
            v = None
            for b in range(va - 4, va - 52, -4):
                w = img.u32(b)
                if w is not None and (w & 0x0F7F0000) == 0x051F0000 and (w >> 12) & 0xF == rd:
                    lit = b + 8 + (w & 0xFFF) if w & 0x00800000 else b + 8 - (w & 0xFFF)
                    lv = img.u32(lit)
                    v = None if lv is None else (lv + pc) & 0xFFFFFFFF
                    break
        if v is not None:
            if v == target:
                refs.append(Ref(f"{mode}_add_pc", va, "resolved", rd=rd))
            else:
                stats["add_pc_resolved_elsewhere"] += 1
            continue
        need = (target - pc) & 0xFFFFFFFF
        sources = _constant_sources(img, need, movw_index)
        if sources:
            refs.append(Ref(f"{mode}_add_pc_unresolved", va,
                            f"needs {hx(need)}; found as " + ", ".join(sources[:4]), rd=rd))
        else:
            stats["add_pc_unreachable"] += 1
    return refs, stats


# ------------------------------------------------------------- PLT and GOT

def plt_stubs(img: Image) -> dict[int, dict]:
    """Call target (stub or its Thumb veneer) -> {name, got, start, len, stub}."""
    sec = img.elf.section(".plt")
    if sec is None:
        return {}
    slots = {r.r_offset: r for r in img.elf.relocations((".rel.plt",))}
    out = {}
    va = sec.sh_addr
    end = sec.sh_addr + sec.sh_size
    while va + 12 <= end:
        w0, w1, w2 = (img.u32(va + k) for k in (0, 4, 8))
        if None in (w0, w1, w2):
            break
        if (w0 & 0x0FFFF000) == 0x028FC000 and (w1 & 0x0FFFF000) == 0x028CC000 and \
                (w2 & 0x0FFFF000) in (0x05BCF000, 0x053CF000):
            off = w2 & 0xFFF if w2 & 0x00800000 else -(w2 & 0xFFF)
            got = (va + 8 + arm_expand_imm(w0 & 0xFFF) + arm_expand_imm(w1 & 0xFFF) + off) & 0xFFFFFFFF
            rel = slots.get(got)
            entry = {"got": got, "stub": va, "name": rel.symbol_name if rel else None,
                     "rel_type": rel.r_type if rel else None}
            out[va] = dict(entry, start=va, len=12)
            if img.read(va - 4, 4) == b"\x78\x47\xc0\x46":       # bx pc; nop
                out[va - 4] = dict(entry, start=va - 4, len=16)
            va += 12
            continue
        va += 4
    return out


# ----------------------------------------------------------------- analysis

@dataclass
class Analysis:
    profile: dict
    report: list[str]


def _function_of(img: Image, va: int) -> tuple[int, int, str]:
    b = img.function_bounds(va)
    if b is None:
        raise AnalysisError(f"no .ARM.exidx entry covers {hx(va)}: function bounds need manual review")
    return b


def _on_boundary(img: Image, va: int) -> bool:
    b = img.function_bounds(va)
    if b is None:
        return True
    return any(i.va == va for i in sweep(img, b[0], b[1]))


def _call_case(insns: list[Insn], idx: int) -> tuple[int | None, int | None]:
    """(address of the LDR, message) of the closest LDR rA, =M; CMP rB, rA before insns[idx]."""
    for j in range(idx - 1, max(-1, idx - 24), -1):
        c = insns[j]
        if c.kind != "cmp_reg":
            continue
        for k in (j - 1, j - 2):
            if k >= 0 and insns[k].kind == "ldr_lit" and insns[k].rd in (c.rn, c.rd):
                return insns[k].va, insns[k].value
    return None, None


def analyze(img: Image, ident: str, label: str, targets: list[str]) -> Analysis:
    if not ID_RE.match(ident):
        raise AnalysisError(f"--id {ident!r}: use letters, digits, '.', '_' or '-' (48 at most)")
    for t in targets:
        if not TARGET_RE.match(t):
            raise AnalysisError(f"--target {t!r}: expected a build target name such as ilce_6400")
    rep: list[str] = []
    sha = hashlib.sha256(img.data).hexdigest()
    rep.append(f"im.elf: {len(img.data)} bytes, SHA-256 {sha}")
    if img.elf.e_type != ET_EXEC:
        raise AnalysisError(f"e_type {img.elf.e_type}: the hook needs a non-PIE executable (ET_EXEC), "
                            "whose GOT sits at a fixed address")
    base = min(s.p_vaddr for s in img.loads)
    rep.append(f"ET_EXEC, ARM, first PT_LOAD at {hx(base)}")

    # 1. the string
    occurrences = []
    i = img.data.find(b"power/state")
    while i >= 0:
        occurrences.append(i)
        i = img.data.find(b"power/state", i + 1)
    def va_of(off: int) -> int | None:
        return next((s.p_vaddr + off - s.p_offset for s in img.loads
                     if s.p_offset <= off < s.p_offset + s.p_filesz), None)

    candidates, others = [], []
    for o in occurrences:
        start = o - 5
        exact = start >= 0 and img.data[start:start + 17] == PATH_TEXT + b"\0"
        if exact and va_of(start) is not None:
            candidates.append(va_of(start))
        # The whole C string around it: when it is longer (a shell command such as
        # "echo mem > /sys/power/state", or a tail-merged string), its own start is
        # another way to reach the file, checked for references below.
        whole = img.data.rfind(b"\0", 0, o) + 1
        if not exact or whole != start:
            others.append(whole)
    rep.append(f"'power/state' occurs {len(occurrences)} time(s); "
               f"NUL-terminated '/sys/power/state' in a loaded segment: "
               + (", ".join(hx(c) for c in candidates) or "none"))
    if not candidates:
        raise AnalysisError("no '/sys/power/state' string in a loaded segment: " + NOT_FOUND)

    # 2. every reference to every candidate (and to longer strings that contain it)
    all_refs: list[tuple[int, Ref]] = []
    stats = None
    for s in candidates:
        refs, stats = find_refs(img, s)
        all_refs += [(s, r) for r in refs]
    for whole in others:
        sva = va_of(whole)
        text = img.data[whole:img.data.find(b"\0", whole)][:60].decode("ascii", "replace")
        rep.append(f"  longer string with 'power/state' at {hx(sva) if sva is not None else 'unloaded bytes'}: "
                   f"{text!r}")
        if sva is None:
            continue
        refs, _ = find_refs(img, sva)
        for r in refs:
            raise AnalysisError(f"another string containing 'power/state' ({hx(sva)}) is referenced "
                                f"at {hx(r.va)} ({r.kind}): review it before using the hook")
    rep.append(f"search: {stats['words_scanned_bytes']} loaded bytes for words, "
               f"{stats['thumb_offsets']} Thumb and {stats['arm_offsets']} ARM decode offsets, "
               f"{stats['add_pc_thumb'] + stats['add_pc_arm']} ADD Rd, PC "
               f"({stats['add_pc_resolved_elsewhere']} resolved to other addresses, "
               f"{stats['add_pc_unreachable']} unresolved and unable to reach the string)")

    loads = [(s, r) for s, r in all_refs if r.kind != "data_word"]
    words = [(s, r) for s, r in all_refs if r.kind == "data_word"]
    if not loads:
        raise AnalysisError("no instruction loads '/sys/power/state': " + NOT_FOUND)
    fn_lo, fn_hi, bounds_src = _function_of(img, loads[0][1].va)
    explained = set()
    artefacts = []
    for s, r in loads:
        inside = fn_lo <= r.va < fn_hi
        if not inside:
            if _on_boundary(img, r.va):
                raise AnalysisError(f"'/sys/power/state' ({hx(s)}) is also used at {hx(r.va)} "
                                    f"({r.kind} {r.detail}), outside the function at {hx(fn_lo)}: "
                                    "more than one function uses it")
            artefacts.append(r)
            continue
        if r.kind.endswith("unresolved"):
            raise AnalysisError(f"unresolved PC-relative add at {hx(r.va)} inside the function: {r.detail}")
        if r.lit is not None:
            explained.add(r.lit)
    for s, r in words:
        if r.va not in explained:
            raise AnalysisError(f"a 32-bit word at {hx(r.va)} ({r.detail}) equals the string address "
                                f"{hx(s)} and no load of the function reads it (a pointer table?)")
    path_va = loads[0][0]
    if any(s != path_va for s, r in loads if fn_lo <= r.va < fn_hi):
        raise AnalysisError("the function uses two copies of the string")
    rep.append(f"references: {len(loads) - len(artefacts)} load(s) and {len(words)} literal word(s), "
               f"all inside one function {hx(fn_lo)}..{hx(fn_hi)} (bounds from {bounds_src})")
    for r in artefacts:
        rep.append(f"  superset artefact at {hx(r.va)} ({r.kind}): not an instruction boundary")

    # 3. what the function does
    stubs = plt_stubs(img)
    insns = sweep(img, fn_lo, fn_hi)
    named = [(n, i, stubs[i.value]["name"] if i.value in stubs else None)
             for n, i in enumerate(insns) if i.kind in ("bl", "blx")]       # (index, insn, PLT name)
    load_idx = next((n for n, i in enumerate(insns)
                     if i.kind == "ldr_lit" and i.value == path_va and i.rd == 0), None)
    if load_idx is None:
        raise AnalysisError("the function does not load the string into r0 (first argument)")
    open_call = next(((n, i) for n, i, nm in named if n > load_idx and nm == "open"), None)
    if open_call is None:
        raise AnalysisError("no open@plt call after the string is loaded into r0")
    for i in insns[load_idx + 1:open_call[0]]:
        if i.kind in ("branch", "return", "bl", "blx", "blx_reg") or i.writes is None or 0 in i.writes:
            raise AnalysisError(f"{hx(i.va)} between the string load and open@plt may change r0 "
                                "or the flow: review by hand")
    after = [nm for n, i, nm in named if n > open_call[0]]
    if "write" not in after or "close" not in after or after.index("close") < after.index("write"):
        raise AnalysisError("open@plt is not followed by write@plt and then close@plt")
    plt_names = sorted({nm for _, _, nm in named if nm})
    internal = sorted({hx(i.value) for _, i, nm in named if nm is None})
    written = []
    for i in insns:
        if i.kind == "ldr_lit" and i.rd == 1 and i.value is not None:
            s = img.cstr(i.value, 16)
            if s and s.isascii() and s.isalpha():
                written.append(s.decode())
    rep.append(f"suspend function {hx(fn_lo)}: loads {hx(path_va)} into r0 at "
               f"{hx(insns[load_idx].va)}, calls open@plt at {hx(open_call[1].va)}; "
               f"PLT calls {', '.join(plt_names)}; internal calls {', '.join(internal) or 'none'}")
    rep.append(f"strings passed to write: {', '.join(written) or 'none found'}")
    if sorted(written) != ["mem", "warm"]:
        rep.append("  WARNING: expected 'warm' and 'mem' (ILCE-6400 2.00): review the function")

    # 4. the two PLT stubs and their GOT words
    def stub_for(name: str) -> dict:
        reached = {i.value for _, i, nm in named if nm == name}
        if len(reached) != 1:
            raise AnalysisError(f"{name}@plt is reached through two different stubs")
        st = stubs[reached.pop()]
        if st["rel_type"] != R_ARM_JUMP_SLOT:
            raise AnalysisError(f"{name}: GOT word {hx(st['got'])} is not an R_ARM_JUMP_SLOT")
        if not img.is_writable(st["got"]) or img.relro_covers(st["got"]):
            raise AnalysisError(f"{name}: GOT word {hx(st['got'])} is not in a writable segment "
                                "outside PT_GNU_RELRO")
        return st
    st_open, st_close = stub_for("open"), stub_for("close")
    slots = {r.symbol_name: r.r_offset for r in img.elf.relocations((".rel.plt",))
             if r.r_type == R_ARM_JUMP_SLOT}
    for name, st in (("open", st_open), ("close", st_close)):
        if slots.get(name) != st["got"]:
            raise AnalysisError(f"{name}: stub jumps through {hx(st['got'])}, .rel.plt says "
                                f"{hx(slots.get(name, 0))}")
        users = sum(1 for lo, hi, _ in img.exec_ranges for a in range(lo & ~1, hi - 3, 2)
                    if (d := decode_thumb(img, a)) and d.kind in ("bl", "blx") and d.value == st["start"])
        rep.append(f"{name}@plt {hx(st['start'])} ({st['len']} bytes) jumps through GOT {hx(st['got'])} "
                   f"= .rel.plt R_ARM_JUMP_SLOT '{name}'; {users} Thumb call(s) in im.elf go through it")
    imports = img.dynsym_names()
    if imports & {"__errno_location", "errno"}:
        raise AnalysisError("im.elf imports __errno_location/errno: the hooks return -1 without "
                            "setting errno, which this im.elf may read")
    rep.append("no __errno_location or errno import: the hooks' raw open/close cannot mislead errno readers")

    # 5. who calls the function
    callers = []
    for lo, hi, _ in img.exec_ranges:
        for a in range(lo & ~1, hi - 3, 2):
            d = decode_thumb(img, a)
            if d and d.kind == "bl" and d.value == fn_lo:
                callers.append(a)
        for a in range((lo + 3) & ~3, hi - 3, 4):
            w = img.u32(a)
            if w is not None and w >> 25 == 0x7D:              # BLX imm (ARM -> Thumb)
                off = ((w & 0xFFFFFF) - (0x1000000 if w & 0x800000 else 0)) << 2 | ((w >> 24) & 1) << 1
                if (a + 8 + off) & 0xFFFFFFFF == fn_lo:
                    callers.append(a)
    pointers = img.word_hits(fn_lo | 1)
    caller = {}
    for a in callers:
        lo, hi, _ = _function_of(img, a)
        cins = sweep(img, lo, hi)
        idx = next((n for n, i in enumerate(cins) if i.va == a), None)
        case_va, msg = _call_case(cins, idx) if idx is not None else (None, None)
        rep.append(f"call at {hx(a)} in function {hx(lo)}: "
                   + (f"after the compare with upm message {hx(msg)} loaded at {hx(case_va)}"
                      if msg is not None else "no message compare found before it"))
        if not caller:
            caller = {"call_site": hx(a), "function": hx(lo),
                      "case": hx(case_va) if case_va is not None else None,
                      "message": hx(msg) if msg is not None else None}
    for p in pointers:
        rep.append(f"  WARNING: word {hx(p)} ({img.section_at(p)}) holds the function address: "
                   "an indirect caller")
    if len(callers) != 1:
        rep.append(f"  WARNING: {len(callers)} direct callers (expected 1, the upm handler)")
    if caller.get("message") != hx(UPM_SUSPEND_MESSAGE):
        rep.append(f"  WARNING: expected upm message {hx(UPM_SUSPEND_MESSAGE)} before the call: review")

    # 6. the profile
    ranges = []
    for name, va, n in (("suspend_fn", fn_lo, fn_hi - fn_lo), ("path", path_va, len(PATH_TEXT) + 1),
                        ("open_plt", st_open["start"], st_open["len"]),
                        ("close_plt", st_close["start"], st_close["len"])):
        b = img.read(va, n)
        if b is None:
            raise AnalysisError(f"{name} {hx(va)}+{n} is not file-backed")
        ranges.append({"name": name, "addr": hx(va), "len": n, "fnv1a32": hx(fnv1a32(b))})
    profile = {
        "schema": SCHEMA,
        "id": ident,
        "label": label,
        "targets": targets,
        "im_elf": {"size": len(img.data), "sha256": sha, "type": "ET_EXEC", "first_load": hx(base)},
        "log_id": int(sha[:8], 16),
        "ranges": ranges,
        "got": {"open": hx(st_open["got"]), "close": hx(st_close["got"])},
        "evidence": {
            "suspend_fn_bounds": bounds_src,
            "path_load": hx(insns[load_idx].va),
            "open_call": hx(open_call[1].va),
            "plt_calls": plt_names,
            "written": written,
            "caller": caller,
            "direct_callers": len(callers),
            "function_pointers": len(pointers),
            "superset_artefacts": len(artefacts),
        },
        "tool": {"name": "tools/wifisync_hook_profile.py", "version": TOOL_VERSION},
        "method": list(METHOD),
    }
    rep.append("profile ranges (FNV-1a 32):")
    for r in ranges:
        rep.append(f"  {r['name']:<10} {r['addr']} +{r['len']:<3} {r['fnv1a32']}")
    rep.append(f"GOT words: open {profile['got']['open']}, close {profile['got']['close']}")
    rep.append(f"expected /log line at ON with this profile: hook_profile {profile['log_id']}")
    return Analysis(profile, rep)


# ---------------------------------------------------------------- verify

CORE_KEYS = ("im_elf", "ranges", "got", "log_id")
SUSPEND_KEYS = ("im_elf", "log_id", "ranges", "got", "evidence")


def verify(profile: dict, img: Image) -> list[tuple[str, bool, str]]:
    """Named checks of a suspend-hook section (or the output of analyze()) against an
    im.elf, recomputed from the file."""
    out = []
    sha = hashlib.sha256(img.data).hexdigest()
    out.append(("im_elf_sha256", profile["im_elf"]["sha256"] == sha, sha))
    out.append(("im_elf_size", profile["im_elf"]["size"] == len(img.data), str(len(img.data))))
    for r in profile["ranges"]:
        b = img.read(int(r["addr"], 16), r["len"])
        got = hx(fnv1a32(b)) if b is not None else "unmapped"
        out.append((f"range_{r['name']}_fnv", got == r["fnv1a32"], f"{got} != {r['fnv1a32']}"))
    slots = {x.symbol_name: x.r_offset for x in img.elf.relocations((".rel.plt",))
             if x.r_type == R_ARM_JUMP_SLOT}
    for name in ("open", "close"):
        want = int(profile["got"][name], 16)
        out.append((f"got_{name}_jump_slot", slots.get(name) == want, hx(slots.get(name, 0))))
    try:
        fresh = analyze(img, "verify", "verify", []).profile
        same = all(fresh[k] == profile[k] for k in CORE_KEYS)
        out.append(("analysis_reproduces_profile", same,
                    "" if same else json.dumps({k: fresh[k] for k in CORE_KEYS})))
    except AnalysisError as exc:
        out.append(("analysis_reproduces_profile", False, str(exc)))
    return out


CAMERA_DIR = ROOT / "mods" / "wifisync" / "camera_profiles"
PROFILE_DIR = CAMERA_DIR      # the directory check_existing() reads by default


def load_camera_profiles(directory: Path = CAMERA_DIR) -> list[dict]:
    """The camera profiles in the order the mod tries them (file name order)."""
    return [json.loads(f.read_text(encoding="utf-8")) for f in sorted(directory.glob("*.json"))]


def check_existing(img: Image, directory: Path = PROFILE_DIR) -> list[dict]:
    """Does the suspend-hook section of an existing camera profile already fit this im.elf?
    For each profile that has one, in table order: every range hashed at the profile's
    address, and the two GOT words against .rel.plt. Writes nothing. (The mod tries the
    section of the profile its libraries matched first, then the others in this order.)"""
    sha = hashlib.sha256(img.data).hexdigest()
    slots = {x.symbol_name: x.r_offset for x in img.elf.relocations((".rel.plt",))
             if x.r_type == R_ARM_JUMP_SLOT}
    out = []
    for prof in load_camera_profiles(directory):
        sec = prof.get("suspend_hook")
        if not sec:
            continue
        ranges = {}
        for r in sec["ranges"]:
            b = img.read(int(r["addr"], 16), r["len"])
            ranges[r["name"]] = b is not None and hx(fnv1a32(b)) == r["fnv1a32"]
        gots = {n: slots.get(n) == int(sec["got"][n], 16) for n in ("open", "close")}
        out.append({"id": prof["id"], "log_id": sec["log_id"], "same_file": sec["im_elf"]["sha256"] == sha,
                    "ranges": ranges, "got": gots, "section": sec,
                    "match": all(ranges.values()) and all(gots.values())})
    return out


# ----------------------------------------------------------- inputs

DEBUGFS_CANDIDATES = ("/opt/homebrew/opt/e2fsprogs/sbin/debugfs", "/usr/local/opt/e2fsprogs/sbin/debugfs",
                      "/usr/sbin/debugfs", "/sbin/debugfs")
NO_DEBUGFS = """debugfs (e2fsprogs) was not found. nflasha15 is an ext2 image; to read /bin/im.elf
from it without writing to it, install e2fsprogs and run this command again:
  macOS:          brew install e2fsprogs
  Debian/Ubuntu:  sudo apt install e2fsprogs   (WSL included)
or extract it yourself, read-only, and pass the file instead of --from-dump:
  debugfs -c -R "dump /bin/im.elf im.elf" nflasha15.bin
(-c opens the image read-only; no -w). Never mount the image read-write."""

# Where each file sits in an extracted /usr tree (nflasha15), flat in one folder, or in an
# unpacked Sony updater (fwtool layout); the first that exists is used.
FIRMWARE_FILES = {
    "im.elf": ("bin/im.elf", "im.elf"),
    "libmpr.so": ("lib/libmpr.so", "libmpr.so"),
    "libInfraFsys.so": ("lib/libInfraFsys.so", "libInfraFsys.so"),
}
UPDATER_USR = "firmware.tar_unpacked/0700_part_image/dev/nflasha15_unpacked"
# The root file system's version.txt (nflasha7, "/" on the camera): next to the files in a flat
# folder, in root/ beside an extracted usr/ (tools/fw_profiles' cache), or in an unpacked updater.
VERSION_TXT = ("version.txt", "../root/version.txt", "root/version.txt",
               "firmware.tar_unpacked/0700_part_image/dev/nflasha7_unpacked/version.txt")
SYSTEM_VERSION_RE = re.compile(r"^([0-9]{1,7})_[0-9A-Za-z.]{1,24}$")


def firmware_files(directory: Path) -> dict[str, Path | None]:
    """im.elf, libmpr.so, libInfraFsys.so and version.txt in a firmware folder, None when absent."""
    out: dict[str, Path | None] = {}
    for name, rels in FIRMWARE_FILES.items():
        out[name] = next((directory / base / rel for base in ("", UPDATER_USR) for rel in rels
                          if (directory / base / rel).is_file()), None)
    out["version.txt"] = next((directory / rel for rel in VERSION_TXT if (directory / rel).is_file()), None)
    return out


def system_version(files: dict[str, Path | None]) -> str | None:
    """The first line of version.txt (e.g. 38111_03.2019052701), when given and well formed."""
    path = files.get("version.txt")
    if path is None:
        return None
    text = path.read_bytes()[:64].split(b"\n")[0].strip().decode("ascii", "replace")
    return text if SYSTEM_VERSION_RE.match(text) else None


def body_code_of(system_version: str) -> int:
    """The body part of a system version: the digits before "_" (38111 for the ILCE-6400)."""
    return int(system_version.split("_", 1)[0])


def extract_from_dump(dump: Path, dest: Path, inner: str = "/bin/im.elf") -> None:
    exe = shutil.which("debugfs") or next((c for c in DEBUGFS_CANDIDATES if os.access(c, os.X_OK)), None)
    if not exe:
        raise SystemExit(NO_DEBUGFS)
    if not dump.is_file():
        raise SystemExit(f"{dump}: not a file")
    before = dump.stat()
    # -c: catastrophic mode, which forces a read-only open; no -w anywhere.
    proc = subprocess.run([exe, "-c", "-R", f'dump "{inner}" "{dest}"', str(dump)],
                          capture_output=True, text=True, timeout=300, check=False)
    after = dump.stat()
    if (before.st_size, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
        raise SystemExit(f"{dump} changed while debugfs read it: stop and check the dump")
    if not dest.is_file() or dest.stat().st_size == 0:
        raise SystemExit(f"debugfs could not read {inner} from {dump}:\n{proc.stderr.strip()}")


def extract_firmware(dump: Path, dest: Path, im_path: str = "/bin/im.elf") -> dict[str, Path | None]:
    """Read im.elf and the two libraries out of a read-only nflasha15 dump into ``dest``."""
    inner = {"im.elf": im_path, "libmpr.so": "/lib/libmpr.so", "libInfraFsys.so": "/lib/libInfraFsys.so"}
    out: dict[str, Path | None] = {}
    for name, path in inner.items():
        target = dest / name
        if name == "im.elf":
            extract_from_dump(dump, target, path)          # im.elf is required
            out[name] = target
            continue
        try:
            extract_from_dump(dump, target, path)
            out[name] = target
        except SystemExit:
            out[name] = None
    return out


def load_input(args, tmp: Path) -> tuple[dict[str, Path | None], str]:
    """The firmware files named on the command line: --from-dump, --firmware-dir, or an im.elf
    path (its libraries then come from --libs, or from ../lib next to a bin/im.elf)."""
    if args.from_dump:
        files = extract_firmware(Path(args.from_dump), tmp, args.dump_path)
        if args.keep_im_elf:
            Path(args.keep_im_elf).parent.mkdir(parents=True, exist_ok=True)
            Path(args.keep_im_elf).write_bytes(files["im.elf"].read_bytes())
        return files, f"{args.from_dump}:{args.dump_path}"
    if args.firmware_dir:
        files = firmware_files(Path(args.firmware_dir))
        if args.im_elf:
            files["im.elf"] = Path(args.im_elf)
        return files, args.im_elf or args.firmware_dir
    if not args.im_elf:
        raise SystemExit("give an im.elf path, --firmware-dir DIR or --from-dump nflasha15.bin")
    im = Path(args.im_elf)
    libs = Path(args.libs) if args.libs else (im.parent.parent / "lib" if im.parent.name == "bin" else im.parent)
    files = firmware_files(libs)
    files["im.elf"] = im
    return files, args.im_elf


# ---------------------------------------------------------- libraries

MOD_SRC = ROOT / "mods" / "wifisync" / "wifisync_mod.c"
AP_SCRIPT = ROOT / "mods" / "wifisync" / "wifisync_ap.sh"
CON_PUT = "_ZNK10MprMonCtrl16ConPutWriteStillEPN5MprIf13Cb_WriteStillE"
FSYS = {"open": "Fsys_Open", "read": "Fsys_Read", "close": "Fsys_Close", "stat": "Fsys_Stat",
        "find_first": "Fsys_FindFirst", "find_next": "Fsys_FindNext"}
NVRAM_DEFAULT = "share/network/nvram/high/bcm4339_H_14.txt"

# The 12 instructions bytes at MprMonCtrl::ConPutWriteStill that the capture hook replaces and
# its trampoline (wifisync_hook.S) replays: push.w {r4-r8, lr}; mov r5, r1; add r7, sp, #0;
# mov r4, r0; ldr r1, [pc, #0x100]. Same bytes in every build seen so far (ILCE-6400 8.2.5.7
# and 8.2.6.0, ILCE-6400A 8.2.7.6); a build whose function starts otherwise needs its own
# trampoline. Byte 10 is the ldr's word offset, wild in the pattern search.
CON_PUT_REPLAY = bytes.fromhex("2de9f0410d4600af04464049")
CON_PUT_WILD = frozenset({10})
# The bytes the mod checks at each Fsys entry point before it calls it: the prologues
# wifisync_mod.c compared byte for byte before camera profiles (now as length + FNV-1a).
FSYS_IDENTITY = {
    "open": bytes.fromhex("2de9f04f8946"),
    "read": bytes.fromhex("2de9f04f0e46"),
    "close": bytes.fromhex("7a492de9f0410546"),
    "stat": bytes.fromhex("2de9f0410e46"),
    "find_first": bytes.fromhex("2de9f0438846"),
    "find_next": bytes.fromhex("53492de9f843"),
}
AP_TOOLS = ("wpa_supplicant", "wpa_cli", "wl", "dhcpd")


def _find(directory: Path, *names: str) -> Path | None:
    for n in names:
        for cand in (directory / n, directory / Path(n).name):
            if cand.is_file():
                return cand
    return None


def find_pattern(elf: Elf32Image, data: bytes, pattern: bytes, wild: frozenset = frozenset()) -> list[int]:
    """Even addresses in the executable sections where ``pattern`` matches, ignoring the bytes
    at the ``wild`` indexes. The longest fixed run is searched first, then the whole pattern."""
    best, i = (0, 0), 0
    while i < len(pattern):
        if i in wild:
            i += 1
            continue
        j = i
        while j < len(pattern) and j not in wild:
            j += 1
        if j - i > best[1]:
            best = (i, j - i)
        i = j
    a0, anchor = best[0], pattern[best[0]:best[0] + best[1]]
    hits = []
    for lo, hi in elf.executable_ranges():
        fo = elf.va_to_offset(lo)
        if fo is None or not anchor:
            continue
        end = min(len(data), fo + hi - lo)
        k = data.find(anchor, fo + a0, end)
        while k >= 0:
            start = k - a0
            va = lo + start - fo
            if start + len(pattern) <= end and not va & 1 and all(
                    data[start + t] == pattern[t] for t in range(len(pattern)) if t not in wild):
                hits.append(va)
            k = data.find(anchor, k + 1, end)
    return hits


def resolve(elf: Elf32Image, data: bytes, dyn: dict, name: str, pattern: bytes,
            wild: frozenset = frozenset()) -> dict:
    """Where ``name`` is, by its exported name first, then by the bytes the mod checks (unique
    match only). Anything a person should look at is said in ``review``; nothing is guessed."""
    x = dyn.get(name)
    if x is not None and x.address:
        va = x.address & ~1
        fo = elf.va_to_offset(va)
        head = data[fo:fo + len(pattern)] if fo is not None else b""
        same = len(head) == len(pattern) and all(head[t] == pattern[t] for t in range(len(pattern))
                                                 if t not in wild)
        out = {"offset": hx(va), "found_by": "exported name", "identity_as_pinned": same}
        if not same:
            out["review"] = ("exported, but its first bytes differ from the ones the mod checks: "
                             "read its code and set the new identity by hand")
        return out
    hits = find_pattern(elf, data, pattern, wild)
    if len(hits) == 1:
        return {"offset": hx(hits[0]), "found_by": f"masked pattern ({len(pattern)} bytes, unique match)",
                "identity_as_pinned": True,
                "review": "not exported: found by its pattern alone; confirm by disassembly"}
    return {"offset": None, "found_by": None,
            "review": (f"not exported, and its pattern matches {len(hits)} places: not chosen"
                       if hits else "not exported, and its pattern is not in the library")}


def _open_lib(path: Path) -> tuple[bytes, Elf32Image, dict]:
    data = path.read_bytes()
    try:
        elf = Elf32Image(data, path)
        dyn = {x.name: x for x in elf._read_symtab_entries(".dynsym", "dynsym") if x.name}
    except (ValueError, struct.error, IndexError) as exc:
        raise AnalysisError(f"{path}: not a readable ELF32 ({exc})") from exc
    first = min((s.p_vaddr for s in elf.load_segments()), default=None)
    if first != 0:
        raise AnalysisError(f"{path}: first PT_LOAD at {first}, expected 0 (offsets are taken from the "
                            "library's load base)")
    return data, elf, dyn


def library_print(data: bytes) -> dict:
    return {"size": len(data), "sha256": hashlib.sha256(data).hexdigest(),
            "fnv1a32_first_4096": hx(fnv1a32(data[:4096]))}


# Site names and fields shared with tools/fw_profiles (profiles/<id>.json, "sites"): the lib,
# the value (offset from the library's load base, no Thumb bit) and how it was found.
CON_PUT_SITE = "WiFiSync.CON_PUT"
FSYS_SITES = {"open": "WiFiSync.FSYS_OPEN", "read": "WiFiSync.FSYS_READ", "close": "WiFiSync.FSYS_CLOSE",
              "stat": "WiFiSync.FSYS_STAT", "find_first": "WiFiSync.FSYS_FINDFIRST",
              "find_next": "WiFiSync.FSYS_FINDNEXT"}
CAMERA_SITES = (CON_PUT_SITE, *FSYS_SITES.values())


def _found_by(r: dict) -> list[str]:
    """resolve()'s method in tools/fw_profiles' words: "name" (exported symbol) or "signature"."""
    return ["name"] if r["found_by"] == "exported name" else ["signature"]


def capture_hook_of(path: Path) -> tuple[dict, list[str]]:
    """MprMonCtrl::ConPutWriteStill in a libmpr.so: by its exported name, then by the masked
    replay pattern. Returns its site (WiFiSync.CON_PUT) and the points a person must review."""
    data, elf, dyn = _open_lib(path)
    r = resolve(elf, data, dyn, CON_PUT, CON_PUT_REPLAY, CON_PUT_WILD)
    review = [f"libmpr.so ConPutWriteStill: {r['review']}"] if "review" in r else []
    if r["offset"] is None:
        raise AnalysisError("libmpr.so: MprMonCtrl::ConPutWriteStill not found: " + r["review"])
    off = int(r["offset"], 16)
    fo = elf.va_to_offset(off)
    head = data[fo:fo + 12] if fo is not None else b""
    if len(head) != 12:
        raise AnalysisError(f"libmpr.so: ConPutWriteStill {hx(off)} is not file-backed")
    if off & 3:
        review.append("libmpr.so ConPutWriteStill is not 4-byte aligned: the 12-byte jump and the "
                      "trampoline's literal offset assume it is")
    if head != CON_PUT_REPLAY:
        review.append("libmpr.so ConPutWriteStill does not start with the 12 bytes the trampoline "
                      "replays: this build needs its own trampoline (wifisync_hook.S)")
    lit_at = ((off + 0x0A + 4) & ~3) + head[10] * 4
    lfo = elf.va_to_offset(lit_at)
    if lfo is None or lfo + 4 > len(data):
        raise AnalysisError("libmpr.so: the literal word of ConPutWriteStill's ldr r1 is not file-backed")
    site = {"lib": "libmpr.so", "value": hx(off), "found_by": _found_by(r), "symbol": CON_PUT,
            "patch": {"len": 12, "fnv1a32": hx(fnv1a32(head))},
            "literal_word": hx(struct.unpack_from("<I", data, lfo)[0])}
    return site, review


def fsys_of(path: Path) -> tuple[dict, list[str]]:
    """The six Fsys entry points of a libInfraFsys.so (sites WiFiSync.FSYS_*), by exported name
    (then by their identity bytes, unique matches only), with the length and FNV-1a of the
    bytes the mod checks at each (identity)."""
    data, elf, dyn = _open_lib(path)
    out, review, missing = {}, [], []
    for key, sym in FSYS.items():
        r = resolve(elf, data, dyn, sym, FSYS_IDENTITY[key])
        if "review" in r:
            review.append(f"libInfraFsys.so {sym}: {r['review']}")
        if r["offset"] is None:
            missing.append(sym)
            continue
        off = int(r["offset"], 16)
        fo = elf.va_to_offset(off)
        n = len(FSYS_IDENTITY[key])
        head = data[fo:fo + n] if fo is not None else b""
        if len(head) != n:
            missing.append(sym)
            continue
        out[FSYS_SITES[key]] = {"lib": "libInfraFsys.so", "value": hx(off), "found_by": _found_by(r),
                                "symbol": sym, "identity": {"len": n, "fnv1a32": hx(fnv1a32(head))}}
    if missing:
        raise AnalysisError("libInfraFsys.so: not found: " + ", ".join(missing) + "; " + "; ".join(review))
    return out, review


ILCE_6400_BODY = 38111
DEFAULT_NVRAM = "high/bcm4339_H_14.txt"


def camera_id_of(fsys_fnv: int, body_code: int = ILCE_6400_BODY) -> int:
    """The /status camera_id, which the phone maps to a body: 0xA64 and the low 24 bits of
    libInfraFsys.so's 4 KiB FNV-1a, as wifisync_mod.c derived it before camera profiles
    (a6e41f02 = 8.2.5.7, a6c5b626 = 8.2.6.0), for the ILCE-6400; other bodies (several share
    that library: the ILCE-6100 and ILCE-7RM3A have the 8.2.6.0 one) mix in the FNV-1a of
    their body code. The header generator refuses two profiles with one camera_id."""
    mix = 0 if body_code == ILCE_6400_BODY else fnv1a32(str(body_code).encode()) & 0x00FFFFFF
    return 0xA6400000 | ((fsys_fnv ^ mix) & 0x00FFFFFF)


def library_match(profiles: list[dict], mpr: dict | None, fsys: dict | None,
                  body_code: int | None = None) -> str | None:
    """The id of the first profile whose two library fingerprints (size, FNV-1a of the first
    4096 bytes) are these, on this body when its code is known: the profile the mod would pick."""
    if not mpr or not fsys:
        return None
    for p in profiles:
        lm, lf = p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"]
        if (lm["size"], lm["fnv1a32_first_4096"], lf["size"], lf["fnv1a32_first_4096"]) != (
                mpr["size"], mpr["fnv1a32_first_4096"], fsys["size"], fsys["fnv1a32_first_4096"]):
            continue
        if body_code is None or body_code_of(p["identity"]["system_version"]) == body_code:
            return p["id"]
    return None


CAMERA_METHOD = (
    "identity.system_version: the first line of the root file system's /version.txt. Its digits "
    "before '_' name the body (38111 ILCE-6400, 38115 ILCE-6100, 38117 ILCE-6400A); the mod reads "
    "/version.txt at ON and uses a profile only on that body, since two bodies can share library "
    "fingerprints.",
    "files: libmpr.so and libInfraFsys.so, size, SHA-256 and 32-bit FNV-1a of the first 4096 "
    "bytes, the fingerprint the mod reads from /usr/lib at ON. The first profile with both "
    "fingerprints is used; with none, ON is refused.",
    "sites, WiFiSync.CON_PUT: MprMonCtrl::ConPutWriteStill, the exported .dynsym symbol, else "
    "the 12 replayed bytes as a pattern with byte 10 (the ldr offset) wild, unique match only. "
    "patch: its 12 bytes, which must be the ones the trampoline replays; literal_word: the raw "
    "file word its 'ldr r1, [pc, #imm]' reads, for the offline checks; the trampoline reads that "
    "word from the running library, through its address.",
    "sites, WiFiSync.FSYS_*: Fsys_Open, Fsys_Read, Fsys_Close, Fsys_Stat, Fsys_FindFirst, "
    "Fsys_FindNext, exported .dynsym symbols, else their identity bytes as a pattern, unique "
    "match only. identity: the bytes the mod hashes at each entry before calling it.",
    "Site values are offsets from the library's load base (first PT_LOAD at 0), without the "
    "Thumb bit. The profile holds sizes, offsets, one pointer-sized literal and hashes, never "
    "code bytes. Field names follow tools/fw_profiles where both describe the same thing.",
)
STRING_LIMITS = {"target": 15, "body": 11, "firmware": 7, "build": 7}


def analyze_camera(files: dict[str, Path | None], ident: str, label: str, identity: dict) -> Analysis:
    """A full camera profile from one firmware's im.elf, libmpr.so, libInfraFsys.so and the root
    file system's version.txt. ``identity``: body, firmware, build (as tools/fw_profiles names
    them) and target; system_version when version.txt is not among the files."""
    if not ID_RE.match(ident) or len(ident) > 23:
        raise AnalysisError(f"--id {ident!r}: letters, digits, '.', '_' or '-', 23 at most")
    for k, n in STRING_LIMITS.items():
        v = identity.get(k) or ""
        if not v or len(v) > n or not v.isprintable() or '"' in v or "\\" in v:
            raise AnalysisError(f"--{k} {v!r}: 1 to {n} printable characters (it goes to /status)")
    if not TARGET_RE.match(identity["target"]):
        raise AnalysisError(f"--target {identity['target']!r}: expected a name such as ilce_6400a")
    for lib in ("libmpr.so", "libInfraFsys.so"):
        if files.get(lib) is None:
            raise AnalysisError(f"{lib} not found: a camera profile needs both libraries "
                                "(--firmware-dir, --libs or --from-dump)")
    sv = identity.get("system_version") or system_version(files)
    if not sv or not SYSTEM_VERSION_RE.match(sv):
        raise AnalysisError("the root file system's version.txt was not found (or not as 38111_03.2019052701): "
                            "it names the body; give --system-version or a folder that holds it")
    if files.get("version.txt") is not None and system_version(files) not in (None, sv):
        raise AnalysisError(f"--system-version {sv} differs from {files['version.txt']}")
    rep: list[str] = []
    prints = {lib: library_print(files[lib].read_bytes()) for lib in ("libmpr.so", "libInfraFsys.so")}
    for name, v in prints.items():
        rep.append(f"{name}: {v['size']} bytes, SHA-256 {v['sha256']}, FNV-1a 4096 {v['fnv1a32_first_4096']}")
    capture, review = capture_hook_of(files["libmpr.so"])
    fsys, fsys_review = fsys_of(files["libInfraFsys.so"])
    review += fsys_review
    rep.append(f"ConPutWriteStill {capture['value']} (found by {', '.join(capture['found_by'])}), 12 bytes "
               f"FNV-1a {capture['patch']['fnv1a32']}, literal word {capture['literal_word']}")
    for v in fsys.values():
        rep.append(f"{v['symbol']:<15} {v['value']} (found by {', '.join(v['found_by'])}), "
                   f"{v['identity']['len']} bytes FNV-1a {v['identity']['fnv1a32']}")
    suspend, notes = None, []
    if files.get("im.elf") is None:
        notes.append("im.elf not given: no suspend-hook section, the mod runs without the suspend hook "
                     "on this build unless another profile's section matches its im.elf")
    else:
        try:
            res = analyze(Image.from_file(files["im.elf"]), ident, label, [identity["target"]])
            suspend = {k: res.profile[k] for k in SUSPEND_KEYS}
            rep += res.report
        except AnalysisError as exc:
            notes.append(f"no suspend-hook section: {exc}")
    fsys_fnv = int(prints["libInfraFsys.so"]["fnv1a32_first_4096"], 16)
    nvram = identity.get("nvram") or DEFAULT_NVRAM
    profile = {
        "schema": CAMERA_SCHEMA,
        "id": ident,
        "label": label,
        "identity": {**{k: identity[k] for k in ("body", "firmware", "build", "target")}, "system_version": sv},
        "camera_id": hx(camera_id_of(fsys_fnv, body_code_of(sv))),
        "radio": {"nvram": nvram},
        "files": prints,
        "sites": {CON_PUT_SITE: capture, **fsys},
        "suspend_hook": suspend,
    }
    if notes:
        profile["notes"] = notes
    profile["tool"] = {"name": "tools/wifisync_hook_profile.py", "version": TOOL_VERSION}
    profile["method"] = list(CAMERA_METHOD) + (list(METHOD) if suspend else [])
    return Analysis(profile, rep + [f"NOTE: {n}" for n in notes] + [f"REVIEW: {r}" for r in review])


def verify_camera(profile: dict, files: dict[str, Path | None]) -> list[tuple[str, bool, str]]:
    """Named checks of a camera profile against firmware files: every value recomputed."""
    out: list[tuple[str, bool, str]] = []
    for lib in ("libmpr.so", "libInfraFsys.so"):
        path = files.get(lib)
        if path is None:
            out.append((f"{lib}_present", False, "not given"))
            continue
        got = library_print(path.read_bytes())
        for k, v in got.items():
            want = profile["files"][lib][k]
            out.append((f"{lib}_{k}", want == v, f"{v} != {want}"))
    if all(files.get(lib) for lib in ("libmpr.so", "libInfraFsys.so")):
        try:
            cap, _ = capture_hook_of(files["libmpr.so"])
            want = profile["sites"][CON_PUT_SITE]
            out.append(("capture_hook", cap == want, json.dumps(cap)))
            fs, _ = fsys_of(files["libInfraFsys.so"])
            out.append(("fsys", fs == {k: profile["sites"][k] for k in FSYS_SITES.values()}, json.dumps(fs)))
        except AnalysisError as exc:
            out.append(("libraries_analysis", False, str(exc)))
        fnv = int(profile["files"]["libInfraFsys.so"]["fnv1a32_first_4096"], 16)
        want = hx(camera_id_of(fnv, body_code_of(profile["identity"]["system_version"])))
        out.append(("camera_id", profile["camera_id"] == want, f"{profile['camera_id']} != {want}"))
    sv = system_version(files)
    if sv is not None:
        out.append(("system_version", sv == profile["identity"]["system_version"], sv))
    else:
        out.append(("version.txt_present", False, "give the root file system's version.txt (body identity)"))
    sec = profile.get("suspend_hook")
    if sec and files.get("im.elf") is not None:
        out += [(f"suspend_{n}", ok, d) for n, ok, d in verify(sec, Image.from_file(files["im.elf"]))]
    elif sec:
        out.append(("im.elf_present", False, "the profile has a suspend-hook section; give its im.elf"))
    return out


def fingerprint_libs(directory: Path, layout: Path | None = None, root: Path | None = None) -> dict:
    """The camera-profile values of the libraries in ``directory`` and the existing profile
    they match. Hashes and offsets only."""
    files = firmware_files(directory)
    found: dict[str, dict] = {}
    review: list[str] = []
    prints: dict[str, dict] = {}
    sites: dict[str, dict] = {}
    for lib, finder in (("libmpr.so", capture_hook_of), ("libInfraFsys.so", fsys_of)):
        path = files[lib]
        if path is None:
            found[lib] = {"missing": f"{directory}/lib/{lib}"}
            continue
        try:
            prints[lib] = library_print(path.read_bytes())
            sec, rev = finder(path)
            mine = {CON_PUT_SITE: sec} if lib == "libmpr.so" else sec
            sites.update(mine)
            found[lib] = {"file": str(path), **prints[lib], "sites": mine}
            review += rev
        except AnalysisError as exc:
            found[lib] = {"file": str(path), **prints.get(lib, {}), "error": str(exc)}
            review.append(str(exc))
    profiles = load_camera_profiles()
    sv = system_version(files)
    match = library_match(profiles, prints.get("libmpr.so"), prints.get("libInfraFsys.so"),
                          body_code_of(sv) if sv else None)
    notes = []
    if all(k in sites for k in FSYS_SITES.values()):
        for p in profiles:
            shifts = {int(sites[k]["value"], 16) - int(p["sites"][k]["value"], 16) for k in FSYS_SITES.values()}
            if len(shifts) == 1:
                d = shifts.pop()
                notes.append(f"the six Fsys entries are at the {p['id']} offsets" if d == 0 else
                             f"the six Fsys entries are those of {p['id']} shifted by "
                             f"{'+' if d > 0 else '-'}{abs(d):#x}")
    report = {"libraries": found, "system_version": sv, "profile_match": match}
    if layout is not None:
        bases = {}
        for line in layout.read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) >= 6 and parts[1] == "r-xp" and parts[2] == "00000000":
                bases.setdefault(parts[5].rsplit("/", 1)[-1], int(parts[0].split("-")[0], 16))
        mpr = bases.get("libmpr.so")
        draft = {"libmpr.so": hx(mpr) if mpr is not None else None,
                 "libInfraFsys.so": hx(bases["libInfraFsys.so"]) if "libInfraFsys.so" in bases else None}
        cap = sites.get(CON_PUT_SITE)
        if mpr is not None and cap:
            off = int(cap["value"], 16)
            draft["ConPutWriteStill"] = hx(mpr + off)
            draft["trampoline literal"] = hx(mpr + off + 0x10C)
            draft["trampoline resume"] = hx(mpr + off + 0x0C | 1)
        report["layout"] = {"file": str(layout), **draft}
    usr = files["libmpr.so"].parent.parent if files["libmpr.so"] and files["libmpr.so"].parent.name == "lib" \
        else directory
    report["wifi_files"] = wifi_files(usr)
    tree = root is not None or any(v is not None for v in report["wifi_files"].values())
    report["ap_tools"] = ap_tools(usr, root) if tree else "not checked: give the /usr tree (and --root)"
    if tree and report["ap_tools"]["wpa_cli"] is None:
        review.append("wpa_cli not found" + ("" if root is not None else " under /usr (add --root to look in /bin "
                      "and /sbin too)") + ": wifisync_ap.sh then checks the AP with ap_seen() (wpa.log and "
                      "wlan0's operstate, no_wpa_cli lines in ap.log), not yet seen on a camera")
    report["notes"], report["review"] = notes, review
    return report


# Before camera profiles these values were #defines and literals in wifisync_mod.c and the
# --hook record of build_wsl.sh; tools/fw_profiles read them there. They now come from the
# camera profiles and the constants above, under the former names.
BUILD_SCRIPT = ROOT / "mods" / "wifisync" / "build_wsl.sh"
FSY_MACRO = {"open": "FSY_OPEN_OFF", "read": "FSY_READ_OFF", "close": "FSY_CLOSE_OFF", "stat": "FSY_STAT_OFF",
             "find_first": "FSY_FINDFIRST_OFF", "find_next": "FSY_FINDNEXT_OFF"}


def pinned_targets(src: str | None = None, directory: Path = CAMERA_DIR) -> dict[str, dict[str, int]]:
    """{target: {LIBMPR_LEN, LIBMPR_FNV4096, LIBFSYS_LEN, LIBFSYS_FNV4096, MPR_CON_PUT_WS_OFF,
    FSY_*_OFF}} of every camera profile (``src`` is ignored: the values left wifisync_mod.c)."""
    out = {}
    for p in load_camera_profiles(directory):
        lm, lf = p["files"]["libmpr.so"], p["files"]["libInfraFsys.so"]
        vals = {"LIBMPR_LEN": lm["size"], "LIBMPR_FNV4096": int(lm["fnv1a32_first_4096"], 16),
                "LIBFSYS_LEN": lf["size"], "LIBFSYS_FNV4096": int(lf["fnv1a32_first_4096"], 16),
                "MPR_CON_PUT_WS_OFF": int(p["sites"][CON_PUT_SITE]["value"], 16)}
        for key, site in FSYS_SITES.items():
            vals[FSY_MACRO[key]] = int(p["sites"][site]["value"], 16)
        out[p["identity"]["target"]] = vals
    return out


def pinned_prologues(src: str | None = None) -> dict[str, bytes]:
    """The identity bytes the mod checks at each Fsys entry, and the first 8 of the 12 bytes
    at ConPutWriteStill (``src`` is ignored: they are FSYS_IDENTITY and CON_PUT_REPLAY)."""
    return {**FSYS_IDENTITY, "con_put": CON_PUT_REPLAY[:8]}


def wifi_files(usr: Path) -> dict:
    """The /usr files wifisync_ap.sh needs, looked up in an extracted /usr tree."""
    text = AP_SCRIPT.read_text(encoding="utf-8")
    rel = sorted({m for m in re.findall(r"/usr/([A-Za-z0-9_./-]+)", text) if not m.endswith("/")})
    rel.append(NVRAM_DEFAULT)
    out = {}
    for r in rel:
        p = usr / r
        out["/usr/" + r] = ({"size": p.stat().st_size, "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
                            if p.is_file() else None)
    return out


def ap_tools(usr: Path, root: Path | None = None) -> dict:
    """The programs wifisync_ap.sh runs by name, looked up in the /usr tree and the root tree."""
    places = [(usr, "/usr")] + ([(root, "")] if root is not None else [])
    out = {}
    for tool in AP_TOOLS:
        out[tool] = next((f"{prefix}/{d}/{tool}" for base, prefix in places for d in ("bin", "sbin")
                          if (base / d / tool).is_file()), None)
    return out




# ----------------------------------------------------------------- CLI

def _check(files: dict[str, Path | None], source: str, directory: Path) -> int:
    profiles = load_camera_profiles(directory)
    prints = {lib: library_print(files[lib].read_bytes()) for lib in ("libmpr.so", "libInfraFsys.so")
              if files.get(lib) is not None}
    rc = 0
    sv = system_version(files)
    print(f"version.txt: {sv}" if sv else "version.txt not found: the body is not checked (the mod checks it)")
    if len(prints) == 2:
        match = library_match(profiles, prints["libmpr.so"], prints["libInfraFsys.so"],
                              body_code_of(sv) if sv else None)
        for lib, v in prints.items():
            print(f"{lib}: {v['size']} bytes, FNV-1a 4096 {v['fnv1a32_first_4096']}")
        if match:
            camera_id = int(next(p["camera_id"] for p in profiles if p["id"] == match), 16)
            print(f"LIBRARIES MATCH {match}: the mod would pick this profile at ON (expect "
                  f"'camera_profile {camera_id}' in its log). Check its offsets with: "
                  f"verify camera_profiles/{match}.json")
        else:
            print("No camera profile has these libraries: the mod refuses ON on this build "
                  "('camera_profile_none'). Make one with the analyze command (docs/WIFISYNC_PORTING.md).")
            rc = 1
    else:
        print("libraries not given: library check skipped (--firmware-dir or --libs)")
    if files.get("im.elf") is None:
        return rc
    img = Image.from_file(files["im.elf"])
    results = check_existing(img, directory)
    print(f"im.elf: {source} ({len(img.data)} bytes, SHA-256 {hashlib.sha256(img.data).hexdigest()})")
    for r in results:
        bad = [k for k, ok in r["ranges"].items() if not ok] + [f"got_{k}" for k, ok in r["got"].items() if not ok]
        print(f"{'MATCH' if r['match'] else 'no   '} {r['id']} suspend hook"
              + (" (the same file)" if r["same_file"] else "")
              + ("" if r["match"] else f": differs at {', '.join(bad)}"))
    first = next((r for r in results if r["match"]), None)
    if first:
        # The hashes say the bytes are the same; the analysis says the rest of this file
        # does not use the path elsewhere and meets the hook's requirements.
        try:
            fresh = analyze(img, "check", "check", []).profile
            agree = fresh["ranges"] == first["section"]["ranges"] and fresh["got"] == first["section"]["got"]
            why = "" if agree else "it finds other ranges"
        except AnalysisError as exc:
            agree, why = False, str(exc)
        if not agree:
            print(f"{first['id']} matches by hash, but the analysis of this file does not agree "
                  f"({why}): do not use the hook before a review (docs/WIFISYNC_PORTING.md).")
            return 1
        print("The analysis of this file agrees: one function writes /sys/power/state, through "
              "these PLT stubs and GOT words.")
        print(f"The mod would use the suspend hook of {first['id']} on this im.elf: expect "
              f"'hook_profile {first['log_id']}' then 'suspend_hook 1' in its log at ON.")
        return rc
    print("No camera profile's suspend hook fits this im.elf.")
    try:
        found = analyze(img, "check", "check", [])
        fn = found.profile["ranges"][0]
        print(f"The analysis finds the suspend writer at {fn['addr']} ({fn['len']} bytes): make a "
              "profile with the analyze command (docs/WIFISYNC_PORTING.md).")
    except AnalysisError as exc:
        print(f"NO PROFILE: {exc}")
    return 1


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("check", "analyze", "verify"):
        p = sub.add_parser(name)
        if name == "verify":
            p.add_argument("profile", type=Path)
        if name == "check":
            p.add_argument("--profiles", type=Path, default=PROFILE_DIR, help=argparse.SUPPRESS)
        p.add_argument("im_elf", nargs="?")
        p.add_argument("--firmware-dir", metavar="DIR",
                       help="a folder with im.elf, libmpr.so and libInfraFsys.so: an extracted /usr tree "
                            "(bin/, lib/), a flat folder, or an unpacked Sony updater")
        p.add_argument("--libs", metavar="DIR", help="where libmpr.so and libInfraFsys.so are (with IM_ELF)")
        p.add_argument("--from-dump", metavar="NFLASHA15_BIN",
                       help="read-only ext2 dump of nflasha15 (/usr on the camera); needs debugfs")
        p.add_argument("--dump-path", default="/bin/im.elf", help="path inside the dump (default /bin/im.elf)")
        p.add_argument("--keep-im-elf", metavar="FILE", help="also save the extracted im.elf (keep it private)")
        if name == "analyze":
            p.add_argument("--id", required=True, help="profile id, also its file name (e.g. ilce6400-fw200-8260)")
            p.add_argument("--label", required=True, help="body, firmware and build, in words")
            p.add_argument("--body", "--model", dest="body", help="the body (/status model), e.g. ILCE-6400A")
            p.add_argument("--firmware", help="/status firmware (the menu version), e.g. 1.01")
            p.add_argument("--system-version", help="the root file system's version.txt, when not in the folder "
                           "(e.g. 38111_03.2019052701: its digits before '_' name the body)")
            p.add_argument("--nvram", help=f"the body's radio file under /usr/share/network/nvram "
                           f"(default {DEFAULT_NVRAM}, the ILCE-6400's)")
            p.add_argument("--build", help="/status build (Sony CE Linux), e.g. 8.2.7.6")
            p.add_argument("--target", help="/status target name, e.g. ilce_6400a")
            p.add_argument("--out", type=Path, help="write the profile JSON here")
    lp = sub.add_parser("libs")
    lp.add_argument("directory", type=Path,
                    help="the extracted /usr tree (nflasha15), or a folder holding libmpr.so and libInfraFsys.so")
    lp.add_argument("--layout", type=Path,
                    help="the body's reference layout (tools/native_camera/mlv2/reference_layout_*.txt)")
    lp.add_argument("--root", type=Path, help="the extracted root tree (nflasha7), for the AP tools")
    args = ap.parse_args(argv)

    if args.cmd == "libs":
        rep = fingerprint_libs(args.directory, args.layout, args.root)
        print(json.dumps(rep, indent=2))
        print("libraries match the camera profile: " + (rep["profile_match"] or
              "none: a new camera profile is needed (docs/WIFISYNC_PORTING.md, part 2)"))
        wifi = rep["wifi_files"]
        print(f"Wi-Fi files found: {sum(v is not None for v in wifi.values())} "
              f"of {len(wifi)} (give the extracted /usr tree to check them)")
        for line in rep["notes"]:
            print(f"note: {line}")
        for line in rep["review"]:
            print(f"REVIEW: {line}")
        return 0
    with tempfile.TemporaryDirectory() as tmp:
        try:
            files, source = load_input(args, Path(tmp))
            if files.get("im.elf") is not None:
                Image.from_file(files["im.elf"])              # readable before anything is said
            return _run(args, files, source)
        except (OSError, ValueError, struct.error, IndexError, AnalysisError) as exc:
            print(f"cannot read the input as an ARM ELF32 executable: {exc}")
            return 2


def _run(args, files: dict[str, Path | None], source: str) -> int:
    if args.cmd == "check":
        return _check(files, source, args.profiles)
    if args.cmd == "verify":
        profile = json.loads(args.profile.read_text(encoding="utf-8"))
        results = verify_camera(profile, files)
        for name, ok, detail in results:
            print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  {detail}"))
        bad = [r for r in results if not r[1]]
        print(f"{len(results) - len(bad)}/{len(results)} checks pass for {profile['id']} on {source}")
        return 1 if bad else 0
    identity = {"body": args.body, "firmware": args.firmware, "build": args.build, "target": args.target,
                "system_version": args.system_version, "nvram": args.nvram}
    try:
        res = analyze_camera(files, args.id, args.label, identity)
    except AnalysisError as exc:
        print(f"input: {source}")
        print(f"NO PROFILE: {exc}")
        return 1
    print(f"input: {source}")
    print("\n".join(res.report))
    print("method:")
    for n, line in enumerate(res.profile["method"], 1):
        print(f"  {n}. {line}")
    text = json.dumps(res.profile, indent=2) + "\n"
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text, encoding="utf-8")
        print(f"profile written: {args.out}")
    else:
        print("profile (not written; pass --out FILE):")
        print(text, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
