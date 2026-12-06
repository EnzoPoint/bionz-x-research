# E0839: ILCE-7C FW 2.03 & ILCE-7M3 FW 4.04 PP8/cc_out PAs, `MovieNR.mod`, and `lvqguard` (LVQ+) Ports

- **Status:** verified-offline (QEMU `pmemsave` diffs + static binary/RTTI extraction + WSL ARM builds + Unicorn emulation; never run on physical cameras)
- **Date:** 2026-12-06
- **Bodies / Firmware:**
  - `ILCE-7C` Ver.2.03 (`0c77df5708ce672306a431ec26f4bce41765598b487402fe32eb887f3169c3b9`, `ORIL` data `0x64588400` / `0x000CA5C4`)
  - `ILCE-7M3` Ver.4.04 (`e1b0f84e8323005a34b43de6dd0083fca712d2c654f0d9716512e0a54631bbe7`, `ORIL` data `0x64696C80` / `0x000BCC34`)

## 1. Live `PP8` & Double-Buffered `cc_out*` PAs (`-M sony-a7m3`, `-M sony-a7c`)

- **`ILCE-7M3` 4.04 (`-M sony-a7m3` `lv_test` `pmemsave 0x035C6000 0x01C00000`):**
  - Navigated `MENU -> Camera 1 (12/14) -> Picture Profile -> PP8` (`a7m3_lv_pp8.png` confirmed `Picture Profile: PP8` active with `DRO/Auto HDR` and `Creative Style` greyed out).
  - Diffing `pp_off.bin` vs `pp_8.bin` and `pp_8_b.bin` (each `29,360,128` B) uniquely resolved:
    - `pp_mode_pa = 0x045FF904` (`0 -> 1`)
    - `pp_color_mode_pa = 0x045FF908` (`+0x04`, `0 -> 11`, S-Gamut3.Cine)
    - `pp_gamma_type_pa = 0x045FF929` (`+0x25`, `0 -> 12`, S-Log3)
    - Live double-buffered `cc_out*` (`STOCK_A0` in `pp_off.bin` -> `STOCK_B8` `[1181, -188, 31, 51, 1024, -51, 118, -356, 1263]` in `pp_8.bin`; `0x00 -> 0x17` at `idx_pa`; bank stride `0x1144`, copy offset `+0x50` / `+0x52E`):
      - `cc_out0_idx_pa = 0x043AB8A0`, `cc_out0_copy2_pa = 0x043ABDCE`
      - `cc_out1_idx_pa = 0x043AC9E4`, `cc_out1_copy2_pa = 0x043ACF12`
      - `cc_buf_idx_pa = 0` (kept fail-closed; `film_sim_live_template.c` defaults `active_buf = 0` when `cc_buf_idx_pa == 0`).
- **`ILCE-7C` 2.03 (`-M sony-a7c` `pp_off.bin` + `liro_dump_a.bin`):**
  - Clean `-M sony-a7c` boot reached `[VPH] ch53` at `69.3 s` and `[VPH] ch51` liveview at wizard step 14 (`MENU (m)` opened `Quality/Image Size1 1/14`, then auto-closed after `~3 s..6 s` on `-loadvm lv_pp8`, preventing `PP8` menu completion).
  - Using `pp_off.bin` (`29,360,128` B) and `liro_dump_a.bin` from `-M sony-a7c`:
    - Searching for `STOCK_A0` (`[1141, -205, 88, -52, 1229, -154, 70, -225, 1179]`) uniquely located the 4 live double-buffered `cc_out*` copies (`idx_pa + 0x50` / `+0x5B2`, bank stride `0x1280`, matching header `0000ffff020000000040050001202000`):
      - `cc_out0_idx_pa = 0x04457EA0`, `cc_out0_copy2_pa = 0x044584A2`
      - `cc_out1_idx_pa = 0x04459120`, `cc_out1_copy2_pa = 0x04459722`
      - `cc_buf_idx_pa = 0` (fail-closed).
    - Matching the exact 56-byte `.bss` state block around `0x045FF904` from `a7m3_404` `pp_off.bin` in `a7c_203` `pp_off.bin` returned one unique hit:
      - `pp_mode_pa = 0x044B62E8`
      - `pp_color_mode_pa = 0x044B62EC` (`+0x04`)
      - `pp_gamma_type_pa = 0x044B630D` (`+0x25`)
- **ISP Studio wiring:** Updated [a7c_203.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7c_203.toml), [a7m3_404.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml), [bionz-preset/src/lib.rs](../../apps/isp-studio/crates/bionz-preset/src/lib.rs), and [tests/test_target_profiles.py](../../tests/test_target_profiles.py). `pa_to_va_va` remains `0` (fail-closed) on both profiles.

## 2. `MovieNR.mod` (`mods/movie_nr/`)

- Added `TARGET_ILCE7C_203` and `TARGET_ILCE7M3_404` target descriptors in [movie_nr.c](../../mods/movie_nr/movie_nr.c), plus `phys_read_u8()` (4-byte aligned `/dev/mem` read + byte shift) for `CS_IS_PAL_PA` (`0x04544D29` on `a7c_203` has `& 3 == 1`):
  - **`TARGET_ILCE7C_203`:** `NR_GOT_SLOT_PA = 0x046574ECu`, `NR_WORK_VA = 0x643EC99Cu`, `CS_PTR_NR_PA = 0x045FB0F0u`, `CS_ID_NTSC_PA = 0x045FAB7Cu`, `CS_ID_PAL_PA = 0x045FAE30u`, `CS_IS_PAL_PA = 0x04544D29u`, `BK_LIVE_NTSC_OFF = 0x00038348u`, `BK_LIVE_PAL_OFF = 0x0004CD14u`.
  - **`TARGET_ILCE7M3_404`:** `NR_GOT_SLOT_PA = 0x047581CCu`, `NR_WORK_VA = 0x64341BF8u`, `CS_PTR_NR_PA = 0x047080CCu`, `CS_ID_NTSC_PA = 0x04707B68u`, `CS_ID_PAL_PA = 0x04707E1Cu`, `CS_IS_PAL_PA = 0x04685DC4u`, `BK_LIVE_NTSC_OFF = 0x000353A4u`, `BK_LIVE_PAL_OFF = 0x00049D30u`.
- **WSL builds (`mods/movie_nr/build_wsl.sh`, zero NEON, 4,684 B each):**
  - `a7c_203`: `sha256 e63d9892ddcfec62e9da6fc7d64aaab2b8c869affc3bbbb44c49a96e5c9d633e`
  - `a7m3_404`: `sha256 5dd0212a657dd5f13268d3f3ec561a53a0c400cfc2e57f8854c92495bef990ea`
  - `ILCE-6400` default regression build: `sha256 fec54bea3f1ebe10f299ca08f3a27d1b32f34c59dcc7b205c5344b0fc379eefb`
- **Unicorn (`scratch/test_movie_nr_unicorn.py` against `liro_dump_a.bin` + `Backup.bin`):**
  - `[a7c_203] PASS MovieNR Unicorn ON+OFF` (`cs=62eb8348`, `0x3100`-byte work copy restored byte-for-byte on OFF).
  - `[a7m3_404] PASS MovieNR Unicorn ON+OFF` (`cs=62eb53a4`, `0x3100`-byte work copy restored byte-for-byte on OFF).

## 3. `liveview_quality` / `lvqguard` (`mods/liveview_quality/`)

- Located `N15NS_SCALAR_INFRA23ScalarInfraSequenceJpegE` via C++ RTTI + vtable + rate-controller disassembly (`+0x28/+0x2B` ratio, `+0x2C` width/height, `+0x30` size limit, `+0x1D4` quality index, `+0x244` max/min index all verified identical in both `av-cam.bin` images):
  - **`TARGET_ILCE7C_203`:** `OBJ_PA = 0x0444FF58u`, `OBJ_VTBL_EXP = 0x645B6178u`
  - **`TARGET_ILCE7M3_404`:** `OBJ_PA = 0x043A43DCu`, `OBJ_VTBL_EXP = 0x646C00C0u`
- Added [lvq_targets.h](../../mods/liveview_quality/lvq_targets.h), wired into [lvqguard.c](../../mods/liveview_quality/lvqguard.c) (preserving default `ILCE-6400` defines for `tests/test_liveview_quality_mod.py`), and updated [build_wsl.sh](../../mods/liveview_quality/build_wsl.sh) (`-mcpu=cortex-a5 -mno-unaligned-access -mfpu=vfpv3-d16`, optional `-DTARGET_*`).
- **WSL builds (zero NEON under `arm-linux-gnueabi-objdump -d -M force-thumb`):**
  - `ILCE-6400` default (`2,720` B): `sha256 13589bd1c37067e5b11383dddc783ec67f276c44698856b3ee3ce2f775de0f64`
  - `TARGET_ILCE7C_203` (`2,720` B): `sha256 461a6b64fbb8c728ec1e8aec72f19524ad4de225aef3482d0b64b12c0ab2e180`
  - `TARGET_ILCE7M3_404` (`2,716` B): `sha256 a08fe0b37f583f4e04dfdac369761d1bfb8fe7df0dfa44b4eeb9ec3665d65f42`
- **Unicorn (`scratch/test_lvq_unicorn.py` on `liro_dump_a.bin` with synthetic `SET_PATH`-populated stock words):**
  - `[a7c_203] PASS lvqguard Unicorn (status/install/status/remove byte-for-byte/fail-closed)`
  - `[a7m3_404] PASS lvqguard Unicorn (status/install/status/remove byte-for-byte/fail-closed)`
