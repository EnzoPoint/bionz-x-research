// Golden of Settings › Storage in its three states, on the phone: the
// gallery (default), a chosen folder, and a chosen folder that is not
// available. Same fonts and platform rule as screens_golden_test.dart.
//
// Regenerate:  flutter test --update-goldens test/storage_section_golden_test.dart
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/screens/storage_section.dart';
import 'package:bionz_look_lab/services/storage_bridge.dart';
import 'package:bionz_look_lab/ui/lab_widgets.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:bionz_look_lab/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/local_images_guard.dart';

final _skip = !Platform.isMacOS;

class _FixedStorage implements StorageBridge {
  const _FixedStorage(this.location);

  final SaveLocation location;

  @override
  Future<SaveLocation> getSaveLocation() async => location;

  @override
  Future<SaveLocation?> chooseSaveFolder() async => null;

  @override
  Future<SaveLocation> useGallery() async => location;

  @override
  Future<bool> openSaveFolder() async => true;
}

const _states = <(String, SaveLocation)>[
  ('Gallery (default)', SaveLocation.gallery),
  (
    'Chosen folder',
    SaveLocation(custom: true, path: ['Pictures', 'BIONZ Look Lab']),
  ),
  (
    'Folder not available',
    SaveLocation(
      custom: true,
      volume: SaveVolume.removable,
      path: ['DCIM', 'Sony'],
      available: false,
    ),
  ),
];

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

Future<void> _pumpStates(WidgetTester tester, String language) async {
  // Phone width; tall enough for the three states in French.
  tester.view.physicalSize = const Size(393, 1000) * 2.0;
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildLabTheme(),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(Space.gutter),
          children: [
            for (final (name, location) in _states) ...[
              Padding(
                padding: const EdgeInsets.only(
                  left: Space.xxs,
                  bottom: Space.xs,
                ),
                child: Eyebrow(name),
              ),
              StorageSection(bridge: _FixedStorage(location)),
              const SizedBox(height: Space.lg),
            ],
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  if (!committedGoldensMayRun()) return;
  setUpAll(_loadFonts);

  testWidgets('phone storage_section', skip: _skip, (tester) async {
    await _pumpStates(tester, 'en');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/phone/storage_section.png'),
    );
  });

  testWidgets('phone fr_storage_section', skip: _skip, (tester) async {
    await _pumpStates(tester, 'fr');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/phone/fr_storage_section.png'),
    );
  });
}
