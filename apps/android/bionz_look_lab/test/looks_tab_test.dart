// Looks tab: the Monitor and Film Sim mock-ups stay hidden from users, and
// the Live ISP block follows the app's language.
import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/look_models.dart';
import 'package:bionz_look_lab/screens/looks_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester, {
  String lang = 'en',
  bool previews = kShowPreviewScreens,
}) async {
  final tab = LooksTab(
    catalog: LookCatalog.fallbackDefaults(),
    files: const [],
    gradedNames: const {},
    thumbFor: (_) => null,
    onSelectAutoApply: (_) {},
    onOpenPhoto: (_) {},
    onPhotoActions: (_) {},
    showPreviewScreens: previews,
  );
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: tab),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Monitor, Film Sim and the LUT loader are hidden by default', (
    tester,
  ) async {
    expect(kShowPreviewScreens, isFalse);
    await _pump(tester);
    expect(find.text('Monitor'), findsNothing);
    expect(find.text('Film Sim'), findsNothing);
    expect(find.text('Load .cube / .bzlook LUT'), findsNothing);
    // The working part of the tab is still there.
    expect(find.text('Apply to Camera ISP'), findsOneWidget);
  });

  testWidgets('the preview switch still shows the mock-ups', (tester) async {
    await _pump(tester, previews: true);
    expect(find.text('Monitor'), findsOneWidget);
    expect(find.text('Load .cube / .bzlook LUT'), findsOneWidget);
    expect(find.text('Film Sim'), findsOneWidget);
  });

  testWidgets('the Live ISP block reads in French', (tester) async {
    await _pump(tester, lang: 'fr');
    expect(find.text("Couleurs calculées par l'appareil"), findsOneWidget);
    expect(find.text("Appliquer à l'appareil"), findsOneWidget);
    expect(find.text('Chaleur'), findsOneWidget);
    expect(find.text('Apply to Camera ISP'), findsNothing);
  });
}
