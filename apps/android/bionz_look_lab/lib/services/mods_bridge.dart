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

  /// The Mac's execute_install() of the last scan's plan: Mod Loader v2 and
  /// MenuTouchFull.mod into the camera's RAM. Only offered after a read
  /// that says it can be (CameraScan.installReady).
  Future<ModInstallResult> installTouchMod(
    void Function(ModInstallProgress) onProgress,
  ) async => ModInstallResult.failed('Installing is not available here.');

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

  /// A supported camera in mass storage, before the one-time debugger
  /// install.
  FakeModsBridge.withoutDebugger()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.found,
          model: 'ILCE-6400',
          firmware: '2.00',
        ),
      );

  /// Debugger installed and Mod Loader v2 running with the touch mod.
  FakeModsBridge.ready()
    : this(
        const ModsCameraStatus(
          state: ModsCameraState.ready,
          model: 'ILCE-6400',
          firmware: '2.00',
          loader: ModLoaderState.running,
          stagedMods: ['MenuTouchFull.mod'],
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
