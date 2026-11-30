import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Runtime permissions the manifest declares (POST_NOTIFICATIONS, and
/// NEARBY_WIFI_DEVICES or ACCESS_FINE_LOCATION up to Android 12). The
/// battery exemption is not a runtime permission: it goes through the
/// existing SyncBridge calls.
enum AppPermission { notifications, nearbyWifi }

enum PermissionState {
  granted,

  /// Not granted; Android can still show its dialog.
  denied,

  /// Refused for good, or switched off: only the app's system settings can
  /// change it.
  blocked,

  /// Nothing to ask on this phone (no native side).
  notNeeded;

  static PermissionState parse(Object? raw) => switch (raw) {
    'granted' => granted,
    'denied' => denied,
    'blocked' => blocked,
    _ => notNeeded,
  };

  bool get ok => this == granted || this == notNeeded;
}

@immutable
class PermissionSnapshot {
  const PermissionSnapshot({
    this.notifications = PermissionState.notNeeded,
    this.nearbyWifi = PermissionState.notNeeded,
    this.wifiIsLocation = false,
  });

  final PermissionState notifications;
  final PermissionState nearbyWifi;

  /// Android 12 and lower: Wi-Fi access is asked as location.
  final bool wifiIsLocation;

  factory PermissionSnapshot.fromMap(Map<dynamic, dynamic> map) =>
      PermissionSnapshot(
        notifications: PermissionState.parse(map['notifications']),
        nearbyWifi: PermissionState.parse(map['nearbyWifi']),
        wifiIsLocation: map['nearbyWifiKind'] == 'location',
      );

  PermissionState of(AppPermission p) => switch (p) {
    AppPermission.notifications => notifications,
    AppPermission.nearbyWifi => nearbyWifi,
  };
}

abstract class PermissionBridge {
  Future<PermissionSnapshot> check();

  /// Shows Android's dialog when it can, and returns the states after it.
  Future<PermissionSnapshot> request(AppPermission permission);

  /// Opens the app's notification settings, or its app info page.
  Future<bool> openSettings(AppPermission permission);

  /// Opens an https page in the browser; false when nothing can open it.
  Future<bool> openUrl(String url);
}

class ChannelPermissionBridge implements PermissionBridge {
  const ChannelPermissionBridge();

  static const _channel = MethodChannel('com.bionz.looklab/sync');

  Future<PermissionSnapshot> _states(String method, [Object? args]) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        method,
        args,
      );
      if (raw != null) return PermissionSnapshot.fromMap(raw);
    } on MissingPluginException {
      // No native side (tests, previews).
    } on PlatformException {
      // A request already open: report the current states instead.
      if (method != 'getPermissionStates') return check();
    }
    return const PermissionSnapshot();
  }

  @override
  Future<PermissionSnapshot> check() => _states('getPermissionStates');

  @override
  Future<PermissionSnapshot> request(AppPermission permission) =>
      _states('requestPermission', {'kind': permission.name});

  Future<bool> _bool(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openSettings(AppPermission permission) =>
      _bool('openPermissionSettings', {'kind': permission.name});

  @override
  Future<bool> openUrl(String url) => _bool('openUrl', {'url': url});
}
