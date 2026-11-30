#!/usr/bin/env python3
"""Check a built APK before it is published: no private image, every pinned mod file inside.

The release workflow (.github/workflows/release-look-lab-android.yml) runs it after
``flutter build apk --release``; it runs the same way by hand:

    python3 apps/android/bionz_look_lab/tool/check_apk_contents.py \\
        apps/android/bionz_look_lab/build/app/outputs/flutter-apk/app-release.apk

It prints every problem and exits 1 when:

- the APK holds an image (by extension or by its first bytes) anywhere except
  ``assets/flutter_assets/assets/cameras/``, where each image must be byte-identical
  to the file committed at the same path under this app (``git`` at HEAD), and
  ``res/``, the Android resources compiled from the committed
  ``android/app/src/main/res`` (AGP shortens their names, so they are listed, not
  matched);
- ``assets/flutter_assets/assets/local/`` holds anything but README files: that
  folder is for third-party photos in a private preview build (assets/local/README.md);
- a Mod Loader v2 file pinned in ``tool/fetch_mlv2_release.py`` is missing from
  ``assets/mlv2/`` or differs from its pinned size or SHA-256;
- a file that the APK's own ``assets/mods/phone_mods.json`` lists as available is
  missing from ``assets/mods/`` or differs from its size or SHA-256 there (the Mods
  tab would then say the mod is missing from this version of the app).

Standard library only.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import zipfile

APP = Path(__file__).resolve().parents[1]
FLUTTER_ASSETS = "assets/flutter_assets/"
LOCAL = FLUTTER_ASSETS + "assets/local/"
CAMERAS = FLUTTER_ASSETS + "assets/cameras/"
PHONE_MODS = FLUTTER_ASSETS + "assets/mods/phone_mods.json"
MLV2 = "assets/mlv2/"
MODS = "assets/mods/"
ANDROID_RES = "res/"

IMAGE_EXTENSIONS = {
    ".arw", ".avif", ".bmp", ".cr2", ".dng", ".gif", ".heic", ".heif", ".ico", ".jpeg",
    ".jpg", ".nef", ".png", ".raf", ".svg", ".tif", ".tiff", ".webp",
}
HEIF_BRANDS = {b"avif", b"avis", b"heic", b"heix", b"hevc", b"mif1", b"msf1"}
README = re.compile(r"README(\.[A-Za-z0-9]+)?", re.IGNORECASE)


def looks_like_image(head: bytes) -> bool:
    """PNG, JPEG, GIF, WebP, TIFF (also ARW and DNG) or HEIF/AVIF, from the first 12 bytes."""
    return (
        head.startswith(b"\x89PNG\r\n\x1a\n")
        or head.startswith(b"\xff\xd8\xff")
        or head.startswith((b"GIF87a", b"GIF89a"))
        or (head[:4] == b"RIFF" and head[8:12] == b"WEBP")
        or head.startswith((b"II*\x00", b"MM\x00*"))
        or (head[4:8] == b"ftyp" and head[8:12] in HEIF_BRANDS)
    )


def committed_blob(app_dir: Path, rel: str) -> str | None:
    """Git blob id of app_dir/rel at HEAD, or None when that path is not committed."""
    try:
        result = subprocess.run(
            ["git", "-C", str(app_dir), "rev-parse", "--verify", "--quiet", f"HEAD:./{rel}"],
            capture_output=True, text=True, check=False,
        )
    except OSError:
        return None
    return result.stdout.strip() if result.returncode == 0 else None


def git_blob_id(data: bytes) -> str:
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def check_pinned(apk: zipfile.ZipFile, names: set[str], path: str, size: int, sha256: str) -> str | None:
    if path not in names:
        return f"missing: {path}"
    data = apk.read(path)
    actual = hashlib.sha256(data).hexdigest()
    if len(data) != size or actual != sha256:
        return f"wrong file: {path} is {len(data)} bytes, sha256 {actual}; pinned {size} bytes, {sha256}"
    return None


def check_apk(apk_path: Path, mlv2_pins: dict[str, tuple[int, str]], app_dir: Path = APP) -> tuple[list[str], list[str]]:
    """(problems, notes) for one APK."""
    problems: list[str] = []
    notes: list[str] = []
    with zipfile.ZipFile(apk_path) as apk:
        entries = [i for i in apk.infolist() if not i.is_dir()]
        names = {i.filename for i in entries}

        for info in entries:
            name = info.filename
            if name.startswith(LOCAL):
                if not README.fullmatch(PurePosixPath(name).name):
                    problems.append(f"private folder: {name} (only README files may ship from assets/local/)")
                continue
            with apk.open(info) as stream:
                head = stream.read(12)
            if PurePosixPath(name).suffix.lower() not in IMAGE_EXTENSIONS and not looks_like_image(head):
                continue
            if name.startswith(ANDROID_RES):
                notes.append(f"Android resource image: {name} ({info.file_size} bytes)")
            elif name.startswith(CAMERAS):
                rel = name[len(FLUTTER_ASSETS):]
                blob = committed_blob(app_dir, rel)
                if blob is None:
                    problems.append(f"image not committed: {name} (no {rel} at HEAD)")
                elif blob != git_blob_id(apk.read(info)):
                    problems.append(f"image differs from the committed file: {name}")
                else:
                    notes.append(f"committed camera image: {name} ({info.file_size} bytes)")
            else:
                problems.append(f"image outside assets/cameras/: {name}")

        for filename, (size, sha256) in sorted(mlv2_pins.items()):
            problem = check_pinned(apk, names, MLV2 + filename, size, sha256)
            if problem:
                problems.append(f"Mod Loader v2 {problem}")

        if PHONE_MODS not in names:
            problems.append(f"missing: {PHONE_MODS}")
        else:
            manifest = json.loads(apk.read(PHONE_MODS))
            listed = 0
            for target in manifest.get("targets", []):
                for mod in target.get("mods", []):
                    for file in mod.get("files", []):
                        if not file.get("available"):
                            continue
                        listed += 1
                        problem = check_pinned(apk, names, MODS + file["asset"], file["size"], file["sha256"])
                        if problem:
                            problems.append(f"catalog mod {problem} (listed in phone_mods.json)")
            notes.append(f"phone_mods.json lists {listed} available mod files")
    return problems, notes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("apk", type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from fetch_mlv2_release import PINS  # noqa: PLC0415

    problems, notes = check_apk(args.apk, PINS)
    for note in notes:
        print(note)
    if problems:
        print(f"\n{args.apk.name}: {len(problems)} problem(s); do not publish this APK:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1
    print(f"{args.apk.name}: no private image, {len(PINS)} Mod Loader v2 files and every listed mod file present")
    return 0


if __name__ == "__main__":
    sys.exit(main())
