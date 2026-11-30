// A photo saved on the phone shows its own thumbnail, read from the phone,
// whatever the camera is doing (asleep, paused, gone): the camera's preview
// is only for photos it has not sent yet.
import 'dart:io';
import 'dart:typed_data';

import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/ui/photo_widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/setup_fakes.dart';

final _jpeg = File('test/assets/sample_photos/test_asset_dune.jpg')
    .readAsBytesSync();

/// The native side as it answers: a saved photo's thumbnail comes from the
/// phone (one distinct image per saved name); anything else would need the
/// camera, which is asleep: no answer.
class _AsleepBridge extends SetupSyncBridge {
  _AsleepBridge(this.onPhone, {this.queue = const []});

  final List<SyncedFile> onPhone;
  final List<CameraQueueItem> queue;
  final asked = <String>[];

  /// A real JPEG (TEST ASSET), told apart per photo by bytes after its end.
  Uint8List bytesOf(String name) =>
      Uint8List.fromList([..._jpeg, ...name.codeUnits]);

  SyncSnapshot get _snap => SyncSnapshot(
    serviceRunning: true,
    connectionState: 'Waiting (10000 ms)',
    lastError: 'connect timed out',
    cameraId: 'a6e41f02',
    syncedCount: onPhone.length,
    recentFiles: onPhone,
    cameraQueue: queue,
  );

  @override
  Future<SyncSnapshot> getSnapshot() async => _snap;

  @override
  Future<Uint8List?> loadPhotoThumbnail(String name) async {
    asked.add(name);
    return onPhone.any((f) => f.dcfName == name) ? bytesOf(name) : null;
  }

  /// The service sends a snapshot on every retry while the camera sleeps.
  void retry() => emit(_snap);
}

SyncedFile _file(
  int i, {
  String ext = 'JPG',
  String folder = '',
  String? shown,
}) {
  final card = 'DSC${i.toString().padLeft(5, '0')}.$ext';
  return SyncedFile(
    cameraId: 'a6e41f02',
    dcfName: shown ?? card,
    seqId: i,
    sizeBytes: 9000000,
    crc32Hex: '0000${i.toString().padLeft(4, '0')}',
    localPath: 'DCIM/BionzLookLab/${shown ?? card}',
    syncedAtMs: 1700000000000 - i * 1000,
    folder: folder,
    cardName: card,
  );
}

/// The "looking for the camera" dot never stops moving: time passes instead.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, _AsleepBridge bridge) async {
  tester.view.physicalSize = const Size(393, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    BionzLookLabApp(bridge: bridge, initialLanguage: 'en'),
  );
  await _settle(tester);
}

/// The thumbnail each photo tile built so far shows, by its file.
Map<String, Uint8List?> _shown(WidgetTester tester) => {
  for (final t in tester.widgetList<PhotoTile>(find.byType(PhotoTile)))
    t.file.dcfName: t.bytes,
};

void main() {
  testWidgets('every saved photo of the gallery gets its local thumbnail, '
      'JPG and ARW, with the camera asleep', (tester) async {
    // A full gallery list (the phone lists the newest 50), JPG and ARW.
    final saved = [
      for (var i = 1; i <= 50; i++) _file(i, ext: i.isEven ? 'ARW' : 'JPG'),
    ];
    final bridge = _AsleepBridge(saved);
    await _pump(tester, bridge);
    bridge.retry();
    await _settle(tester);

    // Asked of the phone for every photo listed, not only the first ones.
    expect(bridge.asked.toSet(), containsAll(saved.map((f) => f.dcfName)));

    await tester.tap(find.byTooltip('Gallery'));
    await _settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -20000));
    await _settle(tester);
    final shown = _shown(tester);
    expect(shown, isNotEmpty);
    for (final MapEntry(key: name, value: bytes) in shown.entries) {
      expect(bytes, bridge.bytesOf(name), reason: name);
    }
    expect(shown.keys, contains('DSC00050.ARW'));
  });

  testWidgets('two folders with the same name: each saved photo shows its own '
      'thumbnail, and a camera tile of that name does not take it', (
    tester,
  ) async {
    final saved = [
      _file(1, ext: 'ARW', folder: '100MSDCF'),
      _file(1, ext: 'ARW', folder: '101MSDCF', shown: 'DSC00001 (101).ARW'),
      _file(2, ext: 'JPG', folder: '101MSDCF'),
    ];
    // A photo still on the camera with the same name, its preview asked of a
    // camera that sleeps.
    final bridge = _AsleepBridge(
      saved,
      queue: const [
        CameraQueueItem(
          seqId: 7,
          dcfName: 'DSC00001.ARW',
          folder: '102MSDCF',
          sizeBytes: 24000000,
          hasPreview: true,
        ),
      ],
    );
    await _pump(tester, bridge);
    for (var i = 0; i < 3; i++) {
      bridge.retry();
      await _settle(tester);
    }
    await tester.tap(find.byTooltip('Gallery'));
    await _settle(tester);
    final shown = _shown(tester);
    expect(shown.keys, {'DSC00001.ARW', 'DSC00001 (101).ARW', 'DSC00002.JPG'});
    for (final MapEntry(key: name, value: bytes) in shown.entries) {
      expect(bytes, bridge.bytesOf(name), reason: name);
    }
    // The camera's photo is asked for by its own key, never as a saved one.
    expect(bridge.asked, contains('102MSDCF/DSC00001.ARW'));
  });
}
