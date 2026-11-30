import 'package:bionz_look_lab/l10n/generated/app_localizations.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/ui/camera_status.dart';
import 'package:bionz_look_lab/ui/photo_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  group('Sync now answer in the snapshot', () {
    test('reads the three counters, 0 when the service sends none', () {
      final s = SyncSnapshot.fromMap({
        'syncNowAsked': 3,
        'syncNowAnswered': 2,
        'syncNowComing': 4,
      });
      expect((s.syncNowAsked, s.syncNowAnswered, s.syncNowComing), (3, 2, 4));
      final none = SyncSnapshot.fromMap({});
      expect(
        (none.syncNowAsked, none.syncNowAnswered, none.syncNowComing),
        (0, 0, 0),
      );
    });

    test('the button waits only while a connected camera owes an answer', () {
      final waiting = SyncSnapshot.fromMap({
        'serviceRunning': true,
        'connectionState': 'Connected',
        'syncNowAsked': 2,
        'syncNowAnswered': 1,
      });
      expect(waiting.syncNowBusy, isTrue);
      final answered = SyncSnapshot.fromMap({
        'serviceRunning': true,
        'connectionState': 'Connected',
        'syncNowAsked': 2,
        'syncNowAnswered': 2,
      });
      expect(answered.syncNowBusy, isFalse);
      // Searching for the camera: nothing can answer, so it never waits.
      final searching = SyncSnapshot.fromMap({
        'serviceRunning': true,
        'connectionState': 'Connecting',
        'syncNowAsked': 2,
        'syncNowAnswered': 1,
      });
      expect(searching.syncNowBusy, isFalse);
    });
  });

  group('EmptyPhotosState Sync now button', () {
    Future<int> pressSyncNow(WidgetTester tester, {required bool busy}) async {
      var presses = 0;
      await tester.pumpWidget(
        _host(
          EmptyPhotosState(
            hint: 'hint',
            serviceRunning: true,
            syncBusy: busy,
            onStartService: () {},
            onSyncNow: () => presses++,
          ),
        ),
      );
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      return presses;
    }

    testWidgets('sends the request when idle', (tester) async {
      expect(await pressSyncNow(tester, busy: false), 1);
    });

    testWidgets('does nothing while a request is being answered', (
      tester,
    ) async {
      expect(await pressSyncNow(tester, busy: true), 0);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });
  });
}
