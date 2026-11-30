import 'package:flutter/services.dart';

import '../models/look_models.dart';
import '../models/sync_models.dart';
import 'camera_wifi.dart';
import 'connection_test.dart';

abstract class SyncBridge {
  Stream<SyncSnapshot> get events;
  Future<SyncSnapshot> getSnapshot();
  Future<SyncConfig> getConfig();
  Future<SyncConfig> saveConfig(SyncConfig config);
  Future<void> startService();
  Future<void> stopService();
  Future<void> syncNow();

  /// "Get it now" on a camera tile: that photo goes first. [fileKey] is
  /// the tile's [CameraQueueItem.key] (folder and name).
  Future<void> getItNow(String fileKey);

  Future<bool> isIgnoringBatteryOptimizations();
  Future<void> requestBatteryOptimizationExemption();
  Future<void> openWifiSettings();
  Future<void> clearLogs();

  Future<LookCatalog> getLookCatalog();
  Future<LookCatalog> saveLookPreset(LookPreset preset);
  Future<LookCatalog> deleteLookPreset(String id);
  Future<LookCatalog> setAutoApplyPreset(String? id);
  Future<Uint8List?> loadPhotoThumbnail(String dcfName);
  Future<Uint8List?> renderPhotoPreview(String dcfName, LookPreset preset);
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String dcfName,
    LookPreset preset,
  );
  Future<RawEditorSession?> loadRawEditorSession(String dcfName);
  Future<Set<String>> getGradedPhotos();
  Future<LookExportResult> exportGradedPhoto(String dcfName, LookPreset preset);

  /// Cameras the app keeps photos for, most recent first.
  Future<List<CameraHistory>> getCameraHistory();

  /// The newest listed photos of one camera, or of every camera when
  /// [cameraId] is null. Null when the platform cannot answer.
  Future<List<SyncedFile>?> getRecentFiles({String? cameraId, int limit = 50});

  /// Hides one camera's photos from the app's lists. The app still knows
  /// they were received; files stay in the gallery.
  Future<List<CameraHistory>> forgetCamera(String cameraId);

  /// Hides every camera's photos from the app's lists.
  Future<List<CameraHistory>> clearSyncHistory();
}

class PlatformSyncBridge
    implements SyncBridge, CameraWifiJoining, ConnectionTesting {
  static const MethodChannel _method = MethodChannel('com.bionz.looklab/sync');
  static const EventChannel _event = EventChannel('com.bionz.looklab/events');

  // Each EventChannel.receiveBroadcastStream() call installs its own native
  // stream handler, replacing the one installed by the previous call, and
  // cancelling a stream clears the native sink. Several consumers (home screen,
  // details sheet, editor) therefore must share this single cached stream, whose
  // underlying broadcast controller listens natively once and cancels only when
  // the last listener leaves.
  late final Stream<SyncSnapshot> _events = _event
      .receiveBroadcastStream()
      .map((dynamic raw) {
        if (raw is Map) {
          return SyncSnapshot.fromMap(raw);
        }
        return const SyncSnapshot();
      })
      .handleError((Object _) {
        // Ignored in headless test environments.
      });

  @override
  Stream<SyncSnapshot> get events => _events;

  @override
  Future<SyncSnapshot> getSnapshot() async {
    try {
      final raw = await _method.invokeMethod<dynamic>('getSnapshot');
      if (raw is Map) return SyncSnapshot.fromMap(raw);
    } on MissingPluginException {
      // Host widget tests do not attach the Android service.
    }
    return const SyncSnapshot();
  }

  @override
  Future<SyncConfig> getConfig() async {
    try {
      final raw = await _method.invokeMethod<dynamic>('getConfig');
      if (raw is Map) return SyncConfig.fromMap(raw);
    } on MissingPluginException {
      // Fallback defaults for widget tests.
    }
    return const SyncConfig();
  }

  @override
  Future<SyncConfig> saveConfig(SyncConfig config) async {
    try {
      final raw = await _method.invokeMethod<dynamic>('saveConfig', config.toMap());
      if (raw is Map) return SyncConfig.fromMap(raw);
    } on MissingPluginException {
      // No-op in headless widget tests.
    }
    return config;
  }

  Future<void> _invokeVoid(String method) async {
    try {
      await _method.invokeMethod<void>(method);
    } on MissingPluginException {
      // No-op in headless widget tests without Android host bindings.
    }
  }

  @override
  Future<void> startService() => _invokeVoid('startService');

  @override
  Future<void> stopService() => _invokeVoid('stopService');

  @override
  Future<void> syncNow() => _invokeVoid('syncNow');

  @override
  Future<void> getItNow(String fileKey) async {
    try {
      await _method.invokeMethod<void>('getItNow', {'dcfName': fileKey});
    } on MissingPluginException {
      // No-op in headless widget tests without Android host bindings.
    }
  }

  @override
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      return await _method.invokeMethod<bool>(
            'isIgnoringBatteryOptimizations',
          ) ??
          true;
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<void> requestBatteryOptimizationExemption() =>
      _invokeVoid('requestBatteryOptimizationExemption');

  @override
  Future<void> openWifiSettings() => _invokeVoid('openWifiSettings');

  @override
  Future<void> joinCameraWifi() => _invokeVoid('joinCameraWifi');

  @override
  Future<void> clearLogs() => _invokeVoid('clearLogs');

  @override
  Future<LookCatalog> getLookCatalog() async {
    try {
      final raw = await _method.invokeMethod<dynamic>('getLookCatalog');
      if (raw is Map) return LookCatalog.fromMap(raw);
    } on MissingPluginException {
      // Fallback catalog for headless widget tests.
    }
    return LookCatalog.fallbackDefaults();
  }

  @override
  Future<LookCatalog> saveLookPreset(LookPreset preset) async {
    try {
      final raw = await _method.invokeMethod<dynamic>(
        'saveLookPreset',
        preset.toMap(),
      );
      if (raw is Map) return LookCatalog.fromMap(raw);
    } on MissingPluginException {
      // No-op in headless widget tests.
    }
    return LookCatalog.fallbackDefaults();
  }

  @override
  Future<LookCatalog> deleteLookPreset(String id) async {
    try {
      final raw = await _method.invokeMethod<dynamic>('deleteLookPreset', {
        'id': id,
      });
      if (raw is Map) return LookCatalog.fromMap(raw);
    } on MissingPluginException {
      // No-op in headless widget tests.
    }
    return LookCatalog.fallbackDefaults();
  }

  @override
  Future<LookCatalog> setAutoApplyPreset(String? id) async {
    try {
      final raw = await _method.invokeMethod<dynamic>('setAutoApplyPreset', {
        'id': id,
      });
      if (raw is Map) return LookCatalog.fromMap(raw);
    } on MissingPluginException {
      // No-op in headless widget tests.
    }
    return LookCatalog.fallbackDefaults();
  }

  @override
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async {
    try {
      return await _method.invokeMethod<Uint8List>('loadPhotoThumbnail', {
        'dcfName': dcfName,
      });
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<Uint8List?> renderPhotoPreview(
    String dcfName,
    LookPreset preset,
  ) async {
    try {
      return await _method.invokeMethod<Uint8List>('renderPhotoPreview', {
        'dcfName': dcfName,
        'preset': preset.toMap(),
      });
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String dcfName,
    LookPreset preset,
  ) async {
    try {
      final raw = await _method.invokeMethod<dynamic>(
        'renderPhotoPreviewWithHistogram',
        {'dcfName': dcfName, 'preset': preset.toMap()},
      );
      if (raw is Map) {
        final jpeg = raw['jpeg'];
        if (jpeg is Uint8List) {
          return PreviewRenderResult(
            jpegBytes: jpeg,
            histogram: HistogramData.fromMap(raw),
          );
        }
      }
    } on MissingPluginException {
      return null;
    }
    return null;
  }

  @override
  Future<RawEditorSession?> loadRawEditorSession(String dcfName) async {
    try {
      final raw = await _method.invokeMethod<dynamic>('loadRawEditorSession', {
        'dcfName': dcfName,
      });
      if (raw is Map) {
        return RawEditorSession.fromMap(raw);
      }
    } on MissingPluginException {
      return null;
    }
    return null;
  }

  @override
  Future<Set<String>> getGradedPhotos() async {
    try {
      final raw = await _method.invokeMethod<dynamic>('getGradedPhotos');
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet();
      }
    } on MissingPluginException {
      return const {};
    }
    return const {};
  }

  @override
  Future<LookExportResult> exportGradedPhoto(
    String dcfName,
    LookPreset preset,
  ) async {
    try {
      final raw = await _method.invokeMethod<dynamic>('exportGradedPhoto', {
        'dcfName': dcfName,
        'preset': preset.toMap(),
      });
      if (raw is Map) return LookExportResult.fromMap(raw);
    } on MissingPluginException {
      return const LookExportResult(localPath: '', elapsedMs: 0);
    }
    return const LookExportResult(localPath: '', elapsedMs: 0);
  }

  @override
  Future<List<CameraHistory>> getCameraHistory() async {
    try {
      return CameraHistory.listFrom(
        await _method.invokeMethod<dynamic>('getCameraHistory'),
      );
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async {
    try {
      final raw = await _method.invokeMethod<List<dynamic>>('getRecentFiles', {
        'cameraId': cameraId,
        'limit': limit,
      });
      return (raw ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map(SyncedFile.fromMap)
          .toList(growable: false);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async {
    try {
      return CameraHistory.listFrom(
        await _method.invokeMethod<dynamic>('forgetCamera', {
          'cameraId': cameraId,
        }),
      );
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<List<CameraHistory>> clearSyncHistory() async {
    try {
      return CameraHistory.listFrom(
        await _method.invokeMethod<dynamic>('clearSyncHistory'),
      );
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<ConnectionTestResult> testConnection({
    required String host,
    required int port,
  }) async {
    try {
      final raw = await _method.invokeMethod<Map<dynamic, dynamic>>(
        'testConnection',
        {'host': host, 'port': port},
      );
      return raw == null
          ? const ConnectionTestResult.failure(ConnectionProblem.unknown)
          : ConnectionTestResult.fromMap(raw);
    } on MissingPluginException {
      return const ConnectionTestResult.failure(ConnectionProblem.unknown);
    } on PlatformException {
      return const ConnectionTestResult.failure(ConnectionProblem.unknown);
    }
  }
}
