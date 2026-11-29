// Phone-size golden screenshots of the main screens, for design review.
//
// Rendered at 393 x 852 logical px with the bundled Plus Jakarta Sans and the
// synthetic photos in test/assets/sample_photos (marked TEST ASSET).
// Goldens are pixel-exact and platform-sensitive, so they only run on macOS.
// Regenerate with:  flutter test --update-goldens test/screens_golden_test.dart
@Tags(['golden'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _phone = Size(393, 852);
const _dpr = 2.0;
final _skip = !Platform.isMacOS;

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

Uint8List _photo(String dcfName) =>
    File('test/assets/sample_photos/test_asset_${_samples[dcfName]}.jpg')
        .readAsBytesSync();

class _SampleBridge implements SyncBridge {
  final _ctrl = StreamController<SyncSnapshot>.broadcast();
  LookCatalog _catalog = _sampleCatalog();
  SyncConfig _config = const SyncConfig(arwInstantPreview: true);

  static LookCatalog _sampleCatalog() {
    final base = LookCatalog.fallbackDefaults();
    return LookCatalog(
      stocks: base.stocks,
      papers: base.papers,
      presets: [
        ...base.presets,
        const LookPreset(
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
        const LookPreset(
          id: 'custom_night_mono',
          name: 'Night Mono',
          stockId: 'hp5_400',
          paperId: 'crystal_archive',
          contrast: 22,
          grain: 48,
          dirCouplers: 0,
          halation: 12,
        ),
      ],
      autoApplyPresetId: 'builtin_portra_400',
    );
  }

  @override
  Stream<SyncSnapshot> get events => _ctrl.stream;

  @override
  Future<SyncSnapshot> getSnapshot() async => SyncSnapshot(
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
          syncedAtMs: 1764448927000 - i * 26000,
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
  // The test engine has no system fonts; transfer logs use 'monospace'.
  final sfMono = File('/System/Library/Fonts/SFNSMono.ttf');
  if (sfMono.existsSync()) {
    final bytes = sfMono.readAsBytesSync();
    await (FontLoader(
      'monospace',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

Future<void> _settleImages(WidgetTester tester) async {
  for (var pass = 0; pass < 2; pass++) {
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pumpAndSettle();
  }
}

Future<_SampleBridge> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = _phone * _dpr;
  tester.view.devicePixelRatio = _dpr;
  tester.view.padding = const FakeViewPadding(
    top: 28 * _dpr,
    bottom: 18 * _dpr,
  );
  tester.view.viewPadding = const FakeViewPadding(
    top: 28 * _dpr,
    bottom: 18 * _dpr,
  );
  addTearDown(tester.view.reset);
  final bridge = _SampleBridge();
  await tester.pumpWidget(BionzLookLabApp(bridge: bridge));
  await tester.pumpAndSettle();
  await _settleImages(tester);
  return bridge;
}

Future<void> _expectScreen(String name) => expectLater(
  find.byType(BionzLookLabApp),
  matchesGoldenFile('goldens/$name.png'),
);

void main() {
  setUpAll(_loadFonts);

  testWidgets('home', skip: _skip, (tester) async {
    await _pumpApp(tester);
    await _expectScreen('home');
  });

  testWidgets('device', skip: _skip, (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('Sync Details & Logs'));
    await tester.pumpAndSettle();
    await _settleImages(tester);
    await _expectScreen('device');
  });

  testWidgets('looks', skip: _skip, (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('Looks'));
    await tester.pumpAndSettle();
    await _settleImages(tester);
    await _expectScreen('looks');
  });

  testWidgets('gallery', skip: _skip, (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('Gallery'));
    await tester.pumpAndSettle();
    await _settleImages(tester);
    await _expectScreen('gallery');
  });

  testWidgets('settings', skip: _skip, (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await _expectScreen('settings');
  });

  Future<void> openEditor(WidgetTester tester) async {
    await _pumpApp(tester);
    await tester.ensureVisible(find.text('DSC01843'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DSC01843'));
    await tester.pumpAndSettle();
    await _settleImages(tester);
  }

  testWidgets('editor', skip: _skip, (tester) async {
    await openEditor(tester);
    await _expectScreen('editor');
  });

  testWidgets('editor film tools', skip: _skip, (tester) async {
    await openEditor(tester);
    await tester.tap(find.text('Film'));
    await tester.pumpAndSettle();
    await _expectScreen('editor_film');
  });

  testWidgets('add filter sheet', skip: _skip, (tester) async {
    await openEditor(tester);
    await tester.tap(find.text('Presets'));
    await tester.pumpAndSettle();
    await _expectScreen('add_filter_sheet');
  });
}
