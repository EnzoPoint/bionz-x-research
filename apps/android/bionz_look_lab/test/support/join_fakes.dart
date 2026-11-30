// Sync bridges for the "Connect to the camera's Wi-Fi" tests: one without
// the call (like the other test bridges) and one with it, which records the
// calls and lets the test push the link's state.
import 'dart:async';
import 'dart:typed_data';

import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';

class PlainBridge implements SyncBridge {
  final ctrl = StreamController<SyncSnapshot>.broadcast();
  SyncConfig config = const SyncConfig();
  SyncSnapshot snapshot = const SyncSnapshot(
    serviceRunning: true,
    connectionState: 'Waiting (4000 ms)',
  );

  /// Calls in order, to check that a save comes before a join.
  final List<String> calls = [];

  /// Sends a new snapshot, as the native side does.
  void push(SyncSnapshot s) {
    snapshot = s;
    ctrl.add(s);
  }

  @override
  Stream<SyncSnapshot> get events => ctrl.stream;

  @override
  Future<SyncSnapshot> getSnapshot() async => snapshot;

  @override
  Future<SyncConfig> getConfig() async => config;

  @override
  Future<SyncConfig> saveConfig(SyncConfig c) async {
    calls.add('save:${c.ssid}');
    return config = c;
  }

  @override
  Future<void> startService() async {}

  @override
  Future<void> stopService() async {}

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> getItNow(String dcfName) async {}

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => true;

  @override
  Future<void> requestBatteryOptimizationExemption() async {}

  @override
  Future<void> openWifiSettings() async {}

  @override
  Future<void> clearLogs() async {}

  @override
  Future<LookCatalog> getLookCatalog() async => LookCatalog.fallbackDefaults();

  @override
  Future<LookCatalog> saveLookPreset(LookPreset preset) async =>
      LookCatalog.fallbackDefaults();

  @override
  Future<LookCatalog> deleteLookPreset(String id) async =>
      LookCatalog.fallbackDefaults();

  @override
  Future<LookCatalog> setAutoApplyPreset(String? id) async =>
      LookCatalog.fallbackDefaults();

  @override
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async => null;

  @override
  Future<Uint8List?> renderPhotoPreview(String d, LookPreset p) async => null;

  @override
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String d,
    LookPreset p,
  ) async => null;

  @override
  Future<RawEditorSession?> loadRawEditorSession(String d) async => null;

  @override
  Future<Set<String>> getGradedPhotos() async => const {};

  @override
  Future<LookExportResult> exportGradedPhoto(String d, LookPreset p) async =>
      const LookExportResult(localPath: '', elapsedMs: 0);

  @override
  Future<List<CameraHistory>> getCameraHistory() async => const [];

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async => const [];

  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async => const [];

  @override
  Future<List<CameraHistory>> clearSyncHistory() async => const [];
}

class JoinBridge extends PlainBridge implements CameraWifiJoining {
  int joins = 0;

  @override
  Future<void> joinCameraWifi() async {
    joins++;
    calls.add('join');
  }

  /// The link's state as the native side reports it.
  void link(CameraLinkState state, {String detail = ''}) => push(
    SyncSnapshot(
      serviceRunning: true,
      connectionState: state == CameraLinkState.connected
          ? 'Connected'
          : 'Waiting (4000 ms)',
      cameraLink: state.name,
      cameraLinkDetail: detail,
    ),
  );
}
