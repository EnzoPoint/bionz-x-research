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

  @override
  Future<ModInstallResult> installTouchMod(
    void Function(ModInstallProgress) onProgress,
  ) async {
    final result = await usb.installTouchMod(onProgress: onProgress);
    // The camera changed: read it again before offering anything else.
    _lastRead = null;
    return result;
  }

  @override
  bool get keepsReceipts => true;

  @override
  Future<int> exportReceipts() => usb.exportReceipts();

  /// A cable came or went: what was read no longer holds.
  @override
  Stream<void> get changes => usb.changes.map((_) => _lastRead = null);
}

ModsCameraStatus statusFromUsbScan(CameraScan scan) =>
    ModsCameraStatus.fromMap(detectCameraMap(scan), usb: scan);

/// The dict ModsCameraStatus.fromMap() reads. When the phone read the camera
/// it is the Mac's own detect_camera() dict, as the native side computed it
/// (MacDetect.kt, checked frame for frame against the Mac). Before that, the
/// phone's USB stage says where things stand: "offline" with no camera,
/// "usb_attached" for a camera on the cable that was not read (yet, or the
/// read stopped), "unavailable" when this build cannot use USB.
Map<String, dynamic> detectCameraMap(CameraScan s) {
  final detect = s.detect;
  if (detect != null) return Map<String, dynamic>.of(detect);
  final state = switch (s.stage) {
    'error' => 'unavailable',
    'no_camera' || 'unplugged' => 'offline',
    _ => 'usb_attached',
  };
  return {
    'connected': state == 'usb_attached',
    'state': state,
    'mlv2_hook_state': 'none',
    'staged_mods': const [],
    'detail': s.message,
  };
}
