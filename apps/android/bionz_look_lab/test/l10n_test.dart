import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/ui/camera_status.dart';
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

  test('sync states read as words, never as retry timings', () {
    SyncSnapshot running(String state, {String error = '', String file = ''}) =>
        SyncSnapshot(
          serviceRunning: true,
          connectionState: state,
          lastError: error,
          activeFile: file,
          queueLen: 3,
        );
    expect(
      en.cameraState(const SyncSnapshot(connectionState: 'Connected')),
      'Not connected · sync is off',
    );
    // Retry timings, a starting service and network errors: searching.
    for (final s in [
      running('Waiting (10000 ms)'),
      running('Connecting'),
      running('Waiting (2000 ms)', error: 'connect timed out'),
      running('Waiting (4000 ms)', error: 'Camera Wi-Fi network not bound'),
    ]) {
      expect(s.phase, CameraPhase.searching);
      expect(fr.cameraState(s), 'Recherche de votre appareil…');
    }
    // Connected with a stale queue is not "receiving"; a file in flight is.
    expect(running('Connected').phase, CameraPhase.connected);
    expect(
      en.cameraState(running('Connected', file: 'DSC01844.ARW')),
      'Connected · receiving 3 photos',
    );
    expect(fr.powerState('STANDBY'), 'en veille');
    expect(fr.powerState('UNKNOWN(7)'), 'UNKNOWN(7)');
  });

  test('a real failure once the camera is reached is said plainly', () {
    final cases = {
      'write failed: ENOSPC (No space left on device)': (
        SyncTrouble.storageFull,
        'Phone storage is full',
      ),
      'MediaStore insert returned null for DSC00012.ARW': (
        SyncTrouble.saveRefused,
        'Photos cannot be saved on the phone',
      ),
      'CRC-32 mismatch: local=1 server=2': (
        SyncTrouble.damaged,
        'A photo arrived damaged',
      ),
      '/file/12 HTTP 500': (
        SyncTrouble.cameraError,
        'The camera refused a photo',
      ),
      'Something odd': (SyncTrouble.other, 'Photos are not coming through'),
    };
    for (final MapEntry(key: error, value: (trouble, title)) in cases.entries) {
      final s = SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Waiting (1000 ms)',
        lastError: error,
      );
      expect(s.phase, CameraPhase.failing, reason: error);
      expect(s.trouble, trouble, reason: error);
      expect(en.cameraState(s), title, reason: error);
      expect(en.troubleHint(trouble), isNotEmpty);
    }
    // Plain network trouble is not a failure.
    for (final error in [
      'failed to connect to /192.168.122.1 (port 8765) after 4000ms: '
          'isConnected failed: EHOSTUNREACH (No route to host)',
      'Unexpected EOF while reading headers',
      'Short transfer: got 1 of 2 bytes',
      'Camera sync shutting down',
    ]) {
      expect(syncTroubleOf(error), isNull, reason: error);
    }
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
