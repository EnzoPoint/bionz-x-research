// Settings › Storage: where photos are saved, the folder picker, a folder
// that is no longer available, and the way back to the gallery.
import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/screens/storage_section.dart';
import 'package:bionz_look_lab/services/storage_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _pictures = SaveLocation(
  custom: true,
  path: ['Pictures', 'BIONZ Look Lab'],
);

class _FakeStorage implements StorageBridge {
  _FakeStorage([this.location = SaveLocation.gallery]);

  SaveLocation location;

  /// What the picker gives: a folder, null (closed), or [refuse].
  SaveLocation? picked = _pictures;
  bool refuse = false;
  bool opens = true;
  final calls = <String>[];

  @override
  Future<SaveLocation> getSaveLocation() async {
    calls.add('get');
    return location;
  }

  @override
  Future<SaveLocation?> chooseSaveFolder() async {
    calls.add('choose');
    if (refuse) throw const FolderRefused();
    if (picked != null) location = picked!;
    return picked;
  }

  @override
  Future<SaveLocation> useGallery() async {
    calls.add('gallery');
    return location = SaveLocation.gallery;
  }

  @override
  Future<bool> openSaveFolder() async {
    calls.add('open');
    return opens;
  }
}

Future<void> _pump(
  WidgetTester tester,
  StorageBridge bridge, {
  String language = 'en',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLabTheme(),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: ListView(children: [StorageSection(bridge: bridge)]),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _shown(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('saveLocation'))).data!;

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final fr = lookupAppLocalizations(const Locale('fr'));

  group('describeSaveLocation', () {
    test('the gallery and phone folders show as their path', () {
      expect(
        describeSaveLocation(SaveLocation.gallery, en),
        'DCIM › BionzLookLab',
      );
      expect(describeSaveLocation(_pictures, en), 'Pictures › BIONZ Look Lab');
      expect(
        describeSaveLocation(const SaveLocation(custom: true, path: []), fr),
        'Mémoire du téléphone',
      );
    });

    test('an SD card shows its name, or "SD card"', () {
      const sd = SaveLocation(
        custom: true,
        volume: SaveVolume.removable,
        path: ['DCIM'],
      );
      expect(describeSaveLocation(sd, en), 'SD card › DCIM');
      expect(describeSaveLocation(sd, fr), 'Carte SD › DCIM');
      expect(
        describeSaveLocation(
          const SaveLocation(
            custom: true,
            volume: SaveVolume.removable,
            volumeName: 'SanDisk SD card',
            path: ['Sony'],
          ),
          en,
        ),
        'SanDisk SD card › Sony',
      );
    });

    test('another app storage shows the app and the folder name', () {
      expect(
        describeSaveLocation(
          const SaveLocation(
            custom: true,
            volume: SaveVolume.other,
            volumeName: 'Drive',
            path: ['Photos'],
          ),
          en,
        ),
        'Drive › Photos',
      );
      expect(
        describeSaveLocation(
          const SaveLocation(custom: true, volume: SaveVolume.other, path: []),
          en,
        ),
        'Chosen folder',
      );
    });
  });

  test('SaveLocation reads the native map', () {
    final l = SaveLocation.fromMap({
      'custom': true,
      'volume': 'removable',
      'volumeName': 'SD card',
      'path': ['DCIM', 'Sony'],
      'available': false,
    });
    expect(l.custom, isTrue);
    expect(l.volume, SaveVolume.removable);
    expect(l.volumeName, 'SD card');
    expect(l.path, ['DCIM', 'Sony']);
    expect(l.available, isFalse);
    final gallery = SaveLocation.fromMap(const {});
    expect(gallery.custom, isFalse);
    expect(gallery.path, SaveLocation.galleryPath);
    expect(gallery.available, isTrue);
  });

  group('PlatformStorageBridge', () {
    const channel = MethodChannel('com.bionz.looklab/sync');
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads the location and the picker answer', () async {
      final asked = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call.method);
        switch (call.method) {
          case 'getSaveLocation':
          case 'chooseSaveFolder':
            return {
              'custom': true,
              'volume': 'phone',
              'path': ['Pictures'],
              'available': true,
            };
          case 'useGalleryForPhotos':
            return {
              'custom': false,
              'volume': 'phone',
              'path': ['DCIM', 'BionzLookLab'],
              'available': true,
            };
          case 'openSaveFolder':
            return false;
        }
        return null;
      });
      const bridge = PlatformStorageBridge();
      expect((await bridge.getSaveLocation()).path, ['Pictures']);
      expect((await bridge.chooseSaveFolder())!.custom, isTrue);
      expect((await bridge.useGallery()).custom, isFalse);
      expect(await bridge.openSaveFolder(), isFalse);
      expect(asked, [
        'getSaveLocation',
        'chooseSaveFolder',
        'useGalleryForPhotos',
        'openSaveFolder',
      ]);
    });

    test('a closed picker gives null, a refused folder throws', () async {
      var refuse = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (refuse) throw PlatformException(code: 'FOLDER_REFUSED');
        return null;
      });
      const bridge = PlatformStorageBridge();
      expect(await bridge.chooseSaveFolder(), isNull);
      refuse = true;
      expect(bridge.chooseSaveFolder(), throwsA(isA<FolderRefused>()));
    });

    test('without the Android side, photos go to the gallery', () async {
      const bridge = PlatformStorageBridge();
      final location = await bridge.getSaveLocation();
      expect(location.custom, isFalse);
      expect(await bridge.chooseSaveFolder(), isNull);
      expect(await bridge.openSaveFolder(), isFalse);
    });
  });

  testWidgets('by default photos go to the gallery', (tester) async {
    await _pump(tester, _FakeStorage());

    expect(_shown(tester), 'DCIM › BionzLookLab');
    expect(find.text('Photos are saved in'), findsOneWidget);
    expect(find.text(en.storageGalleryDetail), findsOneWidget);
    expect(find.text('Choose a folder'), findsOneWidget);
    expect(find.text('Open in Files'), findsOneWidget);
    expect(find.text('Use the gallery again'), findsNothing);
    expect(find.textContaining('Folder not available'), findsNothing);
  });

  testWidgets('French: the gallery by default', (tester) async {
    await _pump(tester, _FakeStorage(), language: 'fr');

    expect(find.text('Vos photos sont enregistrées dans'), findsOneWidget);
    expect(_shown(tester), 'DCIM › BionzLookLab');
    expect(find.text(fr.storageGalleryDetail), findsOneWidget);
  });

  testWidgets('a picked folder is shown and confirmed', (tester) async {
    final storage = _FakeStorage();
    await _pump(tester, storage);

    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();

    expect(storage.calls, contains('choose'));
    expect(_shown(tester), 'Pictures › BIONZ Look Lab');
    expect(
      find.text('Photos will be saved in Pictures › BIONZ Look Lab.'),
      findsOneWidget,
    );
    expect(
      find.text(en.storageFolderDetail('DCIM › BionzLookLab')),
      findsOneWidget,
    );
    expect(find.text('Use the gallery again'), findsOneWidget);
  });

  testWidgets('closing the picker changes nothing', (tester) async {
    final storage = _FakeStorage()..picked = null;
    await _pump(tester, storage);

    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();

    expect(_shown(tester), 'DCIM › BionzLookLab');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a folder the phone refuses is explained', (tester) async {
    final storage = _FakeStorage()..refuse = true;
    await _pump(tester, storage);

    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();

    expect(_shown(tester), 'DCIM › BionzLookLab');
    expect(
      find.text('This folder cannot be used. Choose another one.'),
      findsOneWidget,
    );
  });

  testWidgets('an unavailable folder says where photos go', (tester) async {
    await _pump(
      tester,
      _FakeStorage(
        const SaveLocation(
          custom: true,
          volume: SaveVolume.removable,
          path: ['DCIM'],
          available: false,
        ),
      ),
    );

    expect(_shown(tester), 'SD card › DCIM');
    expect(find.text('Photos are saved in'), findsNothing);
    expect(find.text('Chosen folder'), findsOneWidget);
    expect(
      find.text(
        'Folder not available, photos go to DCIM › BionzLookLab. '
        'Choose it again, or another folder.',
      ),
      findsOneWidget,
    );
    // Both ways out are offered.
    expect(find.text('Choose a folder'), findsOneWidget);
    expect(find.text('Use the gallery again'), findsOneWidget);
  });

  testWidgets('the gallery can be chosen again', (tester) async {
    final storage = _FakeStorage(_pictures);
    await _pump(tester, storage);
    expect(_shown(tester), 'Pictures › BIONZ Look Lab');

    await tester.tap(find.text('Use the gallery again'));
    await tester.pumpAndSettle();

    expect(storage.calls, contains('gallery'));
    expect(_shown(tester), 'DCIM › BionzLookLab');
    expect(
      find.text('Photos will be saved in DCIM › BionzLookLab.'),
      findsOneWidget,
    );
    expect(find.text('Use the gallery again'), findsNothing);
  });

  testWidgets('Open in Files says when no app can', (tester) async {
    final storage = _FakeStorage();
    await _pump(tester, storage);

    await tester.tap(find.text('Open in Files'));
    await tester.pumpAndSettle();
    expect(storage.calls.where((c) => c == 'open'), hasLength(1));
    expect(find.byType(SnackBar), findsNothing);

    storage.opens = false;
    await tester.tap(find.text('Open in Files'));
    await tester.pumpAndSettle();
    expect(find.text('No app can open this folder.'), findsOneWidget);
  });

  testWidgets('the folder is read again when the app comes back', (
    tester,
  ) async {
    final storage = _FakeStorage(_pictures);
    await _pump(tester, storage);
    expect(find.textContaining('Folder not available'), findsNothing);

    // The SD card was taken out while the app was in the background.
    storage.location = const SaveLocation(
      custom: true,
      path: ['Pictures', 'BIONZ Look Lab'],
      available: false,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.textContaining('Folder not available'), findsOneWidget);
  });

  testWidgets('French: « vous » and the same places', (tester) async {
    await _pump(
      tester,
      _FakeStorage(
        const SaveLocation(
          custom: true,
          path: ['Pictures', 'BIONZ Look Lab'],
          available: false,
        ),
      ),
      language: 'fr',
    );

    expect(find.text('Dossier choisi'), findsOneWidget);
    expect(find.text('Choisir un dossier'), findsOneWidget);
    expect(find.text('Ouvrir dans Fichiers'), findsOneWidget);
    expect(find.text('Revenir à la galerie'), findsOneWidget);
    expect(
      find.text(
        'Dossier indisponible, les photos vont dans DCIM › BionzLookLab. '
        'Choisissez-le de nouveau, ou un autre dossier.',
      ),
      findsOneWidget,
    );
  });
}
