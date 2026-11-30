# Mods over USB from the phone

Status: step 1, **read-only**. The app can detect the camera and read the
native USB debugger's state. It cannot write anything to the camera: no
code path exists for it.

The Mac Mod Manager (`src/a6400/mod_manager/camera_service.py`) reaches the
native USB debugger at each camera boot and pushes Mod Loader v2 and `.mod`
files into RAM. This app ports that to Android, starting with the detection
half (`CameraService.detect_camera()` and `_inspect_debugger_state()`).
The one-time persistent debugger install stays on the Mac.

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

Sense `09/81/81` means "busy". A debugger call is two SCSI commands (send the
frame, read the reply); each is retried every 20 ms while busy, within one
8-second budget (`NativeExchange` in `tools/camera_debugger.py`). GetModelInfo
is sent once and its reply polled at most 40 times in 8 s
(`tools/research/a6400a_native_readonly.py`). Sense `05/20/00` on feature
`0x23` means the debugger is not running.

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

Ops this step can encode (`ReadOnlyOp`), and the ones it uses:

| Op | Code | Payload | arg0 | arg1 | Reply | Used |
|---|---|---|---|---|---|---|
| INFO | 1 | empty | 0 | 0 | text: banner, pid, uid, ops, max_data | yes |
| READ | 2 | absolute path, no NUL, < 512 bytes | file offset | size 1..4064 | file bytes (`pread`, `O_RDONLY`); empty = end of file | yes |
| PS | 6 | empty | 0 | 0 | `"<pid> <comm>\n"` lines | yes |
| USB_STATE | 8 | empty | 0 | 0 | text receipt | no (see below) |

Example, `INFO` with id 1: `41 36 34 44 01 00 01 00 01 00 00 00` then zeros to
4096 bytes. `READ /proc/uptime` with id 4:
`41363444 0100 0200 04000000 00000000 0c000000 00000000 00000000 e00f0000`
followed by `/proc/uptime`.

`USB_STATE` is encoded and tested but not called: the installed daemon is v1
and answers -38 (ENOSYS), and on a protocol-2 daemon it reads the 128 KiB
klog ring through `/dev/mem`.

Not implemented on purpose (calling them throws `NotImplementedInThisStep`
before any frame is built): EXEC 3 (root shell, also the only way to push a
file), MEM 4 (ptrace attach on a camera process), THREADS 7, RECOVER 9, DMESG
10, RING_DUMP 11, RING_INFO 12, PING 13, STOP 255.

## Guards

Three independent checks keep this step read-only:

1. `ReadOnlyOp`: only INFO, READ, PS and USB_STATE frames can be built.
2. `CommandGate`: every USB command block is checked before the CBW is sent.
   Allowed: TEST UNIT READY, INQUIRY (36), REQUEST SENSE (18), GetModelInfo
   (the exact 8192-byte request, then 8192 in), and feature `0x23` frames,
   which must pass `DebuggerProtocol.isReadOnlyRequest`. Refused: updater
   feature 0, features 2/4/7, SCSI READ/WRITE, everything else.
3. `ReadablePaths`: READ only accepts `/proc/uptime`, `/proc/mounts`,
   `/proc/<pid>/comm`, `/proc/<pid>/maps`, `/tmp_bt/mlv2/core.bin`,
   `/tmp_bt/mods/mod_loader.log` and `/tmp_bt/mods/<name>.mod`. Every `/dev`
   path is refused (no `/dev/mem`, no `/dev/stream`).

The only control transfer is `CLEAR_FEATURE(ENDPOINT_HALT)`. No Senser, no
updater command, no PMCA backup.

## What "Detect camera" does

Method channel `com.bionz.looklab/mods`, method `scanCamera()`, on a
background thread:

1. List Sony devices (`054c`), log their interface classes, pick the one with
   a Mass Storage Bulk-Only interface. Service (`02a9`, `0336`) and updater
   (`033a`, `03e2`) PIDs are refused; PTP only (PC Remote, MTP) asks for Mass
   Storage mode.
2. USB permission (explicit, mutable `PendingIntent`; not-exported receiver;
   60 s), `openDevice`, `claimInterface(force = true)`.
3. TEST UNIT READY (a no-card sense is only logged), INQUIRY (`Sony` / `DSC`
   required before any Sony command), GetModelInfo: model and product code.
   The serial number in the same reply is dropped.
4. Debugger INFO: reachable, banner, protocol, ops; warns if `feature` is not
   `0x23` or `max_data` is not 4064.
5. `/proc/uptime`; PS for exactly one `im.elf`; `/proc/<pid>/comm`;
   `/proc/<pid>/maps` (512 KiB limit) for the `viewUnified2.so` and
   `libtestcmd.so` bases, reported as biases against `0x155E6000` and
   `0x05660000`.
6. `/proc/mounts`: `/tmp_bt` must be a read-write `tmpfs` (RAM).
7. One byte of `/tmp_bt/mlv2/core.bin` (Mod Loader staged), the SHA-256 of
   `/tmp_bt/mods/MenuTouchFull.mod` if present (release build-5:
   `6abfd294…6ad5`), the last 20 lines of `mod_loader.log`.
8. Release the interface and close, in all cases. An unplug
   (`ACTION_USB_DEVICE_DETACHED`) closes the link and ends the scan.

The result map holds these fields, the USB commands sent by kind
(`commandsSent`) and a timestamped raw log of every command and sense.

Not read in this step, and shown as such: the firmware version (the Mac uses
the updater command set, `SonyUpdaterCamera.init`), the hook bytes (need MEM),
the list of staged `.mod` files (needs EXEC; a directory cannot be READ).

The device filter (`res/xml/sony_camera_filter.xml`, attach intent on
`MainActivity`) lists `054c:0ca8` (Mass Storage) and `054c:0ca7` (seen by the
Mac). The interface check decides, not the PID.

## On the owner's phone (30/11)

Seen on a Samsung SM-F971B with a USB-C OTG adapter, then the camera's
USB-A to micro-USB cable, camera in Mass Storage:

- Host mode works; the phone powers the camera.
- Android adds the USB storage, then posts "Sony USB drive not supported,
  tap to set it up". Tapping it would **format the camera's card**. The
  Mods tab and the lab screen say so in red, in English and French,
  before and while connecting.
- Without the OTG adapter (plain USB-C to micro-USB) the phone stays a
  USB device and sees nothing. In the phone's USB notification,
  "USB controlled by" must be "This device".

So the app takes the interface away from Android's storage driver as soon
as it may, and holds it:

- On `USB_DEVICE_ATTACHED` (broadcast, or the activity intent from the
  device filter, which comes with USB access) and on every passive
  `peekCamera()`, if access is already granted, the interface is claimed
  (`force = true`). Nothing is sent to the camera.
- The claim is held while the camera stays plugged in; scans reuse it.
  It is released on unplug, when no camera is found, on a USB failure
  (the next scan starts clean) and when the app closes.
- Android's removable volumes (`StorageManager`, "description: state")
  are written to the raw log before and after the claim, to see whether
  Android mounted the card. Whether an unmountable card is listed at all
  is not known yet.

## Mods tab

The Mods tab's Setup runs on `UsbModsBridge`: opening the tab only peeks,
"Detect camera" runs the read-only scan, plugging the camera in or out
peeks again (`usbChanged`). `detectCameraMap()` gives the scan the keys of
`CameraService.detect_camera()` and says only what was read: firmware
empty, hook state never `v2` (`v2_core_staged` with `core.bin`, else
`unknown`), staged mods limited to MenuTouchFull.mod, and the new state
`usb_attached` for a camera on the cable that was not read.

## Install from the phone (step B)

Mods & Tweaks > Menu Touch Full > Install writes Mod Loader v2 and
MenuTouchFull.mod into the camera's RAM, as the protocol map's POC
sequence says. It is on only after a read-only scan that reports
`installReady`, and it asks first: an explanation (what, where, how to
undo, battery), then a confirm dialog. Turning the camera off undoes it.

- Files: release `mlv2-layout-build-5` of ivica00/bionz-x-research (MIT,
  LICENSE at the repository root): `core.bin`, `mlv2.req`,
  `mlv2_guard_arm` (the Mac's pins in `tools_bundle.py`) and
  `MenuTouchFull.mod`. They are not in git: `tool/fetch_mlv2_release.py
  --from DIR` or `--download` puts them in
  `android/app/src/main/assets/mlv2/` (git-ignored), checking size and
  SHA-256; the phone checks them again before the first USB command.
- Shell: only `ExecTemplates` (all under /tmp_bt), the Mac's exact text.
  EXEC frames pass the USB gate only on the installer's pipe and only if
  they are one of the templates. MEM, STOP, RECOVER and guard `upgrade`
  stay out.
- Sequence: preflight (ILCE-6400, debugger, one im.elf, the 8.2.5.7
  layout biases -0x61000 / +0x27b8000, /tmp_bt tmpfs), mkdir (no mount),
  guard + request (read back), chmod, guard `check` (stock -> install,
  v2 -> already, else stop), core (read back, mv), guard `install`
  (GUARD_EXIT=0 and INSTALLED), guard `check` again (hooks=v2
  shim=shim), always `rm -f` guard and request, the mod (.part, read
  back, mv), then the mod's SHA-256, uptime and INFO. A JSON receipt
  without serial goes to the app's files, `mods-receipts/`.
- Firmware is not read (that needs the updater commands): the layout
  biases and the guard's exact original-byte check stand in for it.

## Not verified without hardware

- `claimInterface(force = true)` on the owner's Samsung phone, and the first
  Bulk-Only exchange after it.
- Which PID the camera presents to an Android host with USB Connection on
  Auto, and whether the SD card is mounted by Android before the claim. The
  phone's storage view of the card will not come back until a replug.
- The CSW tag: tag 0 is what PMCA sends and the camera answers; a non-zero tag
  was not tried.
- The exact INFO text of the installed v1 daemon (the fake daemon in the
  tests copies the receipt of 29/11).

## Next steps

The write half of `_sync_mlv2_and_mods`, after an explicit go from the owner
for each run: `mkdir` under `/tmp_bt`, push `mlv2_guard`, `mlv2.req` and
`core.bin` (EXEC `echo -ne` chunks with read-back), guard `check` then
`install`, remove the guard, push the `.mod`, verify the hooks with MEM.
EXEC should be built only from a fixed list of command templates with paths
limited to `/tmp_bt` and `/proc/<pid>`, never a free-form shell. Release
files embedded in the APK must be pinned by SHA-256.

## Files

- `android/app/src/main/kotlin/com/bionz/looklab/mods/`: `DebuggerProtocol.kt`
  (frames, ops), `DebuggerClient.kt` (client, read allowlist, text parsing),
  `SonyMscTransport.kt` (Bulk-Only, `CommandGate`, Sony commands),
  `UsbSelection.kt`, `CameraScanner.kt` (permission gate, scan, report),
  `AndroidUsbHost.kt`, `ModsChannel.kt`.
- Tests in `android/app/src/test/kotlin/com/bionz/looklab/mods/`, with byte
  vectors produced by `tools/camera_debugger.py` and a fake camera that
  speaks Bulk-Only and runs a fake v1 daemon.
- Flutter: `lib/services/mods_bridge.dart`, `lib/screens/mods_lab_screen.dart`
  (Settings > Mods (lab), temporary).
