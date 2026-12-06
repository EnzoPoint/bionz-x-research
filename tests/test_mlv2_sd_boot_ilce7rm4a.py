"""ILCE-7RM4A 1.13 SD companion (E0828): worker, preload hook gate, build and package wiring.

The worker (tools/native_camera/mlv2/sd_boot_ilce7rm4a.sh) is the ILCE-7M3 one with this body's
markers, so it gets the same fail-closed checks as tests/test_mlv2_sd_boot_ilce7m3.py. The hook
must start it for /usr/bin/im.elf on this target, and the packager must pin this worker and ship
the build's guard, core and demo mods.
"""

import hashlib
import io
import re
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

from project_paths import PROJECT_ROOT

from tests import test_mlv2_sd_boot_ilce7m3 as ilce7m3

MLV2 = PROJECT_ROOT / 'tools/native_camera/mlv2'
WORKER = MLV2 / 'sd_boot_ilce7rm4a.sh'


class SdBootIlce7rm4aWorkerTests(ilce7m3.SdBootIlce7m3WorkerTests):
    """Every ILCE-7M3 worker check, on the ILCE-7RM4A worker with its own markers."""

    def setUp(self):
        text = WORKER.read_text(encoding='ascii')
        # Map this body's markers back so the inherited assertions apply unchanged.
        self.text = text.replace('A7RM4A_SD_', 'A7M3_SD_')
        self.code = '\n'.join(line for line in self.text.splitlines() if not line.lstrip().startswith('#'))
        self.own = text

    @unittest.skipUnless(shutil.which('sh'), 'no POSIX sh on this host')
    def test_posix_syntax(self):
        subprocess.run(['sh', '-n', str(WORKER)], check=True)

    def test_markers_name_this_body(self):
        self.assertNotIn('A7M3_', self.own)
        for marker in ('A7RM4A_SD_WORKER_START', 'A7RM4A_SD_READY', 'A7RM4A_SD_INSTALLED',
                       'A7RM4A_SD_PACKAGE_UNAVAILABLE', 'A7RM4A_SD_REACTIVATED', 'A7RM4A_SD_GUARD_REFUSED'):
            self.assertIn(marker, self.own)

    def test_logic_equals_the_ilce7m3_worker(self):
        def body(text):
            code = [line for line in text.splitlines() if not line.lstrip().startswith('#')]
            return '\n'.join(code)
        other = (MLV2 / 'sd_boot_ilce7m3.sh').read_text(encoding='ascii')
        self.assertEqual(body(self.text), body(other))


class SdBootIlce7rm4aWiringTests(unittest.TestCase):
    def test_hook_matches_im_elf_on_this_target(self):
        hook = (MLV2 / 'sd_boot_hook.c').read_text(encoding='ascii')
        self.assertIn('#if defined(MLV2_TARGET_ILCE6400A) || defined(MLV2_TARGET_A6100) || '
                      'defined(MLV2_TARGET_ILCE7RM4A)', hook)
        self.assertIn('#define TARGET_IM       "/usr/bin/im.elf"', hook)

    def test_build_makes_the_companion_and_packages_after_the_demo_mods(self):
        build = (MLV2 / 'build_wsl.sh').read_text(encoding='ascii')
        gate = next(line for line in build.splitlines() if 'CI_SKIP_SYSROOT' in line)
        self.assertIn('"$TARGET" != "ilce_7rm3a"', gate)
        self.assertNotIn('ilce_7rm4a', gate)
        self.assertIn('"$TARGET" == "ilce_7rm4a" ||', build)
        package = build.index('python3 -m tools.research.package_mlv2_sd --build "$OUT" --target ilce_7rm4a')
        self.assertLess(build.index('--out "$OUT/HelloOptions.mod"'), package)

    def test_package_pins_this_worker_and_ships_the_demo_mods(self):
        from tools.research.package_mlv2_sd import build_mlv2_sd_package
        with tempfile.TemporaryDirectory() as tmp:
            build = Path(tmp)
            files = {'mlv2_guard_arm': b'GUARD', 'mlv2.req': b'REQ', 'core.bin': b'CORE',
                     'HelloA7M3.mod': b'M1', 'HelloAction.mod': b'M2', 'HelloOptions.mod': b'M3'}
            for name, data in files.items():
                (build / name).write_bytes(data)
            res = build_mlv2_sd_package(build, target='ilce_7rm4a')
            self.assertEqual(res['members'], ['guard', 'mlv2.req', 'core.bin', 'HelloA7M3.mod',
                                              'HelloAction.mod', 'HelloOptions.mod'])
            payload = (build / 'card/MLV2.TAR').read_bytes()
            with tarfile.open(fileobj=io.BytesIO(payload)) as card:
                self.assertEqual(card.extractfile('guard').read(), b'GUARD')
            script = (build / 'companion/mlv2_sd_boot.sh').read_text(encoding='ascii')
            self.assertEqual(script.splitlines()[1], f'set -- {hashlib.sha256(payload).hexdigest()}')
            self.assertIn('A7RM4A_SD_INSTALLED', script)
            self.assertTrue(re.search(r'^# ILCE-7RM4A 1\.13 SD worker', script, re.M))

    def test_package_supports_ilce_7c_ilce_7c_203_and_ilce_7m3(self):
        from tools.research.package_mlv2_sd import build_mlv2_sd_package
        for target, expect_mod, forbid_mod, marker in (
            ('a7c', 'FocusBracket.mod', 'Arrivederci.mod', 'MLV2_SD_INSTALLED'),
            ('a7c_203', 'MenuTouchFull.mod', 'Arrivederci.mod', 'MLV2_SD_INSTALLED'),
            ('ilce_7m3', 'MenuTouchFull.mod', 'Arrivederci.mod', 'A7M3_SD_INSTALLED'),
        ):
            with tempfile.TemporaryDirectory() as tmp:
                build = Path(tmp)
                for name, data in (('mlv2_guard_arm', b'G'), ('mlv2.req', b'R'), ('core.bin', b'C')):
                    (build / name).write_bytes(data)
                res = build_mlv2_sd_package(build, target=target)
                self.assertIn(expect_mod, res['members'], target)
                self.assertNotIn(forbid_mod, res['members'], target)
                script = (build / 'companion/mlv2_sd_boot.sh').read_text(encoding='ascii')
                self.assertIn(marker, script, target)
                res_inc = build_mlv2_sd_package(build, target=target, include_arrivederci=True)
                if target in ('a7c_203', 'ilce_7m3'):
                    self.assertIn('Arrivederci.mod', res_inc['members'], target)


if __name__ == '__main__':
    unittest.main()
