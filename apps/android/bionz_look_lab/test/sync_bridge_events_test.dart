import 'package:bionz_look_lab/services/sync_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = EventChannel('com.bionz.looklab/events');
  MockStreamHandlerEventSink? sink;
  var listens = 0;
  var cancels = 0;

  setUp(() {
    sink = null;
    listens = 0;
    cancels = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      channel,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          listens++;
          sink = events;
        },
        onCancel: (arguments) {
          cancels++;
          sink = null;
        },
      ),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(channel, null);
  });

  test('a second listener (details sheet) does not silence the home screen',
      () async {
    final bridge = PlatformSyncBridge();
    final home = <int>[];
    final sheet = <int>[];

    final homeSub = bridge.events.listen((s) => home.add(s.syncedCount));
    await Future<void>.delayed(Duration.zero);
    sink!.success({'syncedCount': 1});
    await Future<void>.delayed(Duration.zero);

    final sheetSub = bridge.events.listen((s) => sheet.add(s.syncedCount));
    await Future<void>.delayed(Duration.zero);
    sink!.success({'syncedCount': 2});
    await Future<void>.delayed(Duration.zero);

    // The sheet closes: the native sink must stay attached for the home screen.
    await sheetSub.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(sink, isNotNull, reason: 'native sink was detached');
    sink!.success({'syncedCount': 3});
    await Future<void>.delayed(Duration.zero);

    expect(home, [1, 2, 3]);
    expect(sheet, [2]);
    expect(listens, 1);
    expect(cancels, 0);
    await homeSub.cancel();
  });
}
