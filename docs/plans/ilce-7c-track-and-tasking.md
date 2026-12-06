# Sony a7C (`ILCE-7C`) — Track Description & Tasking (FW 2.00 + FW 2.03)

## 1. Objective & Target Matrix

Bring **Sony ILCE-7C (a7C)** (`CXD90045`, 4x Cortex-A5, 24 MP Full-Frame) to full offline emulation, Mod Loader v2, and universal mod parity (`FilmSimulations.mod`, `FilmPost.mod`, `MenuTouchFull.mod`, `FocusBracket.mod`, and Mod Manager) across **both** retail firmware builds:

| Property | FW 2.00 (`8.2.6.0`) | FW 2.03 (`8.2.7.6`) |
| :--- | :--- | :--- |
| **Updater / Build** | `Update_ILCE7CV200.exe` (`39119_05.2021111501`) | `Update_ILCE7CV203.exe` (`e382c3de...`) |
| **Kernel** | `3.0.27_nl-rt106+` (Nov 15 2021) | `3.0.27_nl-rt106+` (`01d72291...`) |
| **`av-cam.bin`** | ORIL v4 (`0x635c6000`) | `0c77df57...` (17,398,676 B, ORIL v4 `0x635c6000`) |
| **`viewUnified2.so`** | `1e524d4e...` (`MENU_REFRESH_OFF = 0x7fada8`) | `236532d4...` (`MENU_REFRESH_OFF = 0x801688`) |
| **`libObj.so`** | `ac07a5df...` (`EventManager::push = +0x89a0bd`) | `a05b335e...` (`EventManager::push = +0x8a1895`) |
| **`libtestcmd.so`** | `ebd2afaa...` (cave `+0x2800`) | `c0f79975...` (cave `+0x2800`) |
| **`mlv2` target** | `MLV2_TARGET_A7C` (`--target a7c`) | `MLV2_TARGET_A7C_203` (`--target a7c_203`) |
| **USB Debugger** | Verified on live camera (`senser_ff01`, `usb_extcmd.ko` + `libusbcmd.so`) | Unverified (`usb_extcmd.ko` `050ff391...` / `libusbcmd.so` `23b94deb...` drifted from 2.00) |
| **`bionz-target` profile** | Not yet created (`a7c.toml`) | Not yet created (`a7c_203.toml`) |

---

## 2. Baseline Already Completed

- **USB Debugger (FW 2.00):** `qualification="verified"` in [usb_debugger_compat.py](../../src/a6400/targets/usb_debugger_compat.py); live read-only telemetry captured in [ilce-7c-fw200-serviceshell-telemetry.md](../evidence/notes/ilce-7c-fw200-serviceshell-telemetry.md) and [ilce-7c-fw200-usb-and-sd-ground-truth.md](../evidence/notes/ilce-7c-fw200-usb-and-sd-ground-truth.md) (MMIO, `/proc/udm/input`, `/proc/osal/uipc`, USB descriptors, SD snapshot).
- **Mod Loader v2 (`mlv2`):**
  - FW 2.00 (`MLV2_TARGET_A7C`): wired in [mlv2.h](../../tools/native_camera/mlv2/mlv2.h), [a7c_layout.py](../../tools/native_camera/mlv2/a7c_layout.py), and verified in Unicorn ([test_mlv2_a7c_guard_unicorn.py](../../tools/native_camera/mlv2/test_mlv2_a7c_guard_unicorn.py), [test_mlv2_a7c_unicorn.py](../../tools/native_camera/mlv2/test_mlv2_a7c_unicorn.py)) and QEMU ([E9318](../evidence/9318-ilce-7c-mod-loader-core-load-cpu-pin-and-menu-relayout.md)), including `MLV2_FLUSH_CPU_MASK = 0x3` (keeping cache flush off CPUs 2-3 owned by `av-cam`).
  - FW 2.03 (`MLV2_TARGET_A7C_203`): C target wired across `mlv2.h`, `core.c`, `mlv2_guard.c`, `mlv2_trampoline.S`, `build_macos.sh`, `build_wsl.sh`, `package.py`, and [test_mlv2_a7c203_layout.py](../../tests/test_mlv2_a7c203_layout.py).
- **QEMU `sony-a7c`:** Converged into [sony_a6400.c](../../emulators/qemu-a6400/qemu-overlay/hw/arm/sony_a6400.c) (`SonyBodyProfile`), [cxd90045_cam.c](../../emulators/qemu-a6400/qemu-overlay/hw/misc/cxd90045_cam.c), and [cxd90014_vph.c](../../emulators/qemu-a6400/qemu-overlay/hw/misc/cxd90014_vph.c) ([E0828](../evidence/0828-ilce-7c-203-sony-a7c-bringup-and-phase3-boundaries.md)): boots FW 2.03 cleanly to `im.elf`, double-buffered OSD (`[VPH] ch53`), `[VPH] ch51` YUV liveview bars, and FAT32 `pcie-sd0` mount with Sony DB creation.
- **Static Profile (FW 2.00):** [ilce7c-fw200-8260.json](../../tools/fw_profiles/profiles/ilce7c-fw200-8260.json) auto-resolved 35/45 static sites (including 20/29 `MenuTouchFull` sites and `libmpr.so` identity).

---

## 3. Detailed Workstreams & Tasking

### Workstream A — `sony-a7c` QEMU Interactive & Media Bring-Up
*Goal: Make `-M sony-a7c` fully interactive (menus, mods, capture, snapshots) for both FW 2.00 and FW 2.03 without regressing `-M sony-a6400`.*

- **A1. Unblock post-`ch51` shooting-mode UI keys (`F2` in [qemu-a7c.md](../map/qemu-a7c.md)) [HIGHEST PRIORITY]**
  - *Symptom:* After `[VPH] ch51` liveview starts on FW 2.03, the OSD settles to a minimal `P` badge and keys (`m` MENU, `p` PLAY, `f` Fn, `up` DISP, `5` Mode Dial) produce `changed=False` in `screendump` despite active slot-A polling (`tx21=190` in 8 s).
  - *Action:* Cross-check FW 2.00 live `/proc/udm/input` keyconfig capture against `sony_a6400_rear_key` / `sony_a6400_submicro_patch_slot_a` and GPIO/ADC1 channels in [sony_a6400.c](../../emulators/qemu-a6400/qemu-overlay/hw/arm/sony_a6400.c); trace the key event path in `im.elf` / `libObj.so` (sub-micro slot-A -> UDM -> `EventManager::push`) to find why keys stop transitioning UI state after `ch51`.
  - *Done when:* `m` opens `MENU`, navigation reaches `MENU -> Shooting -> Drive Mode` / `Setup -> Format`, `p` enters Playback, and `mlv2` Tab 7 (`Mods`) is reachable interactively in `-M sony-a7c`.
- **A2. Root-cause the ~80 s "Camera Error" dialog (`F1`, [E9317](../evidence/9317-ilce-7c-camcore-sequence-errors-and-s-ele-refresh-assert.md)) & 123 s Watchdog reset**
  - *Action:* Break on the error-dialog request on FW 2.00; isolate `A7C_SGC3`, `A7C_VPH_AIF_BUSY_US`, and `A7C_SG_CLOCK_HZ` one at a time; trace why `cxd4115-wdt: ch0` expires at ~123 s on FW 2.03 when `WATCHDOG=1`.
  - *Done when:* Observer-free 180 s+ `-M sony-a7c` run stays on live view with zero "Camera Error" dialogs and `WATCHDOG=1` enabled.
- **A3. Unblock `savevm`/`loadvm` and Still/Movie Capture Pipelines**
  - *Action:* Fix the `loadvm` resume page domain fault at `0x6377ad8a` (`[0x64280bac+0x38]==0` in `pbl_aif_set_func`, likely missing VMState subsection field); trace why two-stage shutter (`s` -> `spc`) blanks `vph` with zero `[CAIF]`/`[JPEG]` output and why `r` produces zero `[IMOLA]`/`.MP4` output.
  - *Done when:* Warm `loadvm` resumes cleanly with zero faults, and still capture writes a valid `.JPG` (required to test `FilmPost.mod` Follow mode in QEMU).

---

### Workstream B — `mlv2` FW 2.03 Verification & CI Coverage
*Goal: Bring `MLV2_TARGET_A7C_203` to the same Unicorn + QEMU verification bar as `MLV2_TARGET_A7C` (FW 2.00).*

- **B1. Add FW 2.03 `mlv2` Unicorn Guard & Shim+Core Harnesses (`[DONE — E0831]`)**
  - *Action:* Add `tools/native_camera/mlv2/test_mlv2_a7c203_guard_unicorn.py` and `tools/native_camera/mlv2/test_mlv2_a7c203_unicorn.py` (mirroring the FW 2.00 harnesses) checking all 3 hook sites (`0x800bc0`, `0x800ff8`, `0x8015bc`), `MENU_REFRESH_OFF` (`0x801688`), `rect_tbl{1,2}_slot6`, `EventManager::push` (`+0x8a1895`), cross-target rejection (FW 2.00 guard rejects FW 2.03 binary and vice versa), and `MLV2_FLUSH_CPU_MASK = 0x3`.
  - *Done when:* Both Unicorn harnesses pass 100% against packaged FW 2.03 binaries and `a7c` + `a7c_203` are built in CI (`Native Probes (ARMv7)`). *(Completed in [E0831](../evidence/0831-ilce-7c-203-mlv2-unicorn-mtf-and-mod-manager.md).)*
- **B2. Verify `mlv2` + `FocusBracket.mod` live in `-M sony-a7c` (depends on A1 + built `qemu-system-arm`)**
  - *Action:* Boot `-M sony-a7c` with `MLV2.TAR`, open `MENU -> Mods`, verify `core_load`, `SMNU` submenu relayout, and `FocusBracket.mod` toggle ON/OFF on both FW 2.00 and FW 2.03.

---

### Workstream C — Universal `FilmSimulations.mod` & `FilmPost.mod` Port (FW 2.00 + FW 2.03)
*Goal: Pack `a7c` (FW 2.00) and `a7c_203` (FW 2.03) directly into the single universal `TGT1`/`LVM2` `FilmSimulations.mod` and `FilmPost.mod` binaries alongside `a6400` and `a6400_8257`.*

- **C1. Extract Full-Frame ISP PAs & Stock Tables (`av-cam.bin` + live `sony-a7c` RAM)**
  - For **each** build (`a7c` FW 2.00 and `a7c_203` FW 2.03):
    - **Identity:** `avcam_sha256`, `oril_b8`, `oril_bc` (verify `ORIL` header at PA `0x035C6000`).
    - **Photo ISP:** `ec_gamma_pa`, `fc_gamma_pa`, `color_a0_pa`, `color_a1_pa`, `color_b2_pa`, `refadr0_pa`, `cc_tuning_pa`, `color_mode_va`.
    - **Movie ISP (`LVM2`):** `record31_ec_pa`, `color_b8_pa`, `movie_cc_pa`, `pp_mode_pa`, `pp_color_mode_pa`, `pp_gamma_type_pa`, `cc_out{0,1}_idx_pa`, `cc_out{0,1}_copy2_pa`, `cc_buf_idx_pa`.
    - **Full-Frame Stock Baseline:** Extract A7C's **own** stock `EC_REC28`, `FC_TBL0`, `RECORD31_EC_SLOG3`, and `STOCK_A0`/`A1`/`B2`/`B8` matrices from A7C `av-cam.bin` / live `pmemsave` (do **not** reuse APS-C `stock_a6400_8257` — A7C uses a 24 MP full-frame sensor).
- **C2. Extract `libObj.so` UI/Render Hooks & `libmpr.so` Still Hooks**
  - For **each** build (FW 2.00 `ac07a5df...`, FW 2.03 `a05b335e...`):
    - `event_push_va` / `orig_bytes` / `resume_va` (already known: `+0x89a0bd` for 2.00, `+0x8a1895` for 2.03).
    - `render_end_va` (post-GPU OSD update), `ppf_submit_va` + `pa_to_va_va` (pre-PPF Morton-tiled Video overlay), `view_mgr_va` + `id_gen_get_va` (Live View vs MENU/Gallery detection), and `osd_a_pa` / `osd_b_pa` (e.g., FW 2.03 `[VPH] ch53` observed `0x22ab2000` / `0x22b48000` in `E0828` — verify against `/proc/<im.elf>/maps`).
    - `libmpr.so` `write_still_va` + `encode_still_va` and 12-byte prologues (for `FilmPost.mod`).
- **C3. Wire `a7c.toml` + `a7c_203.toml` into `bionz-target`, `bionz-preset`, `bionz-cli`, and `FilmPost.mod`**
  - Add `apps/isp-studio/crates/bionz-target/profiles/{a7c,a7c_203}.toml` and register them in [bionz-target/src/lib.rs](../../apps/isp-studio/crates/bionz-target/src/lib.rs).
  - Add `stock_a7c.rs` / `stock_a7c_203.rs` + `TargetAddrs` in [bionz-preset/src/lib.rs](../../apps/isp-studio/crates/bionz-preset/src/lib.rs) and wire `prepare_pp8_movie_table` in `bionz-fit`/`bionz-cli`.
  - Rebuild universal `FilmSimulations.mod` (`--targets a6400,a6400_8257,a7c,a7c_203`) and universal `FilmPost.mod` (adding `a7c` + `a7c_203` `TGT1` entries in [mods/film_sims/film_post_mod/build_macos.sh](../../mods/film_sims/film_post_mod/build_macos.sh)).
  - **CPU affinity check:** Audit `film_sim_live_template.c` and `film_post_mod.c` to ensure no thread/flush pins onto CPUs 2-3 (`exec.coremode=1`).
- **C4. Verification**
  - Cargo workspace tests (`bionz-target`, `bionz-preset`, `bionz-fit`, `bionz-cli`), `dynamic_eval --check-budgets` (Photo + Video PP8 color/gamut checks against A7C stock matrices), Unicorn tests in `mods/film_sims/live_picker/test_mod_v2_unicorn.py` and `mods/film_sims/film_post_mod/test_mod_v2_unicorn.py`, and QEMU `-M sony-a7c` live-picker OSD + ISP RAM read-back verification.

---

### Workstream D — `MenuTouchFull.mod` & Mod Manager Integration
*Goal: Give a7C users 1-click Mod Manager installs and full touch UI support (including `.live_touch_cb` for the FilmSim ribbon).*

- **D1. Port `MenuTouchFull.mod` (`TARGET_A7C` `[PARTIAL: 20/29]` + `TARGET_A7C_203` `[DONE — E0831]`)**
  - FW 2.03 (`TARGET_A7C_203`): all 29/29 `MTF.*` sites resolved against unpacked FW 2.03 binaries, wired into [menu_touch_full.c](../../mods/menu_touch_full/menu_touch_full.c) + [reference_layout_ilce7c_203.txt](../../tools/native_camera/mlv2/reference_layout_ilce7c_203.txt), built to [MenuTouchFull.mod](../../mods/ilce_7c_203/MenuTouchFull.mod), verified in [test_mtf_v2_unicorn.py](../../mods/menu_touch_full/test_mtf_v2_unicorn.py), and wired into CI ([E0831](../evidence/0831-ilce-7c-203-mlv2-unicorn-mtf-and-mod-manager.md)).
  - FW 2.00 (`TARGET_A7C`): 9 of 29 `MTF.*` sites (`WGT_INH_MODE`, `MENU_MAIN_STATE`, `POPUP_OPEN`, `POPUP_CANCEL`, `POPUP_UP`, `POPUP_DOWN`, `POPUP_SET_ROW`, `POPUP_APPLY`, `NODE_IDX_CHILD`) remain unverified without local FW 2.00 binaries (the other 20 are in [ilce7c-fw200-8260.json](../../tools/fw_profiles/profiles/ilce7c-fw200-8260.json)). Kept fail-closed until FW 2.00 binaries are available.
- **D2. Wire `ilce_7c` & `ilce_7c_203` into Mod Manager (`[DONE — E0831]`)**
  - Added `"ilce_7c"` (FW `2.00`, `FocusBracket.mod`) and `"ilce_7c_203"` (FW `2.03`, `MenuTouchFull.mod`, `sd_boot_only`) to `SUPPORTED_CATALOG_TARGETS` in [catalog.py](../../src/a6400/mod_manager/catalog.py), `SUPPORTED_MLV2_TARGETS` in [tools_bundle.py](../../src/a6400/mod_manager/tools_bundle.py), `TARGET_MLV2_LAYOUTS` in [camera_service.py](../../src/a6400/mod_manager/camera_service.py), [usb_debugger_compat.py](../../src/a6400/targets/usb_debugger_compat.py), and [mod_manager_ui](../../tools/mod_manager_ui/index.html) (verified in [E0831](../evidence/0831-ilce-7c-203-mlv2-unicorn-mtf-and-mod-manager.md); universal `FilmSimulations.mod` / `FilmPost.mod` catalog entries remain gated on Workstream C).

---

## 4. Verification Ladder & Hardware Safety Rules

1. **Static & Unit:** `a7c_layout.py` checks, `bionz-target` profile tests, `bionz-preset` `TGT1`/`LVM2` tests, `test_mlv2_target_wiring.py`, `knowledge_map check`, `ci_check --summary` (`6/6 PASS`).
2. **Unicorn:** `test_mlv2_a7c*_guard_unicorn.py`, `test_mlv2_a7c*_unicorn.py`, `live_picker/test_mod_v2_unicorn.py`, `film_post_mod/test_mod_v2_unicorn.py`, `test_mtf_v2_unicorn.py`.
3. **QEMU (`-M sony-a7c`):** Observer-free boot, `mlv2` `core_load`, `MENU -> Mods` toggle, OSD badge/ribbon render (Stills + Video), ISP RAM write/restore, zero faults, `data_dir_unchanged: true`.
4. **Physical `ILCE-7C` (read-only preflight first):**
   - Confirm exact firmware version (`2.00` vs `2.03`) and `/proc/<im.elf>/maps` library SHA-256s.
   - Verify `ORIL` header (`0x035C6000`) and stock ISP tables via single-page `ro_page` (`SIGBUS`-guarded, passing `tools/devmem_policy.py` — never bulk `/dev/mem` scans per `E0314`/`E0647`).
   - Test one mod at a time in RAM-only mode (`MenuTouchFull` -> `FilmSimulations` -> `FilmPost`), verifying stock restore on `OFF` and power cycle.

---

## 5. Recommended Execution Order (Parallelizable)

```mermaid
flowchart LR
    A1["A1: Fix post-ch51 UI keys (sony-a7c QEMU)"] --> B2["B2: QEMU mlv2 + Mods tab test"]
    A1 --> A3["A3: Fix loadvm + Still/Movie capture"]
    B1["B1: FW 2.03 mlv2 Unicorn harnesses"] --> B2
    C1["C1: Extract a7c/a7c_203 ISP PAs & full-frame stock tables"] --> C3["C3: bionz-target + universal FilmSimulations & FilmPost"]
    C2["C2: Extract libObj + libmpr hooks"] --> C3
    C3 --> C4["C4: Cargo + dynamic_eval + Unicorn + QEMU verify"]
    B2 --> C4
    D1["D1: Port MenuTouchFull (9 remaining MTF sites)"] --> D2["D2: Mod Manager ilce_7c wiring"]
    C4 --> D2
```

- **Can run in parallel immediately:** `B1` (FW 2.03 Unicorn harnesses), `D1` (9 remaining `MenuTouchFull` sites), and remaining `A2`/`A3` liveview post-wizard stability & still/movie file output.
- **Completed in E0831 (2026-12-05):**
  - `A1`: Unblocked `MENU`/`Playback` UI keys on `-M sony-a7c` FW 2.03 (default card-reader ID without `0x8750+0x8751`, MBR FAT32 `sd0.img`, wizard + DB dismissal); added `RECIPE=ilce_7c` to `emulators/qemu-a6400/run.sh`.
  - `A2` (partial) & `A3` (partial): Pre-wizard `watchdog=on` survived `146.36 s` guest uptime with 0 WDT resets; `savevm`/`loadvm` succeeded with 0 `0x6377ad8a` fault and `PRIVATE/M4ROOT` DB creation (still/movie file output & `Fn` key remain open).
  - `C1`–`C4`: Extracted FW 2.03 ISP PAs, full-frame `STOCK_A0/A1/B2/B8`, `movie_cc_dispatch_va` (`0x63DFD1D8`), `libObj.so`/`libmpr.so` hooks (`WriteStill+10` `0x6079`), emitted `stock_a7c_203.rs`, wired `a7c_203.toml` + fail-closed `a7c.toml` into `bionz-target`/`bionz-preset`/`bionz-cli` and `FilmPost.mod` (`build_{wsl,macos}.sh`, `film_post_trampoline.S`). (`cargo test` and `pa_to_va_va`/`pp_*`/`cc_out*` remain open.)
- **Completed in E0834 (2026-12-06):**
  - Resolved `pa_to_va_va = 0x0649F221` via [find_pa_to_va.py](../../tools/research/find_pa_to_va.py), fixed `bionz-target` `avcam_sha256` default (`cargo test --workspace` pass), built `mods/ilce_7c_203/FilmSimulations.mod`, `SLog3Ext.mod`, and `BitrateBoost.mod`, verified universal `FilmPost.mod` in Unicorn (`ilce_7c_203`), and exposed all 4 in Mod Manager `catalog.py`.
- **Completed in E0835 (2026-12-06):**
  - Unicorn-verified shipped `mods/ilce_7c_203/FilmSimulations.mod` (photo + movie), ported and built `ModsTabLook.mod`, `Arrivederci.mod`, and `RearLcd60fps.mod` for `ilce_7c_203` (with `RearLcd60fps.mod` Unicorn-verified against real FW 2.03 `libbackup.so`), wired `a7c_203` into `BIONZ Look Lab` (`bionz-app`) and `package_mlv2_sd.py` (`MLV2.TAR`), and inspected `a7c_203` `WiFiSync` binaries (`libInfraFsys.so` = `zve10-fw202-8276`, `libmpr.so` `ConPutWriteStill` `0x89d669`, `im.elf` = `ilce6400a`).
