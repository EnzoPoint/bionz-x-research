// Golden screenshots of the main screens, for design review.
//
// Rendered with the bundled fonts, the synthetic photos in
// test/assets/sample_photos (marked TEST ASSET) and a catalog that mirrors
// the native one. Three windows: a 393 x 852 phone, and the unfolded inner
// screen of a foldable in landscape (932 x 704) and portrait (704 x 932).
// Goldens are pixel-exact and platform-sensitive, so they only run on macOS.
//
// Regenerate:  flutter test --update-goldens test/screens_golden_test.dart
//
// Local preview (never committed): with images dropped in assets/local/,
//   flutter test --update-goldens --dart-define=LOCAL_PREVIEW=true \
//     test/screens_golden_test.dart
// writes every screen at every size to test/goldens/local/ (git-ignored).
@Tags(['golden'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:bionz_look_lab/services/connection_test.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/models/phone_mods.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/services/phone_mods_bridge.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';
import 'package:bionz_look_lab/ui/camera_status.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/local_images_guard.dart';

const _localPreview = bool.fromEnvironment('LOCAL_PREVIEW');

// 29 Nov 2025, 12:00 UTC: the same calendar day from UTC-11 to UTC+11, so
// dates in the goldens do not depend on the machine's time zone.
const _sampleNowMs = 1764417600000;
final _skip = !Platform.isMacOS;

class _Window {
  const _Window(this.name, this.size, this.dpr, this.top, this.bottom);

  final String name;
  final Size size;
  final double dpr;
  final double top;
  final double bottom;
}

const _phone = _Window('phone', Size(393, 852), 2.0, 28, 18);
// Local previews use the foldable's real density (420 dpi).
const _landscape = _Window(
  'landscape',
  Size(932, 704),
  _localPreview ? 2.625 : 1.25,
  24,
  16,
);
const _portrait = _Window(
  'portrait',
  Size(704, 932),
  _localPreview ? 2.625 : 1.25,
  24,
  16,
);

/// dcfName -> synthetic sample photo. Newest first, like the native list.
const _samples = <String, String>{
  'DSC01844.ARW': 'night_street',
  'DSC01843.ARW': 'dusk_sea',
  'DSC01842.ARW': 'fog_forest',
  'DSC01841.JPG': 'facade',
  'DSC01840.ARW': 'dune',
  'DSC01839.ARW': 'window_plant',
  'DSC01838.ARW': 'ridges',
  'DSC01837.ARW': 'snow_tree',
};

/// Other frames (live gallery previews) reuse the sample photos in turn.
Uint8List _photo(String dcfName) {
  final sample =
      _samples[dcfName] ??
      _samples.values.elementAt(
        int.parse(dcfName.substring(3, 8)) % _samples.length,
      );
  return File('test/assets/sample_photos/test_asset_$sample.jpg')
      .readAsBytesSync();
}

/// Two lanes: a new shot arriving ahead of a long backfill (the camera acks
/// files one by one), the next new shot "up next", one just done, and older
/// photos that a long press can ask for now.
SyncSnapshot _lanesSnapshot() {
  const mb = 1024 * 1024;
  final base = _liveSnapshot(previews: true);
  CameraQueueItem item(
    int n, {
    CameraItemState state = CameraItemState.onCamera,
    double received = 0,
    bool preview = true,
    bool priority = false,
    bool canAsk = false,
  }) => CameraQueueItem(
    seqId: n,
    dcfName: 'DSC0$n.ARW',
    sizeBytes: 24 * mb,
    hasPreview: preview,
    state: state,
    receivedBytes: (received * 24 * mb).round(),
    priority: priority,
    canAsk: canAsk,
  );
  return SyncSnapshot(
    serviceRunning: true,
    connectionState: 'Connected',
    cameraId: base.cameraId,
    powerState: base.powerState,
    chanspec: base.chanspec,
    queueLen: 651,
    activeFile: 'DSC01853.ARW',
    progress: 0.35,
    speedMbps: 6.5,
    syncedCount: 2431,
    hookName: base.hookName,
    recentFiles: base.recentFiles,
    cameraQueue: [
      item(1853, state: CameraItemState.receiving, received: 0.35),
      item(1852, priority: true, preview: false),
      item(1851, state: CameraItemState.saving),
      item(1850, canAsk: true),
      item(1849, canAsk: true),
      item(1848, canAsk: true),
      item(1847, canAsk: true),
    ],
    live: LiveSession(
      filesDone: 2431,
      filesTotal: 3082,
      bytesDone: 30 * 1024 * mb,
      bytesRemaining: (7.3 * 1024 * mb).round(),
      rateBytesPerSec: 6.5 * mb,
      newArriving: 2,
      olderDone: 2431,
      olderTotal: 3080,
      olderBytesRemaining: (6.8 * 1024 * mb).round(),
    ),
  );
}

/// Live gallery: the camera's queue during a sync session. With previews,
/// every RAW already shows as its preview (a JPG has none) while the full
/// files arrive oldest first, the oldest at 62 %. Without previews (an older
/// camera), frames stay empty until their file arrives, oldest first.
SyncSnapshot _liveSnapshot({required bool previews}) {
  const mb = 1024 * 1024;
  CameraQueueItem item(
    int n, {
    bool preview = false,
    double received = -1,
    String ext = 'ARW',
  }) => CameraQueueItem(
    seqId: n,
    dcfName: 'DSC0$n.$ext',
    sizeBytes: ext == 'JPG' ? 9123456 : 24 * mb,
    hasPreview: preview,
    state: received < 0 ? CameraItemState.onCamera : CameraItemState.receiving,
    receivedBytes: received < 0 ? 0 : (received * 24 * mb).round(),
  );
  final queue = previews
      ? [
          item(1851, preview: true),
          item(1850, preview: true),
          item(1849, preview: true),
          item(1848, preview: true),
          item(1847, ext: 'JPG'),
          item(1846, preview: true),
          item(1845, preview: true, received: 0.62),
        ]
      : [
          item(1850),
          item(1849),
          item(1848),
          item(1847, ext: 'JPG'),
          item(1846),
          item(1845, received: 0.40),
        ];
  const active = 'DSC01845.ARW';
  final progress = previews ? 0.62 : 0.40;
  final left = queue.fold<int>(0, (n, c) => n + c.sizeBytes - c.receivedBytes);
  return SyncSnapshot(
    serviceRunning: true,
    connectionState: 'Connected',
    cameraId: 'a6c5b626',
    powerState: 'ACTIVE',
    chanspec: 'Ch 36 (80 MHz)',
    queueLen: queue.length,
    activeFile: active,
    progress: progress,
    speedMbps: 1.05,
    syncedCount: 128,
    hookName: 'SpektraFilm Auto: Kodak Portra 400',
    recentFiles: [
      for (final (i, name) in _samples.keys.indexed)
        SyncedFile(
          cameraId: 'a6c5b626',
          dcfName: name,
          seqId: 1844 - i,
          sizeBytes: name.endsWith('.JPG') ? 9123456 : 25165824,
          crc32Hex: '9f3a61c$i',
          localPath: 'DCIM/BionzLookLab/$name',
          syncedAtMs: _sampleNowMs - 3600000 - i * 26000,
        ),
    ],
    cameraQueue: queue,
    live: LiveSession(
      filesDone: 12,
      filesTotal: 12 + queue.length,
      bytesDone: 12 * 24 * mb + (progress * 24 * mb).round(),
      bytesRemaining: left,
      rateBytesPerSec: 1.05 * mb,
      previewsDone: previews ? 6 : 0,
      previewsTotal: previews ? 6 : 0,
      previewsSupported: previews,
    ),
  );
}

/// Mirrors the native catalog (SpektraFilmEngine.STOCKS / PAPERS and the
/// built-in presets of LookPreset.kt), plus one custom preset.
LookCatalog _nativeLikeCatalog() {
  const stocks = [
    FilmStockInfo(
      id: 'neutral',
      name: 'Neutral Digital',
      subtitle: 'Bypass emulsion curves',
      defaultHalation: 0,
      defaultGrain: 0,
      defaultDirCouplers: 0,
    ),
    FilmStockInfo(
      id: 'portra_400',
      name: 'Kodak Portra 400',
      subtitle: 'Natural skin tones, soft highlights',
      defaultHalation: 18,
      defaultGrain: 24,
      defaultDirCouplers: 55,
    ),
    FilmStockInfo(
      id: 'portra_160',
      name: 'Kodak Portra 160',
      subtitle: 'Fine grain pastel portrait negative',
      defaultHalation: 14,
      defaultGrain: 15,
      defaultDirCouplers: 50,
    ),
    FilmStockInfo(
      id: 'gold_200',
      name: 'Kodak Gold 200',
      subtitle: 'Golden warmth, rich mids & blues',
      defaultHalation: 26,
      defaultGrain: 34,
      defaultDirCouplers: 62,
    ),
    FilmStockInfo(
      id: 'ektar_100',
      name: 'Kodak Ektar 100',
      subtitle: 'Ultra-vivid landscapes & deep reds',
      defaultHalation: 20,
      defaultGrain: 14,
      defaultDirCouplers: 78,
    ),
    FilmStockInfo(
      id: 'vision3_250d',
      name: 'Kodak Vision3 250D',
      subtitle: 'Cinema ECN-2 wide dynamic range',
      defaultHalation: 24,
      defaultGrain: 28,
      defaultDirCouplers: 52,
    ),
    FilmStockInfo(
      id: 'cinestill_800t',
      name: 'CineStill 800T',
      subtitle: 'Remjet-free tungsten halation glow',
      defaultHalation: 72,
      defaultGrain: 42,
      defaultDirCouplers: 52,
    ),
    FilmStockInfo(
      id: 'pro_400h',
      name: 'Fuji Pro 400H',
      subtitle: 'Airy mint-cyan shadows, pastel mids',
      defaultHalation: 14,
      defaultGrain: 22,
      defaultDirCouplers: 48,
    ),
    FilmStockInfo(
      id: 'velvia_50',
      name: 'Fujichrome Velvia 50',
      subtitle: 'Punchy slide reversal contrast',
      defaultHalation: 10,
      defaultGrain: 12,
      defaultDirCouplers: 72,
    ),
    FilmStockInfo(
      id: 'hp5_400',
      name: 'Ilford HP5 Plus 400',
      subtitle: 'Classic silver-gelatin B&W negative',
      defaultHalation: 12,
      defaultGrain: 48,
      defaultDirCouplers: 0,
    ),
  ];
  const papers = [
    PrintPaperInfo(
      id: 'endura',
      name: 'Kodak Endura',
      subtitle: 'Warm RA-4 paper with smooth shadows',
    ),
    PrintPaperInfo(
      id: 'crystal_archive',
      name: 'Fuji Crystal Archive',
      subtitle: 'Crisp whites & cool clean contrast',
    ),
    PrintPaperInfo(
      id: 'neutral_scan',
      name: 'Neutral Scan',
      subtitle: 'Flat scanner balance without tint',
    ),
    PrintPaperInfo(
      id: 'warm_silver',
      name: 'Warm Silver Gelatin',
      subtitle: 'Rich silver blacks & ivory highlights',
    ),
  ];
  const presets = [
    LookPreset(
      id: 'builtin_portra_400',
      name: 'Kodak Portra 400',
      stockId: 'portra_400',
      paperId: 'endura',
      builtIn: true,
      contrast: 6,
      structure: 8,
      highlights: -14,
      shadows: 14,
      warmth: 10,
      dirCouplers: 55,
      halation: 18,
      grain: 24,
      fade: 6,
    ),
    LookPreset(
      id: 'builtin_gold_200',
      name: 'Kodak Gold 200',
      stockId: 'gold_200',
      paperId: 'endura',
      builtIn: true,
      contrast: 14,
      structure: 12,
      highlights: -10,
      shadows: 6,
      warmth: 18,
      saturation: 12,
      dirCouplers: 62,
      halation: 26,
      grain: 34,
      fade: 4,
    ),
    LookPreset(
      id: 'builtin_cinestill_800t',
      name: 'CineStill 800T',
      stockId: 'cinestill_800t',
      paperId: 'crystal_archive',
      builtIn: true,
      contrast: 16,
      structure: 6,
      highlights: -18,
      shadows: 12,
      warmth: -16,
      tint: -6,
      dirCouplers: 52,
      halation: 72,
      grain: 42,
      fade: 10,
    ),
    LookPreset(
      id: 'builtin_pro_400h',
      name: 'Fuji Pro 400H',
      stockId: 'pro_400h',
      paperId: 'crystal_archive',
      builtIn: true,
      contrast: 4,
      structure: 4,
      highlights: -18,
      shadows: 20,
      warmth: -6,
      tint: -10,
      dirCouplers: 48,
      halation: 14,
      grain: 22,
      fade: 12,
    ),
    LookPreset(
      id: 'builtin_hp5_400',
      name: 'Ilford HP5 Plus',
      stockId: 'hp5_400',
      paperId: 'warm_silver',
      builtIn: true,
      contrast: 26,
      structure: 28,
      highlights: -14,
      shadows: -8,
      dirCouplers: 0,
      halation: 12,
      grain: 48,
      fade: 14,
      vignette: 16,
    ),
    LookPreset(
      id: 'custom_warm_street',
      name: 'Warm Street',
      stockId: 'gold_200',
      paperId: 'endura',
      warmth: 18,
      contrast: 10,
      halation: 26,
      grain: 34,
      dirCouplers: 62,
    ),
  ];
  return const LookCatalog(
    stocks: stocks,
    papers: papers,
    presets: presets,
    autoApplyPresetId: 'builtin_portra_400',
  );
}

/// Like the real bridge, it can join the camera Wi-Fi and test the camera.
class _SampleBridge
    implements SyncBridge, CameraWifiJoining, ConnectionTesting {
  _SampleBridge({this.live});

  /// Replaces the default snapshot (live gallery scenes).
  final SyncSnapshot? live;

  @override
  Future<void> joinCameraWifi() async {}

  /// What "Test connection" answers.
  ConnectionTestResult testAnswer = const ConnectionTestResult.success(
    cameraId: 'a6c5b626',
    channel: 36,
    widthMhz: 80,
  );

  @override
  Future<ConnectionTestResult> testConnection({
    required String host,
    required int port,
  }) async => testAnswer;

  final _ctrl = StreamController<SyncSnapshot>.broadcast();
  LookCatalog _catalog = _nativeLikeCatalog();
  SyncConfig _config = const SyncConfig(arwInstantPreview: true);

  @override
  Stream<SyncSnapshot> get events => _ctrl.stream;

  @override
  Future<SyncSnapshot> getSnapshot() async =>
      live ??
      SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Connected',
        cameraId: 'a6c5b626',
        powerState: 'ACTIVE',
        chanspec: 'Ch 36 (80 MHz)',
        queueLen: 3,
        activeFile: 'DSC01844.ARW',
        progress: 0.62,
        speedMbps: 11.42,
        syncedCount: 128,
        hookName: 'SpektraFilm Auto: Kodak Portra 400',
        recentFiles: [
          for (final (i, name) in _samples.keys.indexed)
            SyncedFile(
              cameraId: 'a6c5b626',
              dcfName: name,
              seqId: 1844 - i,
              sizeBytes: name.endsWith('.JPG') ? 9123456 : 25165824,
              crc32Hex: i == 0 ? 'preview' : '9f3a61c$i',
              localPath: 'DCIM/BionzLookLab/$name',
              syncedAtMs: _sampleNowMs - i * 26000,
            ),
        ],
        logs: const [
          '[21:42:07] Downloading DSC01844.ARW (25165824 B, seq=1844)',
          '[21:42:06] Saved instant preview DSC01844_preview.JPG (151204 B, 84 ms) -> DCIM/BionzLookLab/DSC01844_preview.JPG',
          '[21:41:58] Auto-graded DSC01843.ARW [Kodak Portra 400] (912 ms) -> DCIM/BionzLookLab/Graded/DSC01843_portra.JPG',
          '[21:41:57] Synced DSC01843.ARW [11.42 MB/s] dl=2204ms pub=61ms grade=912ms CRC=9f3a61c1',
          '[21:41:31] Synced DSC01842.ARW [10.87 MB/s] dl=2316ms pub=58ms grade=0ms CRC=9f3a61c2',
          '[21:40:12] Bound Wi-Fi network 101 (subnet=true validated=false)',
          '[21:40:10] Foreground sync started (A6400-5G-SYNC -> 192.168.122.1:8765)',
        ],
      );

  @override
  Future<SyncConfig> getConfig() async => _config;

  @override
  Future<SyncConfig> saveConfig(SyncConfig config) async => _config = config;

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
  Future<LookCatalog> getLookCatalog() async => _catalog;

  @override
  Future<LookCatalog> saveLookPreset(LookPreset preset) async => _catalog;

  @override
  Future<LookCatalog> deleteLookPreset(String id) async => _catalog;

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
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async =>
      _photo(dcfName);

  @override
  Future<Uint8List?> renderPhotoPreview(
    String dcfName,
    LookPreset preset,
  ) async => _photo(dcfName);

  @override
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String dcfName,
    LookPreset preset,
  ) async =>
      PreviewRenderResult(jpegBytes: _photo(dcfName), histogram: _histogram());

  @override
  Future<RawEditorSession?> loadRawEditorSession(String dcfName) async => null;

  @override
  Future<Set<String>> getGradedPhotos() async => const {
    'DSC01843.ARW',
    'DSC01841.JPG',
    'DSC01839.ARW',
  };

  @override
  Future<LookExportResult> exportGradedPhoto(
    String dcfName,
    LookPreset preset,
  ) async => const LookExportResult(localPath: '', elapsedMs: 0);

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async => (await getSnapshot()).recentFiles
      .where((f) => cameraId == null || f.cameraId == cameraId)
      .take(limit)
      .toList();

  // The real camera, plus the rehearsal camera whose photos are still listed.
  @override
  Future<List<CameraHistory>> getCameraHistory() async => const [
    CameraHistory(
      cameraId: 'a6c5b626',
      count: 128,
      lastSyncedAtMs: _sampleNowMs,
    ),
    CameraHistory(
      cameraId: 'a6400001',
      count: 12,
      lastSyncedAtMs: _sampleNowMs - 4 * Duration.millisecondsPerDay,
    ),
  ];

  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async =>
      getCameraHistory();

  @override
  Future<List<CameraHistory>> clearSyncHistory() async => const [];

  static HistogramData _histogram() {
    List<int> curve(double mu, double sigma, double gain) =>
        List<int>.generate(64, (i) {
          final x = i / 63;
          final v =
              gain * math.exp(-math.pow(x - mu, 2) / (2 * sigma * sigma)) +
              0.35 * gain * math.exp(-math.pow(x - 0.82, 2) / 0.006);
          return (v * 255).round().clamp(0, 255);
        });
    return HistogramData(
      r: curve(0.46, 0.16, 0.86),
      g: curve(0.40, 0.15, 0.92),
      b: curve(0.33, 0.14, 0.80),
      l: curve(0.41, 0.15, 1.0),
    );
  }
}

Future<void> _loadFonts() async {
  final manifest = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  ) as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// Lets thumbnails decode and local assets resolve (or fail) for real.
Future<void> _settleImages(WidgetTester tester) async {
  for (var pass = 0; pass < 3; pass++) {
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e, onError: (_, _) {});
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pumpAndSettle();
  }
}

/// Sync is on but the camera is out of reach: the service reports a retry
/// timing, which the screens must turn into words.
class _SearchingBridge extends _SampleBridge {
  @override
  Future<SyncSnapshot> getSnapshot() async {
    final s = await super.getSnapshot();
    return SyncSnapshot(
      serviceRunning: true,
      connectionState: 'Waiting (10000 ms)',
      ssid: s.ssid,
      syncedCount: s.syncedCount,
      lastError: 'connect timed out',
      hookName: s.hookName,
      recentFiles: s.recentFiles,
      logs: s.logs,
    );
  }
}

/// The camera was reached, then saving failed: the phone is full.
class _FailingBridge extends _SampleBridge {
  @override
  Future<SyncSnapshot> getSnapshot() async {
    final s = await super.getSnapshot();
    return SyncSnapshot(
      serviceRunning: true,
      connectionState: 'Waiting (4000 ms)',
      ssid: s.ssid,
      syncedCount: s.syncedCount,
      lastError: 'write failed: ENOSPC (No space left on device)',
      hookName: s.hookName,
      recentFiles: s.recentFiles,
      logs: s.logs,
    );
  }
}

Future<void> _pumpApp(
  WidgetTester tester,
  _Window w, {
  String language = 'en',
  SyncBridge? bridge,
  ModsBridge? mods,
  PhoneModsBridge? phoneMods,
  bool still = false,
  SyncSnapshot? live,
}) async {
  // The searching dot breathes forever; capture it still.
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  tester.view.physicalSize = w.size * w.dpr;
  tester.view.devicePixelRatio = w.dpr;
  tester.view.padding = FakeViewPadding(
    top: w.top * w.dpr,
    bottom: w.bottom * w.dpr,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: w.top * w.dpr,
    bottom: w.bottom * w.dpr,
  );
  addTearDown(tester.view.reset);
  // The language is pinned so goldens do not depend on the machine.
  await tester.pumpWidget(
    BionzLookLabApp(
      bridge: bridge ?? _SampleBridge(live: live),
      modsBridge: mods,
      phoneModsBridge: phoneMods,
      initialLanguage: language,
    ),
  );
  await tester.pumpAndSettle();
  await _settleImages(tester);
}

Future<void> _expectScreen(_Window w, String name) => expectLater(
  find.byType(BionzLookLabApp),
  matchesGoldenFile(
    _localPreview
        ? 'goldens/local/${w.name}/$name.png'
        : 'goldens/${w.name}/$name.png',
  ),
);

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.byTooltip(tab));
  await tester.pumpAndSettle();
  await _settleImages(tester);
}

Future<void> _openEditor(WidgetTester tester) async {
  final tile = find.byKey(const ValueKey('DSC01843.ARW'));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
  await _settleImages(tester);
}

Future<void> _openCamera(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
  await _settleImages(tester);
}

Future<void> _openTechnicalDetails(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await tester.drag(find.text(label), const Offset(0, -500));
  await tester.pumpAndSettle();
}

typedef _Scene = Future<void> Function(WidgetTester tester);

final _scenes = <String, _Scene>{
  'home': (t) async {},
  'device': (t) => _openCamera(t, 'Sync Details & Logs'),
  'device_details': (t) async {
    await _openCamera(t, 'Sync Details & Logs');
    await _openTechnicalDetails(t, 'Technical details');
  },
  'looks': (t) => _openTab(t, 'Looks'),
  'gallery': (t) => _openTab(t, 'Gallery'),
  'settings': (t) => _openTab(t, 'Settings'),
  'settings_advanced': (t) async {
    await _openTab(t, 'Settings');
    await t.tap(find.text('Advanced'));
    await t.pumpAndSettle();
  },
  // Bottom of Settings: photo history, background, storage, language.
  'settings_end': (t) async {
    await _openTab(t, 'Settings');
    await t.drag(find.text('Transfer'), const Offset(0, -4000));
    await t.pumpAndSettle();
  },
  'editor': _openEditor,
  'editor_film': (t) async {
    await _openEditor(t);
    await t.tap(find.byTooltip('Film'));
    await t.pumpAndSettle();
    await _settleImages(t);
  },
  'add_filter_sheet': (t) async {
    await _openEditor(t);
    await t.tap(find.byTooltip('Presets'));
    await t.pumpAndSettle();
  },
};

/// Committed goldens: every screen on the phone, the main six on the
/// foldable. The local preview renders everything everywhere.
const _foldableScenes = {
  'home',
  'device',
  'looks',
  'gallery',
  'settings',
  'editor',
};

/// French scenes: committed on the phone, every window in local preview.
final _frScenes = <String, _Scene>{
  'fr_home': (t) async {},
  'fr_settings': (t) => _openTab(t, 'Réglages'),
  'fr_editor_film': (t) async {
    await _openEditor(t);
    await t.tap(find.byTooltip('Pellicule'));
    await t.pumpAndSettle();
  },
  'fr_device': (t) => _openCamera(t, 'Détails de la synchro'),
  'fr_device_details': (t) async {
    await _openCamera(t, 'Détails de la synchro');
    await _openTechnicalDetails(t, 'Détails techniques');
  },
};

/// The camera out of reach, in English and French.
final _searchingScenes = <String, (String, _Scene)>{
  'home_searching': ('en', (t) async {}),
  'device_searching': ('en', (t) => _openCamera(t, 'Sync Details & Logs')),
  'fr_home_searching': ('fr', (t) async {}),
  'fr_device_searching': ('fr', (t) => _openCamera(t, 'Détails de la synchro')),
};

/// The phone's mod files and install, in memory: one plan that adds the
/// Open Gate step, keeps the touch mod and removes the smoother screen.
class _GoldenPhone extends PhoneModsBridge {
  _GoldenPhone({this.plan = _goldenPlan, this.result = _goldenDone});

  final ModPlanPreview plan;
  final ModInstallResult result;

  @override
  Future<PhoneModsState> state() async => const PhoneModsState();

  @override
  Future<CustomImport> importCustomMod() async =>
      const CustomImport(PhoneModsState());

  @override
  Future<PhoneModsState> removeCustomMod(String id) async =>
      const PhoneModsState();

  @override
  Future<ModPlanPreview> planMods(List<String> mods) async => plan;

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
    void Function(ModInstallProgress)? onProgress,
  }) async => result;
}

const _goldenPlan = ModPlanPreview(
  hasChanges: true,
  requiresConfirmation: true,
  warnings: [
    'Open Gate 3:2 (Sensor Stage): Emulator-verified (Unicorn + live '
        'sony-a6400 QEMU). Defaults to 5.1K True 4K (5064x3376 unbinned 3:2 '
        'in stock 16:9 container). Test this stage before Full.',
  ],
  add: [
    PlannedMod(
      'open_gate_sensor',
      'Open Gate 3:2 (Sensor Stage)',
      'OpenGateSensor.mod',
    ),
  ],
  keep: [
    PlannedMod(
      'menu_touch_full',
      'Menu Touch Full (MTF2)',
      'MenuTouchFull.mod',
    ),
  ],
  remove: ['RearLcd60fps.mod'],
);

const _goldenDone = ModInstallResult(
  success: true,
  message: 'Installed',
  wrote: true,
  receiptPath: '/data/mod-manager/receipts/install-receipt-1.json',
  receipt: {
    'mlv2_sync': {
      'mods_pushed': [
        {'filename': 'OpenGateSensor.mod'},
      ],
      'mods_removed': ['RearLcd60fps.mod'],
    },
  },
);

const _goldenStopped = ModInstallResult(
  success: false,
  message:
      'USB exchange failed: timeout. Restart the camera: what was copied is '
      'in RAM only.',
  code: 'usb_lost',
  wrote: true,
  step: '[mlv2_sync] Pushing OpenGateSensor.mod with read-back verification...',
);

const _goldenRefused = ModPlanPreview(
  hasChanges: true,
  phoneBlockers: [
    "This install needs about 1100 KiB in the camera's /tmp_bt RAM disk "
        '(1 MiB), more than the 900 KiB the phone allows: restart the camera '
        'first (it empties /tmp_bt), then detect it again. Nothing was written.',
  ],
  phoneBlockerCodes: ['no_room'],
);

/// The Mods tab.
Future<void> _openMods(WidgetTester tester) => _openTab(tester, 'Mods');

/// The Mods tab scrolled so [finder] sits near the top of the screen.
Future<void> _modsAtTop(WidgetTester t, Finder finder) async {
  await _openMods(t);
  await t.scrollUntilVisible(
    finder,
    200,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('modsScroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pumpAndSettle();
  await t.drag(finder, Offset(0, 90 - t.getTopLeft(finder).dy));
  await t.pumpAndSettle();
}

Future<void> _tapMods(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

/// Up to the "Before you install" sheet.
Future<void> _modsPlan(WidgetTester t) async {
  await _openMods(t);
  await _tapMods(t, find.byKey(const ValueKey('phoneMod-open_gate_sensor')));
  await t.tap(find.byKey(const ValueKey('installMods')));
  await t.pumpAndSettle();
}

/// Ticks both boxes of the sheet and confirms: [install] or not.
Future<void> _modsConfirm(WidgetTester t, {bool install = false}) async {
  await _modsPlan(t);
  await _tapMods(t, find.byKey(const ValueKey('phoneModsBattery')));
  await _tapMods(t, find.byKey(const ValueKey('phoneModsAcknowledge')));
  await _tapMods(t, find.byKey(const ValueKey('phoneModsContinue')));
  if (install) {
    await t.tap(find.byKey(const ValueKey('phoneModsConfirm')));
    await t.pumpAndSettle();
  }
}

/// Mods tab scenes: (language, camera, scene). Committed on the phone and
/// the unfolded landscape screen, in English and French.
final _modsScenes = <String, (String, ModsBridge Function(), _Scene)>{
  'mods_unavailable': ('en', FakeModsBridge.new, _openMods),
  'mods_no_camera': ('en', FakeModsBridge.noCamera, _openMods),
  'mods_plugged': ('en', FakeModsBridge.plugged, _openMods),
  'mods_card_mounted': ('en', FakeModsBridge.cardMounted, _openMods),
  'mods_needs_setup': ('en', FakeModsBridge.withoutDebugger, _openMods),
  'mods_ready': ('en', FakeModsBridge.ready, _openMods),
  'fr_mods_no_camera': ('fr', FakeModsBridge.noCamera, _openMods),
  'fr_mods_needs_setup': ('fr', FakeModsBridge.withoutDebugger, _openMods),
  'fr_mods_ready': ('fr', FakeModsBridge.ready, _openMods),
};

/// Phone only: the list, a mod's sheet, the folds, help, and the install
/// (language, phone side, scene), camera ready.
final _modsPhoneScenes = <String, (String, PhoneModsBridge Function(), _Scene)>{
  'mods_list': (
    'en',
    _GoldenPhone.new,
    (t) => _modsAtTop(t, find.text('Choose your mods')),
  ),
  'mods_more': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _modsAtTop(t, find.text('Choose your mods'));
      await _tapMods(
        t,
        find.text('3 more mods, not available from this phone'),
      );
      await _modsAtTop(
        t,
        find.text('3 more mods, not available from this phone'),
      );
    },
  ),
  'mods_sheet': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.text('Open Gate video, step 1'));
    },
  ),
  'fr_mods_sheet': (
    'fr',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.text('Vidéo Open Gate, étape 1'));
      await _tapMods(t, find.text('Détails du Mod Manager (ordinateur)'));
    },
  ),
  'mods_own': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _modsAtTop(t, find.text('Your own .mod files (advanced)'));
      await _tapMods(t, find.text('Your own .mod files (advanced)'));
    },
  ),
  'mods_permanent': (
    'en',
    _GoldenPhone.new,
    (t) => _modsAtTop(t, find.text('Permanent changes')),
  ),
  'fr_mods_permanent': (
    'fr',
    _GoldenPhone.new,
    (t) async {
      await _modsAtTop(t, find.text('Changements permanents'));
      await _tapMods(t, find.text("Comment faire sur l'ordinateur"));
    },
  ),
  'mods_details': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.byKey(const ValueKey('modsTechDetails')));
      await _modsAtTop(t, find.text('Technical details'));
    },
  ),
  'mods_help': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.byKey(const ValueKey('modsHelp')));
    },
  ),
  'mods_guide': (
    'en',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.byKey(const ValueKey('modsHelp')));
      await _tapMods(t, find.text('Camera not found?'));
    },
  ),
  'fr_mods_guide': (
    'fr',
    _GoldenPhone.new,
    (t) async {
      await _openMods(t);
      await _tapMods(t, find.byKey(const ValueKey('modsHelp')));
      await _tapMods(t, find.text('Brancher votre appareil'));
    },
  ),
  'mods_plan': ('en', _GoldenPhone.new, _modsPlan),
  'fr_mods_plan': ('fr', _GoldenPhone.new, _modsPlan),
  'mods_confirm': ('en', _GoldenPhone.new, _modsConfirm),
  'mods_done': ('en', _GoldenPhone.new, (t) => _modsConfirm(t, install: true)),
  'mods_stopped': (
    'en',
    () => _GoldenPhone(result: _goldenStopped),
    (t) async {
      await _modsConfirm(t, install: true);
      await _tapMods(t, find.byKey(const ValueKey('installFailureDetails')));
    },
  ),
  'fr_mods_stopped': (
    'fr',
    () => _GoldenPhone(result: _goldenStopped),
    (t) => _modsConfirm(t, install: true),
  ),
  'mods_refused': ('en', () => _GoldenPhone(plan: _goldenRefused), _modsPlan),
};

void main() {
  // The local preview may show them: it writes to git-ignored goldens/local/.
  if (!_localPreview && !committedGoldensMayRun()) return;
  setUpAll(_loadFonts);
  // "Last photo 2 min ago" whatever the day the goldens run.
  setUpAll(
    () =>
        labClock = () =>
            DateTime.fromMillisecondsSinceEpoch(_sampleNowMs + 2 * 60 * 1000),
  );

  final frWindows = _localPreview ? [_phone, _landscape] : [_phone];
  for (final w in frWindows) {
    for (final entry in _frScenes.entries) {
      testWidgets('${w.name} ${entry.key}', skip: _skip, (tester) async {
        await _pumpApp(tester, w, language: 'fr');
        await entry.value(tester);
        await _expectScreen(w, entry.key);
      });
    }
  }

  // Photos blocked once the camera is reached (phone full).
  for (final w in _localPreview ? [_phone, _landscape] : [_phone]) {
    for (final (name, language, tooltip) in [
      ('home_failing', 'en', null),
      ('device_failing', 'en', 'Sync Details & Logs'),
      ('fr_device_failing', 'fr', 'Détails de la synchro'),
    ]) {
      testWidgets('${w.name} $name', skip: _skip, (tester) async {
        await _pumpApp(tester, w, language: language, bridge: _FailingBridge());
        if (tooltip != null) await _openCamera(tester, tooltip);
        await _expectScreen(w, name);
      });
    }
  }

  // "Test connection" answered, in both languages.
  final testWindows = _localPreview ? [_phone, _landscape] : [_phone];
  for (final w in testWindows) {
    for (final (language, settings, button) in [
      ('en', 'Settings', 'Test connection'),
      ('fr', 'Réglages', 'Tester la connexion'),
    ]) {
      final prefix = language == 'en' ? '' : 'fr_';
      for (final (name, answer, host) in [
        (
          // The sample sync is connected: the answer comes from it.
          'settings_test_ok',
          const ConnectionTestResult.success(
            cameraId: 'a6c5b626',
            channel: 36,
            widthMhz: 80,
            syncing: true,
          ),
          '192.168.122.1',
        ),
        (
          'settings_test_no_wifi',
          const ConnectionTestResult.failure(ConnectionProblem.notOnCameraWifi),
          '192.168.122.1',
        ),
        // A leftover rehearsal address while on the camera's Wi-Fi.
        (
          'settings_test_wrong_address',
          const ConnectionTestResult.failure(
            ConnectionProblem.noAnswer,
            onCameraWifi: true,
          ),
          '192.168.1.20',
        ),
      ]) {
        testWidgets('${w.name} $prefix$name', skip: _skip, (tester) async {
          // Failures are shown with sync looking for the camera, as on a
          // phone where the test fails.
          final bridge = (answer.ok ? _SampleBridge() : _SearchingBridge())
            ..testAnswer = answer;
          await bridge.saveConfig(
            (await bridge.getConfig()).copyWith(host: host),
          );
          await _pumpApp(
            tester,
            w,
            language: language,
            bridge: bridge,
            still: !answer.ok,
          );
          await _openTab(tester, settings);
          await tester.ensureVisible(find.text(button));
          await tester.pumpAndSettle();
          await tester.tap(find.text(button));
          await tester.pumpAndSettle();
          // ensureVisible puts the button at the top: bring the card back.
          await tester.ensureVisible(find.text(button));
          await tester.pumpAndSettle();
          await tester.dragFrom(
            Offset(w.size.width / 2, w.size.height / 2),
            const Offset(0, 420),
          );
          await tester.pumpAndSettle();
          await _expectScreen(w, '$prefix$name');
        });
      }
    }
  }

  for (final w in [_phone, _landscape]) {
    for (final entry in _searchingScenes.entries) {
      final (language, scene) = entry.value;
      testWidgets('${w.name} ${entry.key}', skip: _skip, (tester) async {
        await _pumpApp(
          tester,
          w,
          language: language,
          bridge: _SearchingBridge(),
          still: true,
        );
        await scene(tester);
        await _expectScreen(w, entry.key);
      });
    }
  }

  // Live camera gallery: the phone and the unfolded foldable in landscape.
  for (final w in [_phone, _landscape]) {
    testWidgets('${w.name} live_home', skip: _skip, (tester) async {
      await _pumpApp(tester, w, live: _liveSnapshot(previews: true));
      await _expectScreen(w, 'live_home');
    });
    testWidgets('${w.name} live_gallery', skip: _skip, (tester) async {
      await _pumpApp(tester, w, live: _liveSnapshot(previews: true));
      await _openTab(tester, 'Gallery');
      await _expectScreen(w, 'live_gallery');
    });
    testWidgets('${w.name} live_home_no_preview', skip: _skip, (tester) async {
      await _pumpApp(tester, w, live: _liveSnapshot(previews: false));
      await _expectScreen(w, 'live_home_no_preview');
    });
  }
  for (final w in [_phone, _landscape]) {
    testWidgets('${w.name} live_home_lanes', skip: _skip, (tester) async {
      await _pumpApp(tester, w, live: _lanesSnapshot());
      await _expectScreen(w, 'live_home_lanes');
    });
  }
  testWidgets('phone fr_live_home_lanes', skip: _skip, (tester) async {
    await _pumpApp(tester, _phone, language: 'fr', live: _lanesSnapshot());
    await _expectScreen(_phone, 'fr_live_home_lanes');
  });
  testWidgets('phone fr_live_home', skip: _skip, (tester) async {
    await _pumpApp(
      tester,
      _phone,
      language: 'fr',
      live: _liveSnapshot(previews: true),
    );
    await _expectScreen(_phone, 'fr_live_home');
  });

  for (final w in [_phone, _landscape]) {
    for (final MapEntry(key: name, value: (language, mods, scene))
        in _modsScenes.entries) {
      testWidgets('${w.name} $name', skip: _skip, (tester) async {
        await _pumpApp(
          tester,
          w,
          language: language,
          mods: mods(),
          phoneMods: _GoldenPhone(),
        );
        await scene(tester);
        await _expectScreen(w, name);
      });
    }
  }
  for (final MapEntry(key: name, value: (language, phoneMods, scene))
      in _modsPhoneScenes.entries) {
    testWidgets('phone $name', skip: _skip, (tester) async {
      await _pumpApp(
        tester,
        _phone,
        language: language,
        mods: FakeModsBridge.ready(),
        phoneMods: phoneMods(),
      );
      await scene(tester);
      await _expectScreen(_phone, name);
    });
  }

  for (final w in [_phone, _landscape, _portrait]) {
    for (final entry in _scenes.entries) {
      if (!_localPreview &&
          w != _phone &&
          !_foldableScenes.contains(entry.key)) {
        continue;
      }
      testWidgets('${w.name} ${entry.key}', skip: _skip, (tester) async {
        await _pumpApp(tester, w);
        await entry.value(tester);
        await _expectScreen(w, entry.key);
      });
    }
  }
}
