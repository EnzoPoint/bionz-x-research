import 'dart:async';
import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/models/phone_mods.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/ui/mods_labels.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _phone = Size(393, 852);
const _unfolded = Size(932, 704);

/// The Mods tab on its own, on a phone unless [size] says otherwise.
Future<ModsController> _pumpMods(
  WidgetTester tester, {
  ModsBridge? bridge,
  String language = 'en',
  Size size = _phone,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ModsController(bridge ?? FakeModsBridge.noCamera());
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLabTheme(),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: ModsTab(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder _key(String k) => find.byKey(ValueKey(k));

Finder _in(String key, Finder matching) =>
    find.descendant(of: _key(key), matching: matching);

String _barNote(WidgetTester tester) =>
    tester.widget<Text>(_key('modsBarNote')).data!;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(_key(key)).onPressed != null;

/// The committed catalog, as tool/gen_mods_catalog.py wrote it.
ModsCatalog _catalog() =>
    ModsCatalog.fromJson(File(ModsCatalog.assetPath).readAsStringSync());

/// A check that never answers: the card stays on "Checking the camera…".
class _SlowCamera extends ModsBridge {
  final answer = Completer<ModsCameraStatus>();

  @override
  Future<ModsCameraStatus> peek() async =>
      (await FakeModsBridge.plugged().peek());

  @override
  Future<ModsCameraStatus> scanCamera() => answer.future;
}

void main() {
  group('One screen: the camera card, the mods, a bar at the bottom', () {
    testWidgets('no sub-tabs; Help opens the guides', (tester) async {
      await _pumpMods(tester);
      for (final gone in ['Guides', 'Setup', 'Mods & Tweaks']) {
        expect(find.text(gone), findsNothing);
      }
      expect(
        find.text('Add features to your camera, from your phone'),
        findsOneWidget,
      );
      expect(_key('modsCameraCard'), findsOneWidget);
      expect(find.text('Choose your mods'), findsOneWidget);
      expect(_key('installMods'), findsOneWidget);
      await _tap(tester, _key('modsHelp'));
      expect(find.text('Safe by default'), findsOneWidget);
      for (final g in [
        'How mods work',
        'Connect your camera',
        'Camera not found?',
        'Switch mods on and off',
        'Undo and restore',
      ]) {
        expect(find.text(g), findsOneWidget, reason: g);
      }
      await _tap(tester, find.text('Undo and restore'));
      expect(find.text('Help'), findsOneWidget, reason: 'the eyebrow');
      expect(
        find.textContaining('“Restore camera to stock” undoes all'),
        findsOneWidget,
      );
      // Read-only: nothing to tick or press on a guide.
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('unfolded: the card and the help on the left, the mods right', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready(), size: _unfolded);
      final card = tester.getCenter(_key('modsCameraCard'));
      final list = tester.getCenter(find.text('Choose your mods'));
      expect(card.dx, lessThan(list.dx));
      await tester.dragUntilVisible(
        find.text('Safe by default'),
        _key('modsCameraCard'),
        const Offset(0, -200),
      );
      expect(find.text('Safe by default'), findsOneWidget);
      expect(find.text('How mods work'), findsOneWidget);
      expect(_key('modsHelp'), findsNothing, reason: 'the help is in sight');
      expect(_key('installMods'), findsOneWidget);
    });
  });

  group('The camera card, state by state', () {
    testWidgets('3.1 nothing plugged in: the card warning in full, the steps', (
      tester,
    ) async {
      await _pumpMods(tester);
      expect(find.text('Plug in your camera'), findsOneWidget);
      expect(
        find.text('The phone finds it by itself as soon as it is plugged in.'),
        findsOneWidget,
      );
      expect(_key('usbSafetyNotice'), findsOneWidget);
      expect(find.text('Before you plug in the camera'), findsOneWidget);
      expect(
        find.textContaining('Never accept: it would erase your photos.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'On the camera: MENU → Setup → USB Connection → Mass Storage.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('→ Auto'), findsNothing);
      // The other cable notes moved to "Camera not found?".
      expect(find.textContaining('USB controlled by'), findsNothing);
      await _tap(tester, find.text('Camera not found? ›'));
      expect(
        find.textContaining('“USB controlled by” must be “This device”'),
        findsOneWidget,
      );
      expect(
        find.textContaining("Don't unplug while the phone checks"),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      // The touch mod is ticked already: the install waits for a check.
      expect(find.text('Install 1 mod'), findsOneWidget);
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(_barNote(tester), 'Check the camera first.');
    });

    testWidgets('3.2 plugged in: a one-line reminder, Check the camera', (
      tester,
    ) async {
      final bridge = FakeModsBridge.plugged();
      await _pumpMods(tester, bridge: bridge);
      expect(find.text('Camera plugged in'), findsOneWidget);
      expect(
        find.text(
          'Tap Check the camera. The phone only reads it: nothing is written.',
        ),
        findsOneWidget,
      );
      expect(_key('usbSafetyReminder'), findsOneWidget);
      expect(_key('usbSafetyNotice'), findsNothing);
      expect(
        find.text('If Android asks for USB access, choose OK.'),
        findsOneWidget,
      );
      expect(find.text('Check the camera'), findsOneWidget);
      expect(_barNote(tester), 'Read only: nothing is written.');
      final before = bridge.scans;
      await _tap(tester, _key('modsCheckCamera'));
      expect(bridge.scans, before + 1);
    });

    testWidgets('3.3 checking: do not unplug, the button waits', (
      tester,
    ) async {
      final camera = _SlowCamera();
      final c = await _pumpMods(tester, bridge: camera);
      unawaited(c.scan());
      await tester.pump();
      expect(find.text('Checking the camera…'), findsOneWidget);
      expect(
        find.text("Checking the camera. Don't unplug it."),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(_enabled(tester, 'modsCheckCamera'), isFalse);
      camera.answer.complete(await FakeModsBridge.ready().scanCamera());
      await tester.pumpAndSettle();
      expect(find.text('ILCE-6400 is ready'), findsOneWidget);
    });

    testWidgets('3.4 the card opened by Android: refused, said in full', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.cardMounted());
      expect(find.text("Eject the camera's card first"), findsOneWidget);
      expect(
        find.textContaining(
          "Android has opened the camera's card, so the phone left the "
          'camera alone.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('it would format the card'), findsOneWidget);
      expect(_key('usbSafetyReminder'), findsNothing);
      expect(_key('modsCheckCamera'), findsOneWidget);
    });

    testWidgets('3.4 other stops: a short title and what to do', (
      tester,
    ) async {
      await _pumpMods(
        tester,
        bridge: FakeModsBridge(
          const ModsCameraStatus(
            state: ModsCameraState.attached,
            usb: CameraScan(
              stage: 'permission_denied',
              usbVendorId: 0x054C,
              usbProductId: 0x0CA8,
            ),
          ),
        ),
      );
      expect(find.text('Camera plugged in'), findsOneWidget);
      expect(
        find.text(
          'USB access was refused. Unplug the camera, plug it back in, and '
          'choose OK when Android asks.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('3.5 the one-time setup first, from a computer', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.withoutDebugger());
      expect(find.text('ILCE-6400 needs a one-time setup'), findsOneWidget);
      expect(
        find.textContaining('follow “Guided Setup” up to'),
        findsOneWidget,
      );
      expect(_key('modsComputerStep'), findsOneWidget);
      expect(
        find.textContaining(
          '“Restore camera to stock” on the computer '
          'removes it again.',
        ),
        findsOneWidget,
      );
      expect(_key('usbSafetyReminder'), findsOneWidget);
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(
        _barNote(tester),
        "Can't install now: this camera first needs the one-time setup, done "
        'from a computer with the Mod Manager.',
      );
    });

    testWidgets('3.6 ready: what is on the camera, check again', (
      tester,
    ) async {
      final bridge = FakeModsBridge.ready();
      await _pumpMods(tester, bridge: bridge);
      expect(find.text('ILCE-6400 is ready'), findsOneWidget);
      expect(
        find.text('Switch mods on or off on the camera: MENU → Mods.'),
        findsOneWidget,
      );
      expect(find.text('On the camera now: Touch menus'), findsOneWidget);
      expect(_key('usbSafetyReminder'), findsOneWidget);
      expect(find.text('Install 1 mod'), findsOneWidget);
      expect(_enabled(tester, 'installMods'), isTrue);
      expect(_barNote(tester), 'Ready. Nothing is written before you confirm.');
      final before = bridge.scans;
      await _tap(tester, _key('modsCheckAgain'));
      expect(bridge.scans, before + 1);
      // Nothing ticked: nothing to install.
      await _tap(tester, _key('phoneMod-menu_touch_full'));
      expect(find.text('Install'), findsOneWidget);
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(
        _barNote(tester),
        'Tick at least one mod. To remove them all, just turn the camera off.',
      );
    });

    testWidgets('3.6 the loader not running yet: choose your mods', (
      tester,
    ) async {
      final ready = await FakeModsBridge.ready().scanCamera();
      await _pumpMods(
        tester,
        bridge: FakeModsBridge(
          ModsCameraStatus(
            state: ModsCameraState.ready,
            model: 'ILCE-6400',
            firmware: '2.00',
            loader: ModLoaderState.staged,
            usb: ready.usb,
          ),
        ),
      );
      expect(find.text('ILCE-6400 is ready: choose your mods'), findsOneWidget);
      expect(find.text('No mods on the camera yet.'), findsOneWidget);
    });

    testWidgets('blocked, unsupported, and a USB port the phone cannot use', (
      tester,
    ) async {
      final bridge = FakeModsBridge(
        const ModsCameraStatus(
          state: ModsCameraState.blocked,
          model: 'ILCE-6400',
          firmware: '1.00',
        ),
      );
      final c = await _pumpMods(tester, bridge: bridge);
      expect(
        find.text("Mods can't be installed on this ILCE-6400"),
        findsOneWidget,
      );
      expect(
        find.text(
          "This camera and firmware can't take the one-time setup. Nothing "
          'was changed.',
        ),
        findsOneWidget,
      );
      bridge.status = const ModsCameraStatus(
        state: ModsCameraState.unsupported,
        model: 'ILCE-7M3',
      );
      await c.scan();
      await tester.pumpAndSettle();
      expect(find.text('ILCE-7M3 is not supported yet'), findsOneWidget);
      expect(find.textContaining('“Export Onboarding Bundle”'), findsOneWidget);
      bridge.status = ModsCameraStatus.unavailable;
      await c.scan();
      await tester.pumpAndSettle();
      expect(find.text('The phone could not use its USB port'), findsOneWidget);
      expect(find.textContaining('coming next'), findsNothing);
    });

    testWidgets('Technical details: what the phone read, folded', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      expect(find.text('Internal build'), findsNothing, reason: 'folded');
      await _tap(tester, _key('modsTechDetails'));
      expect(
        find.text(
          'To ask for help or report a bug: what the phone read, and its log.',
        ),
        findsOneWidget,
      );
      for (final (label, value) in [
        ('Camera', 'Connected'),
        ('Model', 'ILCE-6400'),
        ('Firmware', '2.00'),
        ('Internal build', '8.2.5.7'),
        ('USB helper (debugger)', 'Installed\nAnswers: usbcmd 2'),
        ('Mod loader', 'Running'),
        ('Camera program (im.elf)', 'Running, process 152'),
        ('Menu hooks', 'v2'),
        ('Mods on the camera', 'MenuTouchFull.mod'),
        ('On for', '312 s'),
        ('USB', '054c:0ca8'),
        (
          "Phone's mod files",
          'ILCE-6400 · firmware 2.00 · internal build 8.2.5.7',
        ),
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
        expect(find.text(value), findsWidgets, reason: label);
      }
      expect(
        find.text('Read only: nothing was written to the camera.'),
        findsOneWidget,
      );
      expect(find.text('One-time setup, on a computer'), findsOneWidget);
      expect(find.text('Already done on this camera.'), findsOneWidget);
      expect(find.text('Full log'), findsOneWidget);
      // Settings has no "Mods (lab)" any more: its log is here.
      expect(find.text('Raw log'), findsNothing);
    });
  });

  group('The mods', () {
    testWidgets('plain title first, the Mod Manager name small, test level', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      expect(
        _in('mod-menu_touch_full', find.text('Touch menus')),
        findsOneWidget,
      );
      expect(
        _in('mod-menu_touch_full', find.text('Menu Touch Full (MTF2)')),
        findsOneWidget,
      );
      expect(
        _in('mod-menu_touch_full', find.text('Recommended')),
        findsOneWidget,
      );
      expect(
        _in('mod-menu_touch_full', find.text('Tested on a camera')),
        findsOneWidget,
      );
      expect(
        _in(
          'mod-open_gate_sensor',
          find.text('Experimental · Only tested in simulation'),
        ),
        findsOneWidget,
      );
      expect(
        _in(
          'mod-open_gate_sensor',
          find.text(
            'Only tested in simulation so far. Try this step before the full '
            'version. Only one Open Gate mod at a time.',
          ),
        ),
        findsOneWidget,
      );
      // No more preamble, compatibility line, or green "phone or computer".
      for (final gone in [
        'Works with',
        'Install from the phone or the computer',
        'Mods that run in memory',
        'Memory only',
      ]) {
        expect(find.textContaining(gone), findsNothing, reason: gone);
      }
      expect(find.text('Until power-off'), findsOneWidget);
      // The rest, folded under one line.
      expect(
        find.text('3 more mods, not available from this phone'),
        findsOneWidget,
      );
      expect(_key('mod-arrivederci'), findsNothing);
      await _tap(
        tester,
        find.text('3 more mods, not available from this phone'),
      );
      expect(
        _in('mod-arrivederci', find.text('Computer only, for now')),
        findsOneWidget,
      );
      expect(
        _in(
          'mod-rear_lcd_60fps',
          find.text('Not available for your camera yet'),
        ),
        findsOneWidget,
      );
      expect(_key('phoneMod-arrivederci'), findsNothing);
    });

    testWidgets("a mod's sheet: what it does, what to know, where, how long", (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      await _tap(tester, find.text('Open Gate video, step 1'));
      final sheet = _key('modSheet-open_gate_sensor');
      Finder inSheet(Finder f) => find.descendant(of: sheet, matching: f);
      for (final heading in [
        'What it does',
        'Good to know',
        'How well it is tested',
        'Where to install it',
      ]) {
        expect(inSheet(find.text(heading)), findsOneWidget, reason: heading);
      }
      expect(
        inSheet(find.text('Asks you to confirm before it is installed.')),
        findsOneWidget,
      );
      expect(
        inSheet(find.text('Can be installed from this phone')),
        findsOneWidget,
      );
      expect(
        inSheet(
          find.textContaining(
            'When you turn the camera off, the mod is '
            'erased',
          ),
        ),
        findsOneWidget,
      );
      expect(
        inSheet(find.textContaining('To remove it sooner')),
        findsOneWidget,
      );
      // The computer's exact texts, folded.
      expect(inSheet(find.textContaining('Emulator-verified')), findsNothing);
      await _tap(tester, inSheet(_key('modMacFold')));
      expect(inSheet(find.textContaining('Emulator-verified')), findsWidgets);
      expect(inSheet(find.text('OpenGateSensor.mod')), findsOneWidget);
      expect(
        inSheet(
          find.text(
            'For ILCE-6400, firmware 2.00. Up to 12 mods on at '
            'once.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        inSheet(
          find.text(
            '8.2.5.7 port, emulator only, repository '
            'f958fd4e',
          ),
        ),
        findsOneWidget,
      );
      // Tick it from the sheet.
      await _tap(tester, _key('modSheetTick'));
      expect(find.text('Install 2 mods'), findsOneWidget);
    });

    testWidgets('your own .mod files: folded, advanced, for your camera', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      expect(find.text('Your own .mod files (advanced)'), findsOneWidget);
      expect(_key('addCustomMod'), findsNothing, reason: 'folded');
      await _tap(tester, _key('ownModsFold'));
      expect(
        find.text(
          "A .mod file doesn't say which camera it was made for: only add "
          'files made for your ILCE-6400, firmware 2.00 (internal build '
          '8.2.5.7).',
        ),
        findsOneWidget,
      );
      expect(find.text('Add a .mod file'), findsOneWidget);
      expect(find.textContaining('8.2.6.0'), findsNothing);
    });

    testWidgets('permanent changes: on a computer, undo always in sight', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      expect(find.text('Permanent changes'), findsOneWidget);
      expect(find.text('Stays after power-off'), findsOneWidget);
      expect(find.text('No 30-minute video limit'), findsOneWidget);
      expect(find.text('Unlimited Video Recording'), findsOneWidget);
      expect(find.text('On a computer'), findsNWidgets(4));
      expect(_key('tweaksUndo'), findsOneWidget);
      expect(find.textContaining('“Undo last install”'), findsOneWidget);
      // The steps are folded, the shortcut first.
      expect(find.textContaining('The easiest way'), findsNothing);
      await _tap(tester, _key('tweaksHowTo'));
      final shortcut = tester.getTopLeft(
        find.textContaining('The easiest way'),
      );
      final step1 = tester.getTopLeft(
        find.textContaining(
          'Plug the camera into '
          'the computer',
        ),
      );
      expect(shortcut.dy, lessThan(step1.dy));
      expect(find.text('Why not from the phone'), findsOneWidget);
      // A change's sheet.
      await _tap(tester, find.text('Longer 4K recording'));
      expect(
        find.text('Only changes something on bodies that have this limit.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Can be undone from the computer: Restore camera to '
          'stock.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the ILCE-6400A: its catalog, developer tests folded apart', (
      tester,
    ) async {
      await _pumpMods(
        tester,
        bridge: FakeModsBridge(
          const ModsCameraStatus(
            state: ModsCameraState.found,
            model: 'ILCE-6400A',
          ),
        ),
      );
      expect(find.text('Developer tests'), findsOneWidget);
      // Nothing installable here: the others are open, with why.
      expect(
        find.text('6 more mods, not available from this phone'),
        findsOneWidget,
      );
      expect(
        _in('mod-menu_touch_full', find.text('Touch menus')),
        findsOneWidget,
      );
      await _tap(tester, find.text('Developer tests'));
      expect(find.text('RAW over 8 bits test (diagnostic)'), findsOneWidget);
      expect(find.text('USB streaming test (simulation only)'), findsOneWidget);
      await _tap(tester, find.text('Touch menus'));
      expect(
        find.text(
          "Install it from a computer for now: the phone can't install mods "
          'on the ILCE-6400A yet.',
        ),
        findsOneWidget,
      );
      // QEMU/Unicorn in the catalog's compatibility: simulation only.
      expect(find.text('Only tested in simulation'), findsWidgets);
    });

    testWidgets('French, with « vous », the computer texts translated', (
      tester,
    ) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready(), language: 'fr');
      expect(find.text('ILCE-6400 est prêt'), findsOneWidget);
      expect(find.text('Choisissez vos mods'), findsOneWidget);
      expect(find.text("Jusqu'à l'extinction"), findsOneWidget);
      expect(find.text('Menus tactiles'), findsOneWidget);
      expect(find.text('Testé sur un appareil'), findsOneWidget);
      expect(find.text('Installer 1 mod'), findsOneWidget);
      expect(
        find.text("Prêt. Rien n'est écrit avant votre confirmation."),
        findsOneWidget,
      );
      expect(find.text('Changements permanents'), findsOneWidget);
      expect(find.textContaining('mémoire seule'), findsNothing);
      expect(find.textContaining('Mémoire seule'), findsNothing);
      await _tap(tester, find.text('Vidéo Open Gate, étape 1'));
      await _tap(tester, _key('modMacFold'));
      expect(find.text('Texte original (anglais)'), findsOneWidget);
      await _tap(tester, _key('modEnglishFold'));
      expect(find.textContaining('Emulator-verified (Unicorn'), findsWidgets);
    });
  });

  group('Words', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final fr = lookupAppLocalizations(const Locale('fr'));

    test(
      'every mod and change of both bodies has its plain words, EN and FR',
      () {
        for (final t in _catalog().targets) {
          for (final l in [en, fr]) {
            for (final m in t.mods) {
              expect(l.modTitle(m.id), isNotNull, reason: '${t.model} ${m.id}');
              expect(l.modPlain(m.id), isNotNull, reason: '${t.model} ${m.id}');
              if (m.warning != null) {
                expect(
                  l.modShortWarning(m),
                  isNot(m.warning),
                  reason: '${t.model} ${m.id}: plain, not the computer text',
                );
              }
            }
            for (final w in t.tweaks) {
              expect(l.tweakTitle(w.id), isNotNull, reason: w.id);
              expect(l.tweakPlain(w.id), isNotNull, reason: w.id);
            }
          }
        }
      },
    );

    test(
      '"Only tested in simulation" only when the catalog or the file says',
      () {
        final t = _catalog().forModel('ILCE-6400')!;
        CatalogMod mod(String id) => t.mods.firstWhere((m) => m.id == id);
        const ui = ModManagerUi();
        expect(en.modTestLevels(mod('menu_touch_full'), ui), [
          'Tested on a camera',
        ]);
        // Rear LCD 60fps: "Unicorn Verified" is its only proof.
        expect(en.modTestLevels(mod('rear_lcd_60fps'), ui), [
          'Only tested in simulation',
        ]);
        expect(en.modTestLevels(mod('open_gate_32'), ui), [
          'Experimental',
          'Only tested in simulation',
        ]);
        // Arrivederci: usable, no emulator word anywhere.
        expect(en.modTestLevels(mod('arrivederci'), ui), [
          'Works, less tested',
        ]);
        // The phone's own file says "emulator only".
        const pin = PhoneModPin(
          id: 'x',
          filename: 'x.mod',
          available: true,
          version: '8.2.5.7 port, emulator only, repository f958fd4e',
        );
        expect(testedInSimulationOnly(mod('arrivederci'), pin: pin), isTrue);
        expect(testedInSimulationOnly(mod('menu_touch_full')), isFalse);
      },
    );

    test('every native code has its own plain sentence, EN and FR', () {
      // The codes ModsErrors.kt sends, read from the source itself.
      final kotlin = File(
        'android/app/src/main/kotlin/com/bionz/looklab/mods/ModsErrors.kt',
      ).readAsStringSync();
      final codes = {
        for (final m in RegExp(
          r'^\s+"([a-z_]+)" to \{',
          multiLine: true,
        ).allMatches(kotlin))
          m[1]!,
        // The app's own.
        'not_ready', 'busy', 'nothing_to_do',
      };
      expect(codes, containsAll(['card_mounted', 'identity', 'not_ram']));
      const facts = ModsErrorFacts(model: 'ILCE-6400', firmware: '2.00');
      for (final l in [en, fr]) {
        for (final code in codes) {
          expect(
            l.modsErrorText(code, facts),
            isNot(l.modsErrGeneric),
            reason: code,
          );
        }
        expect(l.modsErrorText('something new', facts), l.modsErrGeneric);
      }
      expect(
        en.modsErrorText('usb_lost', const ModsErrorFacts(wrote: true)),
        en.modsErrUsbWrote,
      );
      expect(
        en.modsErrorText('usb_lost', const ModsErrorFacts()),
        en.modsErrUsbNothing,
      );
      expect(
        fr.modsErrorText('unplugged', const ModsErrorFacts(wrote: true)),
        contains('ce qui a été copié s\'efface'),
      );
      for (final code in [
        'not_mod',
        'name',
        'reserved',
        'computer_only',
        'read',
        'no_picker',
        'invalid',
      ]) {
        expect(en.modsImportRefusal(code), isNotEmpty, reason: code);
      }
    });

    test('a sentence after a colon starts in lower case, a model stays', () {
      expect(afterColon('Cet appareil a besoin'), 'cet appareil a besoin');
      expect(afterColon('ILCE-6400 is ready'), 'ILCE-6400 is ready');
    });

    test('no "memory" left in the Mods words, and the USB guide says Mass '
        'Storage', () {
      for (final l in [en, fr]) {
        for (final text in [
          l.modsBadgeMemory,
          l.modsRuntimeTitle,
          l.modsRuntimeNote,
          l.modsSafeBody,
          l.guideHowBody,
          l.guideSwitchBody,
          l.modsNextReady,
          l.phoneModsRemoveTitle(1),
        ]) {
          expect(text.toLowerCase(), isNot(contains('memory only')));
          expect(text.toLowerCase(), isNot(contains('mémoire seule')));
          expect(text, isNot(contains("de l'appareil en mémoire")));
        }
      }
      expect(en.modsNextOffline, contains('Mass Storage'));
      expect(fr.modsNextOffline, contains('Stockage de masse'));
      expect(fr.modsNextOffline, contains('MENU → Réglage →'));
      expect(en.modsNextOffline, isNot(contains('Auto')));
      expect(en.modsNextHelper, isNot(contains('coming next')));
      expect(fr.modsStateUnavailableHint, isNot(contains('bientôt')));
    });
  });
}
