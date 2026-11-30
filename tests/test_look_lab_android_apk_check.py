"""The release workflow's APK gate (apps/android/bionz_look_lab/tool/check_apk_contents.py).

Fake APKs (zip files) stand in for a build: the gate must refuse a private image,
an image outside assets/cameras/, an uncommitted or changed camera image, and a
missing or wrong Mod Loader v2 or catalog mod file.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "apps" / "android" / "bionz_look_lab" / "tool" / "check_apk_contents.py"
_spec = importlib.util.spec_from_file_location("check_apk_contents", TOOL)
gate = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(gate)

PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 24
CORE = b"MLCR core"
MOD = b"SMOD file"
PINS = {"core.bin": (len(CORE), hashlib.sha256(CORE).hexdigest())}
MANIFEST = {"targets": [{"mods": [{"files": [
    {"available": True, "asset": "ilce_6400-8.2.5.7/A.mod", "size": len(MOD), "sha256": hashlib.sha256(MOD).hexdigest()},
    {"available": False, "asset": None, "size": None, "sha256": None},
]}]}]}


def base_entries() -> dict[str, bytes]:
    return {
        "assets/flutter_assets/assets/local/README.md": b"readme",
        "assets/flutter_assets/assets/mods/phone_mods.json": json.dumps(MANIFEST).encode(),
        "assets/mlv2/core.bin": CORE,
        "assets/mods/ilce_6400-8.2.5.7/A.mod": MOD,
        "res/9w.png": PNG,
    }


class ApkGateTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.app = self.tmp / "app"
        (self.app / "assets" / "cameras").mkdir(parents=True)
        (self.app / "assets" / "cameras" / "a6400.png").write_bytes(PNG + b"own photo")
        git = ["git", "-C", str(self.app), "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
        subprocess.run(["git", "init", "-q", str(self.app)], check=True)
        subprocess.run(git + ["add", "."], check=True)
        subprocess.run(git + ["commit", "-q", "-m", "camera photo"], check=True)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def problems(self, entries: dict[str, bytes]) -> list[str]:
        apk = self.tmp / "app.apk"
        with zipfile.ZipFile(apk, "w") as z:
            for name, data in entries.items():
                z.writestr(name, data)
        return gate.check_apk(apk, PINS, self.app)[0]

    def test_clean_build_passes(self) -> None:
        self.assertEqual(self.problems(base_entries()), [])

    def test_private_folder_ships_only_readme_files(self) -> None:
        for name in ("a6400.png", "looks/portra_400.jpg", "notes.txt"):
            entries = base_entries() | {f"assets/flutter_assets/assets/local/{name}": b"x"}
            self.assertEqual(len(self.problems(entries)), 1, name)

    def test_image_outside_cameras_is_refused_by_name_or_bytes(self) -> None:
        for name in ("assets/flutter_assets/assets/looks/a.webp", "assets/flutter_assets/assets/mods/x.bin", "assets/a.jpg"):
            self.assertEqual(len(self.problems(base_entries() | {name: PNG})), 1, name)

    def test_camera_image_must_match_the_committed_file(self) -> None:
        name = "assets/flutter_assets/assets/cameras/a6400.png"
        self.assertEqual(self.problems(base_entries() | {name: PNG + b"own photo"}), [])
        self.assertEqual(len(self.problems(base_entries() | {name: PNG + b"other photo"})), 1)
        self.assertEqual(len(self.problems(base_entries() | {name.replace("a6400", "a6100"): PNG})), 1)

    def test_mod_loader_files_are_required_and_pinned(self) -> None:
        entries = base_entries()
        del entries["assets/mlv2/core.bin"]
        self.assertIn("Mod Loader v2 missing: assets/mlv2/core.bin", self.problems(entries))
        self.assertEqual(len(self.problems(base_entries() | {"assets/mlv2/core.bin": b"other"})), 1)

    def test_every_available_catalog_mod_is_required(self) -> None:
        entries = base_entries()
        del entries["assets/mods/ilce_6400-8.2.5.7/A.mod"]
        self.assertEqual(len(self.problems(entries)), 1)
        del entries["assets/flutter_assets/assets/mods/phone_mods.json"]
        self.assertEqual(len(self.problems(entries)), 1)


if __name__ == "__main__":
    unittest.main()
