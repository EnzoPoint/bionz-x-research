// WiFiSync's /status says whether its sleep protection (the pre-suspend
// hook) is in place; without it a camera sleep can cut WiFiSync off, and
// the status card says what to do.
import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/ui/sync_widgets.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SyncSnapshot _connected(String protection) => SyncSnapshot.fromMap({
  'serviceRunning': true,
  'connectionState': 'Connected',
  'cameraId': 'a6c5b626',
  'suspendProtection': protection,
});

Future<void> _pumpCard(
  WidgetTester tester,
  SyncSnapshot snapshot, {
  String language = 'en',
  bool settle = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLabTheme(),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: SyncActivity(snapshot: snapshot, onStartService: () {}),
      ),
    ),
  );
  // The searching dot breathes forever: then only a few frames.
  settle
      ? await tester.pumpAndSettle()
      : await tester.pump(const Duration(milliseconds: 300));
}

final _warning = find.byKey(const ValueKey('syncSuspendUnprotected'));

void main() {
  test('read from the snapshot; only a known "not hook" is unprotected', () {
    expect(_connected('hook').suspendUnprotected, isFalse);
    expect(_connected('').suspendUnprotected, isFalse);
    expect(
      _connected('unavailable for this firmware build').suspendUnprotected,
      isTrue,
    );
    expect(_connected('none').suspendUnprotected, isTrue);
    expect(const SyncSnapshot().suspendProtection, '');
  });

  testWidgets('the status card warns, in plain words, when it is missing', (
    tester,
  ) async {
    await _pumpCard(tester, _connected('unavailable for this firmware build'));
    expect(_warning, findsOneWidget);
    expect(
      find.textContaining("WiFiSync's sleep protection isn't available"),
      findsOneWidget,
    );
    expect(
      find.textContaining('power save to the longest time'),
      findsOneWidget,
    );
  });

  testWidgets('in French, with « vous »', (tester) async {
    await _pumpCard(tester, _connected('none'), language: 'fr');
    expect(
      find.textContaining('Réglez l\'économie d\'énergie'),
      findsOneWidget,
    );
    expect(find.textContaining('éteignez puis rallumez'), findsOneWidget);
  });

  testWidgets('no warning when protected, unknown, or not connected', (
    tester,
  ) async {
    await _pumpCard(tester, _connected('hook'));
    expect(_warning, findsNothing);
    await _pumpCard(tester, _connected(''));
    expect(_warning, findsNothing);
    await _pumpCard(
      tester,
      SyncSnapshot.fromMap({
        'serviceRunning': true,
        'connectionState': 'Waiting',
        'suspendProtection': 'none',
      }),
      settle: false,
    );
    expect(_warning, findsNothing);
  });
}
