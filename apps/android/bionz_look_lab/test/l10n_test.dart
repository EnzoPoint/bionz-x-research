import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

class _BrokenStore implements LanguageStore {
  @override
  Future<String?> load() async => throw const FormatException('bad prefs');

  @override
  Future<void> save(String? code) async {}
}

/// Every language file must carry every key of the English template, so a
/// screen never falls back to English in the middle of a translated UI.
void main() {
  test('every ARB file has all the keys of app_en.arb', () {
    Set<String> keysOf(File f) => (json.decode(f.readAsStringSync()) as Map)
        .keys
        .cast<String>()
        .where((k) => !k.startsWith('@'))
        .toSet();

    final dir = Directory('lib/l10n');
    final template = keysOf(File('lib/l10n/app_en.arb'));
    final others = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb') && !f.path.endsWith('app_en.arb'))
        .toList();
    expect(others, isNotEmpty);
    for (final f in others) {
      final keys = keysOf(f);
      expect(
        template.difference(keys),
        isEmpty,
        reason: '${f.path} is missing keys',
      );
      expect(
        keys.difference(template),
        isEmpty,
        reason: '${f.path} has keys the template does not know',
      );
    }
  });

  final en = lookupAppLocalizations(const Locale('en'));
  final fr = lookupAppLocalizations(const Locale('fr'));

  test('native sync states read as words, never as retry timings', () {
    expect(fr.connectionState('Connected'), 'Connecté');
    expect(fr.connectionState('Connecting'), 'Connexion');
    expect(fr.connectionState('Stopped'), 'Arrêtée');
    // Retry timings and unknown states never reach the screen.
    expect(
      fr.connectionState('Waiting (2000 ms)'),
      'Recherche de votre appareil…',
    );
    expect(en.connectionState('Waiting (10000 ms)'), 'Looking for your camera…');
    expect(fr.connectionState('Searching'), 'Recherche de votre appareil…');
    expect(fr.headlineLead('Connecting'), 'Connexion à ');
    expect(fr.headlineLead('Waiting (4000 ms)'), 'Recherche de votre ');
    expect(fr.powerState('STANDBY'), 'en veille');
    expect(fr.powerState('UNKNOWN(7)'), 'UNKNOWN(7)');
  });

  test('French counts 0 and 1 as singular', () {
    expect(fr.photoCount(0), '0 photo');
    expect(fr.photoCount(1), '1 photo');
    expect(fr.photoCount(2), '2 photos');
    expect(en.photoCount(0), '0 photos');
    expect(en.photoCount(1), '1 photo');
  });

  test(
    'a saved language is used only when it can be read and is known',
    () async {
      expect(await loadSavedLanguage(MemoryLanguageStore('fr')), 'fr');
      expect(await loadSavedLanguage(MemoryLanguageStore('xx')), isNull);
      expect(await loadSavedLanguage(MemoryLanguageStore()), isNull);
      expect(await loadSavedLanguage(_BrokenStore()), isNull);
    },
  );

  test('the language is saved through the app channel', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.bionz.looklab/sync');
    String? saved;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'setAppLanguage':
              saved = (call.arguments as Map)['code'] as String?;
              return null;
            case 'getAppLanguage':
              return saved;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final store = ChannelLanguageStore();
    await store.save('fr');
    expect(await store.load(), 'fr');
    await store.save(null);
    expect(await store.load(), isNull);
  });
}
