import '../models/mods_models.dart';

/// What the Mods tab asks of the camera.
///
/// The USB transport is built separately: a Kotlin method channel
/// `com.bionz.looklab/mods` whose first, read-only call is `scanCamera()`.
/// It can answer with the map of the Mod Manager's
/// CameraService.detect_camera(), which [ModsCameraStatus.fromMap] reads.
/// Until it lands, the app runs on [FakeModsBridge].
abstract class ModsBridge {
  /// Reads where the camera stands. Read-only: never writes to the camera.
  Future<ModsCameraStatus> scanCamera();
}

/// Answers every scan with [status]. The phone uses it (as "cannot read
/// the camera yet") until the USB transport exists; tests set the status
/// they need.
class FakeModsBridge implements ModsBridge {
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
