# E0832 — ILCE-7M3 Ver. 4.04 macOS Builds, Unicorn/CI Verification, and Mod Manager Integration

- **Date:** 2026-12-06
- **Target:** `ILCE-7M3` (a7 III), Firmware `4.04` (`CXD90045`, Cortex-A5, `-mfpu=vfpv3-d16`, zero NEON inside `im.elf`)
- **Related records:** [E0789](0789-ilce-7m3-host-usb-identity-and-pmbp-lun.md), [E0807](0807-ilce-7m3-mod-loader-v2-port-loads-smod-from-sd-in-qemu.md), [E0808](0808-ilce-7m3-volatile-ram-launcher-libjiritsu-404-and-hooked-smod-in-qemu.md), [E0811](0811-ilce-7m3-jiritsu-ram-route-and-read-only-partition-capture-on-the-camera.md), [E0830](0830-ilce-7m3-404-qemu-bringup-and-film-post-wiring.md)

## 1. Objective

Bring `ILCE-7M3` (FW `4.04`) to the same Workstream B (macOS ARMv7 build parity, Unicorn/CI verification) and Workstream D (ready-to-load `mods/ilce_7m3/*.mod` builds and full Mod Manager integration) bar established for `ILCE-7C` FW `2.03` in [E0831](0831-ilce-7c-203-mlv2-unicorn-mtf-and-mod-manager.md), while strictly preserving the `-mfpu=vfpv3-d16` / zero-NEON constraint (`E0656`/`E0807`) and keeping `mods/ilce_7m3/manifest.json` untouched.

## 2. Workstream B — macOS Builds, Zero-NEON Checks, and CI Wiring

1. **`mlv2` (`tools/native_camera/mlv2/build_macos.sh`):**
   - Added `--target ilce_7m3` (`-DMLV2_TARGET_ILCE7M3=1 -mfpu=vfpv3-d16`), relocated shim linker script (`0x05663800u` / `0x155f6000u`), `HelloA7M3.mod` / `HelloAction.mod` / `HelloOptions.mod` builds, and `llvm-objdump` zero-NEON verification across `shim.elf`, `core.elf`, and `hello_mod.elf`.
   - Command: `bash tools/native_camera/mlv2/build_macos.sh artifacts/tests/mlv2-a7m3-verify --target ilce_7m3 --with-tests`
   - Observed: exit `0`; `shim.bin` `1364 B` (cap `2048`, SHA-256 `2ccbe91608e3662afcea0b9bcc55c6cc2ea370c268737e32190de1005506cf82`), `core.bin` `18796 B` (`18816 B` file, SHA-256 `89c3e969e8c0044baa0a57e7fce9eee5062ec7cde69b4f91a05da001fc72e5d9`); `0` NEON instructions.
2. **`MenuTouchFull` (`mods/menu_touch_full/build_mtf_v2_macos.sh`):**
   - Added `--target ilce_7m3` (`-DTARGET_ILCE7M3=1 -mfpu=vfpv3-d16`, `HOOK_REL=0x068a6dd8`, `HOOK_PRS=0x068a6ee4`, `reference_layout_ilce7m3.txt`) and `llvm-objdump` zero-NEON verification on `mtf.elf`.
   - Command: `bash mods/menu_touch_full/build_mtf_v2_macos.sh artifacts/tests/mtf-a7m3-verify --target ilce_7m3`
   - Unicorn verification: `./venv/bin/python mods/menu_touch_full/test_mtf_v2_unicorn.py artifacts/tests/mtf-a7m3-verify` -> `ALL MTF v2 CHECKS PASSED` (at both `0x40000000` and `0x48123000`, including `.live_touch_cb` ribbon and Touch-AF suppression checks).
3. **`RearLcd60fps`, `ModsTabLook`, and `Arrivederci` macOS build scripts:**
   - Created `mods/rear_lcd_60fps/build_v2_macos.sh`, `mods/mods_tab_look/build_mtl_v2_macos.sh`, and `mods/arri_isp/arrivederci/build_v3_macos.sh` (all enforcing `-mfpu=vfpv3-d16` / zero-NEON `llvm-objdump` checks for `ilce_7m3`).
   - Fixed a source-directory `#include "arrivederci_data.h"` precedence bug in both `mods/arri_isp/arrivederci/build_v3_macos.sh` and `mods/arri_isp/arrivederci/build_v3_wsl.sh` by copying `arrivederci.c` into `$OUT/` so `make_data.py --from-v5-mod --u16-gamma --no-sabin --no-refadr` outputs are always included instead of the tracked `mods/arri_isp/arrivederci/arrivederci_data.h`.
   - `test_mod_v2_unicorn_ilce7m3.py`: ran `./venv/bin/python mods/rear_lcd_60fps/test_mod_v2_unicorn_ilce7m3.py artifacts/tests/rear-lcd-a7m3-verify/RearLcd60fps.mod`; exited `0` with `SKIP: .../libbackup.so not present (private 4.04 input)` because private FW `4.04` binaries are not staged on this macOS host.
4. **CI wiring (`.github/workflows/ci.yml`):**
   - Added `ilce_7m3` `MenuTouchFull` build + `test_mtf_v2_unicorn.py`, `RearLcd60fps`, `ModsTabLook`, and `Arrivederci` builds to the `Native Probes (ARMv7)` job.

## 3. Workstream D — Built `mods/ilce_7m3/*.mod` and Mod Manager Integration

Built with `llvm@22` `clang` (`--target=thumbv7-linux-gnueabi -mthumb -mcpu=cortex-a5 -mfpu=vfpv3-d16 -mfloat-abi=softfp`) + `ld.lld` and verified with `parse_smod` (`mods/ilce_7m3/manifest.json` from the GCC release pack remains untouched and records the GCC release digests):

| Mod file | Bytes | SHA-256 (macOS `llvm@22`) | SMOD v2 / Flags / Hooks / BSS |
| :--- | ---: | :--- | :--- |
| `mods/ilce_7m3/MenuTouchFull.mod` | 4072 | `e20e268fe7da36ffddb1fa154a78fc2ed8c639d314c03ab316359430123d5255` | v2, flags `4`, 2 hooks, bss `632` |
| `mods/ilce_7m3/ModsTabLook.mod` | 1992 | `070f3b28d1e0a497b098f869d2147d21ffd0060fe0fe3b325b6634e177652ae3` | v2, flags `12`, 1 hook, bss `0` |
| `mods/ilce_7m3/Arrivederci.mod` | 1156 | `204a2058a416a0dee05d05d81a5f9f1cefde7cb47102aa56f7632b37f0bac9d1` | v2, flags `0`, 0 hooks, bss `0` |
| `mods/ilce_7m3/RearLcd60fps.mod` | 948 | `a0d40d915073a1396336aa30555480b9f1d19bbe724837757206d0a66d6b34fb` | v2, flags `4`, 1 hook, bss `36` |
| `mods/ilce_7m3/HelloA7M3.mod` | 552 | `16bd1e96a1340e968e3f531f177d4daf882c480d09e94e3798e94eca99db8284` | v2, flags `0`, 0 hooks, bss `0` |

Integrated `ilce_7m3` across Mod Manager:
- `src/a6400/targets/usb_debugger_compat.py`: registered `"ilce_7m3"` (`ILCE-7M3`, FW `4.04`, `qualification="reference"`, `bootstrap_mode="jiritsu_ram_only"`, `E0789` `usb_extcmd.ko` / `libusbcmd.so` digests, `a7m3`/`a7iii` aliases).
- `src/a6400/mod_manager/tools_bundle.py`: added `"ilce_7m3"` to `SUPPORTED_MLV2_TARGETS`, aliases, cave range checks, and bundled search paths.
- `src/a6400/mod_manager/camera_service.py`: added `"ilce_7m3"` `TARGET_MLV2_LAYOUTS` (`0x155E6000` + `0x5828CA`/`0x582A20`/`0x582FD0`) and `default_model`.
- `src/a6400/mod_manager/catalog.py`: added `"ilce_7m3"` to `SUPPORTED_CATALOG_TARGETS` and `BUILTIN_RUNTIME_MODS_ILCE7M3` (all 5 built mods).
- `tools/mod_manager_ui/{index.html,app.js}`: added `ILCE-7M3 (FW 4.04)` target selector and missing-MLv2 hint.
- `tests/test_usb_debugger_compat.py` & `tests/test_mod_manager.py`: added `ilce_7m3` registry, catalog, MLv2 build validation, and `CameraService` detection tests.

## 4. Verification & Remaining Boundaries

- `./venv/bin/python -m unittest tests.test_mod_manager tests.test_usb_debugger_compat tests.test_mlv2_target_wiring -q`: `59` tests OK (`1` skipped: local FW 2.03 pull fixture).
- `./venv/bin/python mods/menu_touch_full/test_mtf_v2_unicorn.py artifacts/tests/mtf-a7m3-verify`: `ALL MTF v2 CHECKS PASSED`.
- `./venv/bin/python mods/rear_lcd_60fps/test_mod_v2_unicorn_ilce7m3.py artifacts/tests/rear-lcd-a7m3-verify/RearLcd60fps.mod`: `SKIP` (private 4.04 `libbackup.so` absent on macOS host).
- **Remaining boundaries:** `test_mlv2_ilce7m3_unicorn.py` and `test_mod_v2_unicorn_ilce7m3.py` require private FW `4.04` binaries on the host; universal `FilmSimulations.mod` / `FilmPost.mod` catalog entries remain gated on `u16` EC patching in Workstream C ([E0830](0830-ilce-7m3-404-qemu-bringup-and-film-post-wiring.md)).
