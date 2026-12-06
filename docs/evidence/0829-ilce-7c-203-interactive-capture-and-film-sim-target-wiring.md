# E0829: ILCE-7C FW 2.03 Interactive UI Keys, Watchdog/Capture Boundaries, and FilmSimulations/FilmPost Target Wiring

- **Status:** verified-offline (QEMU + static binary extraction)
- **Date:** 2026-12-05
- **Body / Firmware:** `ILCE-7C` Ver.2.03 (`sony-a7c`, CXD90045)
- **Inputs (SHA-256):**
  - `av-cam.bin`: `0c77df5708ce672306a431ec26f4bce41765598b487402fe32eb887f3169c3b9` (17,398,676 B)
  - `nflasha3-Image`: `01d7229106f96142ef28c2096994f1b7b2fb6c93cfb69e6d8629c7426aeee7fe`
  - `idt_cam.bin`: `45ffdff1354dd236111572df69b63e902c3d4603e0a04016706de6b163794778` (176,528 B)
  - `libObj.so`: `a05b335ef505cc830d1f7fbead792eca4e77dbdb4e642d2225bd9983201ddfa8`
  - `libmpr.so`: `1ea528de5f459ea96a29b76bdb0fb5e3154d92fcad9f703b8d64510e6205b3b2`
  - `libtestcmd.so`: `c0f7997596557184403ca5abe639a4df1feba6905fd6a5ea4f2feb7b8f1594ca`
  - `viewUnified2.so`: `236532d4434ceaf5b575aca284fbdca99c8bb4cf2eea638c3f2064feb3182d77`
  - `im.elf`: `ed01c9b3896febbe44e06bc82ddbe0e989ad58da82da9a7fc8c77a68b4da6cab`

## Workstream A: QEMU `sony-a7c` Interactive, Watchdog, and Capture Findings

1. **A1 — Root cause & unblock of shooting-mode UI keys (`~/a7c-diag/a1_a3.py`):**
   - Earlier `E0828` runs overrode `pcie-card-reader-device=0x8750+0x8751` (ILCE-7RM4A ID), causing `mmc-pci: probe of 0000:81:00.0 failed with error -1` and leaving a modal `"Unable to read memory card. Reinsert memory card."` dialog over `MENU`/`Playback`.
   - Booting `-M sony-a7c` with its default PCIe card-reader ID, an MBR-partitioned FAT32 `sd0.img` (`mmca10: p1` mounted at `[3.349935]`), `send-key` (`hold-time: 180`), and dismissing both the initial setup wizard and `"Image Database File not ready"` dialog (`ret` at step 15) unblocked UI navigation after `[VPH] ch51` liveview activated:
     - `MENU (m)` opened `Quality/Image Size1` (`4839222d5ab3cecf`).
     - `down -> right -> ret` navigated to `Quality/Image Size2` (`0fda593350ba9b5f`).
     - `Playback (p)` changed screen (`7c44be74bd8a45b1`).
   - Added `RECIPE=ilce_7c` (preserving default `sony-a7c` card-reader ID without `0x8750+0x8751`) and the `ILCE-7C` FW 2.03 `IDT_CAM` check to `emulators/qemu-a6400/run.sh`.

2. **A2 — Watchdog survival to 146.36 s guest uptime (`~/a7c-diag/a2_long.py`):**
   - Under `-M sony-a7c` with default `watchdog=on` (without `watchdog=off`), an observer-free run reached `146.36 s` guest `/proc/uptime` (`333 s` wall-clock under `-icount shift=0,sleep=on`) with `rc=None` and `wdt_lines=0` (zero `cxd4115-wdt: ch0` resets).
   - Screendumps at `~89 s` (`a2l_90s.ppm`) and `146.36 s` (`a2l_end.ppm`) had identical SHA-256 `27aaeccf6b80e0fbdb1c5f2ccde8dad1d3a4a4eff33884c78a715ed61494bb08` (pre-wizard OSD, YUV layer still off). Post-wizard liveview stability past `80 s` guest time remains open.

3. **A3 — `savevm`/`loadvm` and capture pipeline (`~/a7c-diag/a3_verify.py`):**
   - Booted `-M sony-a7c` with `still-capture=on`, `fe-dmac-poll=on`, `clkrst-model=on`, `caif-capture-sync=on`, `movie-codec-hle=on`, `pl330-dma=on`, `audio-io=on`, `-global cxd90045-campig.iif1-model=on`, `-global cxd90014-sa.zma1-{startup,jpeg-fill,jpeg-decode}=on`, and `sd0_a3.qcow2`.
   - `savevm lv_test` and `loadvm lv_test` both succeeded (`{'return': ''}`), with zero `0x6377ad8a` fault, zero kernel oops/panic, and responsive guest shell (`28.73 101.45`). `[CamPig]` streamed frames `#1..#8` (`st48=0x0c000000 en50=0x0c000000 ydet0=0x003381b4 win=(14,1008,2,570)`).
   - `mdir` on `sd0_a3.qcow2` confirmed `/PRIVATE/M4ROOT/{CLIP,SUB,THMBNL,GENERAL,MEDIAPRO.XML,STATUS.BIN}` creation; however, `Fn (f)` (`ea016a5df0292ead` unchanged), still (`s -> spc`, `after_still: ea016a5df0292ead`), and movie (`r`, `after_movie: 8288b4e469b55cad`) did not write `.JPG`, `.ARW`, or `.MP4` files.

## Workstream C: `FilmSimulations.mod` & `FilmPost.mod` Target Extraction & Wiring

1. **Verified FW 2.03 ISP / LIRO RAM addresses (`av-cam.bin` + two 28 MiB `pmemsave` dumps `liro_dump_{a,b}.bin` at `0x035C6000`):**
   - `oril_b8 = 0x64588400`, `oril_bc = 0x000CA5C4`
   - `ec_gamma_pa = 0x03EC0E84` (`EC_REC28_V1`), `fc_gamma_pa = 0x03EFF90A` (`FC_TBL0`), `record31_ec_pa = 0x03EBF190` (`RECORD31_EC_SLOG3`)
   - `color_mode_va = 0x644DEADE`, `movie_cc_pa = 0x044DEC2E`, `cc_tuning_pa = 0x044DEC38`, `refadr0_pa = 0x04544F9A` (banks 1/2/3 at `0x045454CE` / `0x04545B6E` / `0x045462D6`)
   - Full-frame stock matrices (`.bss`, identical across `liro_dump_a` and `liro_dump_b`; `A1`/`B2`/`B8` unique hits in dump):
     - `STOCK_A0` (`0x044DECDE`): `[1141, -205, 88, -52, 1229, -154, 70, -225, 1179]`
     - `STOCK_A1` (`0x044DECF0`): `[1078, -154, 100, 15, 1214, -205, -69, -236, 1328]`
     - `STOCK_B2` (`0x044DFC02`): `[762, 304, -41, -46, 1163, -93, -57, -317, 1399]`
     - `STOCK_B8` (`0x044DFC6E`): `[1063, -5, -34, -55, 1048, 31, 0, -190, 1214]`
   - `movie_cc_dispatch_va = 0x63DFD1D8` (`orig_bytes = "70b505460c461bf599fa2846"`); callers pass `add.w r1, r5, #0x58` and its second callee `0x63B150E0` loads `ldr.w r9, [r1, #12]`.

2. **Verified `libObj.so` (ref base `0x05D18000`) & `libmpr.so` (ref base `0x07144000`) hooks:**
   - `event_push_va = 0x065B9894` (`2de9f04184b0044602af0846`, resume `0x065B98A1`)
   - `render_end_va = 0x0640EE0E` (`2de9f04700f1080800af0446`, resume `0x0640EE1B`)
   - `ppf_submit_va = 0x0648CFF0` (`2de9f04184b0054604af036b`, resume `0x0648CFFD`)
   - `view_mgr_va = 0x071A534C`, `id_gen_get_va = 0x05E6993B`, `osd_a_pa = 0x22AB2000`, `osd_b_pa = 0x22B48000`
   - `libmpr.so`: `write_still` `0x079E99F4` (`b0b582b000af044608467960`, resume `0x079E9A01`), `encode_still` `0x079E9974` (`b0b50c46054600af03c9a269`, resume `0x079E9981`). Note `WriteStill+10` on `ILCE-7C` 2.03 is `79 60` (`str r1, [r7, #4]`), not `3a 60` (`str r2, [r7, #0]`) as on `ILCE-6400`; `film_post_trampoline.S` gates `0x6079` under `TARGET_ILCE7C_203` (assemble-checked with `arm-linux-gnueabi-gcc -march=armv7-a -mthumb -c`).
   - Fail-closed omissions: `pa_to_va_va` (`0`), `pp_mode_pa`/`pp_color_mode_pa`/`pp_gamma_type_pa`, and `cc_out*`/`cc_buf_idx_pa` remain unset/`0` (not uniquely proven statically), and `a7c.toml` (FW 2.00) has `addresses_known = false`.
   - CPU affinity audit: `film_sim_live_template.c`, `film_sim_live.c`, `film_sim_template.c`, and `film_post_mod.c` contain zero CPU 2-3 pinning (`sched_setaffinity`/`CPU_SET`), only `SYS_sched_yield` in `film_sim_live_template.c`.

3. **Artifact & Crate Wiring:**
   - Added `tools/research/emit_stock_rs_a7c_203.py` (`--check` and `--locate --dump` verified), `apps/isp-studio/crates/bionz-preset/src/stock_a7c_203.rs`, `apps/isp-studio/crates/bionz-target/profiles/{a7c_203,a7c}.toml`, and wired `bionz-target`, `bionz-preset`, `bionz-cli`, and `mods/film_sims/film_post_mod/build_{wsl,macos}.sh`.
   - Note: `cargo`/`rustc` is not installed on the Windows/WSL host, so Rust crate edits were verified by inspection and Python schema tests (`TestA7cIspStudioProfiles` in `tests/test_target_profiles.py`), not `cargo test`.
