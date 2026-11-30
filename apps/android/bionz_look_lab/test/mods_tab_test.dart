import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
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

  testWidgets(
    'Mods & Tweaks: the touch mod first, Install off until a USB read',
    (tester) async {
      await _pumpMods(tester, bridge: FakeModsBridge.ready());
      await _openSection(tester, 'Mods & Tweaks');
      expect(find.text('First on the phone'), findsOneWidget);
      expect(find.text('Menu Touch Full (MTF2)'), findsOneWidget);
      expect(find.text('RECOMMENDED'), findsOneWidget);

      // One install for every mod, from "Install from the phone", off until a USB read.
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

      // The other mods of the catalog, by their Mod Manager names.
      for (final title in [
        'Arrivederci (ARRI Classic Look)',
        'Rear LCD 60fps (High Quality)',
        'Mods Tab Icon (ModsTabLook)',
        'Open Gate 3:2 (Sensor Stage)',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Camera mods'), findsOneWidget);
      expect(
        find.text('For ILCE-6400 · firmware 2.00 · up to 12 on at once'),
        findsOneWidget,
      );
      // Arrivederci's power-off warning stays visible.
      expect(
        _inRow(
          'mod-arrivederci',
          find.textContaining('before you power off the camera'),
        ),
        findsOneWidget,
      );
      expect(
        _inRow('mod-open_gate_sensor', find.text('EXPERIMENTAL')),
        findsOneWidget,
      );
      expect(
        _inRow('mod-arrivederci', find.text('MEMORY ONLY')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Persistent tweaks are shown as computer only for now', (
    tester,
  ) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Mods & Tweaks');
    expect(find.text('Permanent tweaks'), findsOneWidget);
    for (final id in _tweakIds) {
      final row = find.byKey(ValueKey('tweak-$id'));
      await tester.ensureVisible(row);
      expect(_inRow('tweak-$id', find.text('PERMANENT')), findsOneWidget);
      expect(
        _inRow('tweak-$id', find.text('Computer only for now')),
        findsOneWidget,
      );
      expect(_inRow('tweak-$id', find.byType(ButtonStyleButton)), findsNothing);
      expect(_inRow('tweak-$id', find.byType(Switch)), findsNothing);
    }
    // Runtime mods say where they install from (phone_mods.json): the phone
    // when a file is published for build 8.2.5.7, else not yet.
    // The four tweaks, and Arrivederci (controller ruling) in the catalog and in the phone's list.
    expect(find.text('Computer only for now'), findsNWidgets(6));
    expect(
      _inRow('mod-arrivederci', find.text('Computer only for now')),
      findsOneWidget,
    );
    for (final id in ['open_gate_sensor', 'open_gate_32']) {
      expect(_inRow('mod-$id', find.text('Phone or computer')), findsOneWidget);
    }
    for (final id in ['rear_lcd_60fps', 'mods_tab_look']) {
      expect(
        _inRow('mod-$id', find.text('Not available for your camera yet')),
        findsOneWidget,
      );
    }
  });

  testWidgets('A row opens on the catalog details', (tester) async {
    await _pumpMods(tester);
    await _openSection(tester, 'Mods & Tweaks');
    final row = find.text('Unlimited Video Recording');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('Mod Manager description'), findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Mod Manager description'), findsOneWidget);
    expect(
      find.text('Can be undone from the computer: Restore camera to stock.'),
      findsOneWidget,
    );
    expect(
      find.text('Removes the 29m50s continuous movie recording cap.'),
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

  testWidgets('French, with « vous »', (tester) async {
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
    expect(find.text("Sur ordinateur pour l'instant"), findsNWidgets(6));
    expect(
      find.text(
        "Utilisez l'écran tactile dans les menus de l'appareil : "
        'onglets, pages, fenêtres et défilement.',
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
      expect(find.text('Mod Manager description'), findsOneWidget);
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
