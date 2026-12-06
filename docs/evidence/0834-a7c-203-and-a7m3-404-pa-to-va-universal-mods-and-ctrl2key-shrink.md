# E0834: `pa_to_va_va` (`a7c_203`), Cargo Workspace Verification, Universal `FilmPost.mod` + `FilmSimulations.mod`, `SLog3Ext`/`BitrateBoost` Builds, and 264-Byte `ctrl2key3.S`

- **Date:** 2026-12-06
- **Bodies / Firmware:** `ILCE-7C` Ver. 2.03 (`a7c_203`) and `ILCE-7M3` Ver. 4.04 (`a7m3_404`)
- **Related records:** [E0831](0831-ilce-7c-203-mlv2-unicorn-mtf-and-mod-manager.md), [E0832](0832-ilce-7m3-404-macos-builds-unicorn-ci-and-mod-manager.md), [E0833](0833-a7c-203-and-a7m3-404-filmsim-filmpost-and-video-mod-ports.md)

## 1. `pa_to_va_va` Resolution for `ILCE-7C` FW 2.03 (`0x0649F221`)

- Created [find_pa_to_va.py](../../tools/research/find_pa_to_va.py) to match the `a6400` `libObj.so` `0x06448151` (`0x05D18000 + 0x730150 + 1`) wrapper + `b.w` target + `inner1` (`cbz r0; cbz r2` vs `va_to_pa`'s `cbz r0; cbz r1; cbz r2`) signature.
- Verified with `--unicorn` null-singleton check:
  - `firmware/extracted_a6400/.../libObj.so`: `pa_to_va_off=0x730150 pa_to_va_va=0x06448151`, `va_to_pa_off=0x730180 va_to_pa_va=0x06448181`, `unicorn_null_singleton: PASS`.
  - `artifacts/ilce7c-203/libObj.so`: `pa_to_va_off=0x787220 pa_to_va_va=0x0649f221`, `va_to_pa_off=0x787250 va_to_pa_va=0x0649f251`, `unicorn_null_singleton: PASS`.
- Wired `pa_to_va_va = 0x0649F221` into [a7c_203.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7c_203.toml) and `bionz-preset` (`known_target("a7c_203")`). `a7m3_404` `pa_to_va_va` remains `0` fail-closed until run on a host with `a7m3` `libObj.so`.

## 2. `cargo test --workspace` Fix, Target Derivation, and `FilmSimulations.mod` + `FilmPost.mod`

- **Rust fix (`bionz-target`):** Added `#[serde(default)]` to `TargetFile::avcam_sha256` in [lib.rs](../../apps/isp-studio/crates/bionz-target/src/lib.rs) so fail-closed stub `a7c.toml` (`addresses_known = false`, no `avcam_sha256`) parses cleanly instead of panicking.
- **IMX410 live-mod derivation (`bionz-cli`):** Verified `EC_REC28_V1` (`min=2432`, `max=58752 <= 0xFFFF`) and `FC_TBL0` are identical across `a6400_8257`, `a7c_203`, and `a7m3_404`. Extended `resolve_live_table_for_target` in [main.rs](../../apps/isp-studio/crates/bionz-cli/src/main.rs) to derive `a7c_203` and `a7m3_404` `CompiledTables` from `a6400` tables via `relative_q10_matrix` + `compose_stock_matrix` against verified `STOCK_A0`/`STOCK_A1`/`STOCK_B2` (checked by unit test `live_mod_derives_a6400_8257_only_when_stock_matches`).
- **Built `FilmSimulations.mod` (13 looks, `movie_pp8_embedded: true`, `skipped: []`):**
  - `mods/film_sims/FilmSimulations.mod` (`a6400,a6400_8257`): `93,632 B`, sha256 `477a9d62804bc0dceea799c2b2e87ef6919fab611893b300118d6f4024e2c2f4`.
  - `mods/ilce_7c_203/FilmSimulations.mod` (`a7c_203`): `93,196 B`, sha256 `7355be4e949af9975e73415d9fe9b2c30518bef2585fbce6566f1be8579a6efb`.
  - `mods/ilce_7m3/FilmSimulations.mod` (`a7m3_404`, `ec_is_u16 = true`): `93,196 B`, sha256 `5ec75b87b24fa644e9847d33589a15562015a73ad2b2e80bf3f2f245a15562b46`.
  - Unicorn `mods/film_sims/live_picker/test_mod_v2_unicorn.py`: `60` tests PASS (`0` skipped).
- **Universal `FilmPost.mod` (`-mfpu=vfpv3-d16`, zero NEON):**
  - Updated `build_macos.sh` to enforce `-mfpu=vfpv3-d16` for `ilce_7m3_404` and `universal`, built `mods/film_sims/film_post_mod/FilmPost.mod` (`43,632 B`, 5 targets, sha256 `da1c49a2a594b91ef377e58232b855830bcb222452bcd5f06ce4171a399681ae`).
  - Updated `test_mod_v2_unicorn.py` (`set_cfg` 5-item `FP_RUNTIME_MODE` support + all 5 targets under `--target universal`); all 5 targets (`ilce_6400`, `ilce_6400_8257`, `ilce_6400a`, `ilce_7c_203`, `ilce_7m3_404`) passed `ALL UNICORN CHECKS PASSED`.

## 3. `SLog3Ext.mod` & `BitrateBoost.mod` macOS Builds, CI Wiring, and Mod Manager

- Created `mods/slog3_ext/build_macos.sh` and `mods/bitrate_boost/build_macos.sh` (`llvm@22` `clang -mfpu=vfpv3-d16 -fno-jump-tables`, zero relocs, zero helpers, zero NEON).
- Built and verified SMOD v2 payloads:
  - `mods/ilce_7c_203/SLog3Ext.mod`: `1,628 B`, sha256 `fa0e5f2a09b412fb733269cb11f612e87ed00e758f5d80ba40e7eb7142cf65f5`.
  - `mods/ilce_7m3/SLog3Ext.mod`: `1,628 B`, sha256 `2b7c18a4ab916d83007a643f7eed0027eeaa2a5bd6cbee7a5bf9d8c095b06d9e`.
  - `mods/ilce_7c_203/BitrateBoost.mod`: `5,252 B`, sha256 `050c37c67f89e0d0f18860dd28a168daa6d65633706a1686817fc35b294cc01a`.
  - `mods/ilce_7m3/BitrateBoost.mod`: `5,252 B`, sha256 `fecf9267dc9e297dbe70fdbde3471619e963e05f2be87f5845a5662b3e4798cc`.
- Wired `slog3_ext` and `bitrate_boost` builds for `ilce_7c_203` and `ilce_7m3_404` into `.github/workflows/ci.yml` and exposed `film_simulations`, `film_post`, `slog3_ext`, and `bitrate_boost` in [catalog.py](../../src/a6400/mod_manager/catalog.py) for both `ilce_7c_203` and `ilce_7m3`.

## 4. `ctrl2key3.S` Shrunk to 264 Bytes for `ILCE-7M3` FW 4.04

- Inlined `post` into `keypad`'s press/release loop in [ctrl2key3.S](../../mods/remote_keypad/ctrl2key3.S), shrinking the assembled body from `274 B` to **`264 B`** (fitting inside `a7m3_404`'s `268 B` `CtrlCode2InputKey` window from `E0833`).
- Verified with `verify_c2k3.py` against `a6400` `libInfraRemote.so`:
  - `part 1: stock non-zero results 126; differences 0 []`
  - `part 2: keypad codes x 256 values, bad cases 0 []`
  - `part 3: adv_hook at 0xb5ba ... OK` -> `VERDICT PASS`.

## 5. `ILCE-7C` FW 2.03 `libInfraRemote.so` Extraction & Architectural Boundary

- Extracted `lib/libInfraRemote.so` from `Update_ILCE7CV203.dmg` into git-ignored `artifacts/ilce7c-203/libInfraRemote.so` (`8,692,096 B`, sha256 `86f9ef5109233102b5e574412007b04aebfdad6e3e0e6cf9f256bc04a2bad858`) via `fwtool.py` (`uv run --with pyyaml --with pycryptodomex`).
- Static ELF/Capstone inspection shows `ILCE-7C` FW 2.03 uses the `8.69 MB` `MrpwDeviceManager` architecture rather than `ILCE-6400`/`ILCE-7M3`'s `InfraRemoteUsb::CtrlCode2InputKey` + `blx memcpy` layout:
  - `InfraRemote::actionControlDevice`: `0x67F549` (`404 B`, dispatches via `0x67C58C`).
  - `MrpwDeviceManager::MakeSupportedCodeList`: `0x68EB31` (`32 B`), `MrpwDeviceManager::MakeSupportedCodeListFromBoard`: `0x693025` (`224 B`, `std::vector` push_back via PLT `0x669E3C`).
  - `InfraRemoteUtil::SendEvtToInput`: `0x68287D` (`284 B`, queue `0x7A0020`, `osal_valloc_msg_wait` PLT `0x65FEEC`, `osal_snd_msg` PLT `0x67412C`).
- Therefore `ctrl2key3.S` / `kpguard3` is not a drop-in patch on `a7c_203` and stays fail-closed pending a dedicated `MrpwDeviceManager` port.

## 6. Remaining Boundaries

- `a7m3_404` `pa_to_va_va`, `pp_*_pa` (`PP8` auto-switch), `movie_nr`, `liveview_quality`, and `a7m3_404` `kpguard3` / `libInfraRemote.so` build+verify stay open for a host with private FW `4.04` binaries / QEMU.
- Physical camera hardware qualification for `ILCE-7C` FW `2.03` and `ILCE-7M3` FW `4.04` remains gated on camera availability and go-ahead.
