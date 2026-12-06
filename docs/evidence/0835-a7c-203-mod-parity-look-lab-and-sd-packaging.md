# E0835: ILCE-7C FW 2.03 Mod Parity (`ModsTabLook`, `Arrivederci`, `RearLcd60fps`), Shipped `FilmSimulations.mod` Unicorn Verification, BIONZ Look Lab Integration, and `MLV2.TAR` SD Packaging

- **Date:** 2026-12-06
- **Status:** Verified offline (Unicorn CPU/ELF emulation, Rust unit/workspace tests, Python unit tests)
- **Targets:** `ILCE-7C` FW 2.03 (`ilce_7c_203` / `a7c_203`), `ILCE-7M3` FW 4.04 (`ilce_7m3` / `a7m3_404`), `ILCE-7C` FW 2.00 (`ilce_7c` / `a7c`)

## Summary

Completed four local offline verification, porting, tooling, and packaging milestones for `ILCE-7C` FW 2.03 and `ILCE-7M3` FW 4.04:

1. **Shipped `FilmSimulations.mod` Unicorn verification (`a7c_203` + `a7m3_404`):** Added end-to-end Unicorn tests (`TestShippedFullFrameFilmSimulations`) exercising the built `mods/ilce_7c_203/FilmSimulations.mod` (photo + movie modes) and `mods/ilce_7m3/FilmSimulations.mod` (`u16` EC + movie mode).
2. **`ILCE-7C` FW 2.03 mod parity (`ModsTabLook.mod`, `Arrivederci.mod`, `RearLcd60fps.mod`):** Extracted `libbackup.so`, `libmpr.so`, and `libInfraFsys.so` from `Update_ILCE7CV203.dmg`, located target hooks/symbols, built all three `.mod` payloads on macOS, Unicorn-verified `RearLcd60fps.mod` against the real FW 2.03 `libbackup.so`, and wired them into Mod Manager and CI.
3. **`BIONZ Look Lab` (`bionz-app`) support:** Extracted shared `bionz_preset::derive_target_table`, wired `a7c_203` and `a7m3_404` into `ModTargetSelection` (`A7c203`, `A7m3_404`, `All`), and verified live-picker / single-export behavior.
4. **`MLV2.TAR` SD packaging & `WiFiSync` inspection:** Added `ilce_7c`, `ilce_7c_203`, and `ilce_7m3` to `tools/research/package_mlv2_sd.py` and inspected `a7c_203` `WiFiSync` target binaries.

## Inputs & Identities

- `Update_ILCE7CV203.dmg` (local firmware updater):
  - `artifacts/ilce7c-203/libbackup.so`: SHA-256 `b6420f8f7cacade524e1ba7c5b0d8b06691c22ed793dca084fdf1c1d9ae092f3`
  - `artifacts/ilce7c-203/libmpr.so`: SHA-256 `1ea528de5f459ea96a29b76bdb0fb5e3154d92fcad9f703b8d64510e6205b3b2`
  - `artifacts/ilce7c-203/libInfraFsys.so`: SHA-256 `90c6a1bf97c292634b00acb5b4c612e5120ed5996a281b683cec89010ace437b` (byte-identical to `zve10-fw202-8276`)
  - `artifacts/ilce7c-203/im.elf`: SHA-256 `ed01c9b3896febbe44e06bc82ddbe0e989ad58da82da9a7fc8c77a68b4da6cab` (matches `ilce6400a` / `ilce7m3`)
- Built mod artifacts:
  - `mods/ilce_7c_203/ModsTabLook.mod`: `1,992 B`, SHA-256 `12397a44aa61eb633b1ce9f08891fea3aee6aa1a70d26d90fa8091e68a44b545`
  - `mods/ilce_7c_203/Arrivederci.mod`: `1,740 B`, SHA-256 `ea4bcaf691a2224ffce76aed08ce9a2817eb51e36dda435705df63b5ce569454`
  - `mods/ilce_7c_203/RearLcd60fps.mod`: `816 B`, SHA-256 `43c4bb3da6574b0bbe9e809000dc3dafba47e437d0bdef901b061d1ed17eea75`

## Observations & Contract Details

### 1. Shipped `FilmSimulations.mod` Unicorn Verification

- `mods/film_sims/live_picker/test_mod_v2_unicorn.py` (`TestShippedFullFrameFilmSimulations`):
  - `test_shipped_a7c_203_filmsimulations_mod_photo_and_movie`
  - `test_shipped_a7m3_404_filmsimulations_mod_u16_ec_and_movie`
- Command: `./venv/bin/python -m unittest mods/film_sims/live_picker/test_mod_v2_unicorn.py -q`
- Result: `Ran 62 tests in 6.813s - OK`.

### 2. `ILCE-7C` FW 2.03 Mod Parity

- **`ModsTabLook.mod` (`TARGET_A7C_203`):**
  - Located unique 12-byte hook at `0x85321e` (`f8b500af0d460446fff7e2ff`) in `artifacts/ilce7c-203/libObj.so`.
  - Wired `HOOK_ADDR=0x0656b21e` (callee `0x0656b1ef`, resume `0x0656b22b`) into `tools/native_camera/mods_tab_look_layout.h`, `tools/native_camera/mods_tab_look_trampoline.S`, `mods/mods_tab_look/build_mtl_v2_macos.sh`, and `mods/mods_tab_look/build_mtl_v2_wsl.sh`.
- **`Arrivederci.mod` (`TARGET_A7C_203`):**
  - Wired `GAMMA_PA=0x03ebf190u`, `GAMMA_ELEM_SZ=4`, `ARRI_NO_SABIN=1` (`--no-sabin --no-refadr`) into `mods/arri_isp/arrivederci/arrivederci.c`, `mods/arri_isp/arrivederci/build_v3_macos.sh`, and `mods/arri_isp/arrivederci/build_v3_wsl.sh`.
- **`RearLcd60fps.mod` (`TARGET_A7C_203`):**
  - Verified `Backup_read` at `0x1205` (`80b584b002af07f108034ff0ff32`, `blx #0xda8`) in `artifacts/ilce7c-203/libbackup.so` and 5 `0x01071489` references in `viewUnified2.so`.
  - Added `libbackup.so` to `tools/native_camera/mlv2/reference_layout_ilce7c_203.txt` and wired `TARGET_A7C_203` (`--bss 36`, `all_reads`) into `mods/rear_lcd_60fps/{rear_lcd_60fps.c,rear_lcd_60fps_trampoline.S,build_v2_macos.sh,build_v2_wsl.sh}`.
  - Unicorn verification: `./venv/bin/python mods/rear_lcd_60fps/test_mod_v2_unicorn_ilce7m3.py mods/ilce_7c_203/RearLcd60fps.mod artifacts/ilce7c-203/libbackup.so` -> `OK` at `0x40b4000` and `0x4b27000`.
- Wired `ilce_7c_203` `ModsTabLook`, `RearLcd60fps`, and `Arrivederci` into `.github/workflows/ci.yml`, `src/a6400/mod_manager/catalog.py`, and `tests/test_mod_manager.py` (8 built `.mod` files in `mods/ilce_7c_203/`).

### 3. `BIONZ Look Lab` (`bionz-app`)

- Extracted `pub fn derive_target_table(look: &Bzlook, target: &str) -> Result<CompiledTables>` in `apps/isp-studio/crates/bionz-preset/src/lib.rs`, shared by `bionz-cli/src/main.rs` and `bionz-app/src/looks.rs`.
- Extended `ModTargetSelection` (`A7c203`, `A7m3_404`, `All`) in `bionz-app/src/{looks.rs,headless.rs,main.rs}` and added `live_picker_and_single_export_support_a7c_203_and_a7m3_404`.
- Command: `PATH="$HOME/.cargo/bin:$PATH" cargo test --manifest-path apps/isp-studio/Cargo.toml -p bionz-app -p bionz-cli` -> `bionz-app` 32/32 PASS, `bionz-cli` 15/15 PASS.

### 4. `MLV2.TAR` SD Packaging & `WiFiSync` Inspection

- Added `ilce_7c` (`a7c`), `ilce_7c_203` (`a7c_203`), and `ilce_7m3` (`a7m3`) to `tools/research/package_mlv2_sd.py` and `tests/test_mlv2_sd_boot_ilce7rm4a.py`.
- Command: `./venv/bin/python -m unittest tests.test_mlv2_sd_boot_ilce7rm4a -q` -> `Ran 13 tests in 0.020s - OK`.
- `WiFiSync` binary inspection for `a7c_203`: `im.elf` matches `ilce6400a` / `ilce7m3`, `libInfraFsys.so` is byte-identical to `zve10-fw202-8276`, and `libmpr.so` has `_ZNK10MprMonCtrl16ConPutWriteStillEPN5MprIf13Cb_WriteStillE` at `0x89d669` (`0x0089d668`).

## Assumptions, Limits & Next Boundary

- All verification in `E0835` is offline (Unicorn emulation, Rust unit/workspace tests, Python unit tests). Physical camera hardware execution on `ILCE-7C` FW 2.03 and `ILCE-7M3` FW 4.04 remains unverified until on-device testing.
- Full `WiFiSync` profile support for `a7c_203` remains pending `WL_REG_ON` and Fsys contract verification.
