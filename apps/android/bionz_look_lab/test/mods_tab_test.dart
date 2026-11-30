import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/ui/lab_icons.dart';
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
  bool still = false,
}) async {
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ModsController(bridge ?? FakeModsBridge.noCamera());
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

Future<void> _openSection(WidgetTester tester, String label) async {
  // The test font is wide: the section row may have scrolled.
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Finder _inRow(String key, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey(key)), matching: matching);

/// The committed catalog, as tool/gen_mods_catalog.py wrote it.
ModsCatalog _catalog() =>
    ModsCatalog.fromJson(File(ModsCatalog.assetPath).readAsStringSync());

const _tweakIds = ['recLimit', 'recLimit4k', 'language', 'palNtscSelector'];

void main() {
  testWidgets('Opens on Setup, with Guides and Mods & Tweaks beside it', (
    tester,
  ) async {
    await _pumpMods(tester);
    expect(find.text('Guides'), findsOneWidget);
    expect(find.text('Setup'), findsOneWidget);
    expect(find.text('Mods & Tweaks'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Setup')),
      matchesSemantics(
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        label: 'Setup',
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    expect(find.text('No camera connected'), findsOneWidget);
    for (final fact in [
      'Camera',
      'Model',
      'Firmware',
      'USB debugger',
      'Mod Loader',
    ]) {
      expect(find.text(fact), findsOneWidget);
    }
    // The one-time debugger install is said to be done from a computer.
    expect(find.text('Done once, from a computer'), findsOneWidget);
    expect(find.textContaining('done from a computer'), findsOneWidget);
  });

  testWidgets('Guides list the help pages and open them read-only', (
    tester,
  ) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Guides');
    for (final title in [
      'How mods work',
      'Connect your camera',
      'Camera not found?',
      'Switch mods on and off',
      'Undo and restore',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Safe by default'), findsOneWidget);

    await tester.tap(find.text('Connect your camera'));
    await tester.pumpAndSettle();
    expect(find.text('Guide'), findsOneWidget);
    expect(
      find.text('On the camera: MENU → Setup → USB Connection → Auto.'),
      findsOneWidget,
    );
    // Steps to follow are numbered.
    expect(find.text('4'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Undo and restore'), findsOneWidget);
  });

  testWidgets('Mods & Tweaks: three titled parts, named as on the computer', (
    tester,
  ) async {
    await _pumpMods(tester, bridge: FakeModsBridge.ready());
    await _openSection(tester, 'Mods & Tweaks');
    final parts = [
      'Mods that run in memory',
      'Your own .mod files',
      'Permanent tweaks',
    ];
    for (final p in parts) {
      expect(find.text(p), findsOneWidget);
    }
    // In that order, down the page.
    final ys = [for (final p in parts) tester.getTopLeft(find.text(p)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
    // Each part says what the computer's Mod Manager calls it.
    final ui = _catalog().ui;
    for (final name in [
      '${ui.label('runtime_section')} (${ui.label('runtime_pill')})',
      ui.label('add_custom'),
      '${ui.label('tweaks_section')} (${ui.label('tweaks_pill')})',
    ]) {
      expect(find.text("In the computer's Mod Manager: $name"), findsOneWidget);
    }
    expect(
      find.text(
        "In the computer's Mod Manager: Runtime Camera Mods (RAM-Only)",
      ),
      findsOneWidget,
    );
    expect(
      find.text('For ILCE-6400 · firmware 2.00 · up to 12 on at once'),
      findsOneWidget,
    );

    // The recommended touch mod comes first, with the Mac's status label.
    expect(
      _inRow('mod-menu_touch_full', find.text('Recommended')),
      findsOneWidget,
    );
    expect(
      _inRow('mod-menu_touch_full', find.text('Verified')),
      findsOneWidget,
    );
    expect(
      _inRow('mod-open_gate_sensor', find.text('Experimental')),
      findsOneWidget,
    );

    // One install for every ticked mod, off until a USB read.
    final install = find.byKey(const ValueKey('installMods'));
    await tester.ensureVisible(install);
    expect(tester.widget<FilledButton>(install).onPressed, isNull);
    expect(
      find.text('Needs a camera read first: Setup, then Detect camera.'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(install),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        label: 'Install (1)',
        isFocusable: false,
      ),
    );
  });

  testWidgets('every mod shows the Mod Manager own words', (tester) async {
    await _pumpMods(tester, bridge: FakeModsBridge.ready());
    await _openSection(tester, 'Mods & Tweaks');
    final target = _catalog().forModel('ILCE-6400')!;
    for (final m in target.mods) {
      final row = find.byKey(ValueKey('mod-${m.id}'));
      await tester.ensureVisible(row);
      expect(_inRow('mod-${m.id}', find.text(m.title)), findsOneWidget);
      expect(_inRow('mod-${m.id}', find.text(m.summary)), findsOneWidget);
      expect(
        _inRow('mod-${m.id}', find.text('Works with ${m.targetNote}')),
        findsOneWidget,
      );
      if (m.warning != null) {
        expect(_inRow('mod-${m.id}', find.text(m.warning!)), findsOneWidget);
      }
    }
    for (final w in target.tweaks) {
      await tester.ensureVisible(find.byKey(ValueKey('tweak-${w.id}')));
      expect(_inRow('tweak-${w.id}', find.text(w.title)), findsOneWidget);
      expect(_inRow('tweak-${w.id}', find.text(w.summary)), findsOneWidget);
    }
  });

  testWidgets('own .mod files: a real button with an icon and what it does', (
    tester,
  ) async {
    await _pumpMods(tester, bridge: FakeModsBridge.ready());
    await _openSection(tester, 'Mods & Tweaks');
    final add = find.byKey(const ValueKey('addCustomMod'));
    await tester.ensureVisible(add);
    expect(
      find.descendant(of: add, matching: find.text('Add your own .mod file')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: add,
        matching: find.byWidgetPredicate(
          (w) => w is LabIcon && w.glyph == LabGlyph.filePlus,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.widget<ButtonStyleButton>(add).onPressed, isNotNull);
    expect(
      find.text(
        'Pick a .mod file from your phone; it is checked like on the '
        'computer before anything is sent.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(add),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        label: 'Add your own .mod file',
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
  });

  testWidgets('before a read: the builds with a file, and why not', (
    tester,
  ) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Mods & Tweaks');
    // Firmware 2.00 has two Sony builds: the phone reads the camera's.
    expect(
      find.text(
        'Firmware 2.00 comes as builds 8.2.5.7, 8.2.6.0: the phone reads '
        'which one your camera has when it detects it.',
      ),
      findsOneWidget,
    );
    for (final id in ['open_gate_sensor', 'open_gate_32']) {
      expect(
        _inRow('mod-$id', find.text('Install from the phone or the computer')),
        findsOneWidget,
      );
      expect(
        _inRow(
          'mod-$id',
          find.text(
            "File for build 8.2.5.7, 8.2.6.0: the phone reads your camera's "
            'build before it sends one.',
          ),
        ),
        findsOneWidget,
      );
    }
    // RearLcd60fps exists for 8.2.6.0 only.
    expect(
      _inRow(
        'mod-rear_lcd_60fps',
        find.textContaining('File for build 8.2.6.0:'),
      ),
      findsOneWidget,
    );
    final target = _catalog().forModel('ILCE-6400')!;
    await tester.ensureVisible(find.byKey(const ValueKey('mod-mods_tab_look')));
    expect(
      _inRow(
        'mod-mods_tab_look',
        find.text('Not installable from the phone yet'),
      ),
      findsOneWidget,
    );
    expect(
      _inRow(
        'mod-mods_tab_look',
        find.text(
          'There is no file built for the ILCE-6400, firmware 2.00, yet.',
        ),
      ),
      findsOneWidget,
    );
    // The computer's own words when it has no file: build_catalog()'s reason.
    final reason = target.mods
        .firstWhere((m) => m.id == 'mods_tab_look')
        .unavailableReason!;
    expect(
      _inRow(
        'mod-mods_tab_look',
        find.text('Computer Mod Manager says: $reason', findRichText: true),
      ),
      findsOneWidget,
    );
    // Arrivederci: computer only, said in plain words.
    expect(
      _inRow('mod-arrivederci', find.text('Computer only for now')),
      findsOneWidget,
    );
    expect(
      _inRow(
        'mod-arrivederci',
        find.textContaining('a phone install must be undone by a restart'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Permanent tweaks: never from the phone, the computer steps', (
    tester,
  ) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Mods & Tweaks');
    expect(find.text('Permanent tweaks'), findsOneWidget);
    for (final id in _tweakIds) {
      final row = find.byKey(ValueKey('tweak-$id'));
      await tester.ensureVisible(row);
      expect(_inRow('tweak-$id', find.text('Permanent')), findsOneWidget);
      expect(
        _inRow('tweak-$id', find.text('Computer only: see the steps above')),
        findsOneWidget,
      );
      expect(_inRow('tweak-$id', find.byType(ButtonStyleButton)), findsNothing);
      expect(_inRow('tweak-$id', find.byType(Switch)), findsNothing);
      expect(_inRow('tweak-$id', find.byType(Checkbox)), findsNothing);
    }
    final card = find.byKey(const ValueKey('tweaksHowTo'));
    await tester.ensureVisible(card);
    Finder inCard(Finder f) => find.descendant(of: card, matching: f);
    expect(inCard(find.text('What “permanent” means')), findsOneWidget);
    expect(inCard(find.text('Why not from the phone')), findsOneWidget);
    expect(inCard(find.text('How to do it on the computer')), findsOneWidget);
    final ui = _catalog().ui;
    expect(
      inCard(
        find.text(
          'Computer Mod Manager says: ${ui.permanentMessage}',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    // Every page, section and button named as the Mod Manager's window shows it.
    final steps = tester
        .widgetList<Text>(inCard(find.byType(Text)))
        .map((t) => t.data ?? '')
        .join('\n');
    for (final key in [
      'guided_setup',
      'connect_step',
      'safe_title',
      'advanced_toggle',
      'mods_tab',
      'tweaks_section',
      'install_bar',
      'confirm_title',
      'confirm_check',
      'confirm_button',
      'first_time_setup',
      'preset_recording',
      'wizard_install',
      'preset_recommended',
      'undo_section',
      'undo_last',
      'restore_stock',
    ]) {
      expect(steps, contains('“${ui.label(key)}”'), reason: key);
    }
    expect(steps, contains('Show advanced options'));
    expect(steps, contains('1-Click Install to Camera'));
    expect(steps, contains('Restore camera to stock'));
    // The shortcut names the one tweak Guided Setup's preset sets.
    expect(steps, contains('Shorter, for “Unlimited Video Recording” only'));
    // Four numbered steps.
    for (final n in ['1', '2', '3', '4']) {
      expect(inCard(find.text(n)), findsOneWidget);
    }
  });

  testWidgets('A row opens on the catalog details', (tester) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Mods & Tweaks');
    final row = find.text('Unlimited Video Recording');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('Details from the Mod Manager'), findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Details from the Mod Manager'), findsOneWidget);
    expect(
      find.text('Can be undone from the computer: Restore camera to stock.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Updates Sony backup property 0x003c0373..75 via per-property PMCA '
        'Senser access and saves to flash.',
      ),
      findsOneWidget,
    );
    expect(find.text('In plain words'), findsOneWidget);
    expect(
      find.text('Removes the 29 min 50 s limit on video recording.'),
      findsOneWidget,
    );
  });

  group('The fake bridge statuses read plainly', () {
    testWidgets('the phone today: cannot read the camera yet', (tester) async {
      await _pumpMods(tester, bridge: FakeModsBridge());
      expect(find.text('The phone cannot read the camera yet'), findsOneWidget);
      expect(find.text('Not read yet'), findsOneWidget);
      expect(find.text('Not connected'), findsNothing);
    });

    testWidgets('no camera', (tester) async {
      await _pumpMods(tester, bridge: FakeModsBridge.noCamera());
      expect(find.text('No camera connected'), findsOneWidget);
      expect(find.text('Not connected'), findsOneWidget);
      expect(find.text('Charge the battery to at least half.'), findsOneWidget);
      // Help for a camera that does not show up.
      await tester.ensureVisible(find.text('Camera not found?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camera not found?'));
      await tester.pumpAndSettle();
      expect(
        find.text('Plug it straight in, not through a USB hub.'),
        findsOneWidget,
      );
    });

    testWidgets('a camera without the debugger', (tester) async {
      await _pumpMods(tester, bridge: FakeModsBridge.withoutDebugger());
      expect(find.text('ILCE-6400 connected'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('2.00'), findsOneWidget);
      expect(find.text('Not installed'), findsOneWidget);
      expect(
        find.text(
          'On a computer, open the Mod Manager: Guided Setup, then Install '
          'on my camera.',
        ),
        findsOneWidget,
      );
      expect(find.text('Already done on this camera.'), findsNothing);
    });

    testWidgets('ready', (tester) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      expect(find.text('ILCE-6400 is ready for mods'), findsOneWidget);
      expect(find.text('Installed'), findsOneWidget);
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('Already done on this camera.'), findsOneWidget);
    });

    testWidgets('debugger in place, Mod Loader not running', (tester) async {
      await _pumpMods(
        tester,
        bridge: FakeModsBridge(
          const ModsCameraStatus(
            state: ModsCameraState.ready,
            model: 'ILCE-6400',
            firmware: '2.00',
            loader: ModLoaderState.staged,
          ),
        ),
      );
      expect(find.text('ILCE-6400 is set up'), findsOneWidget);
      expect(find.text('Copied, not started'), findsOneWidget);
    });
  });

  testWidgets('Detect camera scans the camera again', (tester) async {
    final bridge = FakeModsBridge.noCamera();
    await _pumpMods(tester, bridge: bridge);
    expect(bridge.scans, 1);
    bridge.status = FakeModsBridge.ready().status;
    await tester.ensureVisible(find.text('Detect camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detect camera'));
    await tester.pumpAndSettle();
    expect(bridge.scans, 2);
    expect(find.text('ILCE-6400 is ready for mods'), findsOneWidget);
  });

  testWidgets('A 6400A gets its own catalog', (tester) async {
    await _pumpMods(
      tester,
      bridge: FakeModsBridge(
        const ModsCameraStatus(
          state: ModsCameraState.found,
          model: 'ILCE-6400A',
          firmware: '1.01',
        ),
      ),
    );
    await _openSection(tester, 'Mods & Tweaks');
    expect(
      find.text('For ILCE-6400A · firmware 1.01 · up to 12 on at once'),
      findsOneWidget,
    );
    // Usable, not verified, on the 6400A: not in the Recommended set.
    expect(find.text('RECOMMENDED'), findsNothing);
    expect(
      find.text('PhotonBin 6MP (Low-Light RAW Convergence)'),
      findsOneWidget,
    );
  });

  testWidgets('French, with « vous », the Mod Manager translated', (
    tester,
  ) async {
    await _pumpMods(tester, language: 'fr', bridge: FakeModsBridge.ready());
    expect(find.text('Mise en route'), findsOneWidget);
    await _openSection(tester, 'Mods et ajustements');
    expect(find.text('Installer (1)'), findsOneWidget);
    expect(
      find.text(
        "Lisez d'abord l'appareil : Mise en route, puis Détecter l'appareil.",
      ),
      findsOneWidget,
    );
    for (final p in [
      'Mods qui tournent en mémoire',
      'Vos propres fichiers .mod',
      'Ajustements permanents',
    ]) {
      expect(find.text(p), findsOneWidget);
    }
    expect(find.text('Ajouter votre propre fichier .mod'), findsOneWidget);
    // Arrivederci only: the tweaks point to the computer steps.
    expect(find.text("Sur ordinateur pour l'instant"), findsOneWidget);
    // The Mac's words, translated from tool/mods_catalog_fr.json.
    final mtf = _catalog()
        .forModel('ILCE-6400')!
        .mods
        .firstWhere((m) => m.id == 'menu_touch_full');
    expect(mtf.summaryIn('fr'), isNot(mtf.summary));
    expect(
      _inRow('mod-menu_touch_full', find.text(mtf.summaryIn('fr'))),
      findsOneWidget,
    );
    expect(_inRow('mod-menu_touch_full', find.text('Vérifié')), findsOneWidget);
    // Opened, a row keeps the English the computer shows.
    final row = find.text(mtf.title);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Tel qu'écrit dans le Mod Manager de l'ordinateur (en anglais)",
      ),
      findsOneWidget,
    );
    expect(
      _inRow('mod-menu_touch_full', find.text(mtf.summary)),
      findsOneWidget,
    );
    // The Mac's button names stay in English, in French quotes.
    final card = find.byKey(const ValueKey('tweaksHowTo'));
    await tester.ensureVisible(card);
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('« Show advanced options »'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Unfolded: the sections as a list beside the open one', (
    tester,
  ) async {
    await _pumpMods(tester, size: _unfolded);
    expect(find.text('What you can add to the camera'), findsOneWidget);
    expect(find.text('Safe by default'), findsOneWidget);
    expect(find.text('No camera connected'), findsOneWidget);
    await _openSection(tester, 'Guides');
    expect(find.text('How mods work'), findsOneWidget);
    // The note sits beside the sections, not again in Guides.
    expect(find.text('Safe by default'), findsOneWidget);
  });

  group('Motion', () {
    testWidgets('sections cross-fade when animations are allowed', (
      tester,
    ) async {
      await _pumpMods(tester);
      await tester.tap(find.text('Guides'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      // Both sections on screen mid-fade.
      expect(find.text('No camera connected'), findsOneWidget);
      expect(find.text('How mods work'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('No camera connected'), findsNothing);
    });

    testWidgets('with animations off, a section changes at once', (
      tester,
    ) async {
      await _pumpMods(tester, still: true);
      await tester.tap(find.text('Guides'));
      await tester.pump();
      expect(find.text('How mods work'), findsOneWidget);
      expect(find.text('No camera connected'), findsNothing);
    });

    testWidgets('with animations off, a row opens at once', (tester) async {
      await _pumpMods(tester, still: true);
      await tester.tap(find.text('Mods & Tweaks'));
      await tester.pump();
      final row = find.text('Rear LCD 60fps (High Quality)');
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump();
      expect(find.text('Details from the Mod Manager'), findsOneWidget);
      // Only the touch ripple may still run; the row itself does not ease.
      expect(find.byType(AnimatedSize), findsNothing);
    });
  });

  test('every ILCE-6400 mod and tweak has plain words, EN and FR', () {
    final cat = ModsCatalog.fromJson(
      File(ModsCatalog.assetPath).readAsStringSync(),
    );
    final target = cat.forModel('ILCE-6400')!;
    for (final l in [
      lookupAppLocalizations(const Locale('en')),
      lookupAppLocalizations(const Locale('fr')),
    ]) {
      for (final m in target.mods) {
        expect(l.modPlain(m.id), isNotNull, reason: m.id);
        if (m.warning != null) {
          expect(l.modWarning(m.id), isNotNull, reason: m.id);
        }
      }
      for (final w in target.tweaks) {
        expect(l.tweakPlain(w.id), isNotNull, reason: w.id);
      }
    }
  });
}
