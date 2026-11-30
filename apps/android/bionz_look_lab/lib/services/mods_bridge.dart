import '../models/mods_models.dart';

/// What the Mods tab asks of the camera.
///
/// On the phone this is [UsbModsBridge] (usb_mods_bridge.dart): the Kotlin
/// method channel `com.bionz.looklab/mods`, whose scan is the Mod Manager's
/// own CameraService.detect_camera() dict, which [ModsCameraStatus.fromMap]
/// reads. Elsewhere (tests, previews) the app
/// runs on [FakeModsBridge].
abstract class ModsBridge {
  const ModsBridge();

  /// Reads where the camera stands ("Detect camera"). Read-only: sends
  /// only the Mac's read-only detect_camera() commands.
  Future<ModsCameraStatus> scanCamera();

  /// What can be known without reading the camera, when the tab opens or a
  /// cable comes or goes. Defaults to [scanCamera] for bridges whose scan
  /// is passive anyway.
  Future<ModsCameraStatus> peek() => scanCamera();

  /// Fires when a USB device is plugged in or out.
  Stream<void> get changes => const Stream.empty();

  /// The phone keeps install receipts that [exportReceipts] can share.
  bool get keepsReceipts => false;

  /// Shares the install receipts and logs kept on the phone; how many files.
  Future<int> exportReceipts() async => 0;
}

/// Answers every scan with [status]. The phone uses it (as "cannot read
/// the camera yet") until the USB transport exists; tests set the status
/// they need.
class FakeModsBridge extends ModsBridge {
  FakeModsBridge([this.status = ModsCameraStatus.unavailable]);

  /// No camera plugged in.
  FakeModsBridge.noCamera() : this(ModsCameraStatus.offline);

  /// A camera on the cable, not checked yet.
  FakeModsBridge.plugged()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.attached,
          usb: CameraScan(
            stage: 'not_read',
            usbVendorId: 0x054C,
            usbProductId: 0x0CA8,
          ),
        ),
      );

  /// A camera whose card Android opened: the phone left it alone.
  FakeModsBridge.cardMounted()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.attached,
          usb: CameraScan(
            stage: 'card_mounted',
            usbVendorId: 0x054C,
            usbProductId: 0x0CA8,
            storageVolumes: ['Sony USB drive: mounted'],
          ),
        ),
      );

  /// A supported camera in mass storage, checked, before the one-time
  /// debugger install.
  FakeModsBridge.withoutDebugger()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.found,
          model: 'ILCE-6400',
          firmware: '2.00',
          usb: CameraScan(
            stage: 'done',
            usbVendorId: 0x054C,
            usbProductId: 0x0CA8,
            detect: {
              'connected': true,
              'state': 'msc_verified',
              'debugger_active': false,
              'model_name': 'ILCE-6400',
              'model_code': '0032858730',
              'firmware_version': '2.00',
            },
            installBlockers: [
              'The one-time USB debugger setup is done from a computer, '
                  'with the Mod Manager.',
            ],
            installBlockerCodes: ['needs_computer'],
            camera: CameraFacts(
              identityRead: true,
              model: 'ILCE-6400',
              modelCode: '0032858730',
              firmware: '2.00',
              target: 'ilce_6400',
              hasCatalog: true,
            ),
          ),
        ),
      );

  /// Checked: debugger installed and Mod Loader v2 running with the touch
  /// mod, build 8.2.5.7, ready for an install.
  FakeModsBridge.ready()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.ready,
          model: 'ILCE-6400',
          firmware: '2.00',
          loader: ModLoaderState.running,
          stagedMods: ['MenuTouchFull.mod'],
          usb: CameraScan(
            stage: 'done',
            usbVendorId: 0x054C,
            usbProductId: 0x0CA8,
            detect: {
              'connected': true,
              'state': 'debugger_ready',
              'debugger_active': true,
              'debugger_info': 'usbcmd 2',
              'model_name': 'ILCE-6400',
              'model_code': '0032858730',
              'firmware_version': '2.00',
              'mlv2_hook_state': 'v2',
              'im_pid': 152,
              'uptime': '312 s',
              'staged_mods': [
                {
                  'filename': 'MenuTouchFull.mod',
                  'remote_path': '/tmp_bt/mods/MenuTouchFull.mod',
                },
              ],
            },
            installReady: true,
            camera: CameraFacts(
              identityRead: true,
              model: 'ILCE-6400',
              modelCode: '0032858730',
              firmware: '2.00',
              target: 'ilce_6400',
              hasCatalog: true,
              build: '8.2.5.7',
              buildStatus: BuildStatus.known,
              fingerprint: '61e41f02',
            ),
          ),
        ),
      );

  ModsCameraStatus status;

  /// How many scans were asked for.
  int scans = 0;

  @override
  Future<ModsCameraStatus> scanCamera() async {
    scans++;
    return status;
  }
}
