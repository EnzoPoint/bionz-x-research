// Technical details: the camera's own log kept by the phone, and Share log.
import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/services/camera_log_bridge.dart';
import 'package:bionz_look_lab/ui/camera_log_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLog implements CameraLogSource {
  _FakeLog(this.kept, {this.canShare = true});

  final List<String> kept;
  final bool canShare;
  int asked = 0;
  int shared = 0;

  @override
  Future<List<String>> lines({int count = 50}) async {
    asked = count;
    return kept.length > count ? kept.sublist(kept.length - count) : kept;
  }

  @override
  Future<bool> share() async {
    shared++;
    return canShare;
  }
}

Future<void> _pump(
  WidgetTester tester,
  CameraLogSource source, {
  String lang = 'en',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(child: CameraLogPanel(source: source)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('shows the last 50 lines the phone kept, newest last', (
    tester,
  ) async {
    final log = _FakeLog([
      '----- 2026-11-30 03:01:00.000 camera a6c5b626 (uptime 10000 ms) -----',
      for (var i = 1; i <= 80; i++)
        '2026-11-30 03:02:00.000  ${1000 + i} queued $i',
    ]);
    await _pump(tester, log);
    expect(log.asked, 50);
    expect(find.text('CAMERA LOG'), findsOneWidget);
    expect(
      find.text('2026-11-30 03:02:00.000  1080 queued 80'),
      findsOneWidget,
    );
    expect(find.text('2026-11-30 03:02:00.000  1030 queued 30'), findsNothing);
  });

  testWidgets('Share log hands the whole file to the share sheet', (
    tester,
  ) async {
    final log = _FakeLog(['2026-11-30 03:02:00.000  1001 power 2']);
    await _pump(tester, log);
    await tester.tap(find.text('Share log'));
    await tester.pump();
    expect(log.shared, 1);
  });

  testWidgets('before the camera said anything, it says so', (tester) async {
    final log = _FakeLog(const [], canShare: false);
    await _pump(tester, log);
    expect(find.text('Nothing from the camera yet.'), findsOneWidget);
    await tester.tap(find.text('Share log'));
    await tester.pump();
    expect(find.text('Nothing from the camera yet.'), findsNWidgets(2));
  });

  testWidgets('in French', (tester) async {
    await _pump(tester, _FakeLog(const []), lang: 'fr');
    expect(find.text("JOURNAL DE L'APPAREIL"), findsOneWidget);
    expect(find.text('Partager le journal'), findsOneWidget);
  });
}
