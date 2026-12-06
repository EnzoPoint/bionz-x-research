"""Locate ``pa_to_va`` and ``va_to_pa`` helpers inside a Sony ``libObj.so``.

Usage:
    python -m tools.research.find_pa_to_va path/to/libObj.so [--base 0x05D18000] [--unicorn]
"""
from __future__ import annotations

import argparse
from pathlib import Path
from capstone import CS_ARCH_ARM, CS_MODE_THUMB, Cs

WRAPPER_PAT = bytes.fromhex("094b80b47b441b6800af4bb91846bd4680bc7047")
TARGET_PROLOGUE = bytes.fromhex("b0b582b000af002504467d60")
PA_TO_VA_INNER1 = bytes.fromhex("2de9f0410d4600af1446064650b16ab1")
VA_TO_PA_INNER1 = bytes.fromhex("2de9f0410d4600af1446064658b151b16ab1")


def find_pa_va_helpers(raw: bytes) -> dict[str, int]:
    """Return file offsets (without Thumb bit) for ``pa_to_va`` and ``va_to_pa``."""
    md = Cs(CS_ARCH_ARM, CS_MODE_THUMB)
    results: dict[str, int] = {}
    idx = 0
    while True:
        off = raw.find(WRAPPER_PAT, idx)
        if off < 0:
            break
        idx = off + 2
        insns = list(md.disasm(raw[off : off + 48], off))
        tail_b = [i for i in insns if i.mnemonic in ("b", "b.w") and i.address >= off + 0x20]
        if not tail_b:
            continue
        tgt = int(tail_b[0].op_str.lstrip("#"), 16)
        if raw[tgt : tgt + len(TARGET_PROLOGUE)] != TARGET_PROLOGUE:
            continue
        t_insns = list(md.disasm(raw[tgt : tgt + 48], tgt))
        bls = [i for i in t_insns if i.mnemonic in ("bl", "bl.w")]
        if not bls:
            continue
        inner1 = int(bls[0].op_str.lstrip("#"), 16)
        if raw[inner1 : inner1 + len(PA_TO_VA_INNER1)] == PA_TO_VA_INNER1:
            results["pa_to_va"] = off
        elif raw[inner1 : inner1 + len(VA_TO_PA_INNER1)] == VA_TO_PA_INNER1:
            results["va_to_pa"] = off
    return results


def _unicorn_check_null_singleton(raw: bytes, off: int) -> None:
    from unicorn import UC_ARCH_ARM, UC_MODE_THUMB, Uc
    from unicorn.arm_const import UC_ARM_REG_LR, UC_ARM_REG_R0, UC_ARM_REG_SP

    base = 0x05D18000
    # Zero out the PC-relative pointer slot so the wrapper takes its null-singleton fast return (r0=0).
    buf = bytearray(raw[:0x900000] if len(raw) >= 0x900000 else raw)
    uc = Uc(UC_ARCH_ARM, UC_MODE_THUMB)
    map_size = ((len(buf) + 0xFFF) // 0x1000) * 0x1000
    uc.mem_map(base, map_size)
    uc.mem_write(base, bytes(buf))
    # Clear the singleton slot referenced by `ldr r3, [pc, #0x24]; add r3, pc` at off+0x28
    import struct
    disp = buf[off] * 4
    pc_ldr = ((off + 4) & ~3) + disp
    ptr_off = struct.unpack_from("<I", buf, pc_ldr)[0]
    add_pc = (off + 4) + 4
    slot_va = (base + add_pc + ptr_off) & 0xFFFFFFFF
    slot_page = slot_va & ~0xFFF
    if slot_page >= base + map_size:
        uc.mem_map(slot_page, 0x2000)
    uc.mem_write(slot_va, b"\x00\x00\x00\x00")
    uc.mem_map(0x10000000, 0x10000)
    uc.reg_write(UC_ARM_REG_SP, 0x10008000)
    uc.reg_write(UC_ARM_REG_LR, 0x1000F000)
    uc.reg_write(UC_ARM_REG_R0, 0x22AB2000)
    uc.emu_start((base + off) | 1, 0x1000F000, count=32)
    r0 = uc.reg_read(UC_ARM_REG_R0)
    sp = uc.reg_read(UC_ARM_REG_SP)
    assert r0 == 0 and sp == 0x10008000, f"unexpected Unicorn result r0={r0:#x} sp={sp:#x}"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("libobj", type=Path, help="Path to libObj.so")
    ap.add_argument("--base", type=lambda x: int(x, 0), default=0x05D18000, help="Reference base (default 0x05D18000)")
    ap.add_argument("--unicorn", action="store_true", help="Run Unicorn null-singleton fast-return check")
    args = ap.parse_args()

    raw = args.libobj.read_bytes()
    helpers = find_pa_va_helpers(raw)
    if "pa_to_va" not in helpers:
        raise SystemExit(f"pa_to_va not found in {args.libobj}")
    for name, off in sorted(helpers.items()):
        va = (args.base + off) | 1
        print(f"{name}_off={off:#x} {name}_va={va:#010x}")
    if args.unicorn:
        _unicorn_check_null_singleton(raw, helpers["pa_to_va"])
        print("unicorn_null_singleton: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
