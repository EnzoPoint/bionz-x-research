# ILCE-7C (FW 2.03) & ILCE-7M3 (FW 4.04) — `FilmSimulations.mod`, `FilmPost.mod`, & Video/Remote Unblock Plan

*Scope: Complete live Photo/Movie `FilmSimulations.mod`, universal `FilmPost.mod`, `pa_to_va_va` / `PP8` resolution, and shared video/remote mod parity (`slog3_ext`, `bitrate_boost`, `movie_nr`, `liveview_quality`, `remote_keypad`) for both `ILCE-7C` FW 2.03 (`a7c_203`) and `ILCE-7M3` FW 4.04 (`a7m3_404`) on this Windows + WSL machine (independent of Workstreams B and D).*

---

## 1. Current Blocker Matrix

| Capability | `ILCE-7C` FW 2.03 (`a7c_203`) | `ILCE-7M3` FW 4.04 (`a7m3_404`) |
| :--- | :--- | :--- |
| **Profile state** | [a7c_203.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7c_203.toml) (`addresses_known = true`) | [a7m3_404.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml) (**`addresses_known = false`**) |
| **EC table format** | `u32[96]` (384 B) — already compatible | **`u16[96]` (192 B) — BLOCKED** (`write_table(..., 96, 4)` would overrun 192 B) |
| **Live OSD (`pa_to_va_va`)** | `0` (unverified — disables OSD banner/picker overlay) | `0` (unverified — disables OSD banner/picker overlay) |
| **PP8 auto-switch (`pp_*`)** | Wired (`0x044B62E8`/`0x044B62EC`/`0x044B630D`, [E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) | Wired (`0x045FF904`/`0x045FF908`/`0x045FF929`, [E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) |
| **Runtime `cc_out*` (`movie_cc_dispatch_va`)** | `0x63DFD1D8` + static `cc_out0/1` (`0x04457EA0`..`0x04459722`) verified | `0x63D9348A` + static `cc_out0/1` (`0x043AB8A0`..`0x043ACF12`) verified |
| **`FilmPost.mod` standalone** | Wired (`ilce_7c_203`), unbuilt/untested in Unicorn | Wired (`ilce_7m3_404`), unbuilt/untested in Unicorn |
| **`FilmPost.mod` universal (`TGT1`)** | **BLOCKED** (`WriteStill+10` is `0x6079`, template hardcodes `0x603a`) | Compatible (`WriteStill+10` is `0x603a`) |
| **`slog3_ext`** | `RECORD31_EC_SLOG3_PA = 0x03EBF190` (`u32[96]`) mapped; mod unported | `RECORD31_EC_SLOG3_PA = 0x03E7D90C` (`u16[96]`) mapped; mod needs `u16` stride |
| **`bitrate_boost`** | `config_start_param_avc` unmapped on `0c77df57...` | `config_start_param_avc` mapped ([E0823](../evidence/0823-ilce-7m3-config-start-param-avc-bitrate-table-full-map.md)); 50M→100M & mod wiring open |
| **`movie_nr`** | Ported (`TARGET_ILCE7C_203`), zero NEON, Unicorn ON+OFF pass ([E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) | Ported (`TARGET_ILCE7M3_404`), zero NEON, Unicorn ON+OFF pass ([E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) |
| **`liveview_quality` (`LVQ+`)** | Ported (`OBJ_PA=0x0444FF58`), zero NEON, Unicorn pass ([E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) | Ported (`OBJ_PA=0x043A43DC`), zero NEON, Unicorn pass ([E0839](../evidence/0839-a7c-203-and-a7m3-404-pp8-ccout-movienr-lvq.md)) |
| **`remote_keypad` (`kpguard3`)** | `libInfraRemote.so` offsets unextracted | `libInfraRemote.so` offsets unextracted |

---

## 2. Workstream U1 — Unblock `ILCE-7M3` 4.04 `FilmSimulations.mod` (`u16[96]` EC Stride)

1. **Extend `live_payload` & `film_sim_live_template.c` with explicit EC stride:**
   - In [film_sim_live_payload.h](../../mods/film_sims/live_picker/film_sim_live_payload.h), append an opt-in tail field (e.g. `uint32_t ec_is_u16;` or `ec_stride` inside `targets[]` / tail descriptor so all existing `LVL1`/`LVT1`/`LVM2` offsets stay backward-compatible; default `0` = `u32[96]` 4-byte writes).
   - In [film_sim_live_template.c](../../mods/film_sims/live_picker/film_sim_live_template.c), when `ec_is_u16` is set for the active target, write `96` entries of `uint16_t` (`write_table(..., 96, 2, ...)` or cast `uint32_t` entries down to `uint16_t` with range check `<= 0xFFFF`) for both `ec_gamma_pa` (`0x03E7F7E2`) and `record31_ec_pa` (`0x03E7D90C`), leaving the adjacent exponent table `[0x3, 0x3, 0x4, 0x4, 0x3, 0x3, 0x3, 0x4]` at `+192` untouched.
2. **Rebuild & lock the prebuilt template assets:**
   - Run `wsl.exe -d Ubuntu-24.04 -- bash mods/film_sims/live_picker/build_live_template_wsl.sh` to regenerate `apps/isp-studio/crates/bionz-preset/assets/film_sim_live_template.mod` and `.json`.
   - Verify `-mfpu=vfpv3-d16` / zero-NEON instructions in the compiled `.elf` for `ILCE-7M3` Cortex-A5 compatibility.
3. **Wire `ec_is_u16` into `bionz-target` & `bionz-preset`:**
   - Add `#[serde(default)] pub ec_is_u16: bool` to `TargetFile` ([bionz-target/src/lib.rs](../../apps/isp-studio/crates/bionz-target/src/lib.rs)) and `TargetAddrs` ([bionz-preset/src/lib.rs](../../apps/isp-studio/crates/bionz-preset/src/lib.rs)).
   - Update `smod_v2.rs` to populate the new payload field and validate `u16` range when `ec_is_u16 == true`.
   - Update `movie_variant_for` in [bionz-preset/src/lib.rs](../../apps/isp-studio/crates/bionz-preset/src/lib.rs) and `movie_target` in [bionz-cli/src/main.rs](../../apps/isp-studio/crates/bionz-cli/src/main.rs) to admit `"a7m3_404"` using `stock_a7m3_404::RECORD31_EC_SLOG3` (widened to `u32` for comparison).
   - Flip `addresses_known = true` in [a7m3_404.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml).
4. **Verify in Unicorn:**
   - Extend [test_mod_v2_unicorn.py](../../mods/film_sims/live_picker/test_mod_v2_unicorn.py) with an `a7m3_404` `u16[96]` EC write test confirming `0x03E7F7E2..+192` and `0x03E7D90C..+192` are patched accurately and bytes `+192..+384` (exponent table) remain byte-identical.

---

## 3. Workstream U2 — Resolve `pa_to_va_va` and `PP_*` (`PP8` Auto-Switch) for Both A7C 2.03 & A7III 4.04

1. **Locate `pa_to_va_va` in `libObj.so` (both bodies):**
   - Identify the `pa_to_va(uint32_t pa) -> uint32_t va` helper inside `~/a7c-203-bins/libObj.so` (`a05b335e...`) and `~/a7m3-404-bins/libObj.so` (`1117453a...`) by tracing callers of `/proc/udm/ma_memspace_info` or `DMP_2D_*` physical-to-virtual translation (cross-referencing `a6400` 8.2.5.7 `0x06448151` under `REF_LIBOBJ_BASE = 0x05D18000`).
   - Verify each candidate Thumb function in Unicorn against a synthetic `ma_memspace` / OSD PA (`0x22AB2000` on A7C 2.03, `0x22A80000` on A7III 4.04) before recording `pa_to_va_va` in [a7c_203.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7c_203.toml) and [a7m3_404.toml](../../apps/isp-studio/crates/bionz-target/profiles/a7m3_404.toml) (plus `known_target()` in `bionz-preset`).
2. **Locate `pp_mode_pa`, `pp_color_mode_pa`, `pp_gamma_type_pa` via live QEMU `pmemsave` diffs (both bodies):**
   - Since `MENU` navigation is verified on both `-M sony-a7c` ([E0829](../evidence/0829-ilce-7c-203-interactive-capture-and-film-sim-target-wiring.md)) and `-M sony-a7m3` ([E0830](../evidence/0830-ilce-7m3-404-interactive-capture-and-film-sim-target-wiring.md)):
     1. Boot each body from liveview / `lv_test`, capture `pp_off.bin` (`pmemsave 0x035C6000 0x01C00000`).
     2. Navigate `MENU` to `Picture Profile` and select `PP8` (S-Log3 / S-Gamut3.Cine), capture `pp_8.bin`.
     3. Diff `pp_off.bin` vs `pp_8.bin` for the `u32` `PP_Mode` (`0 -> 8`), `u32` `PP_ColorMode`, and `u8` `PP_GammaType` transitions (matching the `a6400_8257` `0x04407DD8` / `0x04407DDC` / `0x04407DFD` layout).
   - Optionally attach a bounded `qemu_tcg_trace` probe at `movie_cc_dispatch_va` (`0x63DFD1D8` on A7C 2.03, `0x63D9348A` on A7III 4.04) under Movie mode to observe `*(r1 + 0xC)` (`cc_out0_*` / `cc_out1_*`).

---

## 4. Workstream U3 — Build, Unicorn-Verify, & Unify `FilmPost.mod`

1. **Build standalone `.mod`s in WSL:**
   - Run `bash mods/film_sims/film_post_mod/build_wsl.sh --target ilce_7c_203` -> `FilmPost_ilce7c_203.mod`.
   - Run `bash mods/film_sims/film_post_mod/build_wsl.sh --target ilce_7m3_404` -> `FilmPost_ilce7m3_404.mod`.
   - Confirm zero NEON instructions (`arm-linux-gnueabi-objdump -d`) in both outputs.
2. **Unicorn hook-replay verification:**
   - Replay `fp_hook_write_still` + `fp_orig_write_still` and `fp_hook_encode_still` + `fp_orig_encode_still` against the real extracted `~/a7c-203-bins/libmpr.so` and `~/a7m3-404-bins/libmpr.so` prologues in Unicorn (confirming `0x6079` `str r1, [r7, #4]` on A7C 2.03 and `0x603a` `str r2, [r7, #0]` on A7III 4.04 both return cleanly to `+12`).
3. **Unblock universal `FilmPost.mod` for `ILCE-7C` FW 2.03:**
   - Replace the hardcoded 6th halfword `.short 0x603a` in `fp_orig_write_still` ([film_post_trampoline.S](../../mods/film_sims/film_post_mod/film_post_trampoline.S)) with a symbol-patched halfword (e.g. `fp_orig_ws_hw5` default `0x603a`, patched to `0x6079` in `ilce_7c_203`'s `word_patches` / `TGT1` entry in [build_macos.sh](../../mods/film_sims/film_post_mod/build_macos.sh) and [pack_mod_v2.py](../../tools/research/pack_mod_v2.py)).
   - Re-add `ilce_7c_203` to `universal`'s `targets.json` in [build_macos.sh](../../mods/film_sims/film_post_mod/build_macos.sh).

---

## 5. Workstream U5 — Video & Remote Mod Ports (`ILCE-7C` FW 2.03 & `ILCE-7M3` FW 4.04)

Port the shared `av-cam.bin` video mods and PC Remote mods for **both** bodies (following [E0826](../evidence/0826-ilce-7m3-mod-portability-triage-from-shared-avcam-tables.md), compiled with `-mfpu=vfpv3-d16`, zero NEON, and zero CPU 2-3 pinning):

1. **`slog3_ext`** ([slog3_ext.c](../../mods/slog3_ext/slog3_ext.c), [build_wsl.sh](../../mods/slog3_ext/build_wsl.sh)):
   - **A7C FW 2.03:** Wire `RECORD31_EC_SLOG3_PA = 0x03EBF190` (`u32[96]`).
   - **A7III FW 4.04:** Wire `RECORD31_EC_SLOG3_PA = 0x03E7D90C` with explicit `u16[96]` (stride-2) write support so the exponent table at `+192` is never overwritten.
2. **`bitrate_boost`** ([bitrate_boost.c](../../mods/bitrate_boost/bitrate_boost.c), [build_wsl.sh](../../mods/bitrate_boost/build_wsl.sh)):
   - **A7III FW 4.04:** Wire the `config_start_param_avc` 4K (100M → ~200M) and 1080p (50M → 100M) table addresses already mapped in [E0823](../evidence/0823-ilce-7m3-config-start-param-avc-bitrate-table-full-map.md).
   - **A7C FW 2.03:** Locate the equivalent `config_start_param_avc` table in `~/a7c-203-inputs/av-cam.bin` (`0c77df57...`) and wire both 4K and 1080p rows.
3. **`movie_nr`** ([movie_nr.c](../../mods/movie_nr/movie_nr.c), [build_wsl.sh](../../mods/movie_nr/build_wsl.sh)):
   - Locate `CAMNRMOV` / `CAMNRSTL` NR calculation functions and LIRO working-copy PAs in both `av-cam.bin` images + live `liro_dump_{a,b}.bin` dumps, and wire target descriptors for `a7c_203` and `a7m3_404`.
4. **`liveview_quality` (`LVQ+`)** ([lvqguard.c](../../mods/liveview_quality/lvqguard.c), [build_wsl.sh](../../mods/liveview_quality/build_wsl.sh)):
   - Locate the PC Remote JPEG rate-controller ratio (`T = w*h*2/ratio`) and quality-cap (`40 -> 80`) words in both `av-cam.bin` images (equivalent to [E0826](../evidence/0826-qemu-pc-remote-live-view-jpeg-producer-and-lvq-plus.md) on `a6400`), and verify zero-over-extent framing.
5. **`remote_keypad` (`kpguard3`)** ([kpguard3.c](../../mods/remote_keypad/kpguard3.c), [verify_c2k3.py](../../mods/remote_keypad/verify_c2k3.py), [build_wsl.sh](../../mods/remote_keypad/build_wsl.sh)):
   - Extract `libInfraRemote.so` from both `emmc.img` (`nflasha15_unpacked`) images (`~/a7c-203-unpacked` and `~/a7m3-404-unpacked`), locate `CtrlCode2InputKey` and `MakeSupportedCodeList` offsets/prologues, wire both targets, and run Unicorn exhaustiveness checks (`verify_c2k3.py`) across all `0xD2F1..0xD2FD` and stock codes.

---

## 6. Workstream U4 — Verification Gates

- `python3 -m tools.research.emit_stock_rs_a7c_203 --avcam ~/a7c-203-inputs/av-cam.bin --check`
- `python3 -m tools.research.emit_stock_rs_a7m3_404 --avcam ~/a7m3-404-inputs/av-cam.bin --check`
- Unicorn tests: `mods/film_sims/live_picker/test_mod_v2_unicorn.py` (including `u16[96]` EC test), `FilmPost` hook replay (`ilce_7c_203` and `ilce_7m3_404`), and `mods/remote_keypad/verify_c2k3.py` for both bodies.
- Build & zero-NEON checks (`arm-linux-gnueabi-objdump -d`) for `FilmPost.mod`, `slog3_ext`, `bitrate_boost`, `movie_nr`, `liveview_quality`, and `remote_keypad` (`build_wsl.sh`).
- `python -m unittest tests.test_target_profiles tests.test_mlv2_target_wiring tests.test_repository_layout tests.test_research_status_sync -v`
- `python -m tools.research.knowledge_map build && python -m tools.research.knowledge_map check`
- `python -m tools.research.ci_check --summary` (**6/6 PASS**)
- `cargo test` (via GitHub Actions CI or a host with `cargo`/`rustc` installed) covering `bionz-target`, `bionz-preset`, `bionz-fit`, and `bionz-cli`.
---

## 7. Implementation Status ([E0833](../evidence/0833-a7c-203-and-a7m3-404-filmsim-filmpost-and-video-mod-ports.md))

- **Workstream U1 (`u16[96]` EC stride):** **COMPLETE.** `ec_is_u16` / `tgt_ec_is_u16` wired across `film_sim_live_payload.h`, `film_sim_live_template.c`, `film_sim_live_template.{mod,json}`, `bionz-target`, `bionz-preset`, `bionz-cli`, and `a7m3_404.toml` (`addresses_known = true`, `ec_is_u16 = true`). Verified in Unicorn (`test_ec_is_u16_writes_192_bytes_and_preserves_trailing_bytes`).
- **Workstream U3 (`FilmPost.mod`):** **COMPLETE.** Standalone `ilce_7c_203` (`841f685b...`) and `ilce_7m3_404` (`02c0e465...`) built in WSL (43,320 B, zero NEON) and verified in Unicorn; `fp_orig_ws_w2` (`0x60794608` vs `0x603a4608`) wired into `build_macos.sh` `TARGET_UNIVERSAL`.
- **Workstream U2 (`pa_to_va_va` & `PP8`):** **FAIL-CLOSED.** `pa_to_va_va = 0` and `pp_*_pa = 0` retained on both profiles (`libObj.so` `a6400` reference absent on host; QEMU `-icount` dropped rapid `MENU` keystrokes before reaching `12/14`).
- **Workstream U5 (Video & Remote mods):** **PARTIAL (2/5 ported & built; 3/5 fail-closed).** `slog3_ext` (`0x04620B0C` / `0x0472949C` `u16`) and `bitrate_boost` (`0x03EA59A8` / `0x03E34054`) ported, built in WSL with zero NEON. `remote_keypad` (`a7m3_404` `CtrlCode2InputKey` is 268 B vs `c2k3.bin` 274 B), `movie_nr`, and `liveview_quality` remain fail-closed pending size/runtime resolution.

---

## 8. Follow-Up Completed in [E0839](../evidence/0834-a7c-203-and-a7m3-404-pa-to-va-universal-mods-and-ctrl2key-shrink.md) (2026-12-06)

- **`pa_to_va_va` (`a7c_203`):** Resolved `0x0649F221` via [find_pa_to_va.py](../../tools/research/find_pa_to_va.py) (`--unicorn` PASS) and wired into `a7c_203.toml` + `bionz-preset`.
- **`cargo test --workspace` & `FilmSimulations.mod` / `FilmPost.mod`:** Fixed `#[serde(default)]` on `avcam_sha256` in `bionz-target`; all workspace crates pass `cargo test`. Added IMX410 `resolve_live_table_for_target` derivation in `bionz-cli`, rebuilt `FilmSimulations.mod` for `a6400,a6400_8257`, `a7c_203`, and `a7m3_404` (`60/60` `live_picker` Unicorn PASS), and verified universal `FilmPost.mod` across all 5 targets in Unicorn.
- **`SLog3Ext.mod` & `BitrateBoost.mod`:** Added `build_macos.sh` scripts, built into `mods/ilce_7c_203/` and `mods/ilce_7m3/`, wired into CI, and exposed `film_simulations`, `film_post`, `slog3_ext`, and `bitrate_boost` in Mod Manager `catalog.py`.
- **`remote_keypad` (`ctrl2key3.S`):** Inlined `post` to shrink `c2k3.bin` from `274 B` to **`264 B`** (fitting `a7m3_404`'s `268 B` budget); `verify_c2k3.py` `VERDICT PASS`. Extracted `a7c_203` `libInfraRemote.so` (`8.69 MB`, `86f9ef51...`) and confirmed it uses the newer `MrpwDeviceManager` architecture (`0x693025` / `0x68287D`) rather than `CtrlCode2InputKey` + `blx memcpy` (remains fail-closed).
