// Fakes shared by the setup tests: a sync bridge with a film catalog and an
// optional set of synced photos, and a permission bridge whose answers the
// test sets.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/onboarding/permission_bridge.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';

/// dcfName -> synthetic sample photo (TEST ASSET, see
/// test/assets/sample_photos/README.md).
const _samples = {
  'DSC01844.ARW': 'night_street',
  'DSC01843.ARW': 'dusk_sea',
  'DSC01842.ARW': 'fog_forest',
};

LookCatalog sampleCatalog() {
  const stocks = [
    FilmStockInfo(
      id: 'portra_400',
      name: 'Kodak Portra 400',
      subtitle: '',
      defaultHalation: 18,
      defaultGrain: 24,
      defaultDirCouplers: 55,
    ),
    FilmStockInfo(
      id: 'gold_200',
      name: 'Kodak Gold 200',
      subtitle: '',
      defaultHalation: 26,
      defaultGrain: 34,
      defaultDirCouplers: 62,
    ),
    FilmStockInfo(
      id: 'cinestill_800t',
      name: 'CineStill 800T',
      subtitle: '',
      defaultHalation: 72,
      defaultGrain: 42,
      defaultDirCouplers: 52,
    ),
    FilmStockInfo(
      id: 'pro_400h',
      name: 'Fuji Pro 400H',
      subtitle: '',
      defaultHalation: 14,
      defaultGrain: 22,
      defaultDirCouplers: 48,
    ),
    FilmStockInfo(
      id: 'hp5_400',
      name: 'Ilford HP5 Plus 400',
      subtitle: '',
      defaultHalation: 12,
      defaultGrain: 48,
      defaultDirCouplers: 0,
    ),
  ];
  const papers = [
    PrintPaperInfo(id: 'endura', name: 'Kodak Endura', subtitle: ''),
  ];
  // Names and stocks of the built-in presets in LookPreset.kt.
  const presets = [
    LookPreset(
      id: 'builtin_portra_400',
      name: 'Kodak Portra 400',
      stockId: 'portra_400',
      paperId: 'endura',
      builtIn: true,
    ),
    LookPreset(
      id: 'builtin_gold_200',
      name: 'Kodak Gold 200',
      stockId: 'gold_200',
      paperId: 'endura',
      builtIn: true,
    ),
    LookPreset(
      id: 'builtin_cinestill_800t',
      name: 'CineStill 800T',
      stockId: 'cinestill_800t',
      paperId: 'endura',
      builtIn: true,
    ),
    LookPreset(
      id: 'builtin_pro_400h',
      name: 'Fuji Pro 400H',
      stockId: 'pro_400h',
      paperId: 'endura',
      builtIn: true,
    ),
    LookPreset(
      id: 'builtin_hp5_400',
      name: 'Ilford HP5 Plus',
      stockId: 'hp5_400',
      paperId: 'endura',
      builtIn: true,
    ),
  ];
  return const LookCatalog(stocks: stocks, papers: papers, presets: presets);
}

class SetupSyncBridge implements SyncBridge, CameraWifiJoining {
  SetupSyncBridge({this.withPhotos = false, this.batteryExempt = false});

  /// The app already has synced photos (setup opened again).
  final bool withPhotos;
  bool batteryExempt;

  final _ctrl = StreamController<SyncSnapshot>.broadcast();
  SyncConfig config = const SyncConfig();
  LookCatalog catalog = sampleCatalog();
  bool started = false;
  int batteryRequests = 0;
  int joins = 0;

  /// Calls in order, to check that a save comes before a join.
  final List<String> calls = [];

  @override
  Future<void> joinCameraWifi() async {
    joins++;
    calls.add('join');
  }

  /// The camera Wi-Fi request's state, as the native side reports it.
  void link(CameraLinkState state) =>
      _ctrl.add(SyncSnapshot(serviceRunning: true, cameraLink: state.name));
  final List<SyncConfig> saved = [];

  List<SyncedFile> get _files => [
    if (withPhotos)
      for (final (i, name) in _samples.keys.indexed)
        SyncedFile(
          cameraId: 'a6c5b626',
          dcfName: name,
          seqId: 1844 - i,
          sizeBytes: 25165824,
          crc32Hex: '9f3a61c$i',
          localPath: 'DCIM/BionzLookLab/$name',
          syncedAtMs: 1764417600000 - i * 26000,
        ),
  ];

  @override
  Stream<SyncSnapshot> get events => _ctrl.stream;

  /// What the native side would send next (a camera answering, ...).
  void emit(SyncSnapshot snapshot) => _ctrl.add(snapshot);

  @override
  Future<SyncSnapshot> getSnapshot() async =>
      SyncSnapshot(recentFiles: _files, syncedCount: _files.length);

  @override
  Future<SyncConfig> getConfig() async => config;

  @override
  Future<SyncConfig> saveConfig(SyncConfig c) async {
    saved.add(c);
    calls.add('save:${c.ssid}');
    return config = c;
  }

  @override
  Future<void> startService() async => started = true;

  @override
  Future<void> stopService() async => started = false;

  @override
  Future<void> syncNow() async {}

  @override
  Future<void> getItNow(String dcfName) async {}

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => batteryExempt;

  @override
  Future<void> requestBatteryOptimizationExemption() async {
    batteryRequests++;
    batteryExempt = true;
  }

  @override
  Future<void> openWifiSettings() async {}

  @override
  Future<void> clearLogs() async {}

  @override
  Future<LookCatalog> getLookCatalog() async => catalog;

  @override
  Future<LookCatalog> saveLookPreset(LookPreset preset) async => catalog;

  @override
  Future<LookCatalog> deleteLookPreset(String id) async => catalog;

  @override
  Future<LookCatalog> setAutoApplyPreset(String? id) async {
    return catalog = LookCatalog(
      stocks: catalog.stocks,
      papers: catalog.papers,
      presets: catalog.presets,
      autoApplyPresetId: id,
    );
  }

  @override
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async {
    final name = _samples[dcfName];
    if (name == null) return null;
    return File('test/assets/sample_photos/test_asset_$name.jpg')
        .readAsBytesSync();
  }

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
  }) async => _files.take(limit).toList();

  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async => const [];

  @override
  Future<List<CameraHistory>> clearSyncHistory() async => const [];
}

/// Answers as set by the test; a request grants what Android would let the
/// user grant (not what is blocked).
class FakePermissionBridge implements PermissionBridge {
  FakePermissionBridge([this.snapshot = const PermissionSnapshot()]);

  PermissionSnapshot snapshot;
  final List<AppPermission> requested = [];
  final List<AppPermission> settingsOpened = [];
  final List<String> urls = [];
  bool urlOpens = true;

  @override
  Future<PermissionSnapshot> check() async => snapshot;

  @override
  Future<PermissionSnapshot> request(AppPermission p) async {
    requested.add(p);
    if (snapshot.of(p) == PermissionState.denied) {
      snapshot = PermissionSnapshot(
        notifications: p == AppPermission.notifications
            ? PermissionState.granted
            : snapshot.notifications,
        nearbyWifi: p == AppPermission.nearbyWifi
            ? PermissionState.granted
            : snapshot.nearbyWifi,
        wifiIsLocation: snapshot.wifiIsLocation,
      );
    }
    return snapshot;
  }

  @override
  Future<bool> openSettings(AppPermission p) async {
    settingsOpened.add(p);
    return true;
  }

  @override
  Future<bool> openUrl(String url) async {
    urls.add(url);
    return urlOpens;
  }
}
