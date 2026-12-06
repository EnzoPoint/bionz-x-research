# Sony a7 III (`ILCE-7M3`) — Workstream A & C Track and Tasking (FW 4.04)

## 1. Objective & Target Matrix

Bring **Sony ILCE-7M3 (a7 III)** (`CXD90045`, 4x Cortex-A5, IMX410 24 MP full-frame) to the same offline QEMU interactive/capture parity (Workstream A) and `FilmSimulations.mod` / `FilmPost.mod` ISP Studio target parity (Workstream C) completed for `ILCE-7C` FW 2.03 in [E0829](../evidence/0829-ilce-7c-203-interactive-capture-and-film-sim-target-wiring.md).

| Property | ILCE-7M3 Ver. 4.04 |
| :--- | :--- |
| **QEMU machine / body** | `sony-a7m3` (`ilce_7m3` in [sony_a6400.c](../../emulators/qemu-a6400/qemu-overlay/hw/arm/sony_a6400.c)) |
| **Kernel (`nflasha3-Image`)** | `175df4fc47ddf51c1677cb71066e76552c62cfbe0df1ea5fe752589098a06f4d` |
| **`av-cam.bin`** | `e1b0f84e8323005a34b43de6dd0083fca712d2c654f0d9716512e0a54631bbe7` |
| **`idt_cam.bin`** | Shared with ILCE-6400 / ILCE-6400A (validated in [run.sh](../../emulators/qemu-a6400/run.sh)) |
| **`mlv2` target** | `MLV2_TARGET_ILCE7M3` (`--target ilce_7m3` in [build_wsl.sh](../../tools/native_camera/mlv2/build_wsl.sh)) |
| **`mlv2` layout** | [reference_layout_ilce7m3.txt](../../tools/native_camera/mlv2/reference_layout_ilce7m3.txt) + `.bss.json` |
| **`bionz-target` profile** | [a7m3_404.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml) (`addresses_known = false` due to `u16[96]` EC) |
| **CPU / FPU rule** | Cortex-A5 (`-mfpu=vfpv3-d16`, no NEON inside `im.elf`) |

---

## 2. Baseline Already Completed

- **QEMU `sony-a7m3` & packaged inputs:**
  - `sony-a7m3` (`ilce_7m3`) is registered in [sony_a6400.c](../../emulators/qemu-a6400/qemu-overlay/hw/arm/sony_a6400.c).
  - [qemu_packaged_inputs.py](../../tools/research/qemu_packaged_inputs.py) supports `--body ilce_7m3` (`submicro-frames-powered.bin` extraction).
  - [run.sh](../../emulators/qemu-a6400/run.sh) already admits `ILCE-7M3` FW 4.04 (`e1b0f84e...` + `175df4fc...`) in the `IDT_CAM` check.
- **Mod Loader v2 (`mlv2`):**
  - `MLV2_TARGET_ILCE7M3` is wired in [build_wsl.sh](../../tools/native_camera/mlv2/build_wsl.sh), verified in QEMU ([E0807](../evidence/0807-ilce-7m3-mod-loader-v2-port-loads-smod-from-sd-in-qemu.md), [E0808](../evidence/0808-ilce-7m3-volatile-ram-launcher-libjiritsu-404-and-hooked-smod-in-qemu.md)) and against a live camera layout ([E0811](../evidence/0811-ilce-7m3-jiritsu-ram-route-and-read-only-partition-capture-on-the-camera.md)).
- **Mod portability triage:**
  - [E0826](../evidence/0826-ilce-7m3-mod-portability-triage-from-shared-avcam-tables.md) catalogs `av-cam.bin` table portability vs. `libObj.so`/`libmpr.so`/sensor-specific mods on `ILCE-7M3` FW 4.04.

---

## 3. Prerequisite — Stage Local FW 4.04 Inputs

Before running Workstream A or Workstream C on this host, stage the `ILCE-7M3` Ver. 4.04 inputs in WSL (keep firmware binaries and dumps out of Git):

1. Obtain Sony's official `ILCE-7M3` Ver. 4.04 updater (or pre-extracted `emmc.img`, `av-cam.bin` `e1b0f84e...`, `nflasha3-Image` `175df4fc...`, `nflasha3-initrd`, `setting.tar`, `idt_cam.bin`, `submicro-frames-powered.bin`, and `Backup.bin`).
2. Run `python3 -m tools.research.qemu_packaged_inputs --body ilce_7m3 ...` to stage `~/a7m3-404-inputs/`.
3. Extract `libObj.so`, `libmpr.so`, `viewUnified2.so`, `libtestcmd.so`, and `im.elf` from `nflasha15` (`emmc.img`) into `~/a7m3-404-bins/` and record their SHA-256 digests.

---

## 4. Workstream A — `sony-a7m3` QEMU Interactive, Watchdog, & Capture Bring-Up

- **A1. Add `RECIPE=ilce_7m3` and verify UI keys**
  - Add `ilce_7m3` to `case "${RECIPE:-}"` in [run.sh](../../emulators/qemu-a6400/run.sh) with `MACHINE_NAME=sony-a7m3`, `CAMERA_MODEL=ilce_7m3`, and the verified PCIe card-reader ID.
  - Boot with an MBR-partitioned FAT32 `sd0.img`, dismiss any setup wizard / Image Database dialog with `send-key` (`hold-time: 180`), and verify `MENU (m)`, navigation (`down`/`right`/`ret`), `Fn (f)`, and `Playback (p)` via `screendump(device="vph", head=0)`.
- **A2. Observer-free watchdog stability check**
  - Run `-M sony-a7m3` with default `watchdog=on` (without `watchdog=off`) past `135 s+` guest `/proc/uptime` (accounting for `-icount shift=0,sleep=on` wall-clock ratio).
  - Verify zero `cxd4115-wdt` resets and check post-wizard liveview OSD stability for any "Camera Error" dialog.
- **A3. `savevm`/`loadvm` and still/movie capture**
  - Boot with capture flags (`still-capture=on`, `fe-dmac-poll=on`, `clkrst-model=on`, `caif-capture-sync=on`, `movie-codec-hle=on`, `pl330-dma=on`, `audio-io=on`, `-global cxd90045-campig.iif1-model=on`, `-global cxd90014-sa.zma1-{startup,jpeg-fill,jpeg-decode}=on`) and `qcow2` `pcie-sd0` + `emmc` overlays.
  - Verify `savevm`/`loadvm`, inspect `sd0.qcow2` via `mdir` for DB and `.JPG`/`.ARW`/`.MP4` output from `s -> spc` and `r`, and document any remaining emulator boundaries.

---

## 5. Workstream C — `FilmSimulations.mod` & `FilmPost.mod` for `ILCE-7M3` FW 4.04

- **C1. Extract `av-cam.bin` & live LIRO ISP tables**
  - Capture two 28 MiB `-M sony-a7m3` `pmemsave` dumps (`0x035C6000`) to `~/a7m3-404-bins/liro_dump_{a,b}.bin`.
  - Extract verified FW 4.04 `oril_b8`, `oril_bc`, `EC_REC28_V1`, `FC_TBL0`, `RECORD31_EC_SLOG3`, `color_mode_va`, `movie_cc_pa`, `cc_tuning_pa`, `refadr0_pa`, full-frame IMX410 `STOCK_A0/A1/B2/B8` matrices (never borrowed from `a6400` or `a7c_203`), and `movie_cc_dispatch_va` (+ 12-byte prologue).
- **C2. Extract `libObj.so` & `libmpr.so` hooks**
  - From `libObj.so` (against [reference_layout_ilce7m3.txt](../../tools/native_camera/mlv2/reference_layout_ilce7m3.txt)): `event_push_va`, `render_end_va`, `ppf_submit_va` (+ 12-byte prologues and resume VAs), `view_mgr_va`, `id_gen_get_va`, `osd_a_pa`, `osd_b_pa`, and `pa_to_va_va` (if uniquely proven; otherwise leave `0` fail-closed).
  - From `libmpr.so`: `MprIf::WriteStill` and `MprIf::EncodeStill` offsets, resume VAs, and 12-byte prologues. Disassemble `WriteStill+10` explicitly (do not assume `0x603a` vs `0x6079`), and compile with `-mfpu=vfpv3-d16` (no NEON).
  - Keep any unverified `pp_*` or `cc_out*` fields unset/`0` (fail-closed).
- **C3. Create emitter, profiles, and crate/build-script wiring**
  - Create `tools/research/emit_stock_rs_a7m3_404.py` (`--check` and `--locate --dump`) and generate `apps/isp-studio/crates/bionz-preset/src/stock_a7m3_404.rs`.
  - Create `apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml` (and a fail-closed stub if other `a7m3` FW builds are listed) and wire into `bionz-target`, `bionz-preset`, and `bionz-cli`.
  - Add `ilce_7m3` / `ilce_7m3_404` to `mods/film_sims/film_post_mod/{build_wsl.sh,build_macos.sh,film_post_trampoline.S}` and audit CPU affinity (confirm zero CPU 2-3 pinning).
- **C4. Verification & documentation**
  - Run `emit_stock_rs_a7m3_404.py --check` and `--locate --dump`, `bash -n` on modified shell scripts, `arm-linux-gnueabi-gcc -march=armv7-a -mthumb -mfpu=vfpv3-d16 -c` on `film_post_trampoline.S`, and Python tests in [test_target_profiles.py](../../tests/test_target_profiles.py) (plus `cargo test` on a host with `cargo`/`rustc` installed).
  - Record an `E08xx` evidence note, update `docs/map/sources/` + `knowledge_map build/check` + `render_research_status --write`, and pass `python -m tools.research.ci_check --summary` (`6/6 PASS`).
---

## 6. Completed in E0830 (2026-12-05)

- **Prerequisite & Baseline:** Unpacked `Update_ILCE7M3V404.exe`, staged `~/a7m3-404-inputs/` and `~/a7m3-404-bins/`, and passed `tests.test_mlv2_ilce7m3_layout` (`13/13 OK`, 0 skipped).
- **Workstream A:** Added `RECIPE=ilce_7m3` to [run.sh](../../emulators/qemu-a6400/run.sh); verified `MENU`/`down`/`right`/`ret`/`Fn`/`Playback` screendumps, `savevm`/`loadvm` + `PRIVATE/M4ROOT` DB creation, and `146.05 s` guest uptime under `watchdog=on` with `0` WDT resets (still/movie `.JPG`/`.ARW`/`.MP4` output remains open).
- **Workstream C:** Extracted FW 4.04 ISP PAs, `STOCK_A0/A1/B2/B8` from live LIRO `pmemsave` dumps, `movie_cc_dispatch_va` (`0x63D9348A`), `libObj.so`/`libmpr.so` hooks (`WriteStill` `0x07E4DD3A` `0x603a`, `EncodeStill` `0x07E4DCBC`), generated [stock_a7m3_404.rs](../../apps/isp-studio/crates/bionz-preset/src/stock_a7m3_404.rs) via [emit_stock_rs_a7m3_404.py](../../tools/research/emit_stock_rs_a7m3_404.py), wired fail-closed `a7m3_404.toml` (`u16[96]` EC boundary) into `bionz-target`/`bionz-preset`, and wired `ilce_7m3_404` into `FilmPost.mod` (`-mfpu=vfpv3-d16`). (`u16` EC patching in `film_sim_live_template.mod` and `cargo test` on a Rust host remain open.)

---

## 7. Workstreams B & D — macOS Builds, CI Wiring, and Mod Manager (`[DONE — E0832]`)

- **B1. macOS ARMv7 (`-mfpu=vfpv3-d16`, zero NEON) build parity & CI:**
  - Added `--target ilce_7m3` (with `HelloA7M3.mod` / `HelloAction.mod` / `HelloOptions.mod` and `llvm-objdump` zero-NEON checks) to [build_macos.sh](../../tools/native_camera/mlv2/build_macos.sh) and [build_mtf_v2_macos.sh](../../mods/menu_touch_full/build_mtf_v2_macos.sh).
  - Created macOS `-mfpu=vfpv3-d16` zero-NEON build scripts [build_v2_macos.sh](../../mods/rear_lcd_60fps/build_v2_macos.sh), [build_mtl_v2_macos.sh](../../mods/mods_tab_look/build_mtl_v2_macos.sh), and [build_v3_macos.sh](../../mods/arri_isp/arrivederci/build_v3_macos.sh) (plus fixed source-dir header precedence in [build_v3_wsl.sh](../../mods/arri_isp/arrivederci/build_v3_wsl.sh)).
  - Verified `MenuTouchFull.mod` in [test_mtf_v2_unicorn.py](../../mods/menu_touch_full/test_mtf_v2_unicorn.py) (`ALL MTF v2 CHECKS PASSED`) and wired `ilce_7m3` `MenuTouchFull`, `RearLcd60fps`, `ModsTabLook`, and `Arrivederci` builds into [.github/workflows/ci.yml](../../.github/workflows/ci.yml).
- **D1. Built `mods/ilce_7m3/*.mod` & Mod Manager integration:**
  - Built and verified SMOD v2 headers for [MenuTouchFull.mod](../../mods/ilce_7m3/MenuTouchFull.mod), [ModsTabLook.mod](../../mods/ilce_7m3/ModsTabLook.mod), [Arrivederci.mod](../../mods/ilce_7m3/Arrivederci.mod), [RearLcd60fps.mod](../../mods/ilce_7m3/RearLcd60fps.mod), and [HelloA7M3.mod](../../mods/ilce_7m3/HelloA7M3.mod) (preserving [manifest.json](../../mods/ilce_7m3/manifest.json)).
  - Integrated `ilce_7m3` (FW `4.04`, `jiritsu_ram_only`) across [usb_debugger_compat.py](../../src/a6400/targets/usb_debugger_compat.py), [tools_bundle.py](../../src/a6400/mod_manager/tools_bundle.py), [camera_service.py](../../src/a6400/mod_manager/camera_service.py), [catalog.py](../../src/a6400/mod_manager/catalog.py), [mod_manager_ui](../../tools/mod_manager_ui/index.html), and unit tests ([E0832](../evidence/0832-ilce-7m3-404-macos-builds-unicorn-ci-and-mod-manager.md)).
- **Completed in E0834 (2026-12-06):**
  - Passed `cargo test --workspace`, built `mods/ilce_7m3/FilmSimulations.mod` (`u16` EC), `SLog3Ext.mod`, and `BitrateBoost.mod`, verified universal `FilmPost.mod` (`ilce_7m3_404`) in Unicorn, exposed all 4 in Mod Manager `catalog.py`, and shrank `ctrl2key3.S` to `264 B` (`verify_c2k3.py` PASS) to fit `a7m3_404`'s `268 B` `CtrlCode2InputKey` budget.
- **Completed in E0835 (2026-12-06):**
  - Unicorn-verified shipped `mods/ilce_7m3/FilmSimulations.mod` (`u16` EC + movie), wired `a7m3_404` into `BIONZ Look Lab` (`bionz-app` via shared `bionz_preset::derive_target_table`), and added `ilce_7m3` (`a7m3`) to `package_mlv2_sd.py` (`MLV2.TAR`).
