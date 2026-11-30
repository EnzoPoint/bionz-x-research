/// "Connect to the camera's Wi-Fi": the app asks Android for the camera's
/// network itself (a WifiNetworkSpecifier request held by the sync service),
/// instead of waiting for the phone to join it. Kept apart from SyncBridge,
/// like ConnectionTesting, so other bridges and screens can use it without
/// implementing it.
library;

abstract interface class CameraWifiJoining {
  /// Starts the request (and the sync, if it is off). The outcome arrives
  /// in the sync snapshot, as [CameraLinkState].
  Future<void> joinCameraWifi();
}

/// Where the request stands. Android does not say why a request failed;
/// the native side tells apart what it can (see CameraLink.kt).
enum CameraLinkState {
  idle,

  /// First request: Android may show its "connect to device" window.
  joining,

  /// On the camera's network, used for photos only.
  connected,

  /// The camera went away (asleep, WiFiSync OFF, out of range); the app asks
  /// again by itself, without Android's window.
  searching,

  /// The camera's network was not in the last scan.
  notFound,

  /// The network was there: the window was cancelled or the password is wrong.
  notJoined,

  /// Android showed its window again and it was refused twice.
  refused,

  timeout,

  /// Not a Wi-Fi password (8 to 63 characters).
  badPassword,

  /// Nearby Wi-Fi devices (or Location up to Android 12) not allowed.
  needsPermission,

  /// Lost, and the app cannot ask again on its own: a tap is needed.
  lost,

  error;

  static CameraLinkState parse(String raw) => CameraLinkState.values.firstWhere(
    (s) => s.name == raw,
    orElse: () => CameraLinkState.idle,
  );

  /// States where a saved copy of the camera network may be in the way.
  bool get mayBeSavedNetwork => this == notJoined || this == refused;
}
