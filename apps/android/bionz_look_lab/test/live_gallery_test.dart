// Live camera gallery: the snapshot's camera queue and session progress,
// their maths and wording, and the tiles in their three states (on the
// camera, preview, full file).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/services/sync_bridge.dart';
import 'package:bionz_look_lab/ui/motion.dart';
import 'package:bionz_look_lab/ui/photo_widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _mb = 1024 * 1024;

SyncedFile _synced(String name, {int seq = 1}) => SyncedFile(
  cameraId: 'a6c5b626',
  dcfName: name,
  seqId: seq,
  sizeBytes: 24 * _mb,
  crc32Hex: '9f3a61c1',
  localPath: 'DCIM/BionzLookLab/$name',
  syncedAtMs: 1700000000,
);

CameraQueueItem _item(
  int n, {
  bool preview = false,
  CameraItemState state = CameraItemState.onCamera,
  double received = 0,
  String ext = 'ARW',
}) => CameraQueueItem(
  seqId: n,
  dcfName: 'DSC0$n.$ext',
  sizeBytes: 24 * _mb,
  state: state,
  hasPreview: preview,
  receivedBytes: (received * 24 * _mb).round(),
);

class _LiveBridge implements SyncBridge {
  _LiveBridge(this.snapshot);

  SyncSnapshot snapshot;
  final ctrl = StreamController<SyncSnapshot>.broadcast();
  final thumb = File('test/assets/sample_photos/test_asset_dune.jpg')
      .readAsBytesSync();
  final opened = <String>[];

  @override
  Stream<SyncSnapshot> get events => ctrl.stream;
  @override
  Future<SyncSnapshot> getSnapshot() async => snapshot;
  @override
  Future<SyncConfig> getConfig() async => const SyncConfig();
  @override
  Future<SyncConfig> saveConfig(SyncConfig config) async => config;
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
  Future<Uint8List?> loadPhotoThumbnail(String dcfName) async => thumb;
  @override
  Future<Uint8List?> renderPhotoPreview(
    String dcfName,
    LookPreset preset,
  ) async => null;
  @override
  Future<PreviewRenderResult?> renderPhotoPreviewWithHistogram(
    String dcfName,
    LookPreset preset,
  ) async {
    opened.add(dcfName);
    return null;
  }

  @override
  Future<RawEditorSession?> loadRawEditorSession(String dcfName) async {
    opened.add(dcfName);
    return null;
  }

  @override
  Future<Set<String>> getGradedPhotos() async => const {};
  final exported = <String>[];
  @override
  Future<LookExportResult> exportGradedPhoto(
    String dcfName,
    LookPreset preset,
  ) async {
    exported.add(dcfName);
    return const LookExportResult(localPath: '', elapsedMs: 0);
  }

  @override
  Future<List<SyncedFile>?> getRecentFiles({
    String? cameraId,
    int limit = 50,
  }) async => null;
  @override
  Future<List<CameraHistory>> getCameraHistory() async => const [];
  @override
  Future<List<CameraHistory>> forgetCamera(String cameraId) async => const [];
  @override
  Future<List<CameraHistory>> clearSyncHistory() async => const [];
}

/// Mid-session: one file arriving (with its preview), two previews, one file
/// still only on the camera, one full file already on the phone.
SyncSnapshot _midSession({bool? previewsSupported = true}) => SyncSnapshot(
  serviceRunning: true,
  connectionState: 'Connected',
  cameraId: 'a6c5b626',
  queueLen: 4,
  activeFile: 'DSC01851.ARW',
  progress: 0.62,
  speedMbps: 1.05,
  syncedCount: 12,
  recentFiles: [_synced('DSC01844.ARW')],
  cameraQueue: [
    _item(
      1851,
      preview: true,
      state: CameraItemState.receiving,
      received: 0.62,
    ),
    _item(1850, preview: true),
    _item(1849, preview: true),
    _item(1848, ext: 'JPG'),
  ],
  live: LiveSession(
    filesDone: 12,
    filesTotal: 16,
    bytesDone: 300 * _mb,
    bytesRemaining: 81 * _mb,
    rateBytesPerSec: 1.05 * _mb,
    previewsDone: 3,
    previewsTotal: 3,
    previewsSupported: previewsSupported,
  ),
);

Future<_LiveBridge> _pump(
  WidgetTester tester,
  SyncSnapshot snap, {
  String language = 'en',
}) async {
  tester.view.physicalSize = const Size(393, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final bridge = _LiveBridge(snap);
  await tester.pumpWidget(
    BionzLookLabApp(bridge: bridge, initialLanguage: language),
  );
  await tester.pumpAndSettle();
  return bridge;
}

Future<String> _format(
  WidgetTester tester,
  String locale,
  String Function(BuildContext) f,
) async {
  late String out;
  await tester.pumpWidget(
    Localizations(
      locale: Locale(locale),
      delegates: const [
        AppLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      child: Builder(
        builder: (c) {
          out = f(c);
          return const SizedBox();
        },
      ),
    ),
  );
  return out;
}

void main() {
  group('snapshot', () {
    test('parses the camera queue and the session', () {
      final snap = SyncSnapshot.fromMap({
        'cameraId': 'a6c5b626',
        'cameraQueue': [
          {
            'seqId': 7,
            'dcfName': 'DSC00107.ARW',
            'sizeBytes': 25165824,
            'state': 'receiving',
            'hasPreview': true,
            'receivedBytes': 12582912,
          },
          {
            'seqId': 6,
            'dcfName': 'DSC00106.JPG',
            'sizeBytes': 9000000,
            'state': 'camera',
          },
          {'seqId': 5, 'dcfName': 'DSC00105.ARW', 'state': 'saving'},
          {'seqId': 4},
        ],
        'liveSession': {
          'filesDone': 3,
          'filesTotal': 7,
          'bytesDone': 75497472,
          'bytesRemaining': 100663296,
          'rateBytesPerSec': 1048576.0,
          'previewsDone': 2,
          'previewsTotal': 4,
          'previewsSupported': true,
        },
      });
      expect(snap.cameraQueue.map((c) => c.dcfName), [
        'DSC00107.ARW',
        'DSC00106.JPG',
        'DSC00105.ARW',
      ]);
      final first = snap.cameraQueue.first;
      expect(first.state, CameraItemState.receiving);
      expect(first.hasPreview, isTrue);
      expect(first.isRaw, isTrue);
      expect(first.progress, closeTo(0.5, 1e-9));
      expect(snap.cameraQueue[1].state, CameraItemState.onCamera);
      expect(snap.cameraQueue[1].isRaw, isFalse);
      expect(snap.cameraQueue[2].progress, 1.0);
      expect(snap.live.filesTotal, 7);
      expect(snap.live.previewsSupported, isTrue);
      expect(snap.live.loadingPreviews, isTrue);
    });

    test('an older service (no live fields) gives an idle session', () {
      final snap = SyncSnapshot.fromMap({'queueLen': 3});
      expect(snap.cameraQueue, isEmpty);
      expect(snap.live.active, isFalse);
      expect(snap.live.previewsSupported, isNull);
      expect(snap.live.eta, isNull);
    });

    test(
      'a preview opens as an interim file that upgrades to the full one',
      () {
        final f = _item(1850, preview: true).asPreviewFile('a6c5b626');
        expect(f.isPreview, isTrue);
        expect(f.dcfName, 'DSC01850.ARW');
        expect(f.cameraId, 'a6c5b626');
      },
    );

    test('a camera tile leaves once its full file is listed', () {
      final snap = SyncSnapshot(cameraQueue: [_item(1850), _item(1849)]);
      expect(
        snap.cameraTilesBeside([_synced('DSC01849.ARW')]).map((c) => c.dcfName),
        ['DSC01850.ARW'],
      );
    });
  });

  group('progress maths', () {
    test('the bar follows bytes, smoothly while a RAW arrives', () {
      const s = LiveSession(
        filesDone: 1,
        filesTotal: 4,
        bytesDone: 36 * _mb,
        bytesRemaining: 60 * _mb,
      );
      expect(s.active, isTrue);
      expect(s.fraction, closeTo(36 / 96, 1e-9));
    });

    test('without sizes the bar follows files', () {
      const s = LiveSession(filesDone: 1, filesTotal: 4);
      expect(s.fraction, 0.25);
      expect(const LiveSession().fraction, 0);
    });

    test('time left comes from the measured speed, rounded up', () {
      const s = LiveSession(
        filesTotal: 2,
        bytesRemaining: 25 * _mb,
        rateBytesPerSec: 1.0 * _mb,
      );
      expect(s.eta, const Duration(seconds: 25));
      expect(
        const LiveSession(filesTotal: 1, bytesRemaining: 10).eta,
        isNull,
        reason: 'speed not measured yet',
      );
      expect(
        const LiveSession(filesDone: 2, filesTotal: 2, rateBytesPerSec: 9).eta,
        isNull,
      );
    });

    test('done when every file of the session has arrived', () {
      const s = LiveSession(filesDone: 5, filesTotal: 5, bytesDone: 9);
      expect(s.active, isFalse);
      expect(s.fraction, 1.0);
    });

    test('previews stop counting once the camera has none', () {
      const s = LiveSession(
        previewsDone: 1,
        previewsTotal: 9,
        previewsSupported: false,
      );
      expect(s.loadingPreviews, isFalse);
    });
  });

  group('wording', () {
    testWidgets('sizes and time left in English', (tester) async {
      expect(
        await _format(tester, 'en', (c) => LabFormat.bytes(c, 512 * 1024)),
        '512 KB',
      );
      expect(
        await _format(tester, 'en', (c) => LabFormat.bytes(c, 153 * _mb)),
        '153 MB',
      );
      expect(
        await _format(
          tester,
          'en',
          (c) => LabFormat.bytes(c, (1.9 * 1024 * _mb).round()),
        ),
        '1.9 GB',
      );
      expect(
        await _format(
          tester,
          'en',
          (c) => LabFormat.eta(c, const Duration(seconds: 40)),
        ),
        'less than a minute',
      );
      expect(
        await _format(
          tester,
          'en',
          (c) => LabFormat.eta(c, const Duration(seconds: 146)),
        ),
        'about 3 min',
      );
      expect(
        await _format(
          tester,
          'en',
          (c) => LabFormat.eta(c, const Duration(minutes: 125)),
        ),
        'about 2 h 5 min',
      );
      expect(
        await _format(
          tester,
          'en',
          (c) => LabFormat.eta(c, const Duration(minutes: 120)),
        ),
        'about 2 h',
      );
    });

    testWidgets('sizes and time left in French', (tester) async {
      expect(
        await _format(
          tester,
          'fr',
          (c) => LabFormat.bytes(c, (1.9 * 1024 * _mb).round()),
        ),
        '1,9\u00a0Go',
      );
      expect(
        await _format(tester, 'fr', (c) => LabFormat.bytes(c, 153 * _mb)),
        '153\u00a0Mo',
      );
      expect(
        await _format(
          tester,
          'fr',
          (c) => LabFormat.eta(c, const Duration(seconds: 146)),
        ),
        'environ 3\u00a0min',
      );
      expect(
        await _format(
          tester,
          'fr',
          (c) => c.l10n.liveRemainingEta('153\u00a0Mo', 'environ 3\u00a0min'),
        ),
        '153\u00a0Mo restants · environ 3\u00a0min',
      );
    });
  });

  group('gallery states', () {
    testWidgets('Home shows the session and the camera tiles first', (
      tester,
    ) async {
      await _pump(tester, _midSession());

      expect(find.text('Syncing from the camera'), findsOneWidget);
      expect(find.text('12 of 16'), findsOneWidget);
      expect(find.text('81 MB left · about 2 min'), findsOneWidget);
      expect(find.text('Receiving DSC01851.ARW'), findsOneWidget);
      expect(find.textContaining('Loading previews'), findsNothing);

      // On the camera: a camera mark and the kind, no photo.
      final onCamera = find.byKey(const ValueKey('camera:DSC01848.JPG'));
      expect(onCamera, findsOneWidget);
      expect(
        find.descendant(of: onCamera, matching: find.byType(Image)),
        findsNothing,
      );
      expect(
        find.descendant(of: onCamera, matching: find.text('JPG')),
        findsOneWidget,
      );

      // Preview: the camera's JPEG with the PREVIEW badge.
      final preview = find.byKey(const ValueKey('camera:DSC01850.ARW'));
      expect(
        find.descendant(of: preview, matching: find.byType(Image)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.text('PREVIEW')),
        findsOneWidget,
      );

      // Arriving: its own percentage and bar.
      final arriving = find.byKey(const ValueKey('camera:DSC01851.ARW'));
      expect(
        find.descendant(of: arriving, matching: find.text('62%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: arriving, matching: find.byType(EasedProgress)),
        findsOneWidget,
      );

      // Full file: the synced photo tile, RAW badge.
      final full = find.byKey(const ValueKey('DSC01844.ARW'));
      expect(full, findsOneWidget);
      expect(
        find.descendant(of: full, matching: find.text('RAW')),
        findsOneWidget,
      );
    });

    testWidgets('Gallery groups what is still on the camera', (tester) async {
      await _pump(tester, _midSession());
      await tester.tap(find.byTooltip('Gallery'));
      await tester.pumpAndSettle();

      expect(find.text('ON THE CAMERA · 4'), findsOneWidget);
      expect(find.text('ON THE PHONE · 12'), findsOneWidget);
      expect(find.byType(CameraTile), findsNWidgets(4));
      expect(find.text('DSC01848'), findsOneWidget);
    });

    testWidgets('the full file replaces its preview tile, never both', (
      tester,
    ) async {
      final bridge = await _pump(tester, _midSession());
      final before = _midSession();
      bridge.ctrl.add(
        SyncSnapshot(
          serviceRunning: true,
          connectionState: 'Connected',
          cameraId: 'a6c5b626',
          syncedCount: 13,
          recentFiles: [
            _synced('DSC01851.ARW', seq: 1851),
            ...before.recentFiles,
          ],
          // The service may still list it for a moment (saving).
          cameraQueue: [
            _item(1851, preview: true, state: CameraItemState.saving),
            ...before.cameraQueue.skip(1),
          ],
          live: before.live,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('camera:DSC01851.ARW')), findsNothing);
      expect(find.byKey(const ValueKey('DSC01851.ARW')), findsOneWidget);
    });

    testWidgets('a file only on the camera says so; a preview opens', (
      tester,
    ) async {
      final bridge = await _pump(tester, _midSession());
      final onCamera = find.byKey(const ValueKey('camera:DSC01848.JPG'));
      await tester.ensureVisible(onCamera);
      await tester.pumpAndSettle();
      await tester.tap(onCamera);
      await tester.pump();
      expect(
        find.text(
          'DSC01848 is still on the camera. You can open it as soon as it arrives.',
        ),
        findsOneWidget,
      );
      expect(bridge.opened, isEmpty);

      final preview = find.byKey(const ValueKey('camera:DSC01850.ARW'));
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(bridge.opened, contains('DSC01850.ARW'));
    });

    testWidgets('a preview opened in the editor is not exported as final', (
      tester,
    ) async {
      final bridge = await _pump(tester, _midSession());
      final preview = find.byKey(const ValueKey('camera:DSC01850.ARW'));
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pump();
      expect(
        find.text(
          'Full photo not received yet. You can export it as soon as it arrives.',
        ),
        findsOneWidget,
      );
      expect(bridge.exported, isEmpty);
    });

    testWidgets('no camera tiles or session bar once the sync is stopped', (
      tester,
    ) async {
      final running = _midSession();
      await _pump(
        tester,
        SyncSnapshot(
          serviceRunning: false,
          connectionState: 'Stopped',
          cameraId: running.cameraId,
          recentFiles: running.recentFiles,
          cameraQueue: running.cameraQueue,
          live: running.live,
        ),
      );
      expect(find.byType(CameraTile), findsNothing);
      expect(find.text('12 of 16'), findsNothing);
      expect(find.text('Synced Photos (1)'), findsOneWidget);
    });

    testWidgets('without camera previews: frames fill in as files arrive', (
      tester,
    ) async {
      final snap = _midSession(previewsSupported: false);
      await _pump(
        tester,
        SyncSnapshot(
          serviceRunning: true,
          connectionState: 'Connected',
          cameraId: snap.cameraId,
          activeFile: snap.activeFile,
          progress: snap.progress,
          speedMbps: snap.speedMbps,
          recentFiles: snap.recentFiles,
          cameraQueue: [
            _item(1851, state: CameraItemState.receiving, received: 0.62),
            _item(1850),
          ],
          live: snap.live,
        ),
      );
      expect(find.text('PREVIEW'), findsNothing);
      final arriving = find.byKey(const ValueKey('camera:DSC01851.ARW'));
      expect(
        find.descendant(of: arriving, matching: find.text('62%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: arriving, matching: find.byType(Image)),
        findsNothing,
      );
      expect(find.textContaining('Loading previews'), findsNothing);
      expect(find.text('12 of 16'), findsOneWidget);
    });

    testWidgets('the preview pass shows its own count', (tester) async {
      await _pump(
        tester,
        const SyncSnapshot(
          serviceRunning: true,
          connectionState: 'Connected',
          cameraQueue: [
            CameraQueueItem(seqId: 1, dcfName: 'DSC00001.ARW', sizeBytes: 1),
          ],
          live: LiveSession(
            filesTotal: 100,
            bytesRemaining: 2400 * _mb,
            previewsDone: 40,
            previewsTotal: 100,
          ),
        ),
      );
      expect(find.text('Loading previews · 40 of 100'), findsOneWidget);
      expect(find.text('2.3 GB left'), findsOneWidget);
    });

    testWidgets('Home names the camera tiles in its header', (tester) async {
      await _pump(tester, _midSession());
      expect(find.text('Photos (4 on the camera, 12 synced)'), findsOneWidget);
    });

    testWidgets('French wording on Home', (tester) async {
      await _pump(tester, _midSession(), language: 'fr');
      expect(find.text('Synchronisation depuis l\'appareil'), findsOneWidget);
      expect(
        find.text('Photos (4 sur l\'appareil, 12 synchronisées)'),
        findsOneWidget,
      );
      expect(find.text('12 sur 16'), findsOneWidget);
      expect(
        find.text('81\u00a0Mo restants · environ 2\u00a0min'),
        findsOneWidget,
      );
    });
  });
}
