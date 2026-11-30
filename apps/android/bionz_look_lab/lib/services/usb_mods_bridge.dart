import '../models/mods_models.dart';
import 'mods_bridge.dart';
import 'usb_scan_bridge.dart';

/// The Mods tab's camera on the phone: the read-only USB scan of
/// `com.bionz.looklab/mods`, answered as a [ModsCameraStatus].
class UsbModsBridge extends ModsBridge {
  UsbModsBridge([this.usb = const PlatformUsbScanBridge()]);

  final UsbScanBridge usb;

  /// The last full read, kept while the same camera stays plugged in, so
  /// reopening the tab does not hide what "Detect camera" found.
  ModsCameraStatus? _lastRead;

  @override
  Future<ModsCameraStatus> scanCamera() async {
    final status = statusFromUsbScan(await usb.scanCamera());
    _lastRead = status.readOverUsb ? status : null;
    return status;
  }

  @override
  Future<ModsCameraStatus> peek() async {
    final scan = await usb.peekCamera();
    final last = _lastRead;
    if (scan.stage == 'not_read' &&
        last != null &&
        last.usb?.usbId == scan.usbId) {
      return last;
    }
    _lastRead = null;
    return statusFromUsbScan(scan);
  }

  /// A cable came or went: what was read no longer holds.
  @override
  Stream<void> get changes => usb.changes.map((_) => _lastRead = null);
}

ModsCameraStatus statusFromUsbScan(CameraScan scan) =>
    ModsCameraStatus.fromMap(detectCameraMap(scan), usb: scan);

/// The phone's scan in the keys of the Mod Manager's
/// CameraService.detect_camera(), saying only what was actually read:
///
/// - state: "debugger_ready" when the debugger answered; else, for a
///   camera that was read, "msc_verified" (ILCE-6400) or "msc_unsupported",
///   as the Mac does when its debugger session fails; "usb_attached" when a
///   camera is on USB but was not read; "offline" when there is none;
///   "unavailable" when this build cannot use USB.
/// - firmware_version: always empty. The Mac reads it with the updater
///   command set, which the phone does not use.
/// - mlv2_hook_state: never "v2". The hook bytes need a memory read the
///   phone does not do, so with the debugger it is "v2_core_staged" when
///   /tmp_bt/mlv2/core.bin is there and "unknown" otherwise, the same rule
///   as detect_camera() when the hooks cannot be confirmed.
/// - staged_mods: only MenuTouchFull.mod, the one file the phone checks;
///   listing /tmp_bt/mods needs a shell command the phone does not run.
Map<String, dynamic> detectCameraMap(CameraScan s) {
  final state = switch (s.stage) {
    'done' when s.debuggerReachable => 'debugger_ready',
    'done' when s.model == 'ILCE-6400' => 'msc_verified',
    'done' when s.model != null => 'msc_unsupported',
    'error' => 'unavailable',
    'no_camera' || 'unplugged' || 'not_a_camera' => 'offline',
    _ => 'usb_attached',
  };
  final hookState = !s.debuggerReachable
      ? 'none'
      : (s.modLoaderStaged == true ? 'v2_core_staged' : 'unknown');
  return {
    'connected': state != 'offline' && state != 'unavailable',
    'state': state,
    'transport': s.debuggerReachable
        ? 'native_debugger'
        : (s.usbId == null ? 'none' : 'msc'),
    'debugger_active': s.debuggerReachable,
    'model_name': s.model,
    'model_code': s.productCode,
    'firmware_version': '',
    'mlv2_hook_state': hookState,
    'staged_mods': [
      if (s.pocModStaged == true)
        {
          'filename': s.pocModName ?? 'MenuTouchFull.mod',
          'matches_release': s.pocModMatchesRelease,
        },
    ],
    'im_pid': s.imElfPid,
    'uptime': s.uptimeSeconds,
    'debugger_info': s.debuggerVersion,
    'log_tail': s.modLoaderLogTail,
    'detail': s.message ?? s.debuggerError,
  };
}
