# Mods over USB from the phone

Status: the phone runs the Mac Mod Manager's own detect, plan and install
steps for Mod Loader v2 and the mods the owner ticks (catalog mods published
for the camera's build, and custom .mod files), into the camera's RAM only.
A few phone-only checks stop an install the Mac would run; they are listed
in `USB_MODS_PARITY.md` with the reason for each.
`USB_MODS_PARITY.md` maps every Mac step to the phone, with the tests that
check them byte for byte against the Mac's code.

The Mac Mod Manager (`src/a6400/mod_manager/camera_service.py`) reaches the
native USB debugger at each camera boot and pushes Mod Loader v2 and `.mod`
files into RAM. This app ports `detect_camera()`, `plan_install()` and
`execute_install()` / `_sync_mlv2_and_mods()` to Android. The one-time
persistent debugger install, PMCA tweaks and Restore stay on the computer
(Senser, persistent writes).

## Transport

There is no vendor USB interface on the camera. Everything goes through the
camera's normal **Mass Storage** interface: class `08`, subclass `06`,
protocol `50` (Bulk-Only Transport), one bulk IN and one bulk OUT endpoint
(`0x81` / `0x02` on the ILCE-6400, found at runtime).

Android has no SCSI pass-through API, so the app speaks Bulk-Only Transport
itself after `claimInterface(intf, force = true)`, exactly like PMCA's libusb
`MscBbbDriver` on the Mac:

| Packet | Size | Layout (little-endian) |
|---|---|---|
| CBW | 31 | `"USBC"`, tag u32 (always 0, as PMCA), data length u32, flags u8 (`0x00` OUT, `0x80` IN), LUN u8 (0), CB length u8, CB[16] |
| data | n | OUT or IN, one `bulkTransfer` |
| CSW | 13 | `"USBS"`, tag u32 (must echo 0), residue u32, status u8 |

- CSW status 1: REQUEST SENSE (`03 00 00 00 12 00`, 18 bytes IN); sense =
  (byte 2 & 0x0F, byte 12, byte 13).
- Stalled data phase (`bulkTransfer` returns -1): standard
  `CLEAR_FEATURE(ENDPOINT_HALT)` control request on that endpoint, then the
  CSW is still read. A stalled CSW gets one clear and one retry.
- CSW status 2 (phase error), a wrong signature or a wrong tag: the scan
  stops. There is no Bulk-Only reset: the user unplugs and replugs.
- 5 s per bulk transfer.

Sony's vendor SCSI command is opcode `0x7A` plus a little-endian "feature"
and 7 zero bytes (12-byte CB):

| Use | CB | OUT | IN |
|---|---|---|---|
| Debugger frame | `7a 23 00 00 00 00 00 00 00 00 00 00` | 4096 | 4096 |
| GetModelInfo | `7a 01 00 00 00 00 00 00 00 00 00 00` | 8192 (`{dataSize 0, cmd 1, dir 0}` + zeros) | 8192 |
| Updater INIT / QUERY_VERSION | `7a 00 00 00 00 00 00 00 00 00 00 00` | 32 (PMCA `PacketHeader`, command `0x1` / `0x20`) | 512 |

Sense `09/81/81` means "busy". A debugger call is two SCSI commands (send the
frame, read the reply); each is retried every 20 ms while busy, within one
8-second budget (`NativeExchange` in `tools/camera_debugger.py`). GetModelInfo
and the updater commands are sent again while busy, as PMCA does. Sense
`05/20/00` on feature `0x23` means the debugger is not running.

## Debugger frame

Every request and reply is exactly 4096 bytes: a 32-byte header
(`struct '<IHHIiIIII'`) and 4064 data bytes, zero padded.

| Offset | Type | Field | Request | Reply |
|---|---|---|---|---|
| 0 | u32 | magic | `0x44343641` (`41 36 34 44`) | same |
| 4 | u16 | version | 1 | 1 |
| 6 | u16 | op | see below | same |
| 8 | u32 | id | +1 per request | same id, else refused |
| 12 | i32 | status | 0 | ≥ 0 ok, < 0 = -errno |
| 16 | u32 | length | payload bytes | payload bytes (≤ 4064) |
| 20 | u32 | flags | 0 | bit 0 truncated, bit 1 timed out; other bits refused |
| 24 | u32 | arg0 | | |
| 28 | u32 | arg1 | | |

Ops the phone sends, all as the Mac sends them:

| Op | Code | Payload | arg0 | arg1 | Reply |
|---|---|---|---|---|---|
| INFO | 1 | empty | 0 | 0 | text: banner, pid, uid, ops, max_data |
| READ | 2 | absolute path, no NUL, < 512 bytes | file offset | size 1..4064 | file bytes (`pread`, `O_RDONLY`); empty = end of file |
| EXEC | 3 | one of the Mac's shell commands (`ExecTemplates.kt`) | 0 | 0 | output; status = exit code |
| MEM | 4 | u32 size | pid | address | process memory (ptrace read) |
| PS | 6 | empty | 0 | 0 | `"<pid> <comm>\n"` lines |
| PING | 13 | empty | nonce | 0 | the v1 daemon answers -38; the Mac then sends INFO |

Example, `INFO` with id 1: `41 36 34 44 01 00 01 00 01 00 00 00` then zeros to
4096 bytes.

Never sent (refused before any frame is built and again at the USB gate):
THREADS 7, USB_STATE 8 (reads the klog ring through `/dev/mem` on protocol
2), RECOVER 9, DMESG 10, RING_DUMP 11, RING_INFO 12, STOP 255.

## Guards

Independent checks keep the phone to the Mac's commands:

1. `CommandGate` (`SonyMscTransport.kt`): every USB command block and data-out
   buffer is checked before the CBW is sent. Allowed: TEST UNIT READY,
   INQUIRY (5..255), REQUEST SENSE (18), GetModelInfo (the exact 8192-byte
   request), the updater's exact INIT and QUERY_VERSION packets, and feature
   `0x23` frames: INFO, PS, PING, READ of an allow-listed path, EXEC of a
   Mac command template (read-only ones while scanning, all while
   installing), MEM of an allow-listed range. Refused: every other updater
   command, Senser, features 2/4/7, SCSI READ/WRITE, everything else.
2. `ExecTemplates`: the Mac's exact command strings, recognized whole. Every
   write is under `/tmp_bt`; mod names follow smod.py's file-name rule.
3. `ReadablePaths`: READ only of `/proc/<pid>/maps`, `/tmp_bt/mods/<name>.mod`,
   the upload paths (read-back), and the phone's two checks (`/proc/mounts`,
   `/tmp_bt/mods/mod_loader.log`). Every `/dev` path is refused; the USB
   gate checks the path inside each READ frame too.
4. `MemAllowList`: set from the session's own reads, not by the code that
   asks: MEM only for the im.elf pid the session found, at most 16 bytes,
   inside a file-backed mapping of its `/proc/<pid>/maps` or a mod
   hot-reloaded in this session.

The only control transfer is `CLEAR_FEATURE(ENDPOINT_HALT)`. No Senser, no
PMCA backup, nothing persistent.

## What "Detect camera" does

Method channel `com.bionz.looklab/mods`, method `scanCamera()`, on a
background thread:

1. List Sony devices (`054c`), log their interface classes, pick the one with
   a Mass Storage Bulk-Only interface. Service (`02a9`, `0336`) and updater
   (`033a`, `03e2`) PIDs are refused; PTP only (PC Remote, MTP) asks for Mass
   Storage mode.
2. USB permission (explicit, mutable `PendingIntent`; not-exported receiver;
   60 s), `openDevice`, `claimInterface(force = true)`.
3. `detect_camera()` as the Mac (`MacDetect.kt`): PMCA identity (model from
   GetModelInfo, serial dropped; firmware from the updater), then a debugger
   session: INFO, uptime, `im.elf`, its maps, the three hook bytes, core.bin,
   the staged mods and their SHA-256, the loader log tail.
4. `plan_install()` for "Menu Touch Full ON" (`MacPlan.kt`), with the
   catalog and the Mod Loader build the app carries.
5. The interface stays claimed while the camera is plugged in. An unplug
   (`ACTION_USB_DEVICE_DETACHED`) closes the link and ends the scan.

The result map holds the Mac's `detect` and `plan` dicts, `installReady` and
its blockers, the USB commands sent by kind and a timestamped raw log.

The device filter (`res/xml/sony_camera_filter.xml`, attach intent on
`MainActivity`) lists `054c:0ca8` (Mass Storage) and `054c:0ca7` (seen by the
Mac). The interface check decides, not the PID.

## On an Android phone (30/11)

Seen on an Android phone with a USB-C OTG adapter, then the camera's
USB-A to micro-USB cable, camera in Mass Storage:

- Host mode works; the phone powers the camera.
- Android adds the USB storage, then posts "Sony USB drive not supported,
  tap to set it up". Tapping it would **format the camera's card**. The
  Mods tab says so in red, in English and French,
  before and while connecting.
- Without the OTG adapter (plain USB-C to micro-USB) the phone stays a
  USB device and sees nothing. In the phone's USB notification,
  "USB controlled by" must be "This device".

So the app takes the interface away from Android's storage driver as soon
as it may, and holds it:

- On `USB_DEVICE_ATTACHED` (broadcast, or the activity intent from the
  device filter, which comes with USB access) and on every passive
  `peekCamera()`, if access is already granted and the PID is one of the
  device filter's camera PIDs, the interface is claimed (`force = true`).
  Nothing is sent to the camera. Another Sony storage device is left to
  Android.
- The claim is held while the camera stays plugged in; scans reuse it.
  It is released on unplug, when Detect camera finds no Sony camera in
  Mass Storage (PMCA's own check), on a USB failure (the next scan starts
  clean) and when the app closes for good. The scanner and its thread are
  process-wide: a rotated or recreated activity does not stop an install
  or take the interface from it.
- Android's removable volumes (`StorageManager`, "description: state")
  are written to the raw log before and after the claim, to see whether
  Android mounted the card. Whether an unmountable card is listed at all
  is not known yet.

## Mods tab

Setup runs on `UsbModsBridge`: opening the tab only peeks, "Detect camera"
runs the scan, plugging the camera in or out peeks again (`usbChanged`).
`ModsCameraStatus.fromMap()` reads the Mac's `detect_camera()` dict as the
Mac GUI does; before a read, `usb_attached` says a camera is on the cable.
"Export receipts" shares the receipts and logs kept on the phone.

## Install from the phone

Mods & Tweaks has three parts, each named as on the computer's Mod Manager
and in its own words (`assets/mods/catalog.json`, written by
`tool/gen_mods_catalog.py` from `catalog.py` and `tools/mod_manager_ui/`;
French from `tool/mods_catalog_fr.json`, keyed by the exact English, so
`--check` fails when the Mod Manager changes a text):

- Mods that run in memory ("Runtime Camera Mods"): every catalog mod of
  the camera's target (ILCE-6400 2.00 or ILCE-6400A 1.01) with its Mod
  Manager title, summary, status, compatibility and warning. The owner
  ticks the ones with a file published for the camera's Sony build and
  carried by this APK. ILCE-6400 firmware 2.00 exists as builds 8.2.5.7
  (Sony's public updater) and 8.2.6.0; the phone reads which one from the
  fingerprint of `/usr/lib/libInfraFsys.so` (as the WiFiSync mod does;
  USB_MODS_PARITY.md section 8, rows 19 to 22) and never guesses: before a
  read the rows say which builds have a file, after an unknown fingerprint
  no file made for one build is sent. The others say why not, in plain
  words, then with the Mod Manager's own `unavailable_reason` when it has
  no file either; Arrivederci is computer only for now; the ILCE-6400A is
  installed from the computer for now (no published Mod Loader v2).
- Your own .mod files ("+ Add Custom .mod"): a button opens Android's file
  picker; the file is checked as the Mod Manager checks it (an Arrivederci
  file is refused under any file name). Then the install of everything
  ticked.
- Permanent tweaks ("Permanent Firmware Tweaks"): never from the phone
  (its installs are undone by a restart; these are saved in the camera).
  A card says what permanent means and gives the steps on the computer with
  the names its window shows.

Install is on only after a scan that says the phone can install on this
camera. Then:

1. The preview: `plan_install()` of the ticked mods on the last read
   (`planMods`, no USB). What the install would delete from the camera's
   memory is shown first, in red; then what is copied and kept; the
   warnings of risky mods (Open Gate, every custom .mod).
2. A battery tick, and a separate tick for the warnings when the plan has
   any (the Mac's `confirmed_permanent`); a confirm dialog that repeats the
   removals and the warnings.
3. The Mac GUI's `start_install()`: `detect_camera()` and `plan_install()`
   again (nothing is written if the plan is not the one shown), the
   phone's checks (no removal while Mod Loader reports a mod on, read
   before any write and again just before the files go; `/tmp_bt` in RAM,
   read before the Mac's mkdir and again before the first file), then
   `execute_install()` (`MacSync.kt`), step for step as the Mac, with the
   phone kept awake.
4. The result: each mod's status from the Mac's receipt, the step where a
   failure stopped and whether anything was written.

Turning the camera off undoes it.

Before any write the phone also requires (USB_MODS_PARITY.md section 8): the
camera's model, product code and firmware read positively (ILCE-6400, 2.00);
no card Android has mounted from the camera; room for everything in the
1 MiB `/tmp_bt`. A catalog mod staged from the computer that the phone cannot
install is kept. The install runs in a foreground service with an ongoing
notification, and its raw log is written as it goes.

- Files: release `mlv2-layout-build-5` of ivica00/bionz-x-research (MIT,
  LICENSE at the repository root): `core.bin`, `mlv2.req`,
  `mlv2_guard_arm`, `build.json` (`tool/fetch_mlv2_release.py`) and the
  catalog mods (`tool/fetch_mods.py`, pins in `assets/mods/phone_mods.json`).
  They are not in git: `--from DIR` or `--download` puts them in
  `android/app/src/main/assets/mlv2/` and `assets/mods/` (git-ignored),
  checking size and SHA-256; the phone checks them again and validates the
  loader as `validate_mlv2_build()` does.
- Receipt: `install-receipt-YYYYmmdd-HHMMSS.json` in the app's
  `mod-manager/receipts/`, the Mac's JSON text, no serial. A failed install
  keeps its raw USB log in `mod-manager/phone-logs/`.

## Not verified without hardware

Seen on the owner's phone and camera (30/11): the claim with `force = true`,
the read-only scan, and the step-B install of Mod Loader v2 and Menu Touch
Full. Not seen yet from the phone, only against the Mac's recorded
sequences:

- The updater INIT and QUERY_VERSION (firmware), the three MEM hook reads
  and the Mac's read-only shell commands during a scan.
- Several mods, custom mods, removals and hot reloads in one session; the
  phone's own checks (`/proc/mounts`, Mod Loader's log).
- PING on the installed v1 daemon (-38, then INFO, as the Mac's comment says).
- Which PID the camera presents to an Android host with USB Connection on
  Auto.
- The CSW tag: tag 0 is what PMCA sends and the camera answers; a non-zero tag
  was not tried.

## Next steps

- One real install with this APK, after the owner's go, then compare its
  receipt with a Mac install receipt of the same build.
- The one-time debugger install and PMCA tweaks stay on the computer.

## Files

- `android/app/src/main/kotlin/com/bionz/looklab/mods/`: `MacDetect.kt`
  (PMCA identity, `detect_camera()`), `MacPlan.kt` (`plan_install()`),
  `MacSync.kt` (`execute_install()`, `_sync_mlv2_and_mods()`), `Smod.kt`
  (`parse_smod()`, `validate_mlv2_build()`), `PyJson.kt` (Python's
  `json.dumps`), `PhoneChecks.kt` (the phone-only checks),
  `PhoneModCatalog.kt`, `CustomModStore.kt`, `PhoneModSync.kt` (the
  catalog, custom files and loader the Mac's flow gets), `ExecTemplates.kt`,
  `DebuggerProtocol.kt`, `DebuggerClient.kt`, `SonyMscTransport.kt`
  (Bulk-Only, `CommandGate`), `UsbSelection.kt`, `CameraScanner.kt`,
  `ReleaseArtifacts.kt`, `AndroidUsbHost.kt`, `ModsChannel.kt`,
  `ModsCatalogChannel.kt`.
- Tests in `android/app/src/test/kotlin/com/bionz/looklab/mods/`:
  `MacParityTest.kt` replays the fixtures that
  `tool/gen_mod_manager_parity.py` writes from the Mac's own code
  (`src/test/resources/parity/`, `--check` for staleness); `ModPlannerTest`
  and `SmodTest` replay `tool/gen_mod_vectors.py`'s vectors
  (`src/test/resources/mods/`); a fake camera speaks Bulk-Only and runs a
  fake v1 daemon.
- Flutter: `lib/services/usb_mods_bridge.dart`,
  `lib/services/phone_mods_bridge.dart`, `lib/screens/mods_setup.dart`,
  `lib/screens/mods_phone_install.dart`, `lib/screens/phone_mods_controller.dart`.
  The raw USB log of the last scan and of the last install is folded in
  Setup ("Raw log"); the temporary Settings > Mods (lab) screen is gone.
