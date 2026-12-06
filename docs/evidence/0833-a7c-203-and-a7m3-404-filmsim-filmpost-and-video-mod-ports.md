# E0833: ILCE-7C FW 2.03 & ILCE-7M3 FW 4.04 FilmSimulations (u16 EC), FilmPost, & Video/Remote Mod Ports

- **Status:** verified-offline (ARM GCC build + Unicorn 2.1.4 + static binary extraction)
- **Date:** 2026-12-05
- **Bodies / Firmware:** `ILCE-7C` Ver.2.03 (`a7c_203`, `av-cam.bin` `0c77df57...`) and `ILCE-7M3` Ver.4.04 (`a7m3_404`, `av-cam.bin` `e1b0f84e8323005a34b43de6dd0083fca712d2c654f0d9716512e0a54631bbe7`)
- **Toolchains:** WSL `Ubuntu-24.04` `arm-linux-gnueabi-gcc` 13.3.0 (`-mthumb -mcpu=cortex-a5 -mfpu=vfpv3-d16 -mfloat-abi=softfp`), Windows Python `unicorn 2.1.4`. Note: `cargo` / `rustc` is not installed on this host, so Rust changes are verified by Python schema/layout tests and inspection; `cargo test` remains for CI or a Rust-equipped host.

## Workstream U1: `u16[96]` EC Stride & `a7m3_404` Enablement

1. **Live Picker template (`mods/film_sims/live_picker/`):**
   - Appended `uint8_t ec_is_u16;` and `uint8_t tgt_ec_is_u16[16];` to `struct live_payload` (`film_sim_live_payload.h`).
   - Added `active_ec_is_u16()` and `write_ec_table()` in `film_sim_live_template.c`, routing all 6 Photo/PP8 EC writes/restores through `uint16_t[96]` (192 B) when `ec_is_u16 == 1` and `uint32_t[96]` (384 B) otherwise; added freestanding `memset`/`raise` and linked `libgcc.a` in `build_live_template_wsl.sh` (`-mfpu=vfpv3-d16 -fno-tree-loop-distribute-patterns`), plus `p10.` `--data-symbol` filtering.
   - Updated `emit_live_template_assets.py` and rebuilt `apps/isp-studio/crates/bionz-preset/assets/film_sim_live_template.mod` (93,196 B, `code_len = 93040`, `payload_offset = 20628`, `payload_size = 72412`, `reloc_words = 1`, `ec_is_u16` at payload `+72392`, `tgt_ec_is_u16` at payload `+72393`, sha256 `da6cdd2214d0abaf697a98adcdc9d89ea123e664d118eefdfe905c0b61ac4329`) and `film_sim_live_template.json`.
2. **Rust target/preset wiring (`bionz-target`, `bionz-preset`, `bionz-cli`):**
   - Added `ec_is_u16: bool` to `TargetFile` (`bionz-target/src/lib.rs`) and `TargetAddrs` (`bionz-preset/src/lib.rs`).
   - Enabled `addresses_known = true` and `ec_is_u16 = true` in `apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml` and `known_target("a7m3_404")`.
   - Guarded legacy `u32[96]` emitters (`emit_film_sim_data`, `emit_smod_v2`, `emit_movie_live_smod_v2`) fail-closed when `profile.ec_is_u16 == true`; added `check_u16_ec_range()` and `ec_is_u16`/`tgt_ec_is_u16` payload emission in `smod_v2.rs`; wired `"a7m3_404"` into `movie_variant_for` (`RECORD31_EC_SLOG3`) and `bionz-cli/src/main.rs` (`movie_target`).
3. **Unicorn verification (`mods/film_sims/live_picker/test_mod_v2_unicorn.py`):**
   - Added `test_ec_is_u16_writes_192_bytes_and_preserves_trailing_bytes`: verified `live_life(1)` writes 192 B (`uint16_t[96]`) and leaves bytes `+192..+384` untouched (`0xA5 * 192`), and `live_life(0)` restores 192 B stock while leaving `+192..+384` untouched.
   - Result: `29 passed, 3 skipped` (`TestKernelRoute` missing `.ko`, `TestMovieContainer` missing `MovieFilmSims.mod`, `TestUnifiedPhotoMovieRibbon` skipped because untracked `mods/film_sims/FilmSimulations.mod` predates the regenerated `film_sim_live_template.json` and `cargo` is absent on this host to rebuild it).

## Workstream U3: `FilmPost.mod` Build, Unicorn Verification, & Universal `WriteStill+10`

1. **WSL builds (`mods/film_sims/film_post_mod/build_wsl.sh`, zero NEON):**
   - `--target ilce_7c_203`: `artifacts/mods/ilce_7c_203/film_post/FilmPost.mod` (43,320 B, `code_bytes = 42560`, sha256 `841f685b7b15170c6d70af39c4bd96a2d8acd81aaefa26f98976fbd9fcf37a1a`, `hooks = 2`, `WriteStill` `0x079e99f4` orig `b0b582b000af044608467960`, `EncodeStill` `0x079e9974`).
   - `--target ilce_7m3_404`: `artifacts/mods/ilce_7m3_404/film_post/FilmPost.mod` (43,320 B, `code_bytes = 42560`, sha256 `02c0e46521b10e904809e1fdb0ae8482764ac2f729f578299e906f442b0075cb`, `hooks = 2`, `WriteStill` `0x07e4dd3a` orig `b0b582b000af044608463a60`, `EncodeStill` `0x07e4dcbc`).
   - Disassembly (`film_post.disasm`) confirmed zero NEON instructions on both builds.
2. **Unicorn verification (`mods/film_sims/film_post_mod/test_mod_v2_unicorn.py`):**
   - Resolved two stale git conflict markers in `test_mod_v2_unicorn.py`, enabled VFP (`CPACR` + `FPEXC`) in `ModHarness` for `-mfpu=vfpv3-d16` GCC builds, and added `ilce_7c_203` (`str r1, [r7, #4]` / `0x6079` check) and `ilce_7m3_404` (`str r2, [r7, #0]` / `0x603a` check) targets.
   - Both targets passed all 5 JPEG pipeline tests (`4:2:2`, `4:2:0`, `grain-only`, `halation-only`, `headerless`, `peak_mmap=524288 B, 26 log records emitted`).
3. **Universal `TGT1` `WriteStill+10` patching:**
   - Added `fp_orig_ws_w2` at `+0x08` inside `fp_orig_write_still` (`film_post_trampoline.S`) and wired `ilce_7c_203` (`lib = ""`, `value = "0x60794608"`) alongside the other 4 targets (`0x603a4608`) in `build_macos.sh` `TARGET_UNIVERSAL` (`bash -n` passed).

## Workstream U2: `pa_to_va_va` & `PP8` Boundaries (Fail-Closed)

- **`pa_to_va_va`:** Searched `~/a7c-203-bins/libObj.so` and `~/a7m3-404-bins/libObj.so` for `/proc/udm/ma_memspace_info` (absent) and `dmp_allocator_*` symbols (`dmp_allocator_mmap_init`, `dmp_allocator_lib_init`). Without the `a6400` `libObj.so` reference on this host to confirm the exact `0x06448151` instruction pattern, `pa_to_va_va` stays `0` fail-closed on both `a7c_203` and `a7m3_404`.
- **`pp_mode_pa` / `pp_color_mode_pa` / `pp_gamma_type_pa`:** Bounded QEMU `-M sony-a7m3` (`-loadvm lv_test`) navigation probes under `-icount` dropped rapid `right` keystrokes (`1/14 -> 4/14` instead of `12/14`). Per fail-closed rules, `pp_mode_pa`, `pp_color_mode_pa`, and `pp_gamma_type_pa` remain unset/`0` on both profiles.

## Workstream U5: Video & Remote Mod Ports

1. **`slog3_ext` (`mods/slog3_ext/slog3_ext.c`, ported & compiled for both bodies, zero NEON):**
   - `TARGET_ILCE7C_203`: `ORIL_DATA_VA_EXP = 0x64588400u`, `ORIL_DATA_SZ_EXP = 0x000CA5C4u`, `REC31_VA = 0x63EBF190u`, `SLOT63_PA = 0x04620B0Cu` (unique hit in `liro_dump_a.bin`), `REC_FNV_EXP = 0x0F64E280u` (`u32[96]`). Built `/tmp/u5_out/slog3_a7c/SLog3Ext.mod` (1,592 B, sha256 `d700fe767d0e11bb3ed69e955d9a1e24b7bbeffaa0cb60e7e26acb0a31c4963a`).
   - `TARGET_ILCE7M3_404`: `ORIL_DATA_VA_EXP = 0x64696C80u`, `ORIL_DATA_SZ_EXP = 0x000BCC34u`, `REC31_VA = 0x63E7D90Cu`, `SLOT63_PA = 0x0472949Cu` (unique hit in `liro_dump_a.bin`), `REC_IS_U16 = 1u` (`uint16_t[96]` + `uint16_t[9]` exponents, 210 B total), `REC_FNV_EXP = 0xC2EE2F98u`. Built `/tmp/u5_out/slog3_a7m3/SLog3Ext.mod` (1,600 B, sha256 `e2cef6a963eb7e93ee0a0a75445326c42adf0a649561ca6229fd1a66f6c85c24`).
2. **`bitrate_boost` (`mods/bitrate_boost/bitrate_boost.c`, ported & compiled for both bodies, zero NEON):**
   - `TARGET_ILCE7C_203`: `BB_ROW_BASE_PA = 0x03EA59A8u` (`config_start_param_avc`, all 8 HD rows `10..14` and 4K rows `0, 1, 4` verified bit-for-bit against `HD_ROWS`/`K4_ROWS` in `av-cam.bin`). Built `/tmp/u5_out/bb_a7c/BitrateBoost.mod` (4,580 B, sha256 `86fd709e0f16fd756e1434fbc6c5a2b3d0b6bb544ce38261bd7dbe72bd4bb07a`).
   - `TARGET_ILCE7M3_404`: `BB_ROW_BASE_PA = 0x03E34054u` (all 8 HD/4K rows verified bit-for-bit in `av-cam.bin`). Built `/tmp/u5_out/bb_a7m3/BitrateBoost.mod` (4,580 B, sha256 `13150eed2817788aa224001dce143be287883f441f9136e095c2ebdbb16a379e`).
3. **Fail-closed U5 observations (not wired due to unverified runtime/size constraints):**
   - `remote_keypad` (`a7m3_404` `libInfraRemote.so` `c777879ac8102c9c036829663b4c25d7c6f7b76bf2003200229a3c00f59d35a5`): `CtrlCode2InputKey` at `0xb4fe` is **268 B** (ends at `0xb60a` before `SndAsyncMsgToObjMedia` at `0xb60c`), whereas assembled `ctrl2key3.S` (`c2k3.bin`) is **274 B** (6 B too large for in-place replacement). PLTs (`0x9004`/`0x9010`/`0x90c8`) and `MakeSupportedCodeList` `add.w sl, fp, #1` (`0xd212`) / `blx memcpy` (`0xd260`) were located. `a7c_203` `libInfraRemote.so` was not extracted.
   - `movie_nr`: `CAMNRMOV` (`0x03FB34C4` / `0x03F2C817`) and `CAMNRSTL` (`0x03FB2C6E` / `0x03F2C10B`) strings and candidate working-copy addresses (`0x43ec99c`, `0x43eed0c` on `a7c_203`; 5 candidates on `a7m3_404`) were found, but CamShadow table/GOT slot verification requires live tracing, so `movie_nr` stays fail-closed.
   - `liveview_quality`: `SET_PATH` strings (`0x03F1050A` / `0x03E9025F`) were found in `av-cam.bin`, but `liro_dump_a.bin` did not have an active PC Remote JPEG object (`OBJ_PA`/`OBJ_VTBL_EXP` cannot be uniquely proven without a PC Remote session), so `lvqguard.c` stays fail-closed.
