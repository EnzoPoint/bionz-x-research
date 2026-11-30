#!/usr/bin/env python3
"""Write the phone's test vectors from the Mac Mod Manager's own code.

Two JSON files for the Kotlin unit tests (android/app/src/test/resources/mods/):

- ``smod_vectors.json``: small synthetic ``.mod`` files (good, other target,
  truncated, bad FNV-1a hash, every header limit) and the verdict of the Mac's
  "+ Add Custom .mod": ``import_custom_mod_bytes()`` of ``catalog.py`` (file name
  rules, built-in names, then ``smod.parse_smod()``), with its exact error text or
  the parsed ``SmodInfo.to_dict()``. The files are generated here: nothing
  third-party is embedded.
- ``plan_vectors.json``: selections, camera snapshots and the phone catalog
  (``assets/mods/phone_mods.json`` plus custom mods), and what
  ``CameraService.plan_install()`` answers for each, run without USB.

The SMOD part needs only the standard library. ``plan_install`` lives in
``camera_service.py``, which imports the Mod Manager's USB stack: run this with
the repository's virtual environment, from anywhere:

    .venv-gui/bin/python apps/android/bionz_look_lab/tool/gen_mod_vectors.py
    .venv-gui/bin/python apps/android/bionz_look_lab/tool/gen_mod_vectors.py --check
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile

TOOL = Path(__file__).resolve().parent
APP = TOOL.parent
REPO_ROOT = APP.parents[2]
OUT_DIR = APP / "android" / "app" / "src" / "test" / "resources" / "mods"

sys.path.insert(0, str(TOOL))
import fetch_mods  # noqa: E402

smod, catalog = fetch_mods._load_mac_modules()

FNV = smod.fnv1a_32


# --- SMOD builders (layouts from smod.py) -----------------------------------------


def _name(text: bytes) -> bytes:
    return text.ljust(32, b"\x00")[:32]


def v2_hook(target: int, size: int, orig: bytes, tmpl: bytes, fixup: int = 0xFF) -> bytes:
    return struct.pack("<IBB2x16s16s", target, size, fixup, orig.ljust(16, b"\x00"), tmpl.ljust(16, b"\x00"))


def reloc_table(nlib: int = 1, nrel: int = 2, magic: int = smod.SMOD_RELOC_MAGIC, bad_fnv: bool = False) -> bytes:
    body = struct.pack("<IHH", magic, nlib, nrel)
    for i in range(nlib):
        body += struct.pack("<II24s", 0x05D18000 + i * 0x1000, 0x1000, b"libObj.so".ljust(24, b"\x00"))
    for i in range(nrel):
        body += struct.pack("<I", 8 + 4 * i)
    fnv = FNV(body) ^ (1 if bad_fnv else 0)
    return body + struct.pack("<I", fnv)


def submenu_table(
    items: int = 2,
    bss_cfg_off: int = 0,
    cfg_call_off: int = 0x11,
    opt_count: int = 3,
    default_val: int = 0,
    magic: int = smod.SMOD_SUBMENU_MAGIC,
    bad_fnv: bool = False,
) -> bytes:
    body = struct.pack("<IBBHI", magic, items, bss_cfg_off, 0, cfg_call_off)
    for i in range(items):
        body += struct.pack("<BB2x24s108s", opt_count, default_val, f"Row {i}".encode().ljust(24, b"\x00"), b"A\x00B\x00C".ljust(108, b"\x00"))
    fnv = FNV(body) ^ (1 if bad_fnv else 0)
    return body + struct.pack("<I", fnv)


def v2(
    *,
    name: bytes = b"Test Mod",
    flags: int = 0,
    code: bytes | None = None,
    code_size: int | None = None,
    bss: int = 64,
    on: int = 0x11,
    off: int = 0x21,
    hooks: list[bytes] | None = None,
    hook_count: int | None = None,
    fnv: int | None = None,
    trailer: bytes = b"",
    magic: int = smod.SMOD_MAGIC,
    version: int = 2,
) -> bytes:
    code = code if code is not None else bytes((i * 7 + 3) & 0xFF for i in range(256))
    hooks = hooks if hooks is not None else [v2_hook(0x06309DC0, 12, bytes.fromhex("2de9f04788b04ff014080122"), b"\xdf\xf8\x00\xf0" + b"\x00" * 8, 4)]
    header = struct.pack(
        "<III32s6I",
        magic,
        version,
        flags,
        _name(name),
        len(code) if code_size is None else code_size,
        FNV(code) if fnv is None else fnv,
        bss,
        on,
        off,
        len(hooks) if hook_count is None else hook_count,
    )
    return header + b"".join(hooks) + code + trailer


def v1(
    *,
    name: bytes = b"Legacy Mod",
    flags: int = smod.SMOD_V1_FLAG_STATE_INIT,
    code: bytes | None = None,
    state: bytes = bytes(range(32)),
    fnv: int | None = None,
    code_addr: int = 0x0700D708,
) -> bytes:
    code = code if code is not None else bytes((i * 5 + 1) & 0xFF for i in range(128))
    hook = struct.pack("<II16s16s", 0x06309D48, 12, bytes.fromhex("2de9f04788b04ff014080122").ljust(16, b"\x00"), b"\x00\xf0\x00\xb8".ljust(16, b"\x00"))
    header = struct.pack(
        "<III32s6I", smod.SMOD_MAGIC, 1, flags, _name(name), code_addr, len(code), 0x07143920, len(state), 1,
        FNV(code) if fnv is None else fnv,
    )
    return header + hook + code + state


# --- SMOD cases ---------------------------------------------------------------------

GOOD = v2()
RELOC_MENU = v2(flags=smod.SMOD_V2_FLAG_RELOC | smod.SMOD_V2_FLAG_SUBMENU, trailer=reloc_table() + submenu_table())
# Hook of MenuTouchFull's ILCE-6400A (FW 1.01) build: SMOD has no target field.
OTHER_TARGET = v2(name=b"Menu Touch Full", hooks=[v2_hook(0x0659AE98, 12, bytes.fromhex("2de9f04788b04ff014080122"), b"\xdf\xf8\x00\xf0", 4)])


def _cases() -> list[tuple[str, str, bytes, str, int]]:
    big = v2(code_size=4, bss=smod.SMOD_MAX_TOTAL_BYTES)
    c = []

    def add(case: str, filename: str, data: bytes, note: str, pad: int = 0) -> None:
        c.append((case, filename, data, note, pad))

    add("good_v2", "WiFiSyncTest.mod", GOOD, "SMOD v2 with one hook and lifecycle entries")
    add("good_v2_reloc_submenu", "OpenGateLike.mod", RELOC_MENU, "SMOD v2 with RLC1 and SMNU tables")
    add("good_v1", "LegacyV1.mod", v1(), "SMOD v1 with initial state; the Mac accepts v1 too")
    add("good_v2_auto_on_action", "AutoAction.mod", v2(flags=smod.SMOD_V2_FLAG_AUTO_ON | smod.SMOD_V2_FLAG_ACTION), "AUTO_ON and ACTION flags")
    add("good_v2_odd_name", "Name_Test.mod", v2(name=b"  Caf\xe9 Mod  "), "non-ASCII byte and spaces in the header name")
    add("good_v2_empty_name", "Unnamed.mod", v2(name=b""), "empty header name")
    add("good_max_name", "A" + "b" * 42 + ".mod", GOOD, "47-character file name")
    add("other_target_free_name", "MenuTouchFull6400A.mod", OTHER_TARGET, "a mod built for ILCE-6400A: SMOD carries no target, the Mac accepts it")
    add("other_target_reserved_name", "MenuTouchFull.mod", OTHER_TARGET, "a built-in mod's file name is reserved, any target")
    add("reserved_name_case", "arrivederci.MOD", GOOD, "built-in check is case-insensitive, after the name rules")
    add("reserved_name_lowercase", "menutouchfull.mod", GOOD, "built-in names are compared in lower case")
    add("reserved_6400a_name", "PhotonBin6MP.mod", GOOD, "built-in names of both targets are reserved")
    add("truncated_header", "Short.mod", GOOD[:67], "shorter than the 68-byte header")
    add("truncated_code", "Short.mod", GOOD[:-1], "one byte short of the code")
    add("truncated_reloc", "Short.mod", v2(flags=smod.SMOD_V2_FLAG_RELOC, trailer=reloc_table()[:-1]), "relocation table cut")
    add("truncated_reloc_header", "Short.mod", v2(flags=smod.SMOD_V2_FLAG_RELOC, trailer=b"RLC"), "relocation header cut")
    add("truncated_submenu", "Short.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table()[:-1]), "submenu table cut")
    add("truncated_submenu_header", "Short.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=b"SMN"), "submenu header cut")
    add("truncated_v1_state", "Short.mod", v1()[:-1], "v1 initial state cut")
    add("truncated_v1_code", "Short.mod", v1()[: 68 + 40 + 10], "v1 code cut")
    add("bad_hash_code", "BadHash.mod", v2(fnv=FNV(bytes((i * 7 + 3) & 0xFF for i in range(256))) ^ 1), "code FNV-1a off by one bit")
    add("bad_hash_reloc", "BadHash.mod", v2(flags=smod.SMOD_V2_FLAG_RELOC, trailer=reloc_table(bad_fnv=True)), "relocation FNV-1a")
    add("bad_hash_submenu", "BadHash.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(bad_fnv=True)), "submenu FNV-1a")
    add("bad_hash_v1", "BadHash.mod", v1(fnv=1), "v1 code FNV-1a")
    add("bad_magic", "Magic.mod", v2(magic=0x12345678), "wrong magic")
    add("bad_version", "Version.mod", v2(version=3), "unsupported version")
    add("zero_code", "Limits.mod", v2(code=b"", code_size=0), "code_size 0")
    add("unaligned_code", "Limits.mod", v2(code=b"\x00" * 6), "code_size not a multiple of 4")
    add("too_many_hooks", "Limits.mod", v2(hooks=[v2_hook(0x06000000 + 16 * i, 4, b"\x00" * 4, b"\x00" * 4) for i in range(9)]), "nine hooks")
    add("payload_over_1mib", "Limits.mod", big[: 68 + 40] + b"\x00" * 4, "code_size + bss_size over 1 MiB")
    # Stored as GOOD plus "pad" zero bytes, so the JSON stays small.
    add("file_over_1mib", "Big.mod", GOOD, "file over 1 MiB", pad=smod.SMOD_MAX_TOTAL_BYTES)
    add("lifecycle_even", "Limits.mod", v2(on=0x10), "ON entry not a Thumb address")
    add("lifecycle_past_code", "Limits.mod", v2(off=0x101), "OFF entry past the code")
    add("hook_patch_zero", "Limits.mod", v2(hooks=[v2_hook(0x06000000, 0, b"", b"")]), "patch size 0")
    add("hook_patch_17", "Limits.mod", v2(hooks=[v2_hook(0x06000000, 17, b"", b"")]), "patch size 17")
    add("hook_fixup_out", "Limits.mod", v2(hooks=[v2_hook(0x06000000, 8, b"\x00" * 8, b"\x00" * 8, fixup=5)]), "fixup + 4 past the patch")
    add("submenu_and_action", "Flags.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU | smod.SMOD_V2_FLAG_ACTION, trailer=submenu_table()), "submenu and action together")
    add("submenu_magic", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(magic=0)), "submenu magic")
    add("submenu_items_zero", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(items=0)), "no submenu item")
    add("submenu_items_nine", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(items=9)), "nine submenu items")
    add("submenu_cfg_past_bss", "Menu.mod", v2(bss=2, flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(bss_cfg_off=1)), "config slice past bss")
    add("submenu_callback_even", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(cfg_call_off=0x10)), "callback not Thumb")
    add("submenu_options", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(opt_count=1)), "one option")
    add("submenu_default", "Menu.mod", v2(flags=smod.SMOD_V2_FLAG_SUBMENU, trailer=submenu_table(default_val=3)), "default past the options")
    add("reloc_magic", "Reloc.mod", v2(flags=smod.SMOD_V2_FLAG_RELOC, trailer=reloc_table(magic=0)), "relocation magic")
    add("reloc_limits", "Reloc.mod", v2(flags=smod.SMOD_V2_FLAG_RELOC, trailer=reloc_table(nlib=9)), "nine libraries")
    add("v1_limits", "Legacy.mod", v1(code=b"\x00" * 6), "v1 code_size not a multiple of 4")
    add("name_path", "../evil.mod", GOOD, "path in the name")
    add("name_slash", "dir/x.mod", GOOD, "slash in the name")
    add("name_backslash", "dir\\x.mod", GOOD, "backslash in the name")
    add("name_too_long", "A" + "b" * 43 + ".mod", GOOD, "48 characters")
    add("name_upper_ext", "Foo.MOD", GOOD, "extension must be .mod in lower case")
    add("name_dot_start", ".hidden.mod", GOOD, "must start with a letter or digit")
    add("name_space", "My Mod.mod", GOOD, "space in the name")
    add("name_quote", "it's.mod", GOOD, "quote in the name (Python repr)")
    add("name_unicode", "Café.mod", GOOD, "non-ASCII letter")
    add("name_empty", "", GOOD, "empty name")
    add("name_no_ext", "WiFiSync", GOOD, "no extension")
    # Python's "$" matches before a final newline: the Mac accepts this name, the phone does not.
    add("name_trailing_newline", "Trail.mod\n", GOOD, "newline at the end of the name")
    return c


def mac_verdict(filename: str, data: bytes) -> dict[str, object]:
    """The Mac's "+ Add Custom .mod": import_custom_mod_bytes() into a scratch folder."""
    with tempfile.TemporaryDirectory() as tmp:
        try:
            entry = catalog.import_custom_mod_bytes(filename, data, Path(tmp))
        except smod.SmodError as exc:
            return {"ok": False, "error": str(exc)}
    return {
        "ok": True,
        "info": entry["smod"],
        "entry": {k: entry[k] for k in ("id", "title", "filename", "summary", "details", "status", "target_note")},
    }


def smod_vectors() -> dict[str, object]:
    cases = []
    for case, filename, data, note, pad in _cases():
        full = data + b"\x00" * pad
        cases.append(
            {
                "case": case,
                "note": note,
                "filename": filename,
                "size": len(full),
                "sha256": hashlib.sha256(full).hexdigest(),
                "data": base64.b64encode(data).decode("ascii"),
                "pad": pad,
                "mac": mac_verdict(filename, full),
            }
        )
    return {
        "generator": "apps/android/bionz_look_lab/tool/gen_mod_vectors.py",
        "source": "src/a6400/mod_manager/smod.py, catalog.import_custom_mod_bytes()",
        "builtin_filenames": sorted(catalog.BUILTIN_MOD_FILENAMES),
        "cases": cases,
    }


# --- plan_install cases -------------------------------------------------------------


def phone_catalog(
    custom: list[tuple[str, bytes]] = (),
    target_id: str = "ilce_6400",
    build: str | None = fetch_mods.BUILD_8257,
) -> dict[str, object]:
    """The phone's catalog for one target and build in build_catalog()'s shape: pinned mods, then custom ones."""
    manifest = fetch_mods.build_manifest()
    mods = []
    for m in fetch_mods.catalog_view(manifest, target_id, build):
        mods.append(
            {
                "id": m["id"],
                "title": m["title"],
                "filename": m["filename"],
                "exclusive_group": m["exclusive_group"],
                "requires_ack": m["requires_ack"],
                "warning": m["warning"],
                "available": m["available"],
                "unavailable_reason": m["reason"],
                "path": f"mods/{m['asset']}" if m["available"] else None,
                "smod": {"sha256": m["sha256"]} if m["available"] else None,
            }
        )
    with tempfile.TemporaryDirectory() as tmp:
        for filename, data in custom:
            entry = catalog.import_custom_mod_bytes(filename, data, Path(tmp))
            mods.append(
                {
                    k: entry[k]
                    for k in ("id", "title", "filename", "exclusive_group", "requires_ack", "warning", "available", "unavailable_reason")
                }
                | {"path": f"custom_mods/{filename}", "smod": {"sha256": entry["smod"]["sha256"]}}
            )
    return {
        "target_id": target_id,
        "max_active_runtime_mods": catalog.MAX_ACTIVE_RUNTIME_MODS,
        "runtime_mods": mods,
        "pmca_tweaks": [],
    }


def camera(staged: list[dict[str, object]] = (), **over: object) -> dict[str, object]:
    base = {
        "connected": True,
        "state": "debugger_ready",
        "model_name": "ILCE-6400",
        "firmware_version": "2.00",
        "debugger_active": True,
        "mlv2_hook_state": "unknown",
        "staged_mods": [{"filename": s["filename"], "remote_path": f"/tmp_bt/mods/{s['filename']}", **s} for s in staged],
    }
    base.update(over)
    return base


MLV2 = {"available": True, "target_id": "ilce_6400", "error": None}
MTF_SHA = fetch_mods.PINS[("ilce_6400", fetch_mods.BUILD_8257)]["menu_touch_full"]["sha256"]
ARRI_SHA = fetch_mods.ARRIVEDERCI_V5["sha256"]
# The ILCE-6400A has no published Mod Loader v2: the phone's loader status says why.
MLV2_6400A = {"available": False, "target_id": "ilce_6400a", "error": fetch_mods.TARGETS[1]["loader_reason"]}


def _catalogs() -> dict[str, dict[str, object]]:
    cat = phone_catalog()
    return {
        "phone": cat,
        "phone_with_custom": phone_catalog([("WiFiSyncTest.mod", GOOD), ("LegacyV1.mod", v1())]),
        "phone_max_2": dict(cat, max_active_runtime_mods=2),
        "phone_8260": phone_catalog(build=fetch_mods.BUILD_8260),
        "phone_unknown_build": phone_catalog(build=None),
        "phone_6400a": phone_catalog(target_id="ilce_6400a", build=""),
    }


def _plan_cases() -> list[tuple[str, dict, str, dict, dict]]:
    cat, cat_custom, small = "phone", "phone_with_custom", "phone_max_2"
    sel = lambda *ids: {"runtime_mods": {i: True for i in ids}}  # noqa: E731
    return [
        ("fresh_touch_only", sel("menu_touch_full"), cat, camera(), MLV2),
        ("fresh_three_mods", sel("menu_touch_full", "arrivederci", "open_gate_sensor"), cat, camera(), MLV2),
        ("off_entries_ignored", {"runtime_mods": {"menu_touch_full": True, "arrivederci": False}}, cat, camera(), MLV2),
        ("keep_same_sha", sel("menu_touch_full", "arrivederci"), cat, camera([{"filename": "MenuTouchFull.mod", "sha256": MTF_SHA}]), MLV2),
        ("update_other_sha", sel("menu_touch_full"), cat, camera([{"filename": "MenuTouchFull.mod", "sha256": "0" * 64}]), MLV2),
        ("update_sha_unknown", sel("arrivederci"), cat, camera([{"filename": "Arrivederci.mod"}]), MLV2),
        ("remove_unselected_managed", sel("arrivederci"), cat, camera([{"filename": "MenuTouchFull.mod", "sha256": MTF_SHA}, {"filename": "Arrivederci.mod", "sha256": ARRI_SHA}]), MLV2),
        ("unmanaged_staged_left", sel("menu_touch_full"), cat, camera([{"filename": "Foreign.mod", "sha256": "1" * 64}]), MLV2),
        ("staged_case_insensitive", sel("menu_touch_full"), cat, camera([{"filename": "menutouchfull.MOD", "sha256": MTF_SHA}]), MLV2),
        ("nothing_selected_removes", {"runtime_mods": {}}, cat, camera([{"filename": "OpenGate32.mod", "sha256": "2" * 64}]), MLV2),
        ("loader_running_no_change", sel("menu_touch_full"), cat, camera([{"filename": "MenuTouchFull.mod", "sha256": MTF_SHA}], mlv2_hook_state="v2"), MLV2),
        ("exclusive_open_gate", sel("open_gate_sensor", "open_gate_32"), cat, camera(), MLV2),
        ("unavailable_selected", sel("menu_touch_full", "rear_lcd_60fps", "mods_tab_look"), cat, camera(), MLV2),
        ("unknown_id", sel("menu_touch_full", "custom:Nope.mod"), cat, camera(), MLV2),
        ("too_many", sel("menu_touch_full", "arrivederci", "open_gate_32"), small, camera(), MLV2),
        ("warnings_need_confirmation", sel("arrivederci", "open_gate_32"), cat, camera(), MLV2),
        ("custom_mods", sel("menu_touch_full", "custom:WiFiSyncTest.mod", "custom:LegacyV1.mod"), cat_custom, camera(), MLV2),
        ("custom_staged_update_and_remove", sel("custom:WiFiSyncTest.mod"), cat_custom, camera([{"filename": "WiFiSyncTest.mod", "sha256": "3" * 64}, {"filename": "LegacyV1.mod", "sha256": "4" * 64}]), MLV2),
        ("no_debugger", sel("menu_touch_full"), cat, camera(state="msc_verified", debugger_active=False, mlv2_hook_state="none"), MLV2),
        ("not_connected", sel("menu_touch_full"), cat, camera(connected=False, state="offline", debugger_active=False), MLV2),
        ("other_model", sel("menu_touch_full"), cat, camera(model_name="ILCE-6400A", firmware_version="1.01"), MLV2),
        ("unqualified_model", sel("menu_touch_full"), cat, camera(model_name="ZV-E10", firmware_version="2.00"), MLV2),
        ("unknown_model", sel("menu_touch_full"), cat, camera(model_name="ILCE-6100", firmware_version="1.00"), MLV2),
        ("blocked_state", sel("menu_touch_full"), cat, camera(state="msc_blocked", detail="Blocked for test."), MLV2),
        ("unsupported_state", sel("menu_touch_full"), cat, camera(state="msc_unsupported", model_name="ILCE-6100"), MLV2),
        ("no_loader_files", sel("menu_touch_full"), cat, camera(), {"available": False, "target_id": None, "error": None}),
        ("loader_error_text", sel("menu_touch_full"), cat, camera(), {"available": False, "error": "core.bin SHA-256 does not match build.json"}),
        ("loader_other_target", sel("menu_touch_full"), cat, camera(), {"available": True, "target_id": "ilce_6400a"}),
        # Build 8.2.6.0 read from the camera: its own files, RearLcd60fps included.
        ("build_8260_files", sel("menu_touch_full", "rear_lcd_60fps", "open_gate_32"), "phone_8260", camera(), MLV2),
        # An unknown build: no file made for one build (controller ruling).
        ("unknown_build_no_build_file", sel("menu_touch_full", "open_gate_32"), "phone_unknown_build", camera(), MLV2),
        ("unknown_build_nothing_selected", {"runtime_mods": {}}, "phone_unknown_build", camera(), MLV2),
        # The ILCE-6400A: its catalog, no Mod Loader v2, its firmware not read.
        ("a6400a_no_loader", sel("menu_touch_full"), "phone_6400a",
         camera(model_name="ILCE-6400A", firmware_version=""), MLV2_6400A),
    ]


PLAN_KEYS = (
    "has_changes",
    "blocking_errors",
    "warnings",
    "requires_confirmation",
    "confirmation_items",
    "needs_debugger_bootstrap",
    "needs_runtime_sync",
    "mods_to_add",
    "mods_to_update",
    "mods_to_keep",
    "mods_to_remove",
    "camera_model",
    "camera_state",
)


def plan_vectors() -> dict[str, object]:
    sys.path.insert(0, str(REPO_ROOT))
    try:
        from src.a6400.mod_manager.camera_service import CameraService  # noqa: PLC0415
    except ImportError as exc:
        raise SystemExit(f"plan_install needs the Mod Manager's environment ({exc}); run with .venv-gui/bin/python")
    catalogs = _catalogs()
    cases = []
    with tempfile.TemporaryDirectory() as tmp:
        service = CameraService(root=REPO_ROOT, data_dir=Path(tmp), transport=object())
        for case, selection, cat, cam, mlv2 in _plan_cases():
            plan = service.plan_install(selection, catalogs[cat], cam, mlv2)
            cases.append(
                {
                    "case": case,
                    "selection": selection,
                    "catalog": cat,
                    "camera": cam,
                    "mlv2_status": mlv2,
                    "mac_plan": {k: plan[k] for k in PLAN_KEYS},
                }
            )
    return {
        "generator": "apps/android/bionz_look_lab/tool/gen_mod_vectors.py",
        "source": "src/a6400/mod_manager/camera_service.py CameraService.plan_install()",
        "catalogs": catalogs,
        "cases": cases,
    }


def render(data: dict[str, object]) -> str:
    return json.dumps(data, indent=1, ensure_ascii=False) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when the committed vectors are stale")
    args = parser.parse_args()
    outputs = {
        OUT_DIR / "smod_vectors.json": render(smod_vectors()),
        OUT_DIR / "plan_vectors.json": render(plan_vectors()),
    }
    stale = False
    for path, text in outputs.items():
        rel = path.relative_to(REPO_ROOT)
        if args.check:
            current = path.read_text(encoding="utf-8") if path.is_file() else ""
            if current != text:
                print(f"{rel} is out of date; run {Path(__file__).name}.")
                stale = True
            else:
                print(f"{rel} is up to date.")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
            print(f"Wrote {rel}")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
