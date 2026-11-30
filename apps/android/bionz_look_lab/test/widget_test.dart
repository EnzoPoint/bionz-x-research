import 'dart:async';
import 'dart:typed_data';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/services/usb_mods_bridge.dart';
import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:bionz_look_lab/services/connection_test.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter/widgets.dart'
    show
        Animation,
        Column,
        CustomPaint,
        EditableText,
        FadeTransition,
        Hero,
        Offset,
        SlideTransition,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';

class _FakeSyncBridge implements SyncBridge {
  final StreamController<SyncSnapshot> _ctrl =
      StreamController<SyncSnapshot>.broadcast();
  SyncConfig _config = const SyncConfig();
  LookCatalog _catalog = LookCatalog.fallbackDefaults();
  bool started = false;

  @override
  Stream<SyncSnapshot> get events => _ctrl.stream;

  @override
  Future<void> clearLogs() async {}

  @override
  Future<SyncConfig> getConfig() async => _config;

  @override
  Future<SyncSnapshot> getSnapshot() async => const SyncSnapshot(
        serviceRunning: false,
        connectionState: 'Connected',
        chanspec: 'Ch 36 (80 MHz)',
        syncedCount: 2,
        recentFiles: [
          SyncedFile(
            cameraId: 'a6400000',
            dcfName: 'DSC00123.ARW',
            seqId: 12,
            sizeBytes: 25165824,
            crc32Hex: 'deadbeef',
            localPath: 'DCIM/BionzLookLab/DSC00123.ARW',
            syncedAtMs: 1700000000,
          ),
        ],
      );

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => true;

  @override
  Future<void> openWifiSettings() async {}

  @override
  Future<void> requestBatteryOptimizationExemption() async {}

  @override
  Future<SyncConfig> saveConfig(SyncConfig config) async {
    _config = config;
    return config;
  }

  @override
  Future<void> startService() async {
    started = true;
  }

  @override
  Future<void> stopService() async {
    started = false;
  }

  @override
  Future<void> syncNow() async {}
  @override
  Future<void> getItNow(String dcfName) async {}

  @override
  Future<LookCatalog> getLookCatalog() async => _catalog;

  @override
  Future<LookCatalog> saveLookPreset(LookPreset preset) async {
    final next = [
      ..._catalog.presets.where((p) => p.id != preset.id),
      preset,
    ];
    _catalog = LookCatalog(
      stocks: _catalog.stocks,
      papers: _catalog.papers,
      presets: next,
      autoApplyPresetId: _catalog.autoApplyPresetId,
    );
    return _catalog;
  }

  @override
  Future<LookCatalog> deleteLookPreset(String id) async {
    final next = _catalog.presets.where((p) => p.id != id).toList();
    _catalog = LookCatalog(
      stocks: _catalog.stocks,
      papers: _catalog.papers,
      presets: next,
      autoApplyPresetId:
          _catalog.autoApplyPresetId == id ? null : _catalog.autoApplyPresetId,
    );
    return _catalog;
  }

  @override
  Future<LookCatalog> setAutoApplyPreset(String? id) async {
    _catalog = LookCatalog(
      stocks: _catalog.stocks,
      papers: _catalog.papers,
      presets: _catalog.presets,
      autoApplyPresetId: id,
    );
    return _catalog;
  }

  @override
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async => null;

  @override
  Future<Uint8List?> renderPhotoPreview(
    String dcfName,
    LookPreset preset,
  ) async =>
      null;

  @override
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String dcfName,
    LookPreset preset,
  ) async =>
      null;

  @override
  Future<RawEditorSession?> loadRawEditorSession(String dcfName) async => null;

  int gradedReads = 0;

  @override
  Future<Set<String>> getGradedPhotos() async {
    gradedReads++;
    return const {};
  }

  void emit(SyncSnapshot snapshot) => _ctrl.add(snapshot);

  @override
  Future<LookExportResult> exportGradedPhoto(
    String dcfName,
    LookPreset preset,
  ) async =>
      LookExportResult(
        localPath: 'DCIM/BionzLookLab/Graded/${dcfName}_test.JPG',
        elapsedMs: 120,
      );

  List<CameraHistory> history = const [
    CameraHistory(cameraId: 'a6400000', count: 2, lastSyncedAtMs: 1700000000),
  ];
  final List<String> forgotten = [];

  @override
  Future<List<CameraHistory>> getCameraHistory() async => history;

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async =>
      (await getSnapshot())
          .recentFiles
          .where((f) => cameraId == null || f.cameraId == cameraId)
          .take(limit)
          .toList();

  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async {
    forgotten.add(cameraId);
    history = history.where((h) => h.cameraId != cameraId).toList();
    return history;
  }

  @override
  Future<List<CameraHistory>> clearSyncHistory() async {
    history = const [];
    return history;
  }
}

/// The real camera is connected; the rehearsal camera's photos are still
/// in the app's records, one of them too old for the live list.
class _TwoCameraBridge extends _FakeSyncBridge {
  _TwoCameraBridge() {
    history = const [
      CameraHistory(cameraId: 'a6c5b626', count: 1, lastSyncedAtMs: 1764400000000),
      CameraHistory(cameraId: 'a6400001', count: 2, lastSyncedAtMs: 1764300000000),
    ];
  }

  final List<String?> cameraQueries = [];

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async {
    cameraQueries.add(cameraId);
    final live = await super.getRecentFiles(cameraId: cameraId, limit: limit);
    if (cameraId != 'a6400001') return live;
    return [
      ...?live,
      const SyncedFile(
        cameraId: 'a6400001',
        dcfName: 'DSC00004.ARW',
        seqId: 4,
        sizeBytes: 24000000,
        crc32Hex: '01020303',
        localPath: 'DCIM/BionzLookLab/DSC00004.ARW',
        syncedAtMs: 1764200000000,
      ),
    ];
  }

  @override
  Future<SyncSnapshot> getSnapshot() async => const SyncSnapshot(
        connectionState: 'Connected',
        cameraId: 'a6c5b626',
        syncedCount: 2,
        recentFiles: [
          SyncedFile(
            cameraId: 'a6c5b626',
            dcfName: 'DSC01844.ARW',
            seqId: 1844,
            sizeBytes: 25165824,
            crc32Hex: '9f3a61c1',
            localPath: 'DCIM/BionzLookLab/DSC01844.ARW',
            syncedAtMs: 1764400000000,
          ),
          SyncedFile(
            cameraId: 'a6400001',
            dcfName: 'DSC00005.ARW',
            seqId: 5,
            sizeBytes: 24000000,
            crc32Hex: '01020304',
            localPath: 'DCIM/BionzLookLab/DSC00005.ARW',
            syncedAtMs: 1764300000000,
          ),
        ],
      );
}

/// Sync is on but the camera is not reached: the service reports a retry
/// timing that must never be shown as such.
class _SearchingBridge extends _FakeSyncBridge {
  @override
  Future<SyncSnapshot> getSnapshot() async => const SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Waiting (10000 ms)',
        lastError: 'connect timed out',
      );
}

/// The camera's Wi-Fi went away mid-sync (power save): the link searches.
class _AsleepBridge extends _FakeSyncBridge {
  @override
  Future<SyncSnapshot> getSnapshot() async => const SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Searching',
        cameraLink: 'searching',
        queueLen: 12,
      );
}

/// The camera answered, then saving the photo failed: phone full.
class _StorageFullBridge extends _FakeSyncBridge {
  @override
  Future<SyncSnapshot> getSnapshot() async => const SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Waiting (4000 ms)',
        lastError: 'write failed: ENOSPC (No space left on device)',
      );
}

/// A bridge whose "Test connection" answers with [answer].
class _TestingBridge extends _FakeSyncBridge implements ConnectionTesting {
  _TestingBridge(this.answer);

  final Future<ConnectionTestResult> Function() answer;
  final List<(String, int)> tests = [];
  int wifiSettingsOpened = 0;
  int syncRequests = 0;

  /// Saves and tests, in the order they happened.
  final List<String> calls = [];

  /// Makes the next save fail like a platform error.
  bool failNextSave = false;

  @override
  Future<SyncConfig> saveConfig(SyncConfig config) async {
    calls.add('save');
    if (failNextSave) {
      failNextSave = false;
      throw PlatformException(code: 'save');
    }
    return super.saveConfig(config);
  }

  @override
  Future<ConnectionTestResult> testConnection({
    required String host,
    required int port,
  }) {
    calls.add('test');
    tests.add((host, port));
    return answer();
  }

  @override
  Future<void> openWifiSettings() async => wifiSettingsOpened++;

  @override
  Future<void> syncNow() async => syncRequests++;
}

/// Can also join the camera Wi-Fi itself (feat/join-camera-wifi).
class _TestingJoinBridge extends _TestingBridge implements CameraWifiJoining {
  _TestingJoinBridge(super.answer);

  int joins = 0;

  @override
  Future<void> joinCameraWifi() async => joins++;
}

Future<void> _openConnectionTest(WidgetTester tester, SyncBridge bridge) async {
  await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Test connection'));
  await tester.pumpAndSettle();
}

/// Progress (0 to 1) of the active ring drawn around a tab icon.
double _ringProgress(WidgetTester tester, String tab) {
  final paint = tester.widget<CustomPaint>(
    find
        .descendant(
          of: find.byTooltip(tab),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter != null,
          ),
        )
        .first,
  );
  return ((paint.painter as dynamic).progress as Animation<double>).value;
}

void main() {
  test('SyncSnapshot parses camera status and files safely', () {
    final snap = SyncSnapshot.fromMap({
      'serviceRunning': true,
      'connectionState': 'Connected',
      'ssid': 'A6400-5G-SYNC',
      'cameraId': 'a6400001',
      'powerState': 'ACTIVE',
      'chanspec': 'Ch 36 (80 MHz)',
      'syncedCount': 1,
      'recentFiles': [
        {
          'cameraId': 'a6400001',
          'dcfName': 'DSC00005.ARW',
          'seqId': 5,
          'sizeBytes': 24000000,
          'crc32': '01020304',
          'localPath': 'DCIM/BionzLookLab/DSC00005.ARW',
          'syncedAtMs': 42,
        },
      ],
    });
    expect(snap.serviceRunning, isTrue);
    expect(snap.recentFiles, hasLength(1));
    expect(snap.recentFiles.first.isRaw, isTrue);
    expect(snap.recentFiles.first.crc32Hex, '01020304');
  });

  test('LookPreset clamps RAW Develop & film parameters and round-trips maps', () {
    const base = LookPreset(id: 'p1', name: 'Portra');
    final tuned = base
        .withParam(AdjustParam.structure, 150)
        .withParam(AdjustParam.grain, -10)
        .withParam(AdjustParam.halation, 72)
        .withParam(AdjustParam.whites, -25)
        .withParam(AdjustParam.blacks, 18)
        .withParam(AdjustParam.vibrance, 40)
        .withParam(AdjustParam.clarity, 32)
        .withParam(AdjustParam.sharpen, 45);
    expect(tuned.structure, 100);
    expect(tuned.grain, 0);
    expect(tuned.halation, 72);
    expect(tuned.whites, -25);
    expect(tuned.blacks, 18);
    expect(tuned.vibrance, 40);
    expect(tuned.clarity, 32);
    expect(tuned.sharpen, 45);

    final decoded = LookPreset.fromMap(tuned.toMap());
    expect(decoded.id, 'p1');
    expect(decoded.structure, 100);
    expect(decoded.halation, 72);
    expect(decoded.whites, -25);
    expect(decoded.clarity, 32);
    expect(decoded.sharpen, 45);
  });

  test('SyncSnapshot reads the grade counter, 0 when missing', () {
    expect(SyncSnapshot.fromMap({'gradedCount': 4}).gradedCount, 4);
    expect(SyncSnapshot.fromMap(const {}).gradedCount, 0);
  });

  test('SyncedFile detects interim preview entries', () {
    const prev = SyncedFile(
      cameraId: 'a6c5b626',
      dcfName: '_DSC1792.ARW',
      seqId: 1,
      sizeBytes: 350000,
      crc32Hex: 'preview',
      localPath: 'DCIM/BionzLookLab/_DSC1792_preview.JPG',
      syncedAtMs: 1,
    );
    expect(prev.isRaw, isTrue);
    expect(prev.isPreview, isTrue);
    const full = SyncedFile(
      cameraId: 'a6c5b626',
      dcfName: '_DSC1792.ARW',
      seqId: 1,
      sizeBytes: 24850000,
      crc32Hex: 'abcd1234',
      localPath: 'DCIM/BionzLookLab/_DSC1792.ARW',
      syncedAtMs: 2,
    );
    expect(full.isPreview, isFalse);
  });

  test('SyncConfig serializes arwInstantPreview and copies cleanly', () {
    const def = SyncConfig();
    // On by default (the live gallery), like the native side.
    expect(def.arwInstantPreview, isTrue);
    expect(SyncConfig.fromMap(const {}).arwInstantPreview, isTrue);
    final updated = def.copyWith(arwInstantPreview: false);
    expect(updated.arwInstantPreview, isFalse);
    final roundTrip = SyncConfig.fromMap(updated.toMap());
    expect(roundTrip.arwInstantPreview, isFalse);
    expect(roundTrip.ssid, def.ssid);
  });

  testWidgets(
      'App shows home, device details, settings tab, and GPU/fallback Look Lab editor',
      (WidgetTester tester) async {
    final bridge = _FakeSyncBridge();
    await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
    await tester.pumpAndSettle();

    expect(find.text('Connected to a6400'), findsOneWidget);
    expect(find.text('Auto-Apply Film Preset'), findsOneWidget);
    expect(find.text('OFF (Raw only)'), findsOneWidget);
    expect(find.text('Kodak Portra 400'), findsOneWidget);
    expect(find.text('Synced Photos (2)'), findsOneWidget);
    expect(find.byKey(const ValueKey('DSC00123.ARW')), findsOneWidget);
    expect(find.text('RAW'), findsOneWidget);

    await tester.tap(find.byTooltip('Sync Details & Logs'));
    await tester.pumpAndSettle();
    // The camera page: plain state and one action; the technical side is
    // folded away until asked for.
    expect(find.text('a6400'), findsOneWidget);
    expect(find.text('Not connected · sync is off'), findsOneWidget);
    expect(find.text('Start syncing'), findsOneWidget);
    expect(find.text('TRANSFER LOGS'), findsNothing);
    await tester.ensureVisible(find.text('Technical details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Technical details'));
    await tester.pumpAndSettle();
    expect(find.text('TRANSFER LOGS'), findsOneWidget);
    expect(find.text('Ch 36 (80 MHz)'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Camera & Look Lab Settings'), findsOneWidget);
    expect(find.text('Instant preview for RAW files'), findsOneWidget);
    await tester.ensureVisible(find.text('Instant preview for RAW files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instant preview for RAW files'));
    await tester.pumpAndSettle();
    expect((await bridge.getConfig()).arwInstantPreview, isFalse);
    // Settings is a tab now (it was a sheet with a Close button).
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Kodak Portra 400'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kodak Portra 400'));
    await tester.pumpAndSettle();
    expect((await bridge.getLookCatalog()).autoApplyPresetId,
        'builtin_portra_400');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('DSC00123.ARW')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('DSC00123.ARW')));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Presets'), findsOneWidget);
    expect(find.byTooltip('Film'), findsOneWidget);
    expect(find.byTooltip('Light'), findsOneWidget);
    expect(find.byTooltip('Color'), findsOneWidget);
    expect(find.byTooltip('Detail'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);

    await tester.tap(find.byTooltip('Detail'));
    await tester.pumpAndSettle();
    expect(find.text('Structure +8'), findsWidgets);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Synced Photos (2)'), findsOneWidget);
  });

  testWidgets('A finished grade makes the app re-read the graded photos',
      (WidgetTester tester) async {
    final bridge = _FakeSyncBridge();
    await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
    await tester.pumpAndSettle();

    // The photo is shown and counted before its look is rendered...
    bridge.emit(const SyncSnapshot(syncedCount: 3));
    await tester.pumpAndSettle();
    final afterArrival = bridge.gradedReads;
    // ...and the graded badge follows when the service reports the grade.
    bridge.emit(const SyncSnapshot(syncedCount: 3, gradedCount: 1));
    await tester.pumpAndSettle();
    expect(bridge.gradedReads, afterArrival + 1);
  });

  testWidgets('With animations off, a photo opens at once, with no hero flight',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(BionzLookLabApp(bridge: _FakeSyncBridge()));
    await tester.pumpAndSettle();
    expect(find.byType(Hero), findsNothing);

    final tile = find.byKey(const ValueKey('DSC00123.ARW'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();

    // First frame of the editor: fully drawn, no fade and no slide.
    final export = find.text('Export');
    expect(export, findsOneWidget);
    for (final fade in tester.widgetList<FadeTransition>(
      find.ancestor(of: export, matching: find.byType(FadeTransition)),
    )) {
      expect(fade.opacity.value, 1);
    }
    for (final slide in tester.widgetList<SlideTransition>(
      find.ancestor(of: export, matching: find.byType(SlideTransition)),
    )) {
      expect(slide.position.value, Offset.zero);
    }
    expect(find.byType(Hero), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Tabs and sheets keep auto-apply, gallery, endpoint and preset actions reachable',
      (WidgetTester tester) async {
    final bridge = _FakeSyncBridge();
    await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
    await tester.pumpAndSettle();

    // Home card starts the service while it is stopped (old header rule).
    await tester.tap(find.text('ILCE-6400'));
    await tester.pumpAndSettle();
    expect(bridge.started, isTrue);

    // Looks: tapping a print sets the auto-apply preset, OFF clears it.
    await tester.tap(find.byTooltip('Looks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CineStill 800T').first);
    await tester.pumpAndSettle();
    expect((await bridge.getLookCatalog()).autoApplyPresetId,
        'builtin_cinestill_800t');
    await tester.tap(find.text('OFF (Raw only)'));
    await tester.pumpAndSettle();
    expect((await bridge.getLookCatalog()).autoApplyPresetId, isNull);

    // Gallery lists every synced photo; long press opens the photo actions.
    await tester.tap(find.byTooltip('Gallery'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('DSC00123'));
    await tester.pumpAndSettle();
    expect(find.text('Edit in Look Lab'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Settings: the camera connection saves with the same rules, then
    // confirms. Save stays disabled until something changed.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    // First field of the section is the camera Wi-Fi name.
    await tester.enterText(find.byType(EditableText).first, 'A6400-TEST');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await bridge.getConfig()).ssid, 'A6400-TEST');
    expect(find.text('Camera connection saved.'), findsOneWidget);
    expect(find.text('A6400-TEST'), findsWidgets);
    // Let the confirmation leave before moving on.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Editor: the central button opens Save Preset and Reset.
    await tester.tap(find.byTooltip('Gallery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DSC00123'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Presets'));
    await tester.pumpAndSettle();
    expect(find.text('Save Preset'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Film'));
    await tester.pumpAndSettle();
    expect(find.text('Halation 18'), findsOneWidget); // Portra 400 preset
    await tester.tap(find.byTooltip('Presets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Halation 20'), findsOneWidget); // model default
  });

  testWidgets('Photos follow the current camera; old cameras can be forgotten',
      (WidgetTester tester) async {
    final bridge = _TwoCameraBridge();
    await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
    await tester.pumpAndSettle();

    // Home shows the connected camera only.
    expect(find.byKey(const ValueKey('DSC01844.ARW')), findsOneWidget);
    expect(find.byKey(const ValueKey('DSC00005.ARW')), findsNothing);

    // Gallery: another camera's photos are read for that camera, so one too
    // old for the live list still shows; "All cameras" shows the live list.
    await tester.tap(find.byTooltip('Gallery'));
    await tester.pumpAndSettle();
    expect(find.text('DSC00005'), findsNothing);
    await tester.tap(find.text('Camera a6400001 (2)'));
    await tester.pumpAndSettle();
    expect(bridge.cameraQueries.last, 'a6400001');
    expect(find.text('DSC00005'), findsOneWidget);
    expect(find.text('DSC00004'), findsOneWidget);
    expect(find.text('DSC01844'), findsNothing);
    await tester.tap(find.text('All cameras (3)'));
    await tester.pumpAndSettle();
    expect(find.text('DSC00005'), findsOneWidget);
    expect(find.text('DSC01844'), findsOneWidget);

    // Settings: forgetting asks first, then forgets that camera only.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Camera a6400001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget').last);
    await tester.pumpAndSettle();
    expect(find.text('Forget photos from this camera?'), findsOneWidget);
    // The dialog's button is the last "Forget" in the tree.
    await tester.tap(find.text('Forget').last);
    await tester.pumpAndSettle();
    expect(bridge.forgotten, ['a6400001']);
    expect(find.text('Camera a6400001'), findsNothing);
  });

  testWidgets('Language can be switched to French and the choice is saved',
      (WidgetTester tester) async {
    final store = MemoryLanguageStore();
    await tester.pumpWidget(
      BionzLookLabApp(bridge: _FakeSyncBridge(), languageStore: store),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connected to a6400'), findsOneWidget);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Français'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();

    expect(await store.load(), 'fr');
    expect(find.text('Réglages'), findsWidgets);
    expect(find.byTooltip('Accueil'), findsOneWidget);
    await tester.tap(find.byTooltip('Accueil'));
    await tester.pumpAndSettle();
    expect(find.text('Connecté à a6400'), findsOneWidget);

    // Back to the phone's language.
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Système'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Système'));
    await tester.pumpAndSettle();
    expect(await store.load(), isNull);
    expect(find.byTooltip('Home'), findsOneWidget);
  });

  testWidgets('Looking for the camera reads as words, never as retry timings',
      (WidgetTester tester) async {
    await tester.pumpWidget(BionzLookLabApp(bridge: _SearchingBridge()));
    // The status dot breathes while searching, so settle frame by frame.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Looking for your a6400'), findsOneWidget);
    expect(find.text('Looking for your camera…'), findsOneWidget);
    expect(find.textContaining(' ms'), findsNothing);
    expect(find.textContaining('Waiting ('), findsNothing);

    await tester.tap(find.text('ILCE-6400'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Looking for your camera…'), findsOneWidget);
    expect(find.text('Try again now'), findsOneWidget);
    expect(find.text('Stop syncing'), findsOneWidget);
    // A network error is just "looking": its text stays in the details.
    expect(find.textContaining('connect timed out'), findsNothing);
    expect(find.textContaining(' ms'), findsNothing);
  });

  testWidgets('A camera gone quiet mid-sync gets the wake-up hint',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    const hint = 'Camera asleep? Press the shutter halfway to wake it. '
        'Tip: set Power Save Start Time to 30 min while syncing.';
    await tester.pumpWidget(BionzLookLabApp(bridge: _AsleepBridge()));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);

    await tester.tap(find.text('ILCE-6400'));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);
    expect(find.text('Check that the camera is on and WiFiSync is running.'),
        findsNothing);
  });

  testWidgets('No wake-up hint while searching with nothing to receive',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(BionzLookLabApp(bridge: _SearchingBridge()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Camera asleep?'), findsNothing);
  });

  testWidgets('With animations off the searching dot stays still',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(BionzLookLabApp(bridge: _SearchingBridge()));
    // Settles: nothing repeats.
    await tester.pumpAndSettle();
    expect(find.text('Looking for your camera…'), findsOneWidget);
  });

  testWidgets('The active ring spins into place around the new tab',
      (WidgetTester tester) async {
    await tester.pumpWidget(BionzLookLabApp(bridge: _FakeSyncBridge()));
    await tester.pumpAndSettle();
    expect(_ringProgress(tester, 'Home'), 1);
    expect(_ringProgress(tester, 'Gallery'), 0);

    await tester.tap(find.byTooltip('Gallery'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final mid = _ringProgress(tester, 'Gallery');
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pumpAndSettle();
    expect(_ringProgress(tester, 'Gallery'), 1);
    expect(_ringProgress(tester, 'Home'), 0);
  });

  testWidgets('With animations off the ring moves at once',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(BionzLookLabApp(bridge: _FakeSyncBridge()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Gallery'));
    await tester.pump();
    expect(_ringProgress(tester, 'Gallery'), 1);
    expect(_ringProgress(tester, 'Home'), 0);
  });

  testWidgets('A full phone is said plainly, not as "looking for the camera"',
      (WidgetTester tester) async {
    await tester.pumpWidget(BionzLookLabApp(bridge: _StorageFullBridge()));
    await tester.pumpAndSettle();
    expect(find.text('Sync blocked'), findsOneWidget);
    expect(find.text('Phone storage is full'), findsOneWidget);
    expect(find.text('Looking for your camera…'), findsNothing);
    expect(find.textContaining('Free some space'), findsOneWidget);

    await tester.tap(find.text('ILCE-6400'));
    await tester.pumpAndSettle();
    expect(find.text('Phone storage is full'), findsOneWidget);
    expect(
      find.text('Free some space; the photos then come in by themselves.'),
      findsOneWidget,
    );
    expect(find.text('Try again now'), findsOneWidget);
    // The raw message stays in the folded technical details.
    expect(find.textContaining('ENOSPC'), findsNothing);
  });

  test('a connection test answer is read from the channel map', () {
    final ok = ConnectionTestResult.fromMap({
      'ok': true,
      'cameraId': 'a6c5b626',
      'channel': 36,
      'widthMhz': 80,
    });
    expect(ok.ok, isTrue);
    expect(ok.band, '5 GHz');
    expect(
      ConnectionTestResult.fromMap({'ok': false, 'reason': 'wifiSyncOff'})
          .problem,
      ConnectionProblem.wifiSyncOff,
    );
    expect(
      ConnectionTestResult.fromMap({'ok': false, 'reason': 'later'}).problem,
      ConnectionProblem.unknown,
    );
    expect(
      const ConnectionTestResult.success(cameraId: 'x', channel: 6).band,
      '2.4 GHz',
    );
  });

  testWidgets('Test connection saves the fields, then names the camera',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(
        cameraId: 'a6c5b626',
        channel: 36,
        widthMhz: 80,
      ),
    );
    await _openConnectionTest(tester, bridge);
    expect(find.text('Save'), findsNothing);

    await tester.enterText(find.byType(EditableText).first, 'A6400-TEST');
    await tester.pump();
    await tester.ensureVisible(find.text('Test connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();

    expect((await bridge.getConfig()).ssid, 'A6400-TEST');
    // Saved first, then tested.
    expect(bridge.calls, ['save', 'test']);
    expect(bridge.tests, [('192.168.122.1', 8765)]);
    expect(
      find.text('Camera a6c5b626 answered, on Wi-Fi 5 GHz. You are all set.'),
      findsOneWidget,
    );
    // The answer is the confirmation: no "saved" snackbar on top of it.
    expect(find.text('Camera connection saved.'), findsNothing);

    // Editing a field again clears the old answer.
    await tester.enterText(find.byType(EditableText).first, 'A6400-OTHER');
    await tester.pumpAndSettle();
    expect(find.textContaining('answered'), findsNothing);
  });

  testWidgets('A camera that never answers reads as not answering',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () => Completer<ConnectionTestResult>().future,
    );
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pump();
    expect(find.text('Testing…'), findsOneWidget);

    await tester.pump(connectionTestTimeout);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The camera does not answer. Check that it is on and close to the phone.',
      ),
      findsOneWidget,
    );
    expect(find.text('Test connection'), findsOneWidget);
  });

  testWidgets('Each failure is said in plain words', (WidgetTester tester) async {
    var answer = const ConnectionTestResult.failure(
      ConnectionProblem.wifiSyncOff,
    );
    final bridge = _TestingBridge(() async => answer);
    await _openConnectionTest(tester, bridge);

    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('WiFiSync is not running'), findsOneWidget);

    answer = const ConnectionTestResult.failure(ConnectionProblem.passwordInvalid);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8 to 63 characters'), findsOneWidget);

    answer = const ConnectionTestResult.failure(ConnectionProblem.notOnCameraWifi);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining("not on the camera's Wi-Fi"), findsOneWidget);
    await tester.tap(find.text('Wi-Fi settings'));
    await tester.pumpAndSettle();
    expect(bridge.wifiSettingsOpened, 1);
  });

  testWidgets('The camera address is filled in and kept under Advanced',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(cameraId: 'a6c5b626'),
    );
    await _openConnectionTest(tester, bridge);
    // The main card never shows an address, nor a reset offer by default.
    expect(find.text('192.168.122.1'), findsNothing);
    expect(find.text("Use the camera's default address"), findsNothing);

    await tester.ensureVisible(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    expect(find.text('192.168.122.1'), findsOneWidget);
    expect(find.text('8765'), findsOneWidget);
  });

  testWidgets('A leftover address goes back to the camera one in one tap',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(cameraId: 'a6c5b626'),
    );
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5', port: 9000));
    await _openConnectionTest(tester, bridge);
    const notice = "This app uses a different address from the camera's own.";
    await tester.ensureVisible(find.text(notice));
    await tester.pumpAndSettle();

    await tester.tap(find.text("Use the camera's default address"));
    await tester.pumpAndSettle();
    final saved = await bridge.getConfig();
    expect(saved.host, '192.168.122.1');
    expect(saved.port, 8765);
    expect(find.text(notice), findsNothing);
    expect(find.text("Back to the camera's default address."), findsOneWidget);
    expect(bridge.tests, isEmpty);
  });

  testWidgets('A failed test on the camera Wi-Fi points at the address',
      (WidgetTester tester) async {
    final answers = [
      const ConnectionTestResult.failure(
        ConnectionProblem.noAnswer,
        onCameraWifi: true,
      ),
      const ConnectionTestResult.success(cameraId: 'a6c5b626', channel: 36),
    ];
    final bridge = _TestingBridge(() async => answers.removeAt(0));
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5'));
    await _openConnectionTest(tester, bridge);

    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Your phone is on the camera's Wi-Fi, but this app looks for the "
        'camera at another address.',
      ),
      findsOneWidget,
    );
    // One offer only: the hint replaces the card's notice.
    expect(find.text("Use the camera's default address"), findsOneWidget);

    await tester.ensureVisible(find.text("Use the camera's default address"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Use the camera's default address"));
    await tester.pumpAndSettle();
    expect((await bridge.getConfig()).host, '192.168.122.1');
    expect(bridge.tests, [('10.0.0.5', 8765), ('192.168.122.1', 8765)]);
    expect(
      find.text('Camera a6c5b626 answered, on Wi-Fi 5 GHz. You are all set.'),
      findsOneWidget,
    );
  });

  testWidgets('Off the camera Wi-Fi, a failure does not blame the address',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.failure(ConnectionProblem.noAnswer),
    );
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5'));
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('looks for the camera at another'), findsNothing);
    // The card's own notice still offers the camera address.
    expect(find.text("Use the camera's default address"), findsOneWidget);
  });

  testWidgets('A running sync answers for the camera, never "check it is on"',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(
        cameraId: 'a6c5b626',
        channel: 36,
        syncing: true,
      ),
    );
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5'));
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Connected · syncing with camera a6c5b626. Photos come in by themselves.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('looks for the camera at another'), findsNothing);
  });

  testWidgets('A busy camera is not blamed on the address',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.failure(
        ConnectionProblem.busy,
        onCameraWifi: true,
      ),
    );
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5'));
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('busy sending photos'), findsOneWidget);
    expect(find.textContaining('Check that it is on'), findsNothing);
    expect(find.textContaining('looks for the camera at another'), findsNothing);
  });

  testWidgets('Off the camera Wi-Fi, the app offers to connect itself',
      (WidgetTester tester) async {
    final bridge = _TestingJoinBridge(
      () async =>
          const ConnectionTestResult.failure(ConnectionProblem.notOnCameraWifi),
    );
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('connect from here'), findsOneWidget);
    // The link in the answer, not Android's Wi-Fi settings.
    final link = find.descendant(
      of: find.ancestor(
        of: find.textContaining('connect from here'),
        matching: find.byType(Column),
      ).first,
      matching: find.text("Connect to the camera's Wi-Fi"),
    );
    expect(link, findsOneWidget);
    expect(find.text('Wi-Fi settings'), findsNothing);
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(bridge.joins, 1);
    expect(bridge.wifiSettingsOpened, 0);
  });

  testWidgets('Found with sync off: the answer offers to start syncing',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(cameraId: 'a6c5b626'),
    );
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.text('Start syncing to receive photos.'), findsOneWidget);
    await tester.ensureVisible(find.text('Start syncing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start syncing'));
    await tester.pumpAndSettle();
    expect(bridge.started, isTrue);
  });

  testWidgets('A failed save ends the test instead of spinning',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(cameraId: 'a6c5b626'),
    )..failNextSave = true;
    await _openConnectionTest(tester, bridge);
    await tester.enterText(find.byType(EditableText).first, 'A6400-TEST');
    await tester.pump();
    await tester.ensureVisible(find.text('Test connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(bridge.calls, ['save']);
    expect(find.text('Testing…'), findsNothing);
    expect(find.text('Test connection'), findsOneWidget);
    expect(find.textContaining('could not finish'), findsOneWidget);
  });

  testWidgets('Tapping a field keeps the answer; changing it clears it',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async =>
          const ConnectionTestResult.failure(ConnectionProblem.passwordInvalid),
    );
    await _openConnectionTest(tester, bridge);
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8 to 63 characters'), findsOneWidget);
    final password = find.byType(EditableText).at(1);
    await tester.ensureVisible(password);
    await tester.tap(password);
    await tester.pumpAndSettle();
    expect(find.textContaining('8 to 63 characters'), findsOneWidget);
    await tester.enterText(password, 'a-longer-password');
    await tester.pumpAndSettle();
    expect(find.textContaining('8 to 63 characters'), findsNothing);
  });

  testWidgets('The camera address comes back alone; other edits stay typed',
      (WidgetTester tester) async {
    final bridge = _TestingBridge(
      () async => const ConnectionTestResult.success(cameraId: 'a6c5b626'),
    );
    await bridge.saveConfig(const SyncConfig(host: '10.0.0.5'));
    await _openConnectionTest(tester, bridge);
    await tester.enterText(find.byType(EditableText).first, 'A6400-TYPED');
    await tester.pump();
    final reset = find.text("Use the camera's default address");
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    final saved = await bridge.getConfig();
    expect(saved.host, '192.168.122.1');
    expect(saved.ssid, 'A6400-5G-SYNC');
    expect(find.text('A6400-TYPED'), findsOneWidget);
  });

  testWidgets('Mods is a tab between Gallery and Settings, opening on the camera',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      BionzLookLabApp(
        bridge: _FakeSyncBridge(),
        modsBridge: FakeModsBridge.noCamera(),
      ),
    );
    await tester.pumpAndSettle();
    final x = [
      for (final tab in ['Home', 'Looks', 'Gallery', 'Mods', 'Settings'])
        tester.getCenter(find.byTooltip(tab)).dx,
    ];
    expect(x, orderedEquals([...x]..sort()));

    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    expect(_ringProgress(tester, 'Mods'), 1);
    expect(_ringProgress(tester, 'Home'), 0);
    expect(find.text('Plug in your camera'), findsOneWidget);
  });

  testWidgets('With animations off the ring moves to Mods at once',
      (WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(BionzLookLabApp(bridge: _FakeSyncBridge()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mods'));
    await tester.pump();
    expect(_ringProgress(tester, 'Mods'), 1);
    expect(_ringProgress(tester, 'Home'), 0);
  });

  testWidgets('The Mods tab keeps its ticks and looks at the camera on each visit',
      (WidgetTester tester) async {
    final mods = FakeModsBridge.ready();
    await tester.pumpWidget(
      BionzLookLabApp(bridge: _FakeSyncBridge(), modsBridge: mods),
    );
    await tester.pumpAndSettle();
    expect(mods.scans, 0, reason: 'no camera scan before the tab is opened');

    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    expect(find.text('Install 1 mod'), findsOneWidget);
    final tick = find.byKey(const ValueKey('phoneMod-open_gate_sensor'));
    await tester.ensureVisible(tick);
    await tester.pumpAndSettle();
    await tester.tap(tick);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    expect(find.text('Install 2 mods'), findsOneWidget);
    expect(mods.scans, 2);
  });

  testWidgets('The read-only USB scan lives in the Mods tab, not in Settings',
      (WidgetTester tester) async {
    const channel = MethodChannel('com.bionz.looklab/mods');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      calls.add(call.method);
      return {
        'stage': 'not_read',
        'usbVendorId': 0x054C,
        'usbProductId': 0x0CA8,
        'log': ['+    0 ms  Passive check'],
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    // The Android app's own Mods bridge, over the mocked channel.
    await tester.pumpWidget(
        BionzLookLabApp(bridge: _FakeSyncBridge(), modsBridge: UsbModsBridge()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Mods (lab)'), findsNothing);

    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    final detect = find.byKey(const ValueKey('modsCheckCamera'));
    await tester.ensureVisible(detect);
    await tester.pumpAndSettle();
    calls.clear();
    await tester.tap(detect);
    await tester.pumpAndSettle();
    expect(calls, contains('scanCamera'));
  });
}
