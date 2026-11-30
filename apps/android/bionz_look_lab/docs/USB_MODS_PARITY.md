# Phone installer vs Mac Mod Manager: parity table

The phone installs Mod Loader v2 and the mods the owner ticks (catalog mods
published for the camera's target and Sony build, custom .mod files) by running the Mac Mod
Manager's own steps, ported line for line to Kotlin. Where the phone does
something else on purpose, section 8 says so and why. This page maps every
step, check and record of the Mac flow to the phone, says where it is on
both sides, and says why when the phone does something else.

Status legend: **identical** (same commands, bytes, dict or text), **different**
(same goal, another way, with the reason), **not on the phone** (the Mac does it
and the phone refuses or skips it, with the reason).

## How parity is checked

- `tool/gen_mod_manager_parity.py` runs the Mac's Python code on fixed
  inputs, with a fake camera at the debugger-frame level and a fake PMCA
  mass-storage driver (no USB), and writes what the Mac produced to
  `android/app/src/test/resources/parity/*.json`: every SCSI command block,
  data-out buffer and read size of PMCA's identity sequence; every debugger
  request frame of `detect_camera()` and `execute_install()`; the dicts
  `detect_camera()`, `plan_install()`, `parse_smod()`,
  `validate_mlv2_build()` return; the receipt dict, the receipt file text and
  the progress events. Fixed clock and fixed scratch path, so the files are
  the same on every run.
- `MacParityTest.kt` replays them: each phone request must equal the Mac's,
  byte for byte, or the test fails at that request; each dict must equal the
  Mac's.
- Scenarios: one mod on a fresh camera, a hot reload, a failed guard
  install, two multi-mod sessions (`sync_multi.json`,
  `sync_multi_reload.json`), a custom .mod as catalog.py's
  `_custom_entry()` lists it (`sync_custom.json`), a removal while Mod
  Loader reports a mod on (`sync_remove_on.json`, where the phone stops),
  a camera of build 8.2.6.0 whose build the phone reads on the side before
  sending its files (`sync_8260.json`), and an ILCE-6400A on its own Mod
  Loader layout, identity without firmware, plan blocked (`a6400a.json`).
- The plan vectors include the catalogs of build 8.2.6.0, of an unknown
  build and of the ILCE-6400A (`plan_vectors.json`).
- The phone's own checks (section 8) READ on their own debugger client, so
  the Mac's frames keep their ids; the replays answer those READs on the
  side and the tests list them.
- The catalog line's vectors (`tool/gen_mod_vectors.py`, also from the
  Mac's code) check `plan_install()` on the phone's catalog with custom
  mods (`ModPlannerTest`, 25+ cases) and the custom-mod import against
  `import_custom_mod_bytes()` (`SmodTest`, 50+ files).
- `scanThenInstallIsByteIdenticalToTheMacOverUsb` is the end-to-end check:
  `CameraScanner.scan()` then `install()` over the phone's Bulk-Only
  transport must send exactly the Mac's SCSI commands and debugger frames,
  in order. Detect camera: PMCA identity, PMCA `listDevices()` for the
  debugger session, `detect_camera()`'s frames. Install, as the GUI's
  `start_install()`: the same `detect_camera()` again, then `listDevices()`
  and `execute_install()`'s frames.

Regenerate: `.venv-gui/bin/python apps/android/bionz_look_lab/tool/gen_mod_manager_parity.py`
from the repository root (needs the Mod Manager's PMCA copy in `.cache/Sony-PMCA-RE`);
`--check` exits 1 when a fixture is stale. Same for `tool/gen_mod_vectors.py
--check` and `tool/fetch_mods.py --check-manifest`.

Paths: Mac `cs.py` = `src/a6400/mod_manager/camera_service.py`, `cd.py` =
`tools/camera_debugger.py`, `sud.py` = `tools/setup_usb_debugger.py`,
`smod.py` / `tools_bundle.py` / `ledger.py` in `src/a6400/mod_manager/`,
`sony.py` = `.cache/Sony-PMCA-RE/pmca/usb/sony.py` (Mod Manager's PMCA copy,
645714f4). Phone files are in `android/app/src/main/kotlin/com/bionz/looklab/mods/`.

## 1. `detect_camera()` (Detect camera)

| Mac step or check | Mac | Phone | Status | Notes |
|---|---|---|---|---|
| PMCA `listDevices()`: TEST UNIT READY, INQUIRY 5, INQUIRY 5+n, TEST UNIT READY; Sony `DSC` only | `sony.py` / `pmca/usb/__init__.py:48,57`, `pmca/commands/usb.py:175` | `MacDetect.kt:86` `PmcaIdentity.listDevices()` | identical | SCSI bytes replayed in `pmcaIdentitySequenceMatchesTheMac`. |
| Model: `SonyExtCmdCamera.getCameraInfo()` (feature 1, 8192 out / 8192 in), retried while busy 09/81/81 | `sud.py:157-163`, `sony.py:281` | `MacDetect.kt:111`, `SonyMscTransport.kt:292` | identical | The serial number in that reply is dropped on both sides (the Mac's identity has no serial; `ledger.py` docstring). |
| Firmware: updater `init()` then `getFirmwareVersion()` (feature 0, INIT `0x1`, QUERY_VERSION `0x20`, 512-byte replies), skipped for non-`senser_ff01` bodies | `sud.py:164-170`, `sony.py:559-566` | `MacDetect.kt:117-124,130` | identical | Only these two 32-byte packets pass the USB gate for feature 0 (`SonyMscTransport.kt:102`); every other updater command is refused before any I/O. |
| Target lookup `find_debugger_target_by_model(model, fw)` | `cs.py:556-563` | `MacDetect.kt:15-24` `DebuggerTargets` | identical | Same registry rows: ilce_6400, ilce_7c, ilce_6400a (jiritsu_ram_only), zv_e10. |
| Debugger session: `connect_device()` = PMCA `listDevices()` again, fresh ids from 1 | `cs.py:254`, `cd.py:405` | `CameraScanner.kt:390` `session()` | identical | In the end-to-end test. |
| `_probe_debugger_info`: INFO | `cs.py:400` | `MacDetect.kt:269` | identical | |
| `cat /proc/uptime` (EXEC) | `cs.py:481` | `MacDetect.kt:323` | identical | Read-only EXEC template `CatUptime`. |
| `_find_im_pid`: PS, exactly one `im.elf`, `cat /proc/<pid>/comm` | `cs.py:404-420` | `MacDetect.kt:272` | identical | |
| `_read_im_layout`: READ `/proc/<pid>/maps` (512 KiB), first offset-0 mapping of `viewUnified2.so` and `libtestcmd.so`, biases against the target's reference bases | `cs.py:422-456` | `MacDetect.kt:290` | identical | |
| `_read_hooks`: MEM (ptrace read) of the 3 hook ranges (16, 16, 12 bytes) at layout address + view bias | `cs.py:458-470` | `MacDetect.kt:313` | identical | MEM passes the USB gate only inside the session's allow-list, set from its own reads (section 8, `DebuggerProtocol.kt:145,265`); there is no MEM write op at all. |
| `test -f /tmp_bt/mlv2/core.bin && echo YES` | `cs.py:499` | `MacDetect.kt` `inspectDebuggerState` | identical | |
| Mod listing `for f in /tmp_bt/mods/*.mod; ...` then READ of each (1 MiB, SHA-256) | `cs.py:502-525` | same | identical | A staged name outside smod.py's file-name rule, or containing `..`, is not READ: digest and size null, as the Mac reports a read failure. |
| `tail -n 20 /tmp_bt/mods/mod_loader.log` | `cs.py:526` | same | identical | |
| Hook state: `v2` only when the 3 hook bytes are `DF F8 00 F0` + (entry + testcmd bias); else `v2_core_staged` if core.bin, else `unknown` | `cs.py:575-602` | `MacDetect.kt:188-205` | identical | Step A guessed from the log; the phone now reads the hooks like the Mac. |
| Result dicts: `debugger_ready`, `msc_blocked`, `msc_verified`, `msc_unsupported`, `offline` | `cs.py:603-690` | `MacDetect.kt:206-263` | identical | `detectCameraMatchesTheMacFreshAndInstalled`. |
| Failure text in `detail` | `cs.py:552,571` (`type(exc).__name__: exc`) | `MacDetect.kt:62` `describe()` | different | Same text for the Mac's own errors (`RuntimeError`, `DebuggerError`, `ProtocolError`); a phone-only USB failure gets its Kotlin class name. |
| `check_debugger_compatibility()` (Senser read of `usb_extcmd.ko`, `libusbcmd.so`) | `cs.py:1498` | none | not on the phone | Senser service mode; only part of the one-time debugger install, which stays on the computer. `detect_camera()` does not call it. |

## 2. `plan_install()` (what will change)

| Mac step or check | Mac | Phone | Status | Notes |
|---|---|---|---|---|
| Selection | GUI preset or toggles (`tools/mod_manager_ui/app.js:1243-1251`) | the ticks of "Install from the phone" (`mods_phone_install.dart`), `planMods({mods})` -> `CameraScanner.plan(selection)` (`CameraScanner.kt:245`) | identical in shape | `{"runtime_mods": {id: true}, "pmca_tweaks": {}}`. Mods already in the camera's memory start ticked, as the Mac's toggles start from the camera; no tweak screen. |
| Catalog | `catalog.py:530-626` (`build_catalog()`) from the Mac's mod folder and custom mods | `PhoneModCatalog.plannerCatalog()` (`PhoneModCatalog.kt:52`) from `assets/mods/phone_mods.json` and `CustomModStore` | identical in shape | Same ids, titles, file names, exclusive groups, warnings; the catalog is the camera's target's (`ilce_6400` or `ilce_6400a`, picked from the identity read, where the Mac's user picks it and its plan refuses a mismatch); a catalog mod is available only when a file is published for the build read from the camera (rows 19 to 22) and this APK carries it (pinned size and SHA-256); custom entries are `_custom_entry()`'s, with one deliberate difference (section 8). |
| Camera checks: not connected, `msc_blocked`, `msc_unsupported` | `cs.py:730-739` | `MacPlan.kt:11` | identical | `planInstallMatchesTheMac` and `ModPlannerTest`. |
| Unknown or unavailable mod, exclusive groups, max 12 active | `cs.py:741-775` | `MacPlan.kt:37-66` | identical | |
| Add / update / keep by file name and SMOD SHA-256; remove staged catalog mods that are OFF | `cs.py:777-806` | `MacPlan.kt:71-89` | identical | So a catalog mod staged on the camera but not selected (WiFiSync, for example) is in `mods_to_remove` on the phone, as on the Mac. The explanation sheet lists it before the confirm. |
| PMCA tweak changes | `cs.py:808-833` | none | not on the phone | Permanent flash writes through Senser; `tweak_changes` is always `[]`. |
| `needs_runtime_sync`, `needs_debugger_bootstrap`, target and build checks, `has_changes` | `cs.py:835-905` | `MacPlan.kt` | identical | |
| Bootstrap needed | `cs.py:871-881` | `CameraScanner.kt:414` `phoneBlockers()` | different | The plan is the Mac's; the phone then refuses to run it ("The one-time USB debugger setup is done from a computer"), because that step writes `/setting` and `/etc/ld.so.preload` through Senser. |
| Nothing to do | GUI `"Camera already matches selected toggles."` (`tools/mod_manager_gui.py:313-318`) | `has_changes` false: "Nothing to change" in the app, `NOTHING_TO_DO` natively | identical in effect | Nothing is sent. |
| SMOD validation `parse_smod()` | `smod.py:286` | `Smod.kt:115` | identical, but one name | `parseSmodMatchesTheMac` and `SmodTest` (v1, v2, bad magic, bad CRC, relocations, submenus, names). A name ending in a newline is refused (section 8). |
| Build validation `validate_mlv2_build()` (core, request, guard, build.json, entries, official release pin) | `tools_bundle.py:287` | `Smod.kt:368` `Mlv2Build.validate` | identical | `validateMlv2BuildMatchesTheMac`, minus the folder `path` key (the build is in the APK). The APK's files are also pinned by size and SHA-256 (`ReleaseArtifacts.kt:35`, `tool/fetch_mlv2_release.py`). |

## 3. `execute_install()` and `_sync_mlv2_and_mods()` (Install)

Every command below is checked frame for frame in `executeInstallMatchesTheMacFrameForFrame`
(one mod), `hotReloadOfAnUpdatedModMatchesTheMac`, `aMultiModSessionMatchesTheMac`
(two mods added, a catalog mod left OFF removed, a custom file kept, Mod
Loader installed first) and `aMultiModHotReloadSessionMatchesTheMac` (Mod
Loader running: one mod hot-reloaded with its MEM checks, one kept, one
removed). The end-to-end USB test runs the one-mod and both multi-mod
sessions.

| # | Mac step | Mac | Phone | Status |
|---|---|---|---|---|
| 0 | GUI `start_install()`: "Scanning camera and verifying tools...", `detect_camera()` and `plan_install()` again; stop on blocking errors; no changes: "Camera already matches selected toggles." | `tools/mod_manager_gui.py:285-328` | `CameraScanner.kt:261` `install()` | identical commands; the phone also stops when the new plan adds, updates or removes other files than the plan shown (`aCameraThatChangedSinceTheScanIsNotWritten`), and runs the loader-log check of section 8 before any write |
| 1 | Refuse on `blocking_errors`; refuse without confirmation when `requires_confirmation` | `cs.py:1296-1300` | `MacSync.kt:57-61` | identical; `confirmed_permanent` is the owner's own tick for the warnings |
| 2 | Receipt skeleton (`operation`, `timestamp`, `camera_model`, `status`, `tweaks`, `bootstrap`, `mlv2_sync`, `logs`) | `cs.py:1309-1318` | `MacSync.kt:62-71` | identical |
| 3 | `verify`: SHA-256 of each mod to add or update against the plan | `cs.py:1320-1326` | `MacSync.kt:72-74` | identical (`PhoneModSync.modBytes` reads each file again); the phone checks the SHA-256 again on the read for the upload and for a hot reload (`verifiedMod()`, `aModFileThatChangesAfterTheVerifyStepIsNotCopied`) |
| 4 | Senser tweaks, debugger bootstrap | `cs.py:1328-1390` | `MacSync.kt:75-78` | not on the phone (refused before any USB command) |
| 5 | New debugger session (`listDevices()` again) | `cs.py:1133` | `MacSync.kt:117`, `CameraScanner.kt:390` `session()` | identical |
| 6 | `cat /proc/uptime` -> `uptime_before` | `cs.py:1134` | `MacSync.kt:118` | identical |
| 7 | `_find_im_pid`, `_read_im_layout`; abort if a base is missing | `cs.py:1135-1149` | `MacSync.kt:119-131` | identical |
| 8 | MEM of the 3 hooks -> `hooks_before` | `cs.py:1150` | `MacSync.kt:132` | identical |
| 9 | `mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK`; if not OK, `mount -t tmpfs -o size=4096k tmpfs /tmp_bt ... && echo OK`; else stop | `cs.py:1151-1163` | `MacSync.kt` `sync()` | identical commands; the phone reads `/proc/mounts` before the mkdir and again after the fallback (`beforeStage`, `beforeFirstWrite`, section 8) |
| 10 | Push `/tmp_bt/mlv2_guard`, `/tmp_bt/mlv2.req`: `echo -ne '\xHH...' >` / `>>` in 768-byte chunks, each status checked, then READ back of size + 1 bytes | `cd.py:128-145` | `MacSync.kt` `sync()`, `DebuggerClient.kt:90` | identical; when a push or the chmod of step 11 fails, the phone also sends step 15's `rm -f` (section 8) |
| 11 | `chmod 700 /tmp_bt/mlv2_guard` (checked) | `cs.py:1168` | `MacSync.kt:146` | identical |
| 12 | `mlv2_guard check`, `STATE` line -> `guard_check_state`; stock -> install, v1 -> upgrade, v2 + shim -> already, else stop | `cs.py:1169-1183` | `MacSync.kt:152-165` | identical |
| 13 | Push `/tmp_bt/mlv2/core.bin.tmp`, `mv -f` to `core.bin` (checked) | `cs.py:1185-1187` | `MacSync.kt:166-168` | identical |
| 14 | `mlv2_guard install` (or `upgrade`) unless already v2; `MLV2_RESULT` -> `guard_result`; needs `GUARD_EXIT=0` and `INSTALLED`/`UPGRADED` | `cs.py:1188-1199` | `MacSync.kt:169-177` | identical (`aFailedGuardInstallFailsLikeTheMac`) |
| 15 | Always `rm -f /tmp_bt/mlv2_guard /tmp_bt/mlv2.req` (finally) | `cs.py:1200-1201` | `MacSync.kt:178-181` | identical |
| 16 | Each mod to add (and to update when not hot-reloadable): push `.name.part`, `mv -f` (checked) -> `mods_pushed` | `cs.py:1204-1220` | `MacSync.kt:183-195` | identical, for every mod of the plan (`aMultiModSessionMatchesTheMac`, `aCustomModSessionMatchesTheMac`) |
| 17 | Each mod to remove: `rm -f /tmp_bt/mods/name` (checked) -> `mods_removed` | `cs.py:1222-1227` | `MacSync.kt` `sync()` | identical commands; the phone checks no mod is on before any write and again just before the first `rm -f` (`beforeRemove`, section 8) |
| 18 | Hot reload of an updated mod when already v2: push, `mv`, `rm -f reload.result`, push `reload.part`, `mv`, poll `reload.result` 30 s, then MEM check at the new base (4 bytes) or at the SMOD's own hook targets | `cs.py:1229-1263` | `MacSync.kt:204-245` | identical (`hotReloadOfAnUpdatedModMatchesTheMac`, `aMultiModHotReloadSessionMatchesTheMac`); the reloaded code range is added to the MEM allow-list (`MacSync.kt:232`) |
| 19 | MEM of the 3 hooks -> `hooks_after`; `hooks_point_to_v2` must be true | `cs.py:1265-1272` | `MacSync.kt:246-251` | identical |
| 20 | `cat /proc/uptime` -> `uptime_after` | `cs.py:1273` | `MacSync.kt:252` | identical |
| 21 | PING; the v1 daemon answers -38, then INFO -> `ping` | `cs.py:1274-1279` | `MacSync.kt:253-258` | identical |
| 22 | `status = success`, write the receipt, then `[receipt] Receipt saved to ...` | `cs.py:1393-1398` | `MacSync.kt:84-91` | identical text (see records) |

Camera state after the install: the same files in `/tmp_bt` (`mlv2/core.bin`,
each mod of the plan; guard and request removed), the same three hooks, the
same commands in the same order, so the same lines in `mod_loader.log`.

What the Mac does not do, and the phone does not do either (they were in
the step-B APK `7c6c32ef`): a second `mlv2_guard check` after the install,
removing `core.bin.tmp` or `.part` files after a failed push, and the
SHA-256 read-back of each mod. The `/proc/mounts` check is back, on
purpose, before the Mac's mkdir and after its mount fallback (section 8).

## 4. Records

| Record | Mac | Phone | Status |
|---|---|---|---|
| Install receipt file | `<data_dir>/receipts/install-receipt-YYYYmmdd-HHMMSS.json` (`cs.py:158,1394`); `data_dir` is `artifacts/mod-manager/` from source, `%LOCALAPPDATA%\BionzXModManager\` frozen (`tools_bundle.py:105`) | `<app files>/mod-manager/receipts/install-receipt-YYYYmmdd-HHMMSS.json` (`ModsChannel.kt`, `MacSync.kt:336`) | identical name rule (`_2`, `_3` on collision) |
| Receipt content | `json.dumps(receipt, indent=2) + "\n"` | `PyJson.dumps(receipt, 2) + "\n"` (`PyJson.kt:13`) | identical text except `mlv2_sync.mlv2_build`: the Mac writes its build folder, the phone `apk:assets/mlv2 (mlv2-layout-build-5)` (checked byte for byte in `executeInstallMatchesTheMacFrameForFrame`) |
| Receipt on failure | none (the exception goes to the GUI) | none; the phone keeps its raw USB log in `mod-manager/phone-logs/install-log-*.txt` | identical receipts; the log is phone only |
| Serial number | not in the identity, not in the receipt | dropped from the GetModelInfo reply before anything else | identical |
| Per-camera ledger `cameras/<model-code>/ledger.json` | entries only for persistent writes: `pmca_tweak`, `debugger_install` (`ledger.py`, `cs.py:1336-1352`); a RAM-only install writes none | none | identical: the phone makes no persistent write, so the Mac would not have written an entry either |
| Receipt list in the GUI | `list_receipts()` reads `receipts/*.json` (`cs.py:1578`) | Setup > Export receipts | different: the phone shares the files; copied into the Mac's `receipts/` folder they show in its list (same `operation`, `timestamp`, `status`, `camera_model` keys) |

### The step-B receipt (`mods-receipts/`, APK `7c6c32ef`)

The receipt the owner's first phone install wrote is not the Mac's format:

| Step-B key | Mac receipt equivalent |
|---|---|
| `success`, `step`, `message` | `status` (`success`), the failing step is in the exception |
| `wrote`, `cleanup` | none (the Mac does no cleanup beyond the guard) |
| `release` (`mlv2-layout-build-5`) | `mlv2_sync.mlv2_build` (folder) and `core_sha256` |
| `facts.model` | `camera_model` |
| `facts.uptime_before`, `facts.uptime_after` | `mlv2_sync.uptime_before`, `mlv2_sync.uptime_after` (the Mac keeps the whole `/proc/uptime` line) |
| `facts.im_pid`, `view_bias`, `testcmd_bias` (signed hex text) | `mlv2_sync.im_pid`, `view_bias`, `testcmd_bias` (integers) plus `view_base`, `testcmd_base`, `comm` |
| `facts.guard_check_state`, `guard_result` | same keys under `mlv2_sync` |
| `facts.guard_state_after` | `mlv2_sync.hooks_after` + `hooks_point_to_v2` (MEM read, not a second guard check) |
| `facts.mod_sha256` | `mlv2_sync.mods_pushed[].sha256` (of the pushed file, before upload) |
| `facts.debugger_after` | `mlv2_sync.ping` |
| `facts.tmp_bt_mount` | none |
| none | `operation`, `timestamp`, `tweaks`, `bootstrap`, `target_id`, `hooks_before`, `mods_reloaded`, `mods_removed`, `logs` |
| `commandsSent`, `log` (raw USB log) | none |

Neither has a ledger entry. The new APK writes the Mac's format; the old
`mods-receipts/` files stay on the phone and are exported with the rest.

### Export to the computer

Setup > Export receipts opens Android's share sheet with every file in
`mod-manager/receipts/`, `mod-manager/phone-logs/` and the old
`mods-receipts/` (FileProvider `<package>.cameralog`, read permission only for
the chosen app). To see an install in the Mac Mod Manager's receipt list, copy
the `install-receipt-*.json` files into its `receipts/` folder (from source:
`artifacts/mod-manager/receipts/`). Logs and old receipts are for reading only.

## 5. Errors, cleanup and what the user is told

| Situation | Mac | Phone | Status |
|---|---|---|---|
| Progress | `progress_cb({step, status, message})`, GUI shows the message | same events (`installProgress`), the install dialog shows the step and the Mac's message, plus upload block counts; they reach the activity on screen even after a rotation | identical messages; block counts are phone only |
| A step fails | `RuntimeError` / `DebuggerError` / `ProtocolError` with the Mac's text; no receipt | `MacFailure` with the same text (`aFailedGuardInstallFailsLikeTheMac`), no receipt; "Install stopped", the message, "Stopped at: [step] message" (the Mac's last step), then either "Nothing was written" (no write command sent) or "Nothing permanent was changed ... turn the camera off and on" | identical text; the restart advice is the Mac's own RAM-only guidance (`cs.py:1427`) |
| Cleanup after a failure | only the guard and request `rm -f` (finally); nothing else | same, and the same `rm -f` when the guard or request upload, or the chmod, fails (the Mac leaves them there) | different: a guard cut short would hold most of the camera's 1 MiB `/tmp_bt` until a restart |
| Unplugged or USB error mid-install | USB exception from PMCA | "The camera was unplugged during the install." then "Restart the camera: what was copied is in RAM only." or "Nothing was written." | different: phone-only wording for a phone-only cause |
| The camera changed between Detect and Install | `start_install()` detects and plans again and runs the new plan | detects and plans again (same commands); runs only if the files to add, update and remove are the ones the user confirmed, else nothing is written | different: the go is for the plan that was explained |

## 6. Restore

| Mac | Phone | Status |
|---|---|---|
| RAM side: nothing to undo, "a power-cycle clears them" (`cs.py:1427`, `docs/MOD_MANAGER_GUI.md:53`) | the explanation, the confirm and the failure text say: turn the camera off | identical |
| "Undo last install" / "Restore to stock" (`cs.py:1419`): Senser writes of tweaks and `/etc/ld.so.preload`, then `restore-receipt-*.json` | none | not on the phone: Senser, persistent writes |

## 7. The USB gate (what the phone may send)


Checked before every command, independent of the code above
(`SonyMscTransport.kt:102` `CommandGate`):

- SCSI: TEST UNIT READY, INQUIRY of 5 to 255 bytes, REQUEST SENSE, GetModelInfo (exact request).
- Updater (feature 0): only the exact INIT and QUERY_VERSION packets, and their 512-byte replies.
- Debugger (feature `0x23`):
  - INFO, PS, PING;
  - READ only of `/proc/<pid>/maps`, `/tmp_bt/mods/<name>.mod`, the upload paths, `/proc/mounts` and `/tmp_bt/mods/mod_loader.log` (checked in the frame itself);
  - EXEC only of the Mac's command templates (`ExecTemplates.kt`): read-only ones while scanning, all of them while installing; every write template is under `/tmp_bt`;
  - MEM only for the im.elf pid the session found, at most 16 bytes, inside a file-backed mapping of its maps read in this session or a mod hot-reloaded in this session (`memReadsOutsideTheSessionsRangesAreRefusedAtTheGate`).
- Refused everywhere: Senser, every other updater command, MEM outside the list, THREADS, USB_STATE, RECOVER, DMESG, RING_DUMP, RING_INFO, STOP, any other shell text.

Compared with step A, a scan now also sends the Mac's read-only EXEC
commands, three MEM hook reads and the updater INIT and QUERY_VERSION, so it
reads exactly what the Mac reads. Compared with step B, nothing is written
that a Mac install would not write.

## 8. Intentional differences (controller rulings of 30/11)

The owner can reverse any of these. Each one only stops an install, keeps a
file, or asks more of the owner; none sends a command the Mac does not send,
except the two read-only READs (each sent twice) and, after a failed guard
upload, the Mac's own guard `rm -f` (row 9). Rows 10 to 18 come from the
review of 30/11 (findings A to I).

| # | Ruling | Mac | Phone | Where | Tests |
|---|---|---|---|---|---|
| 1 | Arrivederci is computer only for now: it can leave its colour matrix saved in Backup.bin, outside the rule that a phone install is RAM-only and undone by a restart | installable | "Computer only for now", not in the APK; its v5 pin stays documented. As a custom .mod it is refused too, whatever the file is called: the published files by SHA-256, and any SMOD whose own name says Arrivederci (not imported, not listed, not read for an install) | `tool/fetch_mods.py` `COMPUTER_ONLY`, `phone_mods.json`, `CustomModStore.computerOnlyReason()` | `PhoneModCatalogTest`, `phone_mods_test.dart`, `arrivederciUnderAnotherNameIsRefused` |
| 2 | Never remove a staged mod while Mod Loader may have it on (an enabled mod whose file is gone stays `ERR`; switching it off then is unproven) | removes it | when the plan removes anything, READ `/tmp_bt/mods/mod_loader.log`; any mod on (`mod_on`, `auto_on`, `v1_import` less `mod_off`), or a log it cannot read whole, stops before any write: switch every mod OFF in MENU > Mods (the log names mods by address, not by file) or restart the camera. The log is read a second time just before the first `rm -f`, after Mod Loader and the new mods are copied (a minute or more): a mod switched on in between stops the install there, nothing is removed | `PhoneChecks.requireNoModOnBeforeRemoving()`, `CameraScanner.kt` `installOn()`, `MacSync.kt` `beforeRemove` | `aRemovalWhileAModIsOnStopsBeforeAnyWrite` (`sync_remove_on.json`), `theLoaderLogSaysWhichModsAreOn`, `aModSwitchedOnDuringTheInstallIsNotRemoved` |
| 3 | `/tmp_bt` must be RAM before anything is written | no check | READ `/proc/mounts` before the Mac's mkdir: it is sent only when `/tmp_bt` is already a tmpfs, or is not mounted while `/` is read-only (the mkdir then fails and the Mac's tmpfs mount follows); else nothing is written. After the mkdir and mount fallback, READ `/proc/mounts` again: `/tmp_bt` not tmpfs stops before the first file is copied. A non-tmpfs mount inside `/tmp_bt`, or a `/proc/mounts` longer than 64 KiB, stops both | `PhoneChecks.requireStageInRam()`, `requireTmpBtInRam()`, `MacSync.kt` `beforeStage`, `beforeFirstWrite` | `aTmpBtThatIsNotRamStopsBeforeTheFirstFile`, `aTmpBtMountedButNotTmpfsGetsNoWriteAtAll`, `aTmpBtFolderOnAWritableRootGetsNoWriteAtAll`, `aTmpBtFolderOnAReadOnlyRootTakesTheMacsMountFallback`, `theCamerasOwnMountLinesAreRead`, `whenTheMountFallbackFailsNothingIsCopied`, `aMountFallbackThatIsStillNotTmpfsGetsNoFile`, `aMountFallbackOnTmpfsGoesOn` |
| 4 | The MEM allow-list is an independent guard | none | im.elf's pid as detected, at most 16 bytes, inside a file-backed mapping of its maps (never a `/dev/...` mapping) or a reloaded mod's code, all from this session's reads | `DebuggerProtocol.kt:265` | `memReadsOutsideTheSessionsRangesAreRefusedAtTheGate` |
| 5 | Custom .mod files always need the risky-mod acknowledgement | no warning (`_custom_entry()`) | warning "Not from the release: verify this file was built for <the camera: model, firmware, build when read>"; SMOD v1 and AUTO_ON shown on the entry | `PhoneModCatalog.kt:101`, `mods_phone_install.dart` | `thePlannerCatalogIsTheOneTheMacVectorsUse`, `phone_mods_test.dart` |
| 6 | A file picked while the activity is recreated is not lost | n/a | imported anyway, Dart told with `customModsChanged()` and the next `catalogState()` | `ModsCatalogChannel.kt` | `phone_mods_test.dart` (model) |
| 7 | MenuTouchFull pin checked against the release asset | `tools_bundle.py` pins the loader only | 3,016 bytes, SHA-256 `6abfd294...6ad5`, the asset of `mlv2-layout-build-5`, checked by `fetch_mlv2_release.py --download` and `fetch_mods.py --download` at build time | `ReleaseArtifacts.kt`, `fetch_mods.py` | the build log |
| 8 | Scan time | `_inspect_debugger_state()` READs and hashes every staged `.mod` on each detect | the same, kept on purpose: it is what the Mac does | `MacDetect.kt` | `detectCameraMatchesTheMacFreshAndInstalled` |
| 9 | A failed guard upload leaves no guard (review of 30/11, accepted by the controller) | the guard, the request and the chmod come before its try/finally: a failure there leaves them in `/tmp_bt` | when one of the three fails and the camera still answers, the Mac's own `rm -f /tmp_bt/mlv2_guard /tmp_bt/mlv2.req` is sent before the failure is reported; nothing is sent after a USB failure | `MacSync.kt` `sync()` | `aFailedGuardUploadLeavesNoGuardBehind` |
| 10 | A (revised 30/11): the camera's identity read positively, and a target the Mac supports, before any write | falls back to "ILCE-6400" when the identity read fails; the catalog target is the user's choice and the plan refuses a camera of another target | nothing is written unless the product code, the model and the firmware (the updater's QUERY_VERSION) were read, none empty, and are a target of `phone_mods.json` (ILCE-6400 2.00, ILCE-6400A 1.01, as `catalog.SUPPORTED_CATALOG_TARGETS`); the phone picks that target's catalog, and each mod is planned only for it, as the Mac's plan does. Another body (ZV-E10, ILCE-7C, ILCE-6100...) gets "The Mod Manager has no mods for ...": nothing is written | `CameraScanner.identityBlocker()`, `unsupportedCamera()`, `PhoneModLibrary.forCamera()`, `PhoneModSync.expectedIdentity()` | `anIdentityThatWasNotReadWritesNothing`, `anotherFirmwareWritesNothing`, `aBodyTheModManagerHasNoModsForIsRefused`, `phone_mods_test.dart` |
| 11 | B: the install runs in a foreground service, its log written as it goes | n/a (desktop) | `ModsInstallService` (type connectedDevice, ongoing notification) holds the process in the foreground from the first USB command to the last; the raw log goes line by line to `mod-manager/phone-logs/install-log-*.txt`, so a killed process still leaves one | `ModsInstallService.kt`, `ModsChannel.install()`, `ScanReport.onLine` | `theInstallServiceIsAConnectedDeviceForegroundService`, `theInstallLogIsWrittenAsItGoes` |
| 12 | C: nothing while Android has the camera's card mounted | n/a | a removable USB volume Android reports mounted stops Detect (stage `card_mounted`, before any claim or command) and Install; the early claim waits too; the app says how to eject it and never to tap "set it up" (EN, FR) | `CameraScanner.mountedCards()` | `aCardAndroidHasMountedBlocksDetect`, `aCardMountedAfterTheScanBlocksInstall`, `mods_usb_wiring_test.dart` |
| 13 | D: room in the 1 MiB `/tmp_bt` | no check | the largest `/tmp_bt` will hold (guard, request, core and its temporary copy, every staged mod, every file to copy) must stay under 900 KiB, else "restart the camera first" | `PhonePlan.roomBlocker()` | `moreThanTmpBtCanTakeIsRefused` |
| 14 | E: a mod staged from the computer that the phone cannot install is kept | removes a catalog mod that is not switched on | a catalog mod the phone cannot install (Arrivederci, RearLcd60fps, ModsTabLook) is moved from the removals to `phone_kept`, shown as "installed from the computer, kept"; files outside the catalog are never removed, as on the Mac | `PhonePlan.keepWhatThePhoneCannotInstall()`, `mods_phone_install.dart` | `aModTheComputerStagedIsKept`, `phone_mods_test.dart`; the parity removal scenarios now remove a mod the phone can install (OpenGateSensor) |
| 15 | F: no tmpfs mounted over the one there | mounts a new tmpfs when the mkdir fails | when `/proc/mounts` already shows `/tmp_bt` as tmpfs and the mkdir fails (full), nothing more is sent: "restart the camera" | `MacSync.kt` `beforeStage`, `PhoneChecks.requireStageInRam()` | `aTmpfsThatIsThereIsNotMountedOver` |
| 16 | G: Detect opens only the camera's PIDs | n/a | `scan()` keeps to the device filter's PIDs, as the passive check: another Sony device is not opened (stage `unknown_device`) | `CameraScanner.scan()` | `anotherSonyStorageDeviceIsNotKeptFromAndroid` |
| 17 | H: the interface goes back to Android when the app closes for good, an unplug reads as one | n/a | the claim is released when the app finishes and nothing runs, or when the running install ends; an unplug is told from Android's device list even when the detach broadcast is gone: "The camera was disconnected during the install: restart the camera." | `ClaimKeeper`, `ModsChannel.dispose()`, `CameraScanner.installOn()` | `theClaimIsReleasedWhenTheLastWorkEndsAfterTheAppClosed`, `anUnplugDuringTheInstallSaysSo` |
| 18 | I: a hot reload the MENU did not pick up | fails ("Hot-reload failed or timed out") | the new file is in place and the reload request stays: the install goes on and says "file updated; open the camera's MENU to load it" (`mods_reload_pending` in the receipt, only then). A restart would clear the file instead, since `/tmp_bt` is RAM | `MacSync.kt` reload loop | `aHotReloadThatTimesOutKeepsTheNewFile`, `phone_mods_test.dart` |

| 19 | The camera's Sony build read before choosing a file (owner's request, 30/11) | does not tell ILCE-6400 2.00 builds 8.2.5.7 and 8.2.6.0 apart (QUERY_VERSION gives "2.00"); ships the 8.2.6.0 files and relies on Mod Loader v2 refusing a mod whose hook targets differ (`core.c toggle()`, `tgl_err 2`, shown ERR) and on Open Gate's own `err=oril_hdr` | after `detect_camera()`, on the phone's own debugger client (the Mac's frames keep their ids), READ of the first 4096 bytes of `/usr/lib/libInfraFsys.so` (two READs, 4064 + 32), FNV-1a 32, looked up in `build_probe` of `phone_mods.json`, which `tool/fetch_mods.py` generates from `LIBFSYS_FNV4096` in `mods/wifisync/wifisync_mod.c` at upstream `8dfd4f27` (`61e41f02` = 8.2.5.7, `e1c5b626` = 8.2.6.0; `--check-manifest`). The USB gate allows that one file and only its first 4096 bytes. Read again just before the first write: a different build stops the install. The scan result carries `camera`: model, firmware, product code, target, build, build status, fingerprint | `CameraBuild.kt`, `ReadablePaths.allowsRange()`, `CameraScanner.scan()`, `installOn()`, `cameraFacts()` | `CameraBuildTest`, `theGateLetsOnlyTheFirst4096BytesOfTheBuildFileThrough`, `scanThenInstallIsByteIdenticalToTheMacOverUsb` (`sync_8260.json`) |
| 20 | Build 8.2.6.0's Menu Touch Full is the Mac's SMOD v1 file | bundles `mods/menu_touch_full/MenuTouchFull.mod` (SMOD v1) for every FW 2.00 camera | offered only when the fingerprint says 8.2.6.0 (Mod Loader still checks the original hook bytes); its details say it has not been run from the phone on an 8.2.6.0 camera yet. Every 8.2.6.0 file carries that note | `fetch_mods.py` `PINS`, `NOT_RUN_8260` | `phone_mods_test.dart` |
| 21 | ILCE-6400A: catalog shown, install from the computer for now | installs with a locally built Mod Loader v2 (`--target ilce_6400a`); does not read this body's firmware (jiritsu_ram_only) | its catalog with the Mac's texts and its files pinned (`mods/ilce_6400a/`, Arrivederci computer only), but every install is refused: no Mod Loader v2 is published for it, and its firmware cannot be read positively; the reason starts "Install from the computer for now" | `fetch_mods.py` `TARGETS` (`loader_reason`), `PhoneModSync.mlv2Status()`, `identityBlocker()` | `the6400aShowsItsCatalogButIsLeftToTheComputer`, `a6400aScanIsTheMacsAndIsLeftToTheComputer` (`a6400a.json`), `phone_mods_test.dart` |
| 22 | An unknown fingerprint is never guessed | n/a | no fingerprint (no debugger, file missing or short) or one not in the table: every file made for one build is refused with the reason ("no file made for one build is sent"); a target with one build follows the Mac | `PhoneModTarget.resolve()`, `PhoneModCatalog.UNKNOWN_BUILD` | `anUnknownFingerprintIsNeverGuessed`, `aMissingOrShortLibraryIsAnUnknownBuild`, plan vectors `unknown_build_*` |

The updater INIT and QUERY_VERSION on Detect stay: the Mac sends them, and
the phone's packets match its bytes.

## Remaining differences, and why

1. No Senser: no debugger bootstrap, no PMCA tweaks, no compatibility
   check, no Undo or Restore. All of them write persistent memory or enter
   service mode; they stay on the computer.
2. The rulings of section 8.
3. `mlv2_build` in the receipt names the APK's build, not a Mac folder.
4. No tweak screen; Arrivederci and the mods with no file for the camera's build say
   why they are not installable from the phone.
5. Error class names in `detail` for USB failures that only the phone can
   have.
6. A staged mod whose name breaks smod.py's file-name rule is not read
   (null digest, as a failed read on the Mac); a custom file name ending in
   a newline is refused at import (the Mac accepts it, the name would end
   up in a shell command).
7. The phone holds the USB interface (Android would otherwise offer to
   format the card), opens only the camera PIDs of its device filter,
   gives back a device that is not a camera, leaves alone a card Android
   has mounted, and keeps a raw USB log of every install, written as it
   goes.
8. When the camera changed between the preview and Install, the phone
   stops instead of running the new plan: the owner's go is for the plan
   that was shown.
