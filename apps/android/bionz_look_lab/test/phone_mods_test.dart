import 'dart:async';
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
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _mtfSha =
    '6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5';

PhoneModsManifest _manifest() => PhoneModsManifest.fromJson(
  File(PhoneModsManifest.assetPath).readAsStringSync(),
);

/// A camera read over USB that can take an install: the Mac's
/// detect_camera() dict (MacDetect.kt).
CameraScan _read({
  List<String> staged = const [],
  bool ready = true,
  String modelCode = '0032858730',
  String? build = '8.2.5.7',
}) => CameraScan(
  stage: 'done',
  usbVendorId: 0x054C,
  usbProductId: 0x0CA8,
  detect: {
    'connected': true,
    'state': 'debugger_ready',
    'debugger_active': true,
    'model_name': 'ILCE-6400',
    'model_code': modelCode,
    'firmware_version': '2.00',
    'mlv2_hook_state': 'unknown',
    'staged_mods': [
      for (final s in staged)
        {'filename': s, 'remote_path': '/tmp_bt/mods/$s', 'sha256': _mtfSha},
    ],
    'im_pid': 152,
  },
  installReady: ready,
  // The phone's own read of the build (CameraBuild.kt); null: a fingerprint
  // the table does not know.
  camera: CameraFacts(
    identityRead: modelCode.isNotEmpty,
    model: 'ILCE-6400',
    modelCode: modelCode,
    firmware: '2.00',
    target: 'ilce_6400',
    hasCatalog: true,
    build: build,
    buildStatus: build == null ? BuildStatus.unknown : BuildStatus.known,
    fingerprint: build == '8.2.6.0' ? 'e1c5b626' : '61e41f02',
  ),
);

class _Camera extends ModsBridge {
  _Camera(this.scan);

  CameraScan scan;
  int scans = 0;

  /// A cable coming or going, as the USB layer reports it.
  final cable = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => cable.stream;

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
    message: 'Installed',
    wrote: true,
  );

  List<String>? planned;
  List<String>? installed;
  bool? acknowledged;
  int installs = 0;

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
  Future<ModPlanPreview> planMods(List<String> mods) async {
    planned = mods;
    return plan;
  }

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
    void Function(ModInstallProgress)? onProgress,
  }) async {
    installs++;
    installed = mods;
    this.acknowledged = acknowledged;
    onProgress?.call(
      const ModInstallProgress(
        step: 'mlv2_sync',
        message: 'Pushing MenuTouchFull.mod with read-back verification...',
      ),
    );
    onProgress?.call(
      const ModInstallProgress(
        step: 'upload',
        path: '/tmp_bt/mods/.MenuTouchFull.mod.part',
        done: 1,
        total: 4,
      ),
    );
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
  String language = 'en',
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
  addTearDown(camera.cable.close);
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
  if (model == 'ILCE-6400') {
    await controller.scan();
    await tester.pumpAndSettle();
  }
  final tab = find.text(
    language == 'fr' ? 'Mods et ajustements' : 'Mods & Tweaks',
  );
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
    tester.widget<Checkbox>(find.byKey(ValueKey('phoneMod-$id'))).value;

Finder _inRow(String id, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey('mod-$id')), matching: matching);

/// Opens a catalog row by its title, scrolled to the middle of the screen.
Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.scrollUntilVisible(
    f,
    50,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 200));
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(ValueKey(key))).onPressed != null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('phone_mods.json', () {
    test('serves every target of the Mod Manager, each build its files', () {
      final m = _manifest();
      expect(
        [for (final t in m.targets) t.targetId],
        ['ilce_6400', 'ilce_6400a'],
      );
      final t = m.forModel('ILCE-6400')!;
      expect((t.model, t.firmware), ('ILCE-6400', '2.00'));
      expect(t.builds, ['8.2.5.7', '8.2.6.0']);
      expect(t.buildProbe, isTrue);
      expect(t.loaderRelease, 'mlv2-layout-build-5');
      List<String> files(String build) => [
        for (final e in t.mods)
          if (t.pin(e.id, build)!.available) e.filename,
      ];
      expect(files('8.2.5.7'), [
        'MenuTouchFull.mod',
        'OpenGateSensor.mod',
        'OpenGate32.mod',
      ]);
      expect(files('8.2.6.0'), [
        'MenuTouchFull.mod',
        'RearLcd60fps.mod',
        'OpenGateSensor.mod',
        'OpenGate32.mod',
      ]);
      // An unknown build: no file made for one build (controller ruling).
      expect(files('9.9.9.9'), isEmpty);
      expect(t.pin('menu_touch_full', null)!.available, isFalse);
      // Before a read, the screen shows the builds that have a file.
      expect(t.pin('rear_lcd_60fps', null, anyBuild: true)!.available, isTrue);
      expect(t.entry('rear_lcd_60fps')!.builds, ['8.2.6.0']);
      // Controller ruling: Arrivederci stays on the computer, on every target.
      for (final target in m.targets) {
        final arri = target.pin('arrivederci', target.builds.first)!;
        expect(arri.available, isFalse);
        expect(arri.computerOnly, isTrue);
        expect(arri.reason, startsWith('Computer only for now'));
      }
      final mtf = t.pin('menu_touch_full', '8.2.5.7')!;
      expect(mtf.sha256, _mtfSha);
      expect(mtf.size, 3016);
      expect(mtf.source!.label, 'mlv2-layout-build-5 / MenuTouchFull.mod');
      expect(
        t.pin('open_gate_32', '8.2.5.7')!.source!.label,
        'mods/ilce_6400_8257/OpenGate32.mod @ f958fd4e',
      );
      // The Mac's own SMOD v1 file for 8.2.6.0, with the phone's note.
      final v1 = t.pin('menu_touch_full', '8.2.6.0')!;
      expect(v1.smodVersion, 1);
      expect(
        v1.note,
        contains('Not run from the phone on an 8.2.6.0 camera yet'),
      );
      final tabLook = t.pin('mods_tab_look', '8.2.6.0')!;
      expect(tabLook.available, isFalse);
      expect(tabLook.reason, contains('published'));
    });

    test('the ILCE-6400A has its catalog and no Mod Loader yet', () {
      final a = _manifest().forModel('ILCE-6400A')!;
      expect(a.firmware, '1.01');
      expect(a.buildProbe, isFalse);
      expect(a.loaderRelease, isNull);
      expect(a.loaderReason, startsWith('Install from the computer for now'));
      expect(a.pin('menu_touch_full', null)!.available, isTrue);
    });

    test('covers every mod of each catalog target', () {
      final cat = ModsCatalog.fromJson(
        File(ModsCatalog.assetPath).readAsStringSync(),
      );
      for (final t in _manifest().targets) {
        expect(
          [for (final p in t.mods) p.id],
          [for (final m in cat.forModel(t.model)!.mods) m.id],
          reason: t.targetId,
        );
      }
    });
  });

  group('models', () {
    test('per-mod status from the Mac receipt\'s lists', () {
      final r = ModInstallResult.fromMap({
        'success': true,
        'message': 'Installed',
        'wrote': true,
        'receipt': {
          'mlv2_sync': {
            'mods_pushed': [
              {'filename': 'OpenGate32.mod', 'sha256': 'x'},
            ],
            'mods_reloaded': [
              {'filename': 'CustomProbe.mod', 'base': '0x7f00001'},
            ],
            'mods_removed': ['OpenGateSensor.mod'],
          },
        },
      });
      final plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'open_gate_32', 'title': 'OG', 'filename': 'OpenGate32.mod'},
        ],
        'mods_to_update': [
          {
            'id': 'custom:CustomProbe.mod',
            'title': 'Probe',
            'filename': 'CustomProbe.mod',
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
            'filename': 'OpenGateSensor.mod',
            'remote_path': '/tmp_bt/mods/OpenGateSensor.mod',
          },
        ],
      });
      expect(plan.push, ['OpenGate32.mod', 'CustomProbe.mod']);
      expect(modOutcomes(r, plan), {
        'OpenGate32.mod': ModOutcome.installed,
        'CustomProbe.mod': ModOutcome.installed,
        'MenuTouchFull.mod': ModOutcome.alreadyThere,
        'OpenGateSensor.mod': ModOutcome.removed,
      });
      final failed = ModInstallResult.fromMap({
        'success': false,
        'message': 'mlv2_guard install failed',
        'wrote': true,
        'step': '[mlv2_sync] Applying Mod Loader v2 hooks (install)...',
      });
      expect(failed.wrote, isTrue);
      expect(failed.step, startsWith('[mlv2_sync]'));
      expect(modOutcomes(failed, plan)['OpenGate32.mod'], ModOutcome.notDone);
    });

    test('a custom entry shows its SMOD version and AUTO_ON', () {
      final e = CustomModEntry.fromMap({
        'id': 'custom:Old.mod',
        'filename': 'Old.mod',
        'smod': {'version': 1, 'auto_on': true, 'sha256': 'ab'},
      });
      expect((e.version, e.autoOn), (1, true));
    });

    test('an import that ended while the app was recreated', () {
      final st = PhoneModsState.fromMap({
        'custom': [
          {'id': 'custom:A.mod', 'filename': 'A.mod'},
        ],
        'lastImport': {
          'added': {'id': 'custom:A.mod', 'filename': 'A.mod'},
        },
      });
      expect(st.importedLate, 'A.mod');
      expect(
        PhoneModsState.fromMap({
          'lastImport': {'error': 'Ignored x.txt'},
        }).importErrorLate,
        'Ignored x.txt',
      );
    });
  });

  group('the USB channel', () {
    const channel = MethodChannel('com.bionz.looklab/mods');

    test('planMods and installMods carry the ids and the tick', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'planMods') {
          return {
            'has_changes': true,
            'mods_to_add': [
              {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
            ],
            'phone_blockers': <Object>[],
          };
        }
        if (call.method != 'installMods') return null;
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('installProgress', {
              'step': 'upload',
              'path': '/tmp_bt/mlv2/core.bin.tmp',
              'done': 2,
              'total': 15,
            }),
          ),
          (_) {},
        );
        return {
          'success': true,
          'message': 'Installed',
          'wrote': true,
          'receipt': {'mlv2_sync': <String, Object>{}},
          'receipt_path': '/data/install-receipt-20261130-045101.json',
          'logs': ['[receipt] Receipt saved to /data/x.json'],
          'log': ['a'],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const bridge = PlatformPhoneModsBridge();
      final plan = await bridge.planMods(['menu_touch_full']);
      expect(plan.push, ['MenuTouchFull.mod']);
      final seen = <ModInstallProgress>[];
      final result = await bridge.installMods(
        mods: ['menu_touch_full'],
        acknowledged: true,
        onProgress: seen.add,
      );
      expect(calls.map((c) => c.method), ['planMods', 'installMods']);
      expect(calls[1].arguments, {
        'mods': ['menu_touch_full'],
        'acknowledged': true,
      });
      expect(result.success, isTrue);
      expect(result.receiptPath, '/data/install-receipt-20261130-045101.json');
      expect(seen.single.isUpload, isTrue);
    });

    test('Export receipts asks the phone and answers how many', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => 3);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bridge = UsbModsBridge();
      expect(bridge.keepsReceipts, isTrue);
      expect(await bridge.exportReceipts(), 3);
      expect(FakeModsBridge().keepsReceipts, isFalse);
    });

    test('an upload count keeps its step message', () {
      const step = ModInstallProgress(step: 'mlv2_sync', message: 'Pushing');
      const up = ModInstallProgress(step: 'upload', done: 1, total: 2);
      final merged = step.withUpload(up);
      expect(
        (merged.step, merged.message, merged.done),
        ('mlv2_sync', 'Pushing', 1),
      );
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
        // Arrivederci: on the computer for now (it can leave a colour matrix in Backup.bin).
        final arri = find.byKey(const ValueKey('phoneMod-arrivederci'));
        await tester.ensureVisible(arri);
        expect(tester.widget<Checkbox>(arri).onChanged, isNull);
        expect(
          _inRow('arrivederci', find.text('Computer only for now')),
          findsOneWidget,
        );
        final rear = find.byKey(const ValueKey('phoneMod-rear_lcd_60fps'));
        await tester.ensureVisible(rear);
        expect(tester.widget<Checkbox>(rear).onChanged, isNull);
        expect(
          _inRow(
            'rear_lcd_60fps',
            find.text('Not installable from the phone yet'),
          ),
          findsOneWidget,
        );
        // The phone tools' own reason, in the row's details.
        await _tapText(tester, 'Rear LCD 60fps (High Quality)');
        expect(
          _inRow(
            'rear_lcd_60fps',
            find.textContaining('No RearLcd60fps.mod is published'),
          ),
          findsOneWidget,
        );
        expect(
          _inRow('rear_lcd_60fps', find.text('Phone app note')),
          findsOneWidget,
        );
        // An installable mod names the phone's file in its details.
        await _tapText(tester, 'Open Gate 3:2 (Sensor Stage)');
        expect(
          _inRow(
            'open_gate_sensor',
            find.text('8.2.5.7 port, emulator only, repository f958fd4e'),
          ),
          findsOneWidget,
        );
        expect(_enabled(tester, 'installMods'), isTrue);
        expect(find.text('Install (1)'), findsOneWidget);
      },
    );

    testWidgets('the 6400A: its catalog, installed from the computer for now', (
      tester,
    ) async {
      await _open(tester, model: 'ILCE-6400A');
      expect(
        find.text('For ILCE-6400A · firmware 1.01 · up to 12 on at once'),
        findsOneWidget,
      );
      // Nothing can be ticked: no Mod Loader v2 is published for this body.
      for (final c in tester.widgetList<Checkbox>(find.byType(Checkbox))) {
        expect(c.onChanged, isNull);
      }
      expect(
        _inRow(
          'menu_touch_full',
          find.text(
            'Install from the computer for now: the phone cannot install '
            'mods on the ILCE-6400A yet.',
          ),
        ),
        findsOneWidget,
      );
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(find.text('Install (0)'), findsOneWidget);
    });

    testWidgets('build 8.2.6.0 read: its own files, RearLcd60fps too', (
      tester,
    ) async {
      await _open(tester, scan: _read(build: '8.2.6.0'));
      expect(
        find.text("Your camera's build: 8.2.6.0, read from the camera."),
        findsOneWidget,
      );
      expect(
        find.text('For ILCE-6400 · firmware 2.00 · build 8.2.6.0'),
        findsOneWidget,
      );
      final rear = find.byKey(const ValueKey('phoneMod-rear_lcd_60fps'));
      await tester.ensureVisible(rear);
      expect(tester.widget<Checkbox>(rear).onChanged, isNotNull);
      await _tapKey(tester, 'phoneMod-rear_lcd_60fps');
      expect(find.text('Install (2)'), findsOneWidget);
      // The Mac's SMOD v1 touch mod, with the phone's own note.
      await _tapText(tester, 'Menu Touch Full (MTF2)');
      expect(
        _inRow(
          'menu_touch_full',
          find.textContaining(
            'Not run from the phone on an 8.2.6.0 camera yet',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unknown build: no file made for one build', (tester) async {
      await _open(tester, scan: _read(build: null));
      expect(
        find.text(
          "Your camera's build could not be told apart: no file made for one "
          'build is sent.',
        ),
        findsOneWidget,
      );
      expect(_ticked(tester, 'menu_touch_full'), isFalse);
      expect(
        tester
            .widget<Checkbox>(
              find.byKey(const ValueKey('phoneMod-menu_touch_full')),
            )
            .onChanged,
        isNull,
      );
      expect(
        _inRow(
          'menu_touch_full',
          find.text(
            "The phone could not tell your camera's build, so it sends no "
            'file made for one build.',
          ),
        ),
        findsOneWidget,
      );
      expect(_enabled(tester, 'installMods'), isFalse);
    });

    testWidgets('mods already in the camera start ticked', (tester) async {
      await _open(tester, scan: _read(staged: ['OpenGate32.mod']));
      expect(_ticked(tester, 'open_gate_32'), isTrue);
    });

    testWidgets(
      'preview, removals in red, warnings ticked, confirm, progress, status',
      (tester) async {
        final (controller, phone, camera) = await _open(
          tester,
          scan: _read(staged: ['OpenGateSensor.mod']),
        );
        phone.plan = ModPlanPreview.fromMap({
          'has_changes': true,
          'requires_confirmation': true,
          'warnings': [
            'Open Gate 3:2: Emulator-verified (Unicorn + live sony-a6400 QEMU), not tried on a camera.',
          ],
          'mods_to_add': [
            {'id': 'open_gate_32', 'title': 'OG', 'filename': 'OpenGate32.mod'},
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
              'filename': 'OpenGateSensor.mod',
              'remote_path': '/tmp_bt/mods/OpenGateSensor.mod',
            },
          ],
          'phone_blockers': <Object>[],
        });
        phone.result = const ModInstallResult(
          success: true,
          message: 'Installed',
          wrote: true,
          receiptPath: '/data/mod-manager/receipts/install-receipt-1.json',
          receipt: {
            'mlv2_sync': {
              'mods_pushed': [
                {'filename': 'OpenGate32.mod'},
              ],
              'mods_removed': ['OpenGateSensor.mod'],
            },
          },
        );
        // The staged mod starts ticked; the owner unticks it and ticks another.
        await _tapKey(tester, 'phoneMod-open_gate_sensor');
        await _tapKey(tester, 'phoneMod-open_gate_32');
        expect(find.text('Install (2)'), findsOneWidget);
        final scansBefore = camera.scans;

        await _tapKey(tester, 'installMods');
        expect(phone.planned, ['menu_touch_full', 'open_gate_32']);
        // What is removed comes first, in its own red block.
        final removed = find.byKey(const ValueKey('phoneModsRemoveList'));
        expect(removed, findsOneWidget);
        expect(
          find.descendant(
            of: removed,
            matching: find.text("Deleted from the camera's memory"),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: removed,
            matching: find.text('· OpenGateSensor.mod'),
          ),
          findsOneWidget,
        );
        expect(find.text('· OpenGate32.mod'), findsOneWidget);
        expect(find.text('Read before you continue'), findsOneWidget);
        // The battery and the warnings each need their own tick.
        expect(_enabled(tester, 'phoneModsContinue'), isFalse);
        await _tapKey(tester, 'phoneModsBattery');
        expect(_enabled(tester, 'phoneModsContinue'), isFalse);
        await _tapKey(tester, 'phoneModsAcknowledge');
        await _tapKey(tester, 'phoneModsContinue');
        // The confirm repeats the removals and the warnings.
        expect(find.text('Write to the camera now?'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('phoneModsRemoveList')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('phoneModsWarnings')), findsOneWidget);
        expect(phone.installs, 0, reason: 'nothing written before the confirm');

        await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
        await tester.pump();
        expect(find.text('Installing mods'), findsOneWidget);
        expect(find.text("Writing to the camera's RAM"), findsOneWidget);
        expect(
          find.text('Pushing MenuTouchFull.mod with read-back verification...'),
          findsOneWidget,
        );
        expect(
          find.text('/tmp_bt/mods/.MenuTouchFull.mod.part: block 1 of 4'),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(phone.installed, ['menu_touch_full', 'open_gate_32']);
        expect(phone.acknowledged, isTrue);
        expect(find.text('Installed'), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('outcome-OpenGateSensor.mod')),
            matching: find.text('Removed'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('outcome-MenuTouchFull.mod')),
            matching: find.text('Already there'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Export receipts sends it'), findsOneWidget);
        await _tapKey(tester, 'phoneModsClose');
        expect(
          camera.scans,
          greaterThan(scansBefore),
          reason: 'read again after',
        );
        expect(controller.phoneMods.installing, isFalse);
      },
    );

    testWidgets('without warnings there is no tick to give', (tester) async {
      final (_, phone, _) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
      });
      await _tapKey(tester, 'installMods');
      expect(find.byKey(const ValueKey('phoneModsAcknowledge')), findsNothing);
      expect(find.byKey(const ValueKey('phoneModsRemoveList')), findsNothing);
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pumpAndSettle();
      expect(phone.acknowledged, isFalse);
    });

    testWidgets('the last install log stays in Setup, folded', (tester) async {
      final (_, phone, _) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
      });
      phone.result = const ModInstallResult(
        success: true,
        message: 'Installed',
        wrote: true,
        log: ['+    1 ms  debugger EXEC id=4 `mkdir -p /tmp_bt/mlv2`'],
      );
      await _tapKey(tester, 'installMods');
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pumpAndSettle();
      await _tapKey(tester, 'phoneModsClose');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 20000));
      await tester.pumpAndSettle();
      final setup = find.text('Setup');
      await tester.ensureVisible(setup);
      await tester.tap(setup);
      await tester.pumpAndSettle();
      await _tapKey(tester, 'modsRawLog');
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.data ?? '').contains('Last install:') &&
              (w.data ?? '').contains('mkdir -p /tmp_bt/mlv2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a camera that left before the confirm ends on a result', (
      tester,
    ) async {
      final (_, phone, camera) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
      });
      await _tapKey(tester, 'installMods');
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      expect(find.text('Write to the camera now?'), findsOneWidget);
      // The camera turns itself off while the confirm dialog is open.
      camera.scan = const CameraScan(stage: 'no_camera');
      camera.cable.add(null);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pumpAndSettle();
      expect(phone.installs, 0, reason: 'nothing is sent to a camera not read');
      expect(find.text('Installing mods'), findsNothing);
      expect(find.text('Install stopped'), findsOneWidget);
      expect(find.text('Nothing was written to the camera.'), findsOneWidget);
      await _tapKey(tester, 'phoneModsClose');
      expect(find.text('Install stopped'), findsNothing);
    });

    testWidgets('a failed install says where it stopped, in French', (
      tester,
    ) async {
      final (_, phone, _) = await _open(tester, language: 'fr');
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
      });
      phone.result = const ModInstallResult(
        success: false,
        message: 'mlv2_guard install failed: GUARD_EXIT=1',
        wrote: true,
        step: '[mlv2_sync] Applying Mod Loader v2 hooks (install)...',
      );
      await _tapKey(tester, 'installMods');
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('Installation arrêtée'), findsOneWidget);
      expect(
        find.text('mlv2_guard install failed: GUARD_EXIT=1'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Arrêté à\u00a0: [mlv2_sync] Applying Mod Loader v2 hooks (install)...',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('en mémoire vive'), findsOneWidget);
      expect(find.textContaining('Rien n\'a été écrit'), findsNothing);
    });

    testWidgets('an identity not read positively says so (A)', (tester) async {
      await _open(tester, scan: _read(modelCode: '', ready: false));
      expect(_enabled(tester, 'installMods'), isFalse);
      expect(
        find.textContaining('Could not confirm the camera model and firmware'),
        findsOneWidget,
      );
    });

    testWidgets('mods staged from the computer are listed as kept (E)', (
      tester,
    ) async {
      final (_, phone, _) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_add': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
        'phone_kept': ['Arrivederci.mod'],
      });
      await _tapKey(tester, 'installMods');
      expect(
        find.text(
          'Installed from the computer, kept (the phone cannot install them)',
        ),
        findsOneWidget,
      );
      expect(find.text('· Arrivederci.mod'), findsOneWidget);
      expect(find.byKey(const ValueKey('phoneModsRemoveList')), findsNothing);
    });

    testWidgets('a reload the MENU did not pick up says how to load it (I)', (
      tester,
    ) async {
      final (_, phone, _) = await _open(tester);
      phone.plan = ModPlanPreview.fromMap({
        'has_changes': true,
        'mods_to_update': [
          {'id': 'menu_touch_full', 'filename': 'MenuTouchFull.mod'},
        ],
      });
      phone.result = const ModInstallResult(
        success: true,
        message: 'Installed',
        wrote: true,
        reloadPending: ['MenuTouchFull.mod'],
      );
      await _tapKey(tester, 'installMods');
      await _tapKey(tester, 'phoneModsBattery');
      await _tapKey(tester, 'phoneModsContinue');
      await tester.tap(find.byKey(const ValueKey('phoneModsConfirm')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "MenuTouchFull.mod: file updated in the camera's memory. Open MENU on the camera to load it.",
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('outcome-MenuTouchFull.mod')),
          matching: find.text('Updated: open MENU'),
        ),
        findsOneWidget,
      );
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
        // The Mod Manager's own label for a custom mod.
        expect(find.text('Custom'), findsOneWidget);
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
