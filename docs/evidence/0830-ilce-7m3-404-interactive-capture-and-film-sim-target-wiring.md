# E0830: ILCE-7M3 FW 4.04 Interactive UI Keys, Watchdog/Snapshot Checks, u16 EC Discovery, and FilmPost Target Wiring

- **Status:** verified-offline (QEMU + static binary extraction)
- **Date:** 2026-12-05
- **Body / Firmware:** `ILCE-7M3` Ver.4.04 (`sony-a7m3`, CXD90045, IMX410 full-frame)
- **Inputs (SHA-256):**
  - `av-cam.bin`: `e1b0f84e8323005a34b43de6dd0083fca712d2c654f0d9716512e0a54631bbe7` (18,449,784 B)
  - `nflasha3-Image`: `175df4fc47ddf51c1677cb71066e76552c62cfbe0df1ea5fe752589098a06f4d`
  - `idt_cam.bin`: `d21e2c0b6b87f49f70ccf451781093037db8093b5a378587ec0029a16dcaef92`
  - `submicro-frames-powered.bin`: `86ced27ae9e46797c3e7e385c515110586d21c32160a5d4118d1f45eef16037e`
  - `im.elf`: `de26c4b208d9d4524a0d0e76474b626ddd5902a868c2b271d19ec1c7caffdbe5`
  - `libObj.so`: `1117453a969c9dedeb9bf6b006514fd9c2644a79085590a797189df109d64d23`
  - `libmpr.so`: `16b0260a33748838ba05fdb79e11392e7562052f79ed072123b1bf991bab966d`
  - `libbackup.so`: `b6420f8f7cacade524e1ba7c5b0d8b06691c22ed793dca084fdf1c1d9ae092f3`
  - `libtestcmd.so`: `2f90a95259cc5320efe064fb2bd4e0bdd6ddfd185a023d57f7a37373c9db47d2`
  - `viewUnified2.so`: `f561a1e5fa0d10d55727dd4a10ced97c9613b698a40b489ff9317634485e5129`
  - `tests.test_mlv2_ilce7m3_layout` (`A7M3_LIB_DIR="$HOME/a7m3-404-bins"`): **13/13 OK** (0 skipped).

## Workstream A: QEMU `sony-a7m3` Interactive, Watchdog, & Snapshot Results

1. **A1 — `RECIPE=ilce_7m3` and interactive UI keys (`~/a7m3-diag/a7m3_verify.py`):**
   - Staging `Backup.bin` (1,153,748 B from `setting.tar`) at `0x02E80000` is required on `-M sony-a7m3`; without it `libMWF.so` logs `FixedAreaTop : FFFFFFFF` / `ERROR : Failed to mmap!` and faults (`0x017` at `0x00000000`).
   - With `Backup.bin` staged and `E0796` liveview flags (`emount-lens=none`, `dfe-ddr-lp=on`, `imager-thermistor=on`, `idt-reg-readback=on`, `fe-dmac-poll=on`, `crcdc-model=on`, `clkrst-model=on`, `pl330-dma=on`, `audio-io=on`, `liveview-source=bars`, MBR FAT32 `sd0_a3.qcow2`), VPH ch53 activated (`0x22A80000` / `0x22B16000`), and dismissing the first-boot wizard brought up `[VPH] ch51` liveview (`128f1a5960042605`) at step 11.
   - All tested UI keys changed the `screendump(device="vph", head=0)` SHA-256 prefix:
     - `MENU (m)`: `128f1a5960042605 -> 3f3c5955acfdb188`
     - `down -> right -> ret`: `e2d8465000b7b5b2 -> 2b48941d193a1ea6 -> f17afc4b840dea51`
     - `Fn (f)`: `10599f455557988e`
     - `Playback (p)`: `a6087ec5178c7619`
   - Added `RECIPE=ilce_7m3` to `emulators/qemu-a6400/run.sh` (`bash -n` passed).

2. **A2 — Watchdog survival (`~/a7m3-diag/a7m3_watchdog.py`):**
   - Observer-free `-M sony-a7m3` run with default `watchdog=on` (without `watchdog=off`) reached `146.05 s` guest `/proc/uptime` (`286 s` wall-clock under `-icount shift=0,sleep=on`) with `rc=None` and `wdt_lines=0` (zero `cxd4115-wdt` resets).

3. **A3 — `savevm`/`loadvm` & SD database (`~/a7m3-diag/a7m3_verify.py`):**
   - `savevm lv_test` and `loadvm lv_test` both succeeded (`{'return': ''}`) with responsive guest shell (`30.94 113.75`), `[CamPig]` streaming frames `#1..#8`, and zero oops/panic.
   - `mdir` on `sd0_a3.qcow2` confirmed `/PRIVATE/M4ROOT/{CLIP,SUB,THMBNL,GENERAL,MEDIAPRO.XML,STATUS.BIN}` creation; on the `E0796` liveview boot (without `still-capture`/`movie-codec-hle`, which caused an earlier `0x017` fault when combined with `emount-lens=fe50f18`), `s -> spc` and `r` left `after_still`/`after_movie` unchanged (`63558edd300d1d65`) with no `.JPG`/`.ARW`/`.MP4` written.

## Workstream C: `ILCE-7M3` FW 4.04 ISP Discovery, `u16` EC Boundary, & `FilmPost.mod`

1. **Critical structural difference — `u16[96]` EC tables (fail-closed `a7m3_404.toml`):**
   - Unlike `ILCE-6400` (`8.2.5.7`/`8.2.6.0`) and `ILCE-7C` (`2.03`), where `EC_REC28_V1` and `RECORD31_EC_SLOG3` are `u32[96]` (384 B), in `ILCE-7M3` FW 4.04 `av-cam.bin` (`e1b0f84e...`) both `EC_REC28_V1` (`PA 0x03E7F7E2`) and `RECORD31_EC_SLOG3` (`PA 0x03E7D90C`) are **`u16[96]` (192 B)**, followed immediately at `+192 B` by `[0x3, 0x3, 0x4, 0x4, 0x3, 0x3, 0x3, 0x4]`.
   - Because `film_sim_live_template.c` (`write_table(..., 96, 4, ...)`) writes `u32[96]` (384 B), `a7m3_404.toml` and `known_target("a7m3_404")` carry all verified FW 4.04 addresses with **`addresses_known = false`** so `FilmSimulations.mod` emission is refused until `ec_stride = 2` support is added and rebuilt into `film_sim_live_template.mod`.

2. **Verified FW 4.04 ISP & LIRO `.bss` addresses (`liro_dump_{a,b}.bin` via `-loadvm lv_test` + QMP `pmemsave`):**
   - `oril_b8 = 0x64696C80`, `oril_bc = 0x000BCC34`
   - `ec_gamma_pa = 0x03E7F7E2` (`u16[96]`), `fc_gamma_pa = 0x03E80C28` (`u16[96]`), `record31_ec_pa = 0x03E7D90C` (`u16[96]`)
   - `color_mode_va = 0x646271C6` (`0x64707ECC`, `0x647583E0`), `movie_cc_pa = 0x04627316`, `cc_tuning_pa = 0x04627320`, `refadr0_pa = 0x04686235` (banks 1/2/3 at `0x04686769` / `0x04686E09` / `0x04687571`)
   - Full-frame IMX410 `.bss` stock matrices (stable across `liro_dump_a` and `liro_dump_b`; `A1`/`B2`/`B8` unique hits):
     - `STOCK_A0` (`0x046273C6`): `[1141, -205, 88, -52, 1229, -154, 70, -225, 1179]`
     - `STOCK_A1` (`0x046273D8`): `[1078, -154, 100, 15, 1214, -205, -69, -236, 1328]`
     - `STOCK_B2` (`0x046282EA`): `[1024, -88, 88, 51, 1024, -51, 48, -289, 1264]`
     - `STOCK_B8` (`0x04628356`): `[1181, -188, 31, 51, 1024, -51, 118, -356, 1263]`
   - `movie_cc_dispatch_va = 0x63D9348A` (`70b505460c4659f5fefa2846`; 4th callee `0x63AE9894` loads `ldr.w r9, [r1, #12]`).
   - Generated `apps/isp-studio/crates/bionz-preset/src/stock_a7m3_404.rs` via `tools/research/emit_stock_rs_a7m3_404.py` (`--check` and `--locate --dump` passed).

3. **Verified `libObj.so` (ref `0x05D18000`) & `libmpr.so` (`reference_layout_ilce7m3.txt` base `0x075EF000`) hooks:**
   - `libObj.so`: `event_push_va = 0x0657BF88` (`2de9f04184b0044602af0846`, resume `0x0657BF95`), `render_end_va = 0x063D2DFE` (`2de9f04700f1080800af0446`, resume `0x063D2E0B`), `ppf_submit_va = 0x06452100` (`2de9f04184b0054604af036b`, resume `0x0645210D`), `view_mgr_va = 0x070409F4`, `id_gen_get_va = 0x05E5D18D`, `osd_a_pa = 0x22A80000`, `osd_b_pa = 0x22B16000` (`pa_to_va_va = 0` fail-closed).
   - `libmpr.so`: `MprIf::WriteStill` at `0x07E4DD3A` (`+0x85ED3A`, `b0b582b000af044608463a60`, standard `0x603a`, resume `0x07E4DD47`), `MprIf::EncodeStill` at `0x07E4DCBC` (`+0x85ECBC`, `b0b50c46054600af03c9a269`, resume `0x07E4DCC9`).
   - Wired `ilce_7m3_404` into `mods/film_sims/film_post_mod/{build_wsl.sh,build_macos.sh,film_post_trampoline.S}` with `-mfpu=vfpv3-d16` (no NEON on Cortex-A5); verified with `arm-linux-gnueabi-gcc -march=armv7-a -mthumb -mfpu=vfpv3-d16 -c` and `bash -n`.
   - Note: `cargo`/`rustc` is not installed on the Windows/WSL host, so Rust crate edits (`bionz-target`, `bionz-preset`) were verified by inspection and `TestA7m3IspStudioProfiles` in `tests/test_target_profiles.py`, not `cargo test`.
