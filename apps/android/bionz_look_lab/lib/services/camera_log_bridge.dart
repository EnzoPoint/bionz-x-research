import 'package:flutter/services.dart';

/// The camera's own log as the phone keeps it (CameraLog.kt on Android): the
/// camera forgets its log when it restarts, the phone does not.
abstract class CameraLogSource {
  /// Its last [count] lines, oldest first.
  Future<List<String>> lines({int count = 50});

  /// Opens the share sheet with the whole log; false when there is none yet.
  Future<bool> share();
}

class PlatformCameraLog implements CameraLogSource {
  const PlatformCameraLog();

  static const MethodChannel _method = MethodChannel('com.bionz.looklab/sync');

  @override
  Future<List<String>> lines({int count = 50}) async {
    try {
      final raw = await _method.invokeMethod<List<dynamic>>('getCameraLog', {
        'lines': count,
      });
      return raw?.cast<String>() ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  @override
  Future<bool> share() async {
    try {
      return await _method.invokeMethod<bool>('shareCameraLog') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
