# E0838 — `SilentShutterUnlock.mod` Port to Retail `ILCE-6400` 2.00 (`8.2.5.7`)

- **Date:** 2026-12-06
- **Scope:** Port `SilentShutterUnlock` (`SMOD v2`) from captured `ILCE-6400` (`8.2.6.0`) to retail `ILCE-6400` 2.00 (`8.2.5.7`), add macOS LLVM/LLD build parity, parameterize the Unicorn verification harness for multi-target + CI synthetic fallback, and wire into CI and Mod Manager.

## Inputs and Verified Firmware Sites

- `ILCE-6400` 2.00 (`8.2.5.7`) `libObj.so` (`sha256: 60ffd2b0f31f4bc1...`):
  - `ExcMgr` master exclusion evaluator hook: `+0x00c70920` (ref VA `0x06988920`, resume VA `0x0698892d`, exact 12-byte Thumb-2 prologue `2de9f04104464cf2b60000af`, `+0x80` relative to `8.2.6.0`).
  - Strobe-OFF gate: `+0x00abce76` (ref VA `0x067d4e76`, exact 20-byte context `40f25143984203d042f2e633984206d12046ab21`, `+0x80` relative to `8.2.6.0`).
- `ILCE-6400` 2.00 (`8.2.5.7`) `libSysDef.so` (`sha256: 4b132f759fd427872de01f25fdc6d4d3d02b3dd294d143436627f32e7c93a6f7`, `scm_version = " 0.21 "`):
  - `_ZN6DefInh9sm_refTblE`: vaddr `+0x000208b8` (file offset `0x188b8`, ref VA `0x056918b8`, `1,401,600 B`, `2190 * 160 * 4`), identical layout to `8.2.6.0`. All 461 target bits (`381` Silent Shooting `FactorId` bits + `80` Auto/SCN/Panorama mode bits) and all 17 sentinel bits are present and set.
- `ILCE-7C` FW 2.03 (`a7c_203`) note: `libObj.so` (`a05b335ef505cc83...`) has `ExcMgr` at `+0x00c8bd80` (`movw r0, #0xc03a`) and strobe gate at `+0x00b4de34`, but `a7c_203` `libSysDef.so` is not yet extracted and its `DefInh` tables are unverified, so `a7c_203` is intentionally excluded from this change.

## Build & Artifacts

- Added `mods/silent_shutter_unlock/build_v2_macos.sh` and parameterized `mods/silent_shutter_unlock/build_v2_wsl.sh` and `mods/silent_shutter_unlock/silent_shutter_unlock_trampoline.S` (`--target ilce_6400|ilce_6400_8257`).
- Linked `silent_tramp.o` before `silent.o` so `pack_mod_v2` emits all 3 `RLC1` word relocations across `libObj.so` (`0x0698892d`, `0x067d4e76`) and `libSysDef.so` (`0x056918b8`).
- Packaged `mods/ilce_6400_8257/SilentShutterUnlock.mod` (`2,092 B`, `sha256: f7be17059c3e6cc0cacd7a13393d2fec9d0fd19113c8073e269ba486fcc61fd3`).
- Wired `silent_shutter_unlock` into `src/a6400/mod_manager/catalog.py` (`BUILTIN_RUNTIME_MODS`) and `.github/workflows/ci.yml`.

## Verification

- `./venv/bin/python mods/silent_shutter_unlock/test_mod_v2_unicorn.py artifacts/tests/silent-unlock-8260 artifacts/tests/silent-unlock-8257 mods/silent_shutter_unlock mods/ilce_6400_8257` -> PASS (`24` unlocked, `4` stock-preserved, `inh_cleared=461`, byte-for-byte `DefInh::sm_refTbl` restore, `mprotect` + `__ARM_NR_cacheflush` strobe gate checks `w`/`x`/`a`/`p` on real `8.2.5.7` `libSysDef.so`).
- `SILENT_TEST_SYNTHETIC=1 ./venv/bin/python mods/silent_shutter_unlock/test_mod_v2_unicorn.py artifacts/tests/silent-unlock-8260 artifacts/tests/silent-unlock-8257` -> PASS (`inh_cleared=470`, CI synthetic fallback path).
- `./venv/bin/python -m unittest tests.test_mod_manager tests.test_repository_layout -q` -> PASS.
- `./venv/bin/python -m tools.research.knowledge_map check` and `./venv/bin/python -m tools.research.ci_check --summary` -> `6/6 PASS`.
