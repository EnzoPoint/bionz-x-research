#!/usr/bin/env python3
"""Pin, fetch and list the catalog mods the phone can install on the owner's camera.

The phone installs RAM-only SMOD v2 mods on the ILCE-6400, firmware 2.00, Sony build
8.2.5.7 (the public updater's build; target ``ilce_6400_8257``). The Mod Manager's
catalog (``src/a6400/mod_manager/catalog.py``) knows one ILCE-6400 target and does not
tell 8.2.5.7 from the captured 8.2.6.0 build, whose fixed addresses differ. So this
tool keeps, for each catalog mod, the one file published for 8.2.5.7, with its source,
size and SHA-256, or the reason there is none yet:

- ``MenuTouchFull.mod``: asset of release ``mlv2-layout-build-5`` of
  ivica00/bionz-x-research, whose notes say "Arrivederci v5 and MenuTouchFull SMOD v2
  for 8.2.5.7".
- ``Arrivederci.mod`` (v5, same release): computer only for now (``COMPUTER_ONLY``):
  it can leave a colour matrix saved in Backup.bin, outside the rule that a phone
  install is RAM-only and undone by a restart.
- ``OpenGateSensor.mod`` and ``OpenGate32.mod``: ``mods/ilce_6400_8257/`` of the same
  repository at commit ``f958fd4e`` (its README: emulator only, no camera yet).
- ``RearLcd60fps.mod`` and ``ModsTabLook.mod``: nothing published for 8.2.5.7.

The repository is MIT licensed (LICENSE at its root). The binaries are never committed:
``--from DIR``, the local checkout (for the ``mods/ilce_6400_8257`` files) or
``--download`` put them in ``android/app/src/main/assets/mods/`` (git-ignored), and
every file must match its size and SHA-256 and parse as SMOD v2 with the Mac's own
``smod.py``. The phone checks size and SHA-256 again before anything is sent to the
camera. Mod Loader v2 itself comes from ``tool/fetch_mlv2_release.py``.

``assets/mods/phone_mods.json`` (committed, text only) is written from the pins below
and catalog.py; the app reads it to show what is available for this camera.

Usage:
    python3 tool/fetch_mods.py --from DIR         # copy DIR/<file>, checkout for repo files
    python3 tool/fetch_mods.py --download         # release assets and raw files at the pinned commit
    python3 tool/fetch_mods.py --clean            # remove the copied files
    python3 tool/fetch_mods.py --write-manifest   # write assets/mods/phone_mods.json
    python3 tool/fetch_mods.py --check-manifest   # fail if it is stale
    python3 tool/fetch_mods.py --list             # the table: mod, available, source, hash

Standard library only.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import types
import urllib.request

APP = Path(__file__).resolve().parents[1]
REPO_ROOT = APP.parents[2]
MOD_MANAGER_DIR = REPO_ROOT / "src" / "a6400" / "mod_manager"
DEST = APP / "android" / "app" / "src" / "main" / "assets" / "mods"
MANIFEST = APP / "assets" / "mods" / "phone_mods.json"

REPOSITORY = "ivica00/bionz-x-research"
RELEASE_TAG = "mlv2-layout-build-5"
RELEASE_URL = f"https://github.com/{REPOSITORY}/releases/download/{RELEASE_TAG}"
# Commit of ivica00/bionz-x-research main that added mods/ilce_6400_8257/ (2026-11-28).
REPO_COMMIT = "f958fd4ea2e209de7961766b2bf3f1b6cbf07c28"
RAW_URL = f"https://raw.githubusercontent.com/{REPOSITORY}/{REPO_COMMIT}"

TARGET = {
    "target_id": "ilce_6400_8257",
    # The Mod Manager's own target for this body (catalog.py has no 8.2.5.7 split).
    "catalog_target_id": "ilce_6400",
    "model": "ILCE-6400",
    "firmware_version": "2.00",
    "build": "8.2.5.7",
}


def _release(asset: str) -> dict[str, str]:
    return {
        "kind": "release",
        "repository": REPOSITORY,
        "tag": RELEASE_TAG,
        "asset": asset,
        "url": f"{RELEASE_URL}/{asset}",
    }


def _repo(path: str) -> dict[str, str]:
    return {
        "kind": "repository",
        "repository": REPOSITORY,
        "commit": REPO_COMMIT,
        "path": path,
        "url": f"{RAW_URL}/{path}",
    }


# Catalog id -> the file published for build 8.2.5.7.
PINS: dict[str, dict[str, object]] = {
    "menu_touch_full": {
        "filename": "MenuTouchFull.mod",
        "size": 3_016,
        "sha256": "6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5",
        "version": "MTF2 for 8.2.5.7, release mlv2-layout-build-5",
        "source": _release("MenuTouchFull.mod"),
    },
    "open_gate_sensor": {
        "filename": "OpenGateSensor.mod",
        "size": 6_672,
        "sha256": "ae4d498b4f628db50e9a1478136d8a1d97393ca4a2f25f8928391509fbd57ee6",
        "version": "8.2.5.7 port, emulator only, repository f958fd4e",
        "source": _repo("mods/ilce_6400_8257/OpenGateSensor.mod"),
    },
    "open_gate_32": {
        "filename": "OpenGate32.mod",
        "size": 9_780,
        "sha256": "dd06fa2671da5d7b1c4693f9d18e4b12a659aeee40b514f54a26f33b46af2de4",
        "version": "8.2.5.7 port, emulator only, repository f958fd4e",
        "source": _repo("mods/ilce_6400_8257/OpenGate32.mod"),
    },
}

# Catalog id -> why there is no file for build 8.2.5.7 yet.
NOT_FOR_THIS_BUILD: dict[str, str] = {
    "rear_lcd_60fps": (
        "No RearLcd60fps.mod is published for build 8.2.5.7: the repository's "
        "mods/rear_lcd_60fps/RearLcd60fps.mod is the captured 8.2.6.0 build."
    ),
    "mods_tab_look": (
        "No ModsTabLook.mod is published: the repository and its releases have none, "
        "for any build."
    ),
}

# Catalog id -> why the phone leaves it to the computer for now, though a file is
# published (controller ruling of 30/11; the owner can reverse it). Arrivederci v5 is
# in release mlv2-layout-build-5 (129,444 bytes, sha256 46c41981...0b64b7, the Mac's
# ARRIVEDERCI_V5_ASSET), but it can leave its colour matrix saved in Backup.bin, while
# a phone install must stay RAM-only and be undone by a restart.
ARRIVEDERCI_V5 = {
    "filename": "Arrivederci.mod",
    "size": 129_444,
    "sha256": "46c41981e7b37231a6cadb0d033f514c5b05a17ecb38c85f68d909d64a0b64b7",
    "source": _release("Arrivederci.mod"),
}
COMPUTER_ONLY: dict[str, str] = {
    "arrivederci": (
        "Computer only for now: Arrivederci can leave its colour matrix saved in the "
        "camera's settings (Backup.bin), and a phone install must be undone by a restart."
    ),
}

_PACKAGE = "_phone_mods_source"


def _load_mac_modules() -> tuple[types.ModuleType, types.ModuleType]:
    """smod.py and catalog.py from their files, as tool/gen_mods_catalog.py loads them."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    try:
        from gen_mods_catalog import _tools_bundle_stand_in  # noqa: PLC0415
    finally:
        sys.path.pop(0)
    package = types.ModuleType(_PACKAGE)
    package.__path__ = [str(MOD_MANAGER_DIR)]
    sys.modules[_PACKAGE] = package
    stand_in = _tools_bundle_stand_in()
    stand_in.__name__ = f"{_PACKAGE}.tools_bundle"
    sys.modules[f"{_PACKAGE}.tools_bundle"] = stand_in
    loaded = {}
    for name in ("smod", "catalog"):
        full = f"{_PACKAGE}.{name}"
        if full not in sys.modules:
            spec = importlib.util.spec_from_file_location(full, MOD_MANAGER_DIR / f"{name}.py")
            module = importlib.util.module_from_spec(spec)
            sys.modules[full] = module
            spec.loader.exec_module(module)
        loaded[name] = sys.modules[full]
    return loaded["smod"], loaded["catalog"]


def build_manifest() -> dict[str, object]:
    """phone_mods.json: every ILCE-6400 catalog mod, in catalog order, with its pin or reason."""
    _, catalog = _load_mac_modules()
    specs = catalog.BUILTIN_RUNTIME_MODS
    ids = [s.id for s in specs]
    unknown = (set(PINS) | set(NOT_FOR_THIS_BUILD) | set(COMPUTER_ONLY)) - set(ids)
    missing = set(ids) - set(PINS) - set(NOT_FOR_THIS_BUILD) - set(COMPUTER_ONLY)
    if unknown or missing:
        raise SystemExit(f"pins out of step with catalog.py: unknown {sorted(unknown)}, missing {sorted(missing)}")
    mods = []
    for spec in specs:
        # What plan_install() reads from a catalog entry, as catalog.py sets it.
        entry: dict[str, object] = {
            "id": spec.id,
            "filename": spec.filename,
            "title": spec.title,
            "exclusive_group": spec.exclusive_group,
            "requires_ack": spec.requires_ack,
            "warning": spec.warning,
        }
        pin = PINS.get(spec.id)
        if pin is not None:
            if pin["filename"] != spec.filename:
                raise SystemExit(f"{spec.id}: pinned {pin['filename']}, catalog says {spec.filename}")
            entry.update(
                available=True,
                size=pin["size"],
                sha256=pin["sha256"],
                smod_version=2,
                version=pin["version"],
                source=pin["source"],
                reason=None,
                catalog_reason=None,
            )
        elif spec.id in COMPUTER_ONLY:
            entry.update(
                available=False,
                computer_only=True,
                reason=COMPUTER_ONLY[spec.id],
                catalog_reason=COMPUTER_ONLY[spec.id],
            )
        else:
            entry.update(
                available=False,
                reason=NOT_FOR_THIS_BUILD[spec.id],
                # What build_catalog() says when the file is not found.
                catalog_reason=spec.unavailable_reason or f"Missing {spec.filename}",
            )
        mods.append(entry)
    return {
        "generator": "apps/android/bionz_look_lab/tool/fetch_mods.py",
        "catalog_source": "src/a6400/mod_manager/catalog.py",
        **TARGET,
        "loader_release": RELEASE_TAG,
        "asset_dir": "mods",
        "mods": mods,
    }


def render_manifest() -> str:
    return json.dumps(build_manifest(), indent=2, ensure_ascii=False) + "\n"


def check(mod_id: str, data: bytes) -> None:
    """Size, SHA-256, then the Mac's own SMOD parser: RAM-only SMOD v2 only."""
    pin = PINS[mod_id]
    actual = hashlib.sha256(data).hexdigest()
    if len(data) != pin["size"] or actual != pin["sha256"]:
        raise SystemExit(
            f"{pin['filename']}: {len(data)} bytes, sha256 {actual}; "
            f"expected {pin['size']} bytes, {pin['sha256']}"
        )
    smod, _ = _load_mac_modules()
    info = smod.parse_smod(data, filename=str(pin["filename"]))
    if info.version != 2:
        raise SystemExit(f"{pin['filename']}: SMOD v{info.version}, the phone installs SMOD v2 only")


def _read(mod_id: str, source_dir: Path | None, download: bool) -> bytes:
    pin = PINS[mod_id]
    name = str(pin["filename"])
    src = pin["source"]
    if source_dir is not None and (source_dir / name).is_file():
        return (source_dir / name).read_bytes()
    if src["kind"] == "repository" and (REPO_ROOT / src["path"]).is_file():
        return (REPO_ROOT / src["path"]).read_bytes()
    if download:
        with urllib.request.urlopen(src["url"], timeout=60) as response:
            return response.read()
    raise SystemExit(f"{name}: not found in {source_dir or 'the checkout'}; use --download or --from DIR")


def print_table() -> None:
    manifest = build_manifest()
    print(f"Target {manifest['target_id']}: {manifest['model']} FW {manifest['firmware_version']} build {manifest['build']}")
    for m in manifest["mods"]:
        if m["available"]:
            src = m["source"]
            where = f"{src['tag']}/{src['asset']}" if src["kind"] == "release" else f"{src['path']}@{src['commit'][:8]}"
            print(f"{m['filename']:20} yes  {m['size']:>7} B  {where}  {m['sha256']}")
        else:
            print(f"{m['filename']:20} no   {m['reason']}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--from", dest="source", type=Path, help="folder holding the mod files")
    group.add_argument("--download", action="store_true", help="download them (release and pinned commit)")
    group.add_argument("--clean", action="store_true", help="remove the copied files")
    group.add_argument("--write-manifest", action="store_true", help="write assets/mods/phone_mods.json")
    group.add_argument("--check-manifest", action="store_true", help="exit 1 when phone_mods.json is stale")
    group.add_argument("--list", action="store_true", help="print the catalog table")
    args = parser.parse_args()

    if args.clean:
        for mod_id in PINS:
            (DEST / str(PINS[mod_id]["filename"])).unlink(missing_ok=True)
        print(f"removed the mod files from {DEST}")
        return 0
    if args.list:
        print_table()
        return 0
    if args.write_manifest or args.check_manifest:
        text = render_manifest()
        if args.check_manifest:
            current = MANIFEST.read_text(encoding="utf-8") if MANIFEST.is_file() else ""
            if current != text:
                print(f"{MANIFEST.relative_to(REPO_ROOT)} is out of date; run {Path(__file__).name} --write-manifest.")
                return 1
            print(f"{MANIFEST.relative_to(REPO_ROOT)} is up to date.")
            return 0
        MANIFEST.parent.mkdir(parents=True, exist_ok=True)
        MANIFEST.write_text(text, encoding="utf-8")
        print(f"Wrote {MANIFEST.relative_to(REPO_ROOT)}")
        return 0

    files: dict[str, bytes] = {}
    for mod_id in PINS:
        data = _read(mod_id, args.source, args.download)
        check(mod_id, data)
        files[mod_id] = data
    DEST.mkdir(parents=True, exist_ok=True)
    for mod_id, data in files.items():
        name = str(PINS[mod_id]["filename"])
        tmp = DEST / f".{name}.tmp"
        tmp.write_bytes(data)
        tmp.replace(DEST / name)
        print(f"{name}: {len(data)} bytes, sha256 ok, SMOD v2")
    return 0


if __name__ == "__main__":
    sys.exit(main())
