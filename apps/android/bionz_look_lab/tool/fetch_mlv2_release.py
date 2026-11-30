#!/usr/bin/env python3
"""Put the Mod Loader v2 release files in the APK's assets, checked by SHA-256.

The phone installs Mod Loader v2 and MenuTouchFull.mod from release
``mlv2-layout-build-5`` of ivica00/bionz-x-research (MIT licence, see LICENSE at
the repository root). The binaries are never committed: this script copies them
from a local folder, or downloads them from the release, into
``android/app/src/main/assets/mlv2/`` (git-ignored) and refuses any file whose
size or SHA-256 differs from the pins below. The same pins are in
``ReleaseArtifacts.kt`` (ReleaseBuild5), which checks them again on the phone
before anything is sent to the camera. ``core.bin``, ``mlv2.req`` and
``mlv2_guard_arm`` are the files the Mac Mod Manager pins in
``src/a6400/mod_manager/tools_bundle.py``.

Usage:
    python3 tool/fetch_mlv2_release.py --from DIR   # copy DIR/core.bin, ..., DIR/build.json
    python3 tool/fetch_mlv2_release.py --download   # from the GitHub release
    python3 tool/fetch_mlv2_release.py --clean      # remove them after a build

A build without these files still works: the Install button then says the
release files are not in this build. Standard library only.
"""
from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import shutil
import sys
import urllib.request

APP = Path(__file__).resolve().parents[1]
DEST = APP / "android" / "app" / "src" / "main" / "assets" / "mlv2"
RELEASE = "https://github.com/ivica00/bionz-x-research/releases/download/mlv2-layout-build-5"
PINS = {
    "core.bin": (11_136, "58a35fa1d13169d40a636911d2ecfb18d9d6cb95ec22ebae3509147691a2fcc2"),
    "mlv2.req": (1_136, "02dd9b7d2319674d8d4874c067b73dde0ecaf6614830215361c1ae69f91e2e10"),
    "mlv2_guard_arm": (692_700, "ff42c9a8462c403d0cd32f1dc38cec217e49e579b478493ce1ee3596fe09dc36"),
    "MenuTouchFull.mod": (3_016, "6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5"),
    # validate_mlv2_build() checks core.bin and mlv2.req against it, as on the Mac.
    "build.json": (1_036, "c33fe2868f502f18efd34cce1ad922f207e68a8d1f86dcf6110ad8b7a73b1166"),
}


def check(name: str, data: bytes) -> None:
    size, sha = PINS[name]
    actual = hashlib.sha256(data).hexdigest()
    if len(data) != size or actual != sha:
        raise SystemExit(f"{name}: {len(data)} bytes, sha256 {actual}; expected {size} bytes, {sha}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--from", dest="source", type=Path, help="folder holding the four release files")
    group.add_argument("--download", action="store_true", help="download them from the GitHub release")
    group.add_argument("--clean", action="store_true", help="remove the copied files")
    args = parser.parse_args()
    if args.clean:
        shutil.rmtree(DEST, ignore_errors=True)
        print(f"removed {DEST}")
        return 0
    files: dict[str, bytes] = {}
    for name in PINS:
        if args.source:
            data = (args.source / name).read_bytes()
        else:
            with urllib.request.urlopen(f"{RELEASE}/{name}", timeout=60) as response:
                data = response.read()
        check(name, data)
        files[name] = data
    DEST.mkdir(parents=True, exist_ok=True)
    for name, data in files.items():
        (DEST / name).write_bytes(data)
        print(f"{name}: {len(data)} bytes, sha256 ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
