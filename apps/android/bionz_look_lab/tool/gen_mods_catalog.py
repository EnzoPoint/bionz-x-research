#!/usr/bin/env python3
"""Write the Mods tab catalog (assets/mods/catalog.json) from the Mod Manager catalog.

The phone app shows the same mods and PMCA tweaks as the desktop Mod Manager. This
script runs the Mod Manager's own ``build_catalog()`` for every supported target and
keeps only what the phone shows: names, descriptions, compatibility, status, warnings
and persistence (``ram_only`` or ``permanent_flash``, exactly as ``build_catalog()``
sets them). Paths, hashes and SMOD headers stay out: they describe files on one
computer, and the app never carries mod binaries.

``src/a6400/mod_manager/__init__.py`` imports the USB and ELF tooling, which the
catalog does not need. So the script loads ``catalog.py`` and ``smod.py`` from their
files, and gives ``catalog.py`` a small stand-in for ``tools_bundle`` whose path
helpers point at an empty folder: no ``.mod`` file is found there, so the output
never depends on what happens to be built on this machine. Standard library only.

Usage, from anywhere:
    python3 apps/android/bionz_look_lab/tool/gen_mods_catalog.py          # write
    python3 apps/android/bionz_look_lab/tool/gen_mods_catalog.py --check  # fail if stale
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import sys
import tempfile
import types
from pathlib import Path

APP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = APP_DIR.parents[2]
MOD_MANAGER_DIR = REPO_ROOT / "src" / "a6400" / "mod_manager"
OUTPUT = APP_DIR / "assets" / "mods" / "catalog.json"

# Fields the phone shows, in the order they are written.
RUNTIME_FIELDS = (
    "id",
    "title",
    "filename",
    "summary",
    "details",
    "status",
    "target_note",
    "persistence",
    "exclusive_group",
    "requires_ack",
    "warning",
)
TWEAK_FIELDS = ("id", "title", "summary", "details", "persistence", "requires_ack")

_PACKAGE = "_mods_catalog_source"


def _tools_bundle_stand_in() -> types.ModuleType:
    """Only the names catalog.py imports; every path comes from build_catalog's arguments."""
    stub = types.ModuleType(f"{_PACKAGE}.tools_bundle")
    stub.ARRIVEDERCI_V5_ASSET = {}
    stub.MLV2_RELEASE_TAG = ""

    def bundle_root() -> Path:
        raise RuntimeError("bundle_dir must be passed explicitly")

    def repo_root(override: Path | None = None) -> Path:
        if override is None:
            raise RuntimeError("root must be passed explicitly")
        return Path(override).resolve()

    def user_data_dir(override: Path | None = None, *, root: Path | None = None) -> Path:
        if override is None:
            raise RuntimeError("data_dir must be passed explicitly")
        path = Path(override)
        path.mkdir(parents=True, exist_ok=True)
        return path

    def find_arrivederci_v5(**_kwargs) -> None:
        # The released Arrivederci v5 binary is a file on one computer, not catalog data.
        return None

    stub.bundle_root = bundle_root
    stub.repo_root = repo_root
    stub.user_data_dir = user_data_dir
    stub.find_arrivederci_v5 = find_arrivederci_v5
    return stub


def _load_catalog_module() -> types.ModuleType:
    package = types.ModuleType(_PACKAGE)
    package.__path__ = [str(MOD_MANAGER_DIR)]
    sys.modules[_PACKAGE] = package
    sys.modules[f"{_PACKAGE}.tools_bundle"] = _tools_bundle_stand_in()
    for name in ("smod", "catalog"):
        full = f"{_PACKAGE}.{name}"
        spec = importlib.util.spec_from_file_location(full, MOD_MANAGER_DIR / f"{name}.py")
        module = importlib.util.module_from_spec(spec)
        sys.modules[full] = module
        spec.loader.exec_module(module)
    return sys.modules[f"{_PACKAGE}.catalog"]


def build_app_catalog() -> dict[str, object]:
    catalog = _load_catalog_module()
    targets = []
    with tempfile.TemporaryDirectory() as tmp:
        empty = Path(tmp)
        for target_id in catalog.SUPPORTED_CATALOG_TARGETS:
            built = catalog.build_catalog(
                root=empty / "root",
                data_dir=empty / "data",
                bundle_dir=empty / "bundle",
                target_id=target_id,
            )
            if any(not m["builtin"] for m in built["runtime_mods"]):
                raise RuntimeError("custom mods leaked into the built-in catalog")
            targets.append(
                {
                    "target_id": built["target_id"],
                    "target_model": built["target_model"],
                    "firmware_version": built["firmware_version"],
                    "max_active_runtime_mods": built["max_active_runtime_mods"],
                    "runtime_mods": [
                        {k: m[k] for k in RUNTIME_FIELDS} for m in built["runtime_mods"]
                    ],
                    "pmca_tweaks": [
                        {k: t[k] for k in TWEAK_FIELDS} for t in built["pmca_tweaks"]
                    ],
                }
            )
    # build_catalog clears default_enabled when the .mod file is missing; the
    # phone needs the catalog's own choice (the Mod Manager's "Recommended").
    specs = {
        (target_id, spec.id): spec
        for target_id, group in (
            ("ilce_6400", catalog.BUILTIN_RUNTIME_MODS),
            ("ilce_6400a", catalog.BUILTIN_RUNTIME_MODS_ILCE6400A),
        )
        for spec in group
    }
    for target in targets:
        for mod in target["runtime_mods"]:
            mod["default_enabled"] = specs[(target["target_id"], mod["id"])].default_enabled
    return {
        "source": "src/a6400/mod_manager/catalog.py",
        "generator": "apps/android/bionz_look_lab/tool/gen_mods_catalog.py",
        "targets": targets,
    }


def render() -> str:
    return json.dumps(build_app_catalog(), indent=2, ensure_ascii=False) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--check",
        action="store_true",
        help="exit 1 when the committed JSON differs from catalog.py",
    )
    args = parser.parse_args()
    text = render()
    if args.check:
        current = OUTPUT.read_text(encoding="utf-8") if OUTPUT.is_file() else ""
        if current != text:
            print(f"{OUTPUT.relative_to(REPO_ROOT)} is out of date; run {Path(__file__).name}.")
            return 1
        print(f"{OUTPUT.relative_to(REPO_ROOT)} is up to date.")
        return 0
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(text, encoding="utf-8")
    print(f"Wrote {OUTPUT.relative_to(REPO_ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
