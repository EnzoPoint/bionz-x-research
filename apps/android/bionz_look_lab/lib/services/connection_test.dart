/// "Test connection": ask the camera for its status right now, through its
/// Wi-Fi, and say plainly what went wrong when it does not answer.
/// Kept apart from [SyncBridge] so other bridges and screens (onboarding)
/// can use it without implementing it.
library;

/// Why a connection test failed, in the camera owner's terms.
enum ConnectionProblem {
  /// The phone is not on the camera's Wi-Fi (not joined, or wrong password).
  notOnCameraWifi,

  /// The saved password cannot be a Wi-Fi password (not 8 to 63 characters).
  passwordInvalid,

  /// On the camera's network, but the camera does not answer in time.
  noAnswer,

  /// The camera was reached but did not answer in time: it serves one
  /// connection at a time and sync is using it. Never "check it is on".
  busy,

  /// The camera's Wi-Fi is up but WiFiSync is not running.
  wifiSyncOff,

  /// The camera answered with an error.
  cameraError,

  /// Anything else.
  unknown,
}

class ConnectionTestResult {
  const ConnectionTestResult.success({
    required this.cameraId,
    this.channel = 0,
    this.widthMhz = 0,
    this.syncing = false,
    this.cameraModel = '',
    this.cameraFirmware = '',
    this.cameraBuild = '',
    this.cameraTarget = '',
  }) : problem = null,
       onCameraWifi = true;

  const ConnectionTestResult.failure(
    ConnectionProblem this.problem, {
    this.onCameraWifi = false,
  }) : cameraId = '',
       channel = 0,
       widthMhz = 0,
       syncing = false,
       cameraModel = '',
       cameraFirmware = '',
       cameraBuild = '',
       cameraTarget = '';

  factory ConnectionTestResult.fromMap(Map<dynamic, dynamic> map) {
    if (map['ok'] == true) {
      return ConnectionTestResult.success(
        cameraId: (map['cameraId'] as String?) ?? '',
        channel: (map['channel'] as num?)?.toInt() ?? 0,
        widthMhz: (map['widthMhz'] as num?)?.toInt() ?? 0,
        syncing: map['syncing'] == true,
        cameraModel: (map['cameraModel'] as String?) ?? '',
        cameraFirmware: (map['cameraFirmware'] as String?) ?? '',
        cameraBuild: (map['cameraBuild'] as String?) ?? '',
        cameraTarget: (map['cameraTarget'] as String?) ?? '',
      );
    }
    final reason = map['reason'] as String?;
    return ConnectionTestResult.failure(
      ConnectionProblem.values.firstWhere(
        (p) => p.name == reason,
        orElse: () => ConnectionProblem.unknown,
      ),
      onCameraWifi: map['onCameraWifi'] == true,
    );
  }

  final ConnectionProblem? problem;
  final String cameraId;

  /// What /status says of the camera ("model", "firmware", "build",
  /// "target"), when WiFiSync sends it; "" otherwise.
  final String cameraModel;
  final String cameraFirmware;
  final String cameraBuild;
  final String cameraTarget;

  /// The phone is on the camera's own Wi-Fi (its usual subnet), so a
  /// failure there points at the address set in the app.
  final bool onCameraWifi;

  /// The answer came from the running sync, which is connected to this
  /// camera (the camera serves one connection at a time).
  final bool syncing;

  /// The camera's access point channel and width, 0 when unknown.
  final int channel;
  final int widthMhz;

  bool get ok => problem == null;

  /// "5 GHz" or "2.4 GHz" from the channel, null when unknown.
  String? get band => channel >= 32
      ? '5 GHz'
      : (channel >= 1 && channel <= 14 ? '2.4 GHz' : null);
}

/// A bridge that can test the camera connection.
abstract interface class ConnectionTesting {
  /// GET /status on [host]:[port] through the camera's Wi-Fi, with about
  /// 3 s of native timeouts.
  Future<ConnectionTestResult> testConnection({
    required String host,
    required int port,
  });
}

/// How long the app waits for a test: above the native worst case (3 s to
/// connect, 3 s to read), so a slow answer is not mistaken for none.
const connectionTestTimeout = Duration(seconds: 9);
