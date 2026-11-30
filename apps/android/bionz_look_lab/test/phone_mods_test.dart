import 'dart:io';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/models/phone_mods.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/screens/phone_mods_controller.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/services/phone_mods_bridge.dart';
import 'package:bionz_look_lab/services/usb_mods_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _mtfSha =
    '6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5';

PhoneModsManifest _manifest() => PhoneModsManifest.fromJson(
  File(PhoneModsManifest.assetPath).readAsStringSync(),
);

/// A camera read over USB that can take an install.
CameraScan _read({List<String> staged = const []}) => CameraScan(
  stage: 'done',
  usbVendorId: 0x054C,
  usbProductId: 0x0CA8,
  model: 'ILCE-6400',
  debuggerReachable: true,
  imElfPid: 152,
  tmpBtIsRam: true,
  installReady: true,
  stagedModFiles: staged,
  stagedModHashes: {for (final s in staged) s: _mtfSha},
);

class _Camera extends ModsBridge {
  _Camera(this.scan);

  CameraScan scan;
  int scans = 0;

  @override
  Future<ModsCameraStatus> scanCamera() async {
    scans++;
    return statusFromUsbScan(scan);
  }
}

/// The native side, in memory.
class _Phone extends PhoneModsBridge {
  PhoneModsState st = const PhoneModsState();
  CustomImport Function()? nextImport;
  ModPlanPreview plan = const ModPlanPreview();
  ModInstallResult result = const ModInstallResult(
    success: true,
    step: ModInstallStep.done,
    message: 'Installed',
    wrote: true,
  );

  List<String>? planned;
  Map<String, Object?>? plannedCamera;
  List<String>? installed;
  ModPlanPreview? confirmed;

  @override
  Future<PhoneModsState> state() async => st;

  @override
  Future<CustomImport> importCustomMod() async {
    final r = nextImport!();
    st = r.state;
    return r;
  }

  @override
  Future<PhoneModsState> removeCustomMod(String id) async {
    st = PhoneModsState(custom: [...st.custom.where((c) => c.id != id)]);
    return st;
  }

  @override
  Future<ModPlanPreview> planMods(
    List<String> mods,
    Map<String, Object?> camera,
  ) async {
    planned = mods;
    plannedCamera = camera;
    return plan;
  }

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required ModPlanPreview confirmed,
    required bool acknowledged,
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) async {
    installed = mods;
    this.confirmed = confirmed;
    onProgress?.call(const ModInstallProgress(ModInstallStep.pushMod, 1, 2));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return result;
  }
}

const _wifi = CustomModEntry(
  id: 'custom:WiFiSyncTest.mod',
  title: 'WiFiSync',
  filename: 'WiFiSyncTest.mod',
  summary: 'Custom SMOD v2 binary (1 hook(s), 412 B).',
  targetNote: 'Custom .mod · Verify target firmware before enabling',
);

Future<(ModsController, _Phone, _Camera)> _open(
  WidgetTester tester, {
  CameraScan? scan,
  String model = 'ILCE-6400',
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final phone = _Phone();
  final camera = _Camera(scan ?? _read());
  final controller = ModsController(
    model == 'ILCE-6400'
        ? camera
        : FakeModsBridge(
            ModsCameraStatus(state: ModsCameraState.found, model: model),
          ),
    phoneMods: PhoneModsController(
      phone,
      loadManifest: () async => _manifest(),
    ),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLabTheme(),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: ModsTab(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
  if (model == 'ILCE-6400') {
    await controller.scan();
    await tester.pumpAndSettle();
  }
  final tab = find.text('Mods & Tweaks');
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
  return (controller, phone, camera);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

bool? _ticked(WidgetTester tester, String id) =>
    tester.widget<CheckboxListTile>(find.byKey(ValueKey('phoneMod-$id'))).value;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(ValueKey(key))).onPressed != null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('phone_mods.json', () {
    test(
      'pins the files published for build 8.2.5.7, with reasons for the rest',
      () {
        final m = _manifest();
        expect(m.targetId, 'ilce_6400_8257');
        expect(
          (m.model, m.firmware, m.build),
          ('ILCE-6400', '2.00', '8.2.5.7'),
        );
        expect(m.loaderRelease, 'mlv2-layout-build-5');
        expect(
          [for (final p in m.mods.where((p) => p.available)) p.filename],
          [
            'MenuTouchFull.mod',
            'Arrivederci.mod',
            'OpenGateSensor.mod',
            'OpenGate32.mod',
          ],
        );
        final mtf = m.pin('menu_touch_full')!;
        expect(mtf.sha256, _mtfSha);
        expect(mtf.size, 3016);
        expect(mtf.source!.label, 'mlv2-layout-build-5 / MenuTouchFull.mod');
        expect(
          m.pin('open_gate_32')!.source!.label,
          'mods/ilce_6400_8257/OpenGate32.mod @ f958fd4e',
        );
        for (final id in ['rear_lcd_60fps', 'mods_tab_look']) {
          final p = m.pin(id)!;
          expect(p.available, isFalse);
          expect(p.reason, contains('published'));
          expect(p.catalogReason, isNotEmpty);
        }
      },
    );

    test('covers every mod of the ILCE-6400 catalog', () {
      final cat = ModsCatalog.fromJson(
        File(ModsCatalog.assetPath).readAsStringSync(),
      ).forModel('ILCE-6400')!;
      expect(
        [for (final p in _manifest().mods) p.id],
        [for (final m in cat.mods) m.id],
      );
    });
  });

  group('models', () {
    test('the scan keeps the staged hashes; the result keeps its facts', () {
      final scan = CameraScan.fromMap({
        'stage': 'done',
        'stagedModFiles': ['MenuTouchFull.mod'],
        'stagedModHashes': {'MenuTouchFull.mod': _mtfSha},
      });
      expect(scan.stagedModHashes, {'MenuTouchFull.mod': _mtfSha});
      final camera = planCamera(detectCameraMap(scan), scan);
      expect(camera['staged_mods'], [
        {
          'filename': 'MenuTouchFull.mod',
          'remote_path': '/tmp_bt/mods/MenuTouchFull.mod',
          'sha256': _mtfSha,
        },
      ]);
      final r = ModInstallResult.fromMap({
        'success': true,
        'step': 'done',
        'facts': {
          'mods_pushed': [
            {'filename': 'Arrivederci.mod', 'sha256': 'x'},
          ],
          'mods_removed': ['OpenGate32.mod'],
          'mods_kept': ['MenuTouchFull.mod'],
        },
      });
      final plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {
            'id': 'arrivederci',
            'title': 'Arrivederci',
            'filename': 'Arrivederci.mod',
          },
        ],
        'mods_to_keep': [
          {
            'id': 'menu_touch_full',
            'title': 'MTF',
            'filename': 'MenuTouchFull.mod',
          },
        ],
        'mods_to_remove': [
          {
            'filename': 'OpenGate32.mod',
            'remote_path': '/tmp_bt/mods/OpenGate32.mod',
          },
        ],
      });
      expect(plan.push, ['Arrivederci.mod']);
      expect(modOutcomes(r, plan), {
        'Arrivederci.mod': ModOutcome.installed,
        'MenuTouchFull.mod': ModOutcome.alreadyThere,
        'OpenGate32.mod': ModOutcome.removed,
      });
      final failed = ModInstallResult.fromMap({
        'success': false,
        'step': 'push_mod',
        'facts': r.facts,
      });
      expect(modOutcomes(failed, plan)['Arrivederci.mod'], ModOutcome.notDone);
    });
  });

  group('Install from the phone', () {
    testWidgets(
      'lists what this build can install, says why not for the rest',
      (tester) async {
        await _open(tester);
        expect(find.byKey(const ValueKey('phoneMods')), findsOneWidget);
        expect(
          find.text('For ILCE-6400 · firmware 2.00 · build 8.2.5.7'),
          findsOneWidget,
        );
        // The Mac's default: the recommended touch mod on.
        expect(_ticked(tester, 'menu_touch_full'), isTrue);
        expect(_ticked(tester, 'arrivederci'), isFalse);
        final rear = find.byKey(const ValueKey('phoneMod-rear_lcd_60fps'));
        await tester.ensureVisible(rear);
        expect(tester.widget<CheckboxListTile>(rear).onChanged, isNull);
        expect(
          find.descendant(
            of: rear,
            matching: find.text('Not available for your camera yet'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: rear,
            matching: find.textContaining('No RearLcd60fps.mod is published'),
          ),
          findsOneWidget,
        );
        expect(_enabled(tester, 'installMods'), isTrue);
        expect(find.text('Install (1)'), findsOneWidget);
      },
    );

    testWidgets('nothing for another body (6400A)', (tester) async {
      await _open(tester, model: 'ILCE-6400A');
      expect(find.byKey(const ValueKey('phoneMods')), findsNothing);
      expect(find.text('Phone or computer'), findsNothing);
    });

    testWidgets('mods already in the camera start ticked', (tester) async {
      await _open(tester, scan: _read(staged: ['OpenGate32.mod']));
      expect(_ticked(tester, 'open_gate_32'), isTrue);
    });

    testWidgets('preview, explanation, confirm, progress, per-mod status', (
      tester,
    ) async {
      final (controller, phone, camera) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'requires_confirmation': true,
        'warnings': [
          'Arrivederci (ARRI Classic Look): Turn Arrivederci OFF before power-off.',
        ],
        'mods_to_add': [
          {
            'id': 'menu_touch_full',
            'title': 'MTF',
            'filename': 'MenuTouchFull.mod',
          },
          {'id': 'arrivederci', 'title': 'Arri', 'filename': 'Arrivederci.mod'},
        ],
        'mods_to_remove': [
          {
            'filename': 'OpenGate32.mod',
            'remote_path': '/tmp_bt/mods/OpenGate32.mod',
          },
        ],
      });
      phone.result = const ModInstallResult(
        success: true,
        step: ModInstallStep.done,
        message: 'Installed',
        wrote: true,
        facts: {
          'mods_pushed': [
            {'filename': 'MenuTouchFull.mod'},
            {'filename': 'Arrivederci.mod'},
          ],
          'mods_removed': ['OpenGate32.mod'],
        },
      );
      await _tapKey(tester, 'phoneMod-arrivederci');
      expect(find.text('Install (2)'), findsOneWidget);
      final scansBefore = camera.scans;

      await _tapKey(tester, 'installMods');
      expect(phone.planned, ['menu_touch_full', 'arrivederci']);
      expect(phone.plannedCamera!['state'], 'debugger_ready');
      expect(find.text("Copied into the camera's memory"), findsOneWidget);
      expect(find.text('· Arrivederci.mod'), findsOneWidget);
      expect(find.text('· OpenGate32.mod'), findsOneWidget);
      expect(find.text('Read before you continue'), findsOneWidget);
      expect(_enabled(tester, 'phoneModsContinue'), isFalse);
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      expect(find.text('Write to the camera now?'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pump();
      expect(find.text('Installing mods'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(phone.installed, ['menu_touch_full', 'arrivederci']);
      expect(phone.confirmed!.push, ['MenuTouchFull.mod', 'Arrivederci.mod']);
      expect(phone.confirmed!.remove, ['OpenGate32.mod']);
      expect(find.text('Installed'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('outcome-OpenGate32.mod')),
          matching: find.text('Removed'),
        ),
        findsOneWidget,
      );
      await _tapKey(tester, 'phoneModsClose');
      expect(
        camera.scans,
        greaterThan(scansBefore),
        reason: 'read again after',
      );
      expect(controller.phoneMods.installing, isFalse);
    });

    testWidgets('a blocked plan says why and writes nothing', (tester) async {
      final (_, phone, _) = await _open(tester);
      phone.plan = const ModPlanPreview(
        hasChanges: true,
        blockingErrors: [
          'Mutually exclusive mods cannot both be ON: Open Gate 3:2 (Sensor Stage) and Open Gate 3:2',
        ],
      );
      await _tapKey(tester, 'installMods');
      expect(find.byKey(const ValueKey('phoneModsBlocked')), findsOneWidget);
      expect(find.textContaining('Mutually exclusive'), findsOneWidget);
      expect(phone.installed, isNull);
    });

    testWidgets(
      'a custom .mod: refused with the Mac reason, then added, then removed',
      (tester) async {
        final (_, phone, _) = await _open(tester);
        phone.nextImport = () => const CustomImport(
          PhoneModsState(),
          error: "Mod filename 'Foo.MOD' must be ASCII alphanumeric/._- and end with .mod",
        );
        await _tapKey(tester, 'addCustomMod');
        expect(
          find.text(
            "Not added: Mod filename 'Foo.MOD' must be ASCII alphanumeric/._- and end with .mod",
          ),
          findsOneWidget,
        );
        phone.nextImport = () =>
            const CustomImport(PhoneModsState(custom: [_wifi]), added: _wifi);
        await _tapKey(tester, 'addCustomMod');
        expect(find.text('Added: WiFiSyncTest.mod'), findsOneWidget);
        expect(find.text('CUSTOM'), findsOneWidget);
        expect(_ticked(tester, 'custom:WiFiSyncTest.mod'), isTrue);
        expect(find.text('Install (2)'), findsOneWidget);
        await _tapKey(tester, 'removeCustom-custom:WiFiSyncTest.mod');
        expect(
          find.byKey(const ValueKey('phoneMod-custom:WiFiSyncTest.mod')),
          findsNothing,
        );
        expect(find.text('Install (1)'), findsOneWidget);
      },
    );

    testWidgets('off until the camera was read', (tester) async {
      final (_, _, _) = await _open(
        tester,
        scan: const CameraScan(
          stage: 'not_read',
          usbVendorId: 0x054C,
          usbProductId: 0x0CA8,
        ),
      );
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(
        find.text('Needs a camera read first: Setup, then Detect camera.'),
        findsOneWidget,
      );
    });
  });
}
