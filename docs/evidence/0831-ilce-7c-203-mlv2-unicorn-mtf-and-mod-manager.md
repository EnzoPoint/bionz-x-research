# E0831: ILCE-7C (a7C) FW 2.03 Mod Loader v2 Unicorn Verification, MenuTouchFull Port, and Mod Manager Integration

- **Date:** 2026-12-05
- **Area:** `mods`, `ilce-7c`, `mlv2`, `mod-manager`
- **Status:** `verified-offline` (Unicorn ARMv7 emulation + Python unit/guardrail suites; no physical camera or live QEMU `-M sony-a7c` UI key run)

## 1. Inputs & Provenance

Extracted read-only from `Update_ILCE7CV203.dmg` (`347 MB`, `model=0x91030019`, `ver=2.03`, `Sony CE Linux 8.2.7.6`) into git-ignored `artifacts/ilce7c-203/`:

| File | Size (B) | SHA-256 |
| :--- | ---: | :--- |
| `viewUnified2.so` | 13,605,332 | `236532d4434ceaf5b575aca284fbdca99c8bb4cf2eea638c3f2064feb3182d77` |
| `libObj.so` | 21,285,392 | `a05b335ef505cc830d1f7fbead792eca4e77dbdb4e642d2225bd9983201ddfa8` |
| `CautionConfig.so` | 16,532,928 | `4b236bb5f0cf858930a880a039377b13183a62eb9af4b3845914108910b7d841` |
| `libtestcmd.so` | 10,128 | `c0f7997596557184403ca5abe639a4df1feba6905fd6a5ea4f2feb7b8f1594ca` |
| `im.elf` | 23,240 | `ed01c9b3896febbe44e06bc82ddbe0e989ad58da82da9a7fc8c77a68b4da6cab` |
| `usb_extcmd.ko` | 14,796 | `050ff3913e172f1b98365d88f27c37f0dcd40ed7a6ec014ee8ccc82fba01ad2b` |
| `libusbcmd.so` | 15,996 | `23b94deb094d31f160cfe1d46330f2425e94d4801dfccb66720c4cf4b81cfb7e` |

All 23 identity, prologue, cave, and target-wiring checks in `tests/test_mlv2_a7c203_layout.py` ran against these unpacked binaries with 0 skipped tests (`Ran 23 tests ... OK`).

## 2. Workstream B (`B1`): Mod Loader v2 FW 2.03 Unicorn & CI Verification

- Built `MLV2_TARGET_A7C_203` (`--target a7c_203 --with-tests`), `MLV2_TARGET_A7C` (`--target a7c --with-tests`), and `ilce_6400` (`--target ilce_6400 --with-tests`) via `tools/native_camera/mlv2/build_macos.sh` (`llvm@22` `clang`/`ld.lld` + `zig cc` `arm-linux-musleabi` for `mlv2_guard_arm`).
  - `a7c_203`: `shim` = 1,368 B (`<= 2048`), `core.bin` = 18,700 B (`18,680 B` code, `<= 65536`), `mlv2.req` = 1,512 B.
- **Guard Unicorn (`tools/native_camera/mlv2/test_mlv2_a7c203_guard_unicorn.py`):**
  - Mapped real FW 2.03 `viewUnified2.so` RX (`0xae52d0` B) and `libtestcmd.so` at relocated bases (`0x15f00000`, `0x05800000`).
  - Verified `check` (`stock`/`zero`), `install` (`0x800bc0`, `0x800ff8`, `0x8015bc`, `0xa00460`, `0xa004e0`, 23 shim relocations, zero unintended RX edits), idempotent re-`install` (`ALREADY_INSTALLED`), refusal of single-byte mutations / ZV-E10 frame / non-zero slot-6 rect (`-14`) / corrupted request, and **cross-target refusal** by both `a7c` (FW 2.00) and `ilce_6400` guards (`MLV2_RESULT=-13 changed=0`). Result: `RESULT PASS 0`.
- **Runtime Shim + Core Unicorn (`tools/native_camera/mlv2/test_mlv2_a7c203_unicorn.py`):**
  - Verified relocated `core.bin` (`CTX 6`), `set_root` / `refresh` / `open_item` replay and epilogues, tab-6 icon fallback (`tab_icon_tab6`), V1 anchor at `+0xd9f98c`, `TestMod.mod` ON/OFF/corrupt/sd-disabled lifecycle, `ActionTest.mod` posting `KEY_MENU` (`0x15010102`) through FW 2.03 `libObj.so` (`_Znwj` `+0x108c40`, `Event::Event` `+0x8a02e9`, `EventManager::push` `+0x8a1895`, direct `g_pEvtMgr` `+0x148d210`), and `SubmenuTest.mod` entering native `menu_refresh` (`0x801688`) with verified callees `(0x800894, 0x80090c, 0x7ffb48, 0x7ffef0, 0x7ffd5c, 0x800340, 0x801250, 0x8014f8)`. Result: `RESULT PASS 0`.
- **CI Coverage:** Added `MLV2_TARGET=a7c` and `MLV2_TARGET=a7c_203` builds + size checks to `.github/workflows/ci.yml` (`Native Probes (ARMv7 & Host)`) and updated `CI_TARGETS` in `tests/test_mlv2_target_wiring.py` (`Ran 9 tests ... OK`).

## 3. Workstream D (`D1`): `MenuTouchFull.mod` Port for `TARGET_A7C_203`

Created `tools/native_camera/mlv2/reference_layout_ilce7c_203.txt` (`libObj.so` `0x05D18000`, `viewUnified2.so` `0x155E6000`, `CautionConfig.so` `0x16400000`, non-overlapping ELF `PT_LOAD` bounds) and verified all 29 firmware sites by `.dynsym`, exact 12-byte prologue match, and Capstone disassembly:

- **`libObj.so` (`0x05D18000 + offset`):**
  - `HOOK_REL` `0x00618040` (`0x06330040`, resume `0x0633004d`, `2de9f04788b04ff014080122`), `HOOK_PRS` `0x0061814c` (`0x0633014c`, resume `0x06330159`, `2de9f04788b04ff014090122`), `SYS_GET_INST` `0x00617025`, `GET_POS` `0x0061730d`, `WGT_LOOKUP` `0x005f05ef`, `WGT_IS_HIT` `0x00613375`, `WGT_INH_MODE` `0x00613c11` (`_ZNK2ux6wgtsys6Widget13calcFinalModeEv`), `VIEW_MGR_SLOT` `0x0148d34c` (`pViewManager`), `EVMGR_SLOT` `0x0148d210` (`g_pEvtMgr`, direct pointer), `OP_NEW` `0x00108c44` (ARM PLT entry after `7847c046`), `EV_CTOR` `0x008a02e9`, `EVMGR_PUSH` `0x008a1895`.
- **`viewUnified2.so` (`0x155E6000 + offset`):**
  - `VT_MENU_TAB` `0x00b72548`, `VT_VIEW_SETTING` `0x00b15578`, `MENU_BINDING` `0x0080090d`, `MENU_REFRESH` `0x00801689`, `MENU_MAIN_STATE` `0x007ff9d5`, `MENU_ENTER_SEL` `0x008015bd`, `POPUP_OPEN` `0x007e8fc1`, `POPUP_CANCEL` `0x00800db9`, `POPUP_UP` `0x00800827`, `POPUP_DOWN` `0x00800851`, `POPUP_SET_ROW` `0x007ea371`, `POPUP_CONFIRM` `0x007e97eb`, `POPUP_APPLY` `0x002ebc21`.
- **`CautionConfig.so` (`0x16400000 + offset`):**
  - `VT_SETTING_NODE` `0x00ea8fd8` (`_ZTV18CmnViewSettingNode + 8`), `NODE_SEL_INDEX` `0x00ac7529`, `NODE_IDX_CHILD` `0x00ac74cd` (`_ZN18CmnViewSettingNode17getSubItemByIndexEiPPS_`), `NODE_SET_SEL_IDX` `0x00ac79ed`.
- **Build & Unicorn Verification:** Built `mods/ilce_7c_203/MenuTouchFull.mod` (`4,068 B`, `3,652 B` code, SHA-256 `4aacbcd63c6ada8f4503b4ae183e64100ca2029b29508d62b9b5f52dcd9349d5`, all 40 `RLC1` words across `libObj.so`/`viewUnified2.so`/`CautionConfig.so`). `mods/menu_touch_full/test_mtf_v2_unicorn.py` passed (`ALL MTF v2 CHECKS PASSED`) at both `0x40000000` and `0x48123000`, including Phase 2C `.live_touch_cb` suppression checks; `ilce_6400` build also passed with zero regression. Wired into `.github/workflows/ci.yml`.

## 4. Workstream D (`D2`): Mod Manager Integration (`ilce_7c` & `ilce_7c_203`)

- `src/a6400/targets/usb_debugger_compat.py`: kept `ilce_7c` (FW `2.00`, `verified`, `senser_ff01`) intact; added `ilce_7c_203` (FW `2.03`, `qualification="reference"`, `bootstrap_mode="sd_boot_only"`, `usb_extcmd_normalized_sha256="unverified"`, pinned `usb_extcmd.ko` `14,796 B` `050ff391...` and `libusbcmd.so` `15,996 B` `23b94deb...`) and `a7c` / `a7c_203` aliases.
- `src/a6400/mod_manager/{tools_bundle.py,camera_service.py,catalog.py}`, `tools/mod_manager_gui.py`, and `tools/mod_manager_ui/{index.html,app.js}`: added `ilce_7c` (FW `2.00`, `FocusBracket.mod` available) and `ilce_7c_203` (FW `2.03`, `MenuTouchFull.mod` available), target-isolated `validate_mlv2_build` / `resolve_mlv2_build`, and `TARGET_MLV2_LAYOUTS` hook inspection.
- `tests/test_mod_manager.py` and `tests/test_usb_debugger_compat.py`: verified catalog generation, `ilce_7c` vs `ilce_7c_203` MLv2 build isolation, `sd_boot_only` detection on `ILCE-7C` FW `2.03`, and fail-closed Senser compatibility on real unpacked FW 2.03 binaries.

## 5. Open Boundaries

- **Workstream B2 (live QEMU `-M sony-a7c` menu verification):** Blocked on Workstream A1 (post-`ch51` UI key handling) and a built `qemu-system-arm` binary on this host.
- **ILCE-7C FW 2.00 `MenuTouchFull.mod`:** 9 of 29 sites (`WGT_INH_MODE`, `MENU_MAIN_STATE`, `POPUP_OPEN`, `POPUP_CANCEL`, `POPUP_UP`, `POPUP_DOWN`, `POPUP_SET_ROW`, `POPUP_APPLY`, `NODE_IDX_CHILD`) remain unverified because FW 2.00 `libObj.so`/`viewUnified2.so`/`CautionConfig.so` binaries are not present locally; `ilce_7c` keeps `MenuTouchFull.mod` unavailable (fail-closed) rather than extrapolating from FW 2.03.
- **Physical hardware:** Neither `MLV2_TARGET_A7C_203` nor `mods/ilce_7c_203/MenuTouchFull.mod` has been run on a physical ILCE-7C camera.
