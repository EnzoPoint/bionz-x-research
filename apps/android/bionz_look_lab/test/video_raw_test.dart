import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/raw_video.dart';
import 'package:bionz_look_lab/screens/video_raw/clip_screen.dart';
import 'package:bionz_look_lab/screens/video_raw/develop_screen.dart';
import 'package:bionz_look_lab/screens/video_raw/export_screen.dart';
import 'package:bionz_look_lab/screens/video_raw/raw_video_guide.dart';
import 'package:bionz_look_lab/screens/video_raw/video_gallery.dart';
import 'package:bionz_look_lab/screens/video_raw/video_raw_controller.dart';
import 'package:bionz_look_lab/services/video_raw_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Gallery › Video with fake sources and a fake develop engine: the screens,
/// their figures and their errors, nothing native.

RawClip _clip(
  String root,
  String folder,
  ClipLocation where, {
  int bytes = 550000000,
  int frames = 240,
}) => RawClip(
  root: root,
  folder: folder,
  bytes: bytes,
  files: 10,
  frameFiles: frames,
  location: where,
  frames: root == 'RAWLIVE' ? frames : null,
);

class FakeTransfer implements ClipTransferBridge {
  FakeTransfer(this.bySource, {this.errors = const {}});

  final Map<TransferRoute?, List<RawClip>> bySource;

  /// The code a route fails with instead of 'no_source'.
  final Map<TransferRoute, String> errors;
  final _events = StreamController<TransferProgress>.broadcast();
  final List<String> calls = [];

  void emit(TransferProgress p) => _events.add(p);

  @override
  Future<bool> pickSource(TransferRoute route) async {
    calls.add('pick:${route.kind}');
    return false;
  }

  @override
  Future<List<RawClip>> listClips(TransferRoute? route) async {
    final l = bySource[route];
    if (l == null) throw VideoRawError(errors[route] ?? 'no_source');
    return l;
  }

  @override
  Future<void> startTransfer(RawClip clip, TransferRoute route) async =>
      calls.add('start:${clip.id}:${route.kind}');

  @override
  Future<void> stopTransfer(RawClip clip) async => calls.add('stop:${clip.id}');

  @override
  Stream<TransferProgress> get transfers => _events.stream;

  @override
  Future<int> freeBytes() async => 41 * 1000 * 1000 * 1000;
}

class FakeEngine implements DevelopEngine {
  FakeEngine({
    this.info = const EngineInfo(developer: true, exporter: true, prores: true),
    this.missing = false,
  });

  final EngineInfo info;
  final bool missing;
  final _events = StreamController<ExportProgress>.broadcast();
  final List<String> calls = [];
  DevelopSettings? lastSettings;

  void emit(ExportProgress p) => _events.add(p);

  @override
  Future<EngineInfo> engines() async => info;

  @override
  Future<PreviewFrame> preview(
    RawClip clip,
    int frame,
    DevelopSettings s,
  ) async {
    lastSettings = s;
    calls.add('preview:$frame:${s.render.name}:${s.exposureEv}');
    if (missing) throw const VideoRawError('engine_missing');
    return PreviewFrame(
      width: 4,
      height: 2,
      rgba: Uint8List(4 * 2 * 4),
      histogram: List.filled(192, 3),
      waveform: List.filled(4 * 32, 1),
      columns: 4,
      frames: 240,
    );
  }

  @override
  Future<void> startExport(
    RawClip clip,
    ExportFormat f,
    DevelopSettings s, {
    FrameFill fill = FrameFill.repeat,
  }) async => calls.add('export:${clip.id}:${f.code}:${fill.code}');

  @override
  Future<void> stopExport(RawClip clip) async =>
      calls.add('stopExport:${clip.id}');

  @override
  Stream<ExportProgress> get exports => _events.stream;
}

/// Scrolls the screen's list until [key] is built and on screen (the frame
/// fill card pushes the export button below the first screen).
Future<void> _reveal(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(
    find.byKey(ValueKey(key)),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String language = 'en',
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildLabTheme(),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('estimates: routes, sizes, durations', () {
    final live = _clip('RAWLIVE', 'C0007', ClipLocation.camera);
    expect(live.duration!.inMilliseconds, 10010);
    expect(live.badge, 'RAW 24p');
    expect(
      roughDuration(TransferRoute.cardReader.estimate(live.bytes)),
      '~ 8 s',
    );
    expect(
      roughDuration(TransferRoute.wifi.estimate(live.bytes)),
      '~ 3 min 04',
    );
    expect(clipDuration(live.duration), '0:10');
    expect(clipSize(live.bytes), '550 MB');
    expect(ExportFormat.dng.estimateBytes(live), live.bytes);
    expect(
      ExportFormat.prores422hq.estimateBytes(live),
      greaterThan(ExportFormat.hevc10.estimateBytes(live)),
    );
    final burst = _clip('RAWLOOP', 'C001', ClipLocation.card, frames: 47);
    expect(burst.badge, 'RAW BURST');
    expect(burst.duration!.inSeconds, 10);
    expect(routesFor(ClipLocation.camera), TransferRoute.values);
    expect(routesFor(ClipLocation.card), [TransferRoute.cardReader]);
    expect(
      const EngineInfo(developer: true).supports(ExportFormat.prores422hq),
      isFalse,
    );
    expect(
      const EngineInfo(
        developer: true,
        prores: true,
      ).supports(ExportFormat.prores4444),
      isTrue,
    );
  });

  test('a clip on the phone carries what its RLF headers say', () {
    // The map VideoRawChannel.listClips sends for the V49 clip C0016.
    final c = RawClip.fromMap({
      'root': 'RAWLIVE',
      'folder': 'C0016',
      'bytes': 6 * 2359296,
      'files': 6,
      'frameFiles': 6,
      'location': 'phone',
      'frames': 6,
      'fpsNum': 12000,
      'fpsDen': 1001,
      'width': 2016,
      'height': 1134,
      'bits': 11,
      'droppedFrames': 0,
    });
    expect(c.frameCount, 6);
    expect(c.badge, 'RAW 12p');
    expect(c.duration!.inMilliseconds, closeTo(500, 1));
    expect(c.width, 2016);
    // From a source not yet read, the defaults stay.
    final away = RawClip.fromMap({
      'root': 'RAWLIVE',
      'folder': 'C0017',
      'location': 'card',
    });
    expect(away.frames, isNull);
    expect(away.fpsNum, 24000);
  });

  test('real views: read from the phone map, said per language', () {
    final c = RawClip.fromMap({
      'root': 'RAWLIVE',
      'folder': 'C0020',
      'location': 'phone',
      'realPercent': 83,
      'longestHoldMs': 125,
    });
    expect(c.realPercent, 83);
    expect(c.longestHoldMs, 125);
    expect(c.copyWith(location: ClipLocation.phone).realPercent, 83);
    expect(
      RawClip.fromMap({'root': 'RAWLIVE', 'folder': 'C1'}).realPercent,
      isNull,
    );
    expect(holdSeconds(15265, 'en'), '15.3');
    expect(holdSeconds(125, 'fr'), '0,1');
    // DNG always repeats; variable rate only in the HEVC MP4
    expect(FrameFill.blend.fits(ExportFormat.dng), isFalse);
    expect(FrameFill.blend.fits(ExportFormat.prores422hq), isTrue);
    expect(FrameFill.vfr.fits(ExportFormat.hevc10), isTrue);
    expect(FrameFill.vfr.fits(ExportFormat.prores4444), isFalse);
    expect(FrameFill.repeat.fits(ExportFormat.dng), isTrue);
  });

  testWidgets('export: frame fill, blend labelled, repeat by default', (
    tester,
  ) async {
    final engine = FakeEngine();
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: engine,
    );
    await c.refresh();
    await _pump(
      tester,
      ExportScreen(
        controller: c,
        clipId: 'RAWLIVE/C0007',
        settings: const DevelopSettings(),
      ),
    );
    expect(find.text('FRAME FILL'), findsOneWidget);
    expect(find.text('Variable frame rate'), findsOneWidget);
    await _reveal(tester, 'fill:blend');
    await tester.tap(find.byKey(const ValueKey('fill:blend')));
    await tester.pump();
    expect(
      find.text(
        'Blend makes up frames between real views: they are not real images.',
      ),
      findsOneWidget,
    );
    // ProRes cannot take variable rate: the tap does nothing
    await _reveal(tester, 'fmt:prores422hq');
    await tester.tap(find.byKey(const ValueKey('fmt:prores422hq')));
    await tester.pump();
    await _reveal(tester, 'fill:vfr');
    await tester.tap(find.byKey(const ValueKey('fill:vfr')));
    await tester.pump();
    await _reveal(tester, 'vrStartExport');
    await tester.tap(find.byKey(const ValueKey('vrStartExport')));
    await tester.pump();
    expect(engine.calls, contains('export:RAWLIVE/C0007:prores422hq:blend'));
  });

  testWidgets('export: variable rate goes out with HEVC', (tester) async {
    final engine = FakeEngine();
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: engine,
    );
    await c.refresh();
    await _pump(
      tester,
      ExportScreen(
        controller: c,
        clipId: 'RAWLIVE/C0007',
        settings: const DevelopSettings(),
      ),
    );
    await _reveal(tester, 'fill:vfr');
    await tester.tap(find.byKey(const ValueKey('fill:vfr')));
    await tester.pump();
    await _reveal(tester, 'vrStartExport');
    await tester.tap(find.byKey(const ValueKey('vrStartExport')));
    await tester.pump();
    expect(engine.calls, contains('export:RAWLIVE/C0007:hevc10:vfr'));
  });

  test('engine errors said in words', () async {
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(videoErrorText(l, 'hevc_not_10bit'), l.vrErrHevcNot10Bit);
    expect(videoErrorText(l, 'no_whole_frame'), l.vrErrNoWholeFrame);
    expect(videoErrorText(l, 'engine_missing'), l.vrErrEngineMissing);
  });

  testWidgets('gallery: video tiles with badge, length and size; sources', (
    tester,
  ) async {
    final transfer = FakeTransfer({
      null: [_clip('RAWLIVE', 'C0002', ClipLocation.phone)],
      TransferRoute.wifi: [
        _clip('RAWLIVE', 'C0002', ClipLocation.camera),
        _clip(
          'RAWLIVE',
          'C0007',
          ClipLocation.camera,
          bytes: 660000000,
          frames: 288,
        ),
      ],
    });
    final c = VideoRawController(transfer: transfer, engine: FakeEngine());
    var photos = false;
    await _pump(
      tester,
      Scaffold(
        body: VideoRawGallery(controller: c, onShowPhotos: () => photos = true),
      ),
    );
    expect(find.text('2 RAW clips'), findsOneWidget);
    expect(find.text('RAW 24p'), findsNWidgets(2));
    expect(find.text('0:12'), findsOneWidget);
    expect(find.text('660 MB'), findsOneWidget);
    // The phone's copy wins over the camera's.
    expect(c.clipById('RAWLIVE/C0002')!.location, ClipLocation.phone);
    // Card not picked yet: one line for the reader and the camera by USB
    // (the same SD card to Android), never two pickers.
    expect(find.byKey(const ValueKey('pick:card')), findsOneWidget);
    expect(find.byKey(const ValueKey('pick:usb')), findsNothing);
    expect(transfer.calls.where((x) => x.startsWith('pick')), isEmpty);
    // The explanation comes first; the picker opens only on its button.
    await tester.tap(find.byKey(const ValueKey('pick:card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vrPickHelp')), findsOneWidget);
    expect(find.textContaining('Mass Storage'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vrPickOpen')));
    await tester.pumpAndSettle();
    expect(transfer.calls.where((x) => x.startsWith('pick')), ['pick:card']);
    await tester.tap(find.byKey(const ValueKey('mediaPhotos')));
    expect(photos, isTrue);
  });

  testWidgets('gallery: newest clip first, toggle to oldest', (tester) async {
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0003', ClipLocation.phone)],
        TransferRoute.cardReader: [
          _clip('RAWLIVE', 'C0001', ClipLocation.card),
          _clip('RAWLIVE', 'C0012', ClipLocation.card),
          _clip('RAWLIVE', 'C0004', ClipLocation.card),
        ],
      }),
      engine: FakeEngine(),
    );
    await _pump(
      tester,
      Scaffold(
        body: VideoRawGallery(controller: c, onShowPhotos: () {}),
      ),
    );
    List<String> order() => [for (final x in c.clips) x.folder];
    expect(order(), ['C0012', 'C0004', 'C0003', 'C0001']);
    double x(String f) =>
        tester.getTopLeft(find.byKey(ValueKey('clip:RAWLIVE/$f'))).dx;
    expect(x('C0012'), lessThan(x('C0004')));
    expect(find.text('Newest first'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vrSort')));
    await tester.pump();
    expect(order(), ['C0001', 'C0003', 'C0004', 'C0012']);
    expect(find.text('Oldest first'), findsOneWidget);
    // A refresh keeps the order chosen.
    await c.refresh();
    expect(order().first, 'C0001');
  });

  testWidgets('gallery: card picked but unreadable says why', (tester) async {
    for (final (code, needle) in [
      ('mtp_no_clips', 'MTP mode'),
      ('no_clip_folder', 'No RAWLIVE folder'),
      ('source_missing', 'cannot be read'),
    ]) {
      final c = VideoRawController(
        transfer: FakeTransfer(
          {null: const []},
          errors: {TransferRoute.cardReader: code},
        ),
        engine: FakeEngine(),
      );
      await _pump(
        tester,
        Scaffold(
          body: VideoRawGallery(
            key: ValueKey(code),
            controller: c,
            onShowPhotos: () {},
          ),
        ),
      );
      await tester.pump();
      expect(c.cardError, code);
      expect(find.byKey(const ValueKey('vrCardProblem')), findsOneWidget);
      expect(find.textContaining(needle), findsOneWidget);
      expect(find.text('Choose the SD card again'), findsOneWidget);
    }
  });

  test('sortClips: number within a folder, date between folders', () {
    RawClip at(String root, String folder, int ms) => RawClip(
      root: root,
      folder: folder,
      bytes: 1,
      files: 1,
      frameFiles: 1,
      location: ClipLocation.card,
      modified: ms,
    );
    final day = DateTime.utc(2026, 12, 6).millisecondsSinceEpoch;
    final clips = [
      // RAWLIVE dates from a camera clock never set: the number decides.
      at('RAWLIVE', 'C0001', 1000),
      at('RAWLIVE', 'C0002', 500),
      at('RAWLOOP', 'C001', day - 3600000),
      at('RAWLOOP', 'C002', day),
      at('RAW1', 'S001', day + 3600000),
    ];
    final sorted = sortClips(clips);
    expect(
      [for (final c in sorted) c.id],
      [
        'RAW1/S001',
        'RAWLOOP/C002',
        'RAWLOOP/C001',
        'RAWLIVE/C0002',
        'RAWLIVE/C0001',
      ],
    );
    expect(
      [for (final c in sortClips(clips, newestFirst: false)) c.id],
      [for (final c in sorted.reversed) c.id],
    );
    expect(sortClips(const []), isEmpty);
  });

  test('clip date comes from the channel map', () {
    final c = RawClip.fromMap({
      'root': 'RAWLIVE',
      'folder': 'C0016',
      'location': 'card',
      'modified': 1765000000000,
    });
    expect(c.modified, 1765000000000);
    expect(c.number, 16);
    expect(c.copyWith(location: ClipLocation.phone).modified, 1765000000000);
  });

  testWidgets('gallery in French, empty', (tester) async {
    final c = VideoRawController(
      transfer: FakeTransfer({null: []}),
      engine: FakeEngine(),
    );
    await _pump(
      tester,
      Scaffold(
        body: VideoRawGallery(controller: c, onShowPhotos: () {}),
      ),
      language: 'fr',
    );
    expect(find.text('Aucun clip RAW'), findsOneWidget);
    expect(find.byKey(const ValueKey('vrEmpty')), findsOneWidget);
    expect(find.text('Vidéo RAW'), findsOneWidget);
  });

  testWidgets('guide: from the empty gallery, all parts, back to Mods', (
    tester,
  ) async {
    final c = VideoRawController(
      transfer: FakeTransfer({null: []}),
      engine: FakeEngine(),
    );
    var mods = 0;
    await _pump(
      tester,
      Scaffold(
        body: VideoRawGallery(
          controller: c,
          onShowPhotos: () {},
          onOpenMods: () => mods++,
        ),
      ),
    );
    final en = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.byKey(const ValueKey('vrEmptyGuide')));
    await tester.pumpAndSettle();
    expect(find.byType(RawVideoGuideScreen), findsOneWidget);
    expect(find.text(en.rawGuideTitle), findsOneWidget);
    final guide = find.byKey(const ValueKey('rawGuide'));
    for (final p in RawGuidePart.values) {
      await tester.scrollUntilVisible(
        find.text(en.rawGuidePartTitle(p).toUpperCase()),
        200,
        scrollable: find.descendant(
          of: guide,
          matching: find.byType(Scrollable),
        ),
      );
    }
    final open = find.byKey(const ValueKey('rawGuideOpenMods'));
    await tester.scrollUntilVisible(
      open,
      200,
      scrollable: find.descendant(of: guide, matching: find.byType(Scrollable)),
    );
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(mods, 1);
    expect(find.byType(RawVideoGuideScreen), findsNothing);
  });

  testWidgets('guide: the help button of the clip sheet opens it, in French', (
    tester,
  ) async {
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0002', ClipLocation.phone)],
      }),
      engine: FakeEngine(),
    );
    await c.refresh();
    await _pump(
      tester,
      ClipScreen(controller: c, clipId: 'RAWLIVE/C0002'),
      language: 'fr',
    );
    await tester.tap(find.byKey(const ValueKey('vrGuide')));
    await tester.pumpAndSettle();
    expect(find.text('Filmer en vidéo RAW'), findsOneWidget);
    // No way to the Mods tab from a clip: no button.
    expect(find.byKey(const ValueKey('rawGuideOpenMods')), findsNothing);
  });

  testWidgets(
    'clip sheet: routes with times, Wi-Fi warning, transfer, develop',
    (tester) async {
      final transfer = FakeTransfer({
        null: [],
        TransferRoute.wifi: [
          _clip(
            'RAWLIVE',
            'C0007',
            ClipLocation.camera,
            bytes: 3200000000,
            frames: 1440,
          ),
        ],
      });
      final c = VideoRawController(transfer: transfer, engine: FakeEngine());
      await c.refresh();
      await _pump(tester, ClipScreen(controller: c, clipId: 'RAWLIVE/C0007'));
      expect(find.text('Card reader'), findsOneWidget);
      expect(find.text('USB cable to the camera'), findsOneWidget);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(find.text('advised'), findsOneWidget);
      expect(find.text('~ 46 s'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('route:wifi')));
      await tester.pump();
      expect(
        find.textContaining('over Wi-Fi; with a card reader'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('route:card')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vrGet')));
      await tester.pumpAndSettle();
      expect(transfer.calls, contains('start:RAWLIVE/C0007:card'));
      expect(find.text('Getting the clip'), findsOneWidget);

      transfer.emit(
        const TransferProgress(
          clipId: 'RAWLIVE/C0007',
          state: JobState.running,
          doneBytes: 1024000000,
          totalBytes: 3200000000,
          doneFiles: 3,
          totalFiles: 10,
          bytesPerSecond: 70e6,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('32 %'), findsOneWidget);
      expect(find.text('3 / 10'), findsOneWidget);
      expect(find.text('~ 32 s'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vrPause')));
      await tester.pump();
      expect(transfer.calls, contains('stop:RAWLIVE/C0007'));

      transfer.emit(
        const TransferProgress(
          clipId: 'RAWLIVE/C0007',
          state: JobState.failed,
          error: 'V0003.RLF: the file ended at 12 of 64 bytes',
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Stopped: V0003.RLF'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);

      transfer.emit(
        const TransferProgress(
          clipId: 'RAWLIVE/C0007',
          state: JobState.done,
          doneBytes: 3200000000,
          totalBytes: 3200000000,
          doneFiles: 10,
          totalFiles: 10,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(c.clipById('RAWLIVE/C0007')!.location, ClipLocation.phone);
      expect(find.byKey(const ValueKey('vrDevelopAfter')), findsOneWidget);
    },
  );

  testWidgets('develop: scopes, render, exposure', (tester) async {
    final semantics = tester.ensureSemantics();
    final engine = FakeEngine();
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: engine,
    );
    await c.refresh();
    await _pump(tester, DevelopScreen(controller: c, clipId: 'RAWLIVE/C0007'));
    expect(find.bySemanticsLabel(RegExp('Histogram')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Waveform')), findsOneWidget);
    expect(find.text('+0,0 EV'), findsOneWidget);
    expect(find.text('5600 K'), findsOneWidget);
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    expect(engine.lastSettings!.render, RenderCurve.log);
    await tester.drag(
      find.byKey(const ValueKey('vrExposure')),
      const Offset(200, 0),
    );
    await tester.pumpAndSettle();
    expect(engine.lastSettings!.exposureEv, greaterThan(0));
    semantics.dispose();
  });

  testWidgets('develop: a missing engine is said in words', (tester) async {
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: FakeEngine(missing: true),
    );
    await c.refresh();
    await _pump(tester, DevelopScreen(controller: c, clipId: 'RAWLIVE/C0007'));
    expect(
      find.text('The develop engine is not in this version of the app yet.'),
      findsOneWidget,
    );
  });

  testWidgets('export: four formats, ProRes started and followed', (
    tester,
  ) async {
    final engine = FakeEngine();
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: engine,
    );
    await c.refresh();
    await _pump(
      tester,
      ExportScreen(
        controller: c,
        clipId: 'RAWLIVE/C0007',
        settings: const DevelopSettings(),
      ),
    );
    expect(find.text('HEVC 10 bits'), findsOneWidget);
    expect(find.text('ProRes 422 HQ'), findsOneWidget);
    expect(find.text('ProRes 4444'), findsOneWidget);
    expect(find.text('DNG sequence'), findsOneWidget);
    expect(find.text('41.0 GB'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fmt:prores422hq')));
    await tester.pump();
    expect(find.text('10 bits 4:2:2'), findsOneWidget);
    await _reveal(tester, 'vrStartExport');
    await tester.tap(find.byKey(const ValueKey('vrStartExport')));
    await tester.pump();
    expect(engine.calls, contains('export:RAWLIVE/C0007:prores422hq:repeat'));
    engine.emit(
      const ExportProgress(
        clipId: 'RAWLIVE/C0007',
        state: JobState.running,
        done: 118,
        total: 240,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('118 / 240 fr.'), findsOneWidget);
    await _reveal(tester, 'vrStopExport');
    await tester.tap(find.byKey(const ValueKey('vrStopExport')));
    await tester.pump();
    expect(engine.calls, contains('stopExport:RAWLIVE/C0007'));
    engine.emit(
      const ExportProgress(
        clipId: 'RAWLIVE/C0007',
        state: JobState.failed,
        error: 'prores_missing',
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Export stopped: ProRes export is not in this version of the app.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('export: a format the build lacks is refused with the reason', (
    tester,
  ) async {
    final c = VideoRawController(
      transfer: FakeTransfer({
        null: [_clip('RAWLIVE', 'C0007', ClipLocation.phone)],
      }),
      engine: FakeEngine(info: const EngineInfo(developer: true)),
    );
    await c.refresh();
    await _pump(
      tester,
      ExportScreen(
        controller: c,
        clipId: 'RAWLIVE/C0007',
        settings: const DevelopSettings(),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('fmt:prores4444')));
    await tester.pump();
    expect(
      find.text('ProRes export is not in this version of the app.'),
      findsOneWidget,
    );
    await _reveal(tester, 'vrStartExport');
    final button = tester.widget<FilledButton>(
      find.descendant(
        of: find.byKey(const ValueKey('vrStartExport')),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  // Pixel goldens of the bench (design A), macOS only like the others.
  group('goldens', () {
    setUpAll(() async {
      final manifest = json.decode(
        await rootBundle.loadString('FontManifest.json'),
      ) as List<dynamic>;
      for (final entry in manifest.cast<Map<String, dynamic>>()) {
        final loader = FontLoader(entry['family'] as String);
        for (final font
            in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
          loader.addFont(rootBundle.load(font['asset'] as String));
        }
        await loader.load();
      }
    });
    final skip = !Platform.isMacOS;
    VideoRawController controller() {
      final c = VideoRawController(
        transfer: FakeTransfer({
          null: [_clip('RAWLIVE', 'C0002', ClipLocation.phone)],
          TransferRoute.wifi: [
            _clip(
              'RAWLIVE',
              'C0007',
              ClipLocation.camera,
              bytes: 660000000,
              frames: 288,
            ),
            _clip(
              'RAWLOOP',
              'C004',
              ClipLocation.camera,
              bytes: 108000000,
              frames: 47,
            ),
            _clip(
              'RAW1',
              'S001',
              ClipLocation.camera,
              bytes: 2300000,
              frames: 1,
            ),
          ],
        }),
        engine: FakeEngine(
          info: const EngineInfo(developer: true, prores: true),
        ),
      );
      return c;
    }

    testWidgets('video_gallery', skip: skip, (tester) async {
      final c = controller();
      await _pump(
        tester,
        Scaffold(
          body: VideoRawGallery(controller: c, onShowPhotos: () {}),
        ),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone/video_gallery.png'),
      );
    });

    testWidgets('video_clip', skip: skip, (tester) async {
      final c = controller();
      await c.refresh();
      await _pump(tester, ClipScreen(controller: c, clipId: 'RAWLIVE/C0007'));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone/video_clip.png'),
      );
    });

    testWidgets('video_transfer', skip: skip, (tester) async {
      final c = controller();
      await c.refresh();
      await _pump(tester, ClipScreen(controller: c, clipId: 'RAWLIVE/C0007'));
      await tester.tap(find.byKey(const ValueKey('vrGet')));
      await tester.pumpAndSettle();
      (c.transfer as FakeTransfer).emit(
        const TransferProgress(
          clipId: 'RAWLIVE/C0007',
          state: JobState.running,
          doneBytes: 214000000,
          totalBytes: 660000000,
          doneFiles: 3,
          totalFiles: 10,
          bytesPerSecond: 71e6,
        ),
      );
      await tester.pump();
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone/video_transfer.png'),
      );
    });

    testWidgets('video_develop', skip: skip, (tester) async {
      final c = controller();
      await c.refresh();
      await _pump(
        tester,
        DevelopScreen(controller: c, clipId: 'RAWLIVE/C0002'),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone/video_develop.png'),
      );
    });

    testWidgets('video_export', skip: skip, (tester) async {
      final c = controller();
      await c.refresh();
      await _pump(
        tester,
        ExportScreen(
          controller: c,
          clipId: 'RAWLIVE/C0002',
          settings: const DevelopSettings(),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('fmt:prores422hq')));
      await tester.tap(find.byKey(const ValueKey('vrStartExport')));
      await tester.pump();
      (c.engine as FakeEngine).emit(
        const ExportProgress(
          clipId: 'RAWLIVE/C0002',
          state: JobState.running,
          done: 118,
          total: 240,
        ),
      );
      await tester.pump();
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/phone/video_export.png'),
      );
    });
  });
}
