import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/services/usb_mods_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Mac's detect_camera() for an A6400 whose debugger answers, before
/// Mod Loader (shape from test/resources/parity/sync_install.json).
const _detect = <String, dynamic>{
  'connected': true,
  'state': 'debugger_ready',
  'transport': 'native_debugger',
  'debugger_active': true,
  'model_name': 'ILCE-6400',
  'firmware_version': '2.00',
  'mlv2_hook_state': 'unknown',
  'staged_mods': <Object>[],
  'uptime': '512.04',
  'im_pid': 152,
  'im_comm': 'im.elf',
  'detail': 'Native USB debugger active in normal Mass Storage mode.',
};

CameraScan _read({bool ready = true, List<String> blockers = const []}) =>
    CameraScan(
      stage: 'done',
      usbVendorId: 0x054C,
      usbProductId: 0x0CA8,
      detect: _detect,
      plan: const {
        'mods_to_add': [
          {'filename': 'MenuTouchFull.mod'},
        ],
        'mods_to_update': <Object>[],
        'mods_to_remove': <Object>[],
        'has_changes': true,
      },
      installReady: ready,
      installBlockers: blockers,
    );

/// A camera read over USB; install answers [result], with two progress steps.
class _InstallBridge extends ModsBridge {
  _InstallBridge(this.scan, this.result);

  CameraScan scan;
  ModInstallResult result;
  int installs = 0;
  int scans = 0;

  @override
  Future<ModsCameraStatus> scanCamera() async {
    scans++;
    return statusFromUsbScan(scan);
  }

  @override
  Future<ModInstallResult> installTouchMod(
    void Function(ModInstallProgress) onProgress,
  ) async {
    installs++;
    onProgress(
      const ModInstallProgress(
        step: 'mlv2_sync',
        message: 'Running mlv2_guard check against live firmware hooks...',
      ),
    );
    onProgress(
      const ModInstallProgress(
        step: 'upload',
        path: '/tmp_bt/mlv2_guard',
        done: 451,
        total: 902,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onProgress(const ModInstallProgress(step: 'receipt', status: 'done'));
    return result;
  }
}

const _ok = ModInstallResult(
  success: true,
  message: 'Installed',
  receipt: {'success': true},
  receiptPath: '/data/user/0/com.bionz.looklab/files/mod-manager/receipts/install-receipt-20261130-045101.json',
  logs: ['[verify] Verifying local mod binaries and checksums...'],
  log: ['+    0 ms  USB debugger session'],
);

Future<ModsController> _openCatalog(
  WidgetTester tester,
  ModsBridge bridge, {
  String language = 'en',
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ModsController(bridge);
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
  final tab = find.text(
    language == 'fr' ? 'Mods et ajustements' : 'Mods & Tweaks',
  );
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
  return controller;
}

Finder get _install => find.byKey(const ValueKey('installTouchMod'));

bool _enabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_install).onPressed != null;

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('off until a read-only scan says the camera matches', (
    tester,
  ) async {
    await _openCatalog(tester, FakeModsBridge.ready());
    expect(_enabled(tester), isFalse);
    expect(find.text('Detect the camera in Setup first.'), findsOneWidget);
  });

  testWidgets('off, with the reason, when the read says it cannot', (
    tester,
  ) async {
    final bridge = _InstallBridge(
      _read(
        ready: false,
        blockers: ['Nothing to install: the selection matches the camera.'],
      ),
      _ok,
    );
    await _openCatalog(tester, bridge);
    expect(_enabled(tester), isFalse);
    expect(
      find.text(
        'Not possible now: Nothing to install: the selection matches the camera.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('explanation, battery check, confirm, progress, result', (
    tester,
  ) async {
    final bridge = _InstallBridge(_read(), _ok);
    await _openCatalog(tester, bridge);
    expect(
      find.text('Ready: the camera was read and matches the release.'),
      findsOneWidget,
    );
    expect(_enabled(tester), isTrue);

    await _tapKey(tester, 'installTouchMod');
    expect(find.text('Install Menu Touch Full from the phone'), findsOneWidget);
    expect(
      find.textContaining('To undo: turn the camera off.'),
      findsOneWidget,
    );
    expect(find.textContaining('in the camera\'s RAM'), findsOneWidget);
    // The Mac's plan_install(), in plain words.
    expect(find.text('Mods to add: MenuTouchFull.mod'), findsOneWidget);
    // Continue needs the battery check.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('installContinue')))
          .onPressed,
      isNull,
    );
    await _tapKey(tester, 'installBattery');
    await _tapKey(tester, 'installContinue');

    expect(find.text('Write to the camera now?'), findsOneWidget);
    expect(bridge.installs, 0, reason: 'nothing written before the confirm');
    await tester.tap(find.byKey(const ValueKey('installConfirm')));
    await tester.pump();
    expect(find.text('Installing Menu Touch Full'), findsOneWidget);
    // The Mac's own step message, with the upload count under it.
    expect(find.text('Writing to the camera\'s RAM'), findsOneWidget);
    expect(
      find.text('Running mlv2_guard check against live firmware hooks...'),
      findsOneWidget,
    );
    expect(find.text('/tmp_bt/mlv2_guard: block 451 of 902'), findsOneWidget);
    expect(
      find.text('Do not unplug the camera. Keep this screen open.'),
      findsOneWidget,
    );

    await tester.pumpAndSettle();
    expect(bridge.installs, 1);
    expect(find.text('Installed'), findsOneWidget);
    expect(
      find.textContaining('MENU → Mods → Menu Touch Full → ON'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Setup → Export receipts sends it'),
      findsOneWidget,
    );
    // The camera is read again after the install.
    expect(bridge.scans, 2);
    await _tapKey(tester, 'installClose');
    expect(find.text('Installed'), findsNothing);
  });

  testWidgets('cancel at the confirm writes nothing', (tester) async {
    final bridge = _InstallBridge(_read(), _ok);
    await _openCatalog(tester, bridge);
    await _tapKey(tester, 'installTouchMod');
    await _tapKey(tester, 'installBattery');
    await _tapKey(tester, 'installContinue');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(bridge.installs, 0);
  });

  testWidgets('a failed install says what happened, in French', (tester) async {
    final bridge = _InstallBridge(
      _read(),
      const ModInstallResult(
        success: false,
        message: 'mlv2_guard install failed: GUARD_EXIT=1',
      ),
    );
    await _openCatalog(tester, bridge, language: 'fr');
    await _tapKey(tester, 'installTouchMod');
    expect(
      find.text('Installer Menu Touch Full depuis le téléphone'),
      findsOneWidget,
    );
    await _tapKey(tester, 'installBattery');
    await _tapKey(tester, 'installContinue');
    await tester.tap(find.byKey(const ValueKey('installConfirm')));
    await tester.pumpAndSettle();
    expect(find.text('Installation arrêtée'), findsOneWidget);
    expect(
      find.text('mlv2_guard install failed: GUARD_EXIT=1'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Rien de permanent n\'a été modifié. Ce qui a été copié est en mémoire vive : éteignez puis rallumez l\'appareil pour l\'effacer.',
      ),
      findsOneWidget,
    );
    // No receipt on failure, as on the Mac.
    expect(find.textContaining('reçu est enregistré'), findsNothing);
  });

  // Plain async test: platform messages need the real event loop.
  test('the USB bridge forwards progress and the result', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.bionz.looklab/mods');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method != 'installTouchMod') return null;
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
        'receipt': {'mods_installed': <Object>[]},
        'receipt_path': '/data/install-receipt-20261130-045101.json',
        'logs': ['[receipt] Receipt saved to /data/x.json'],
        'log': ['a', 'b'],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final seen = <ModInstallProgress>[];
    final result = await UsbModsBridge().installTouchMod(seen.add);
    expect(calls.single.method, 'installTouchMod');
    expect(result.success, isTrue);
    expect(result.receiptPath, '/data/install-receipt-20261130-045101.json');
    expect(result.receipt, {'mods_installed': <Object>[]});
    expect(result.logs.single, startsWith('[receipt]'));
    expect(seen.single.isUpload, isTrue);
    expect(seen.single.path, '/tmp_bt/mlv2/core.bin.tmp');
    expect(seen.single.done, 2);
  });

  test('the USB bridge exports receipts and answers how many', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.bionz.looklab/mods');
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 3;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final bridge = UsbModsBridge();
    expect(bridge.keepsReceipts, isTrue);
    expect(await bridge.exportReceipts(), 3);
    expect(calls, ['exportReceipts']);
    expect(FakeModsBridge().keepsReceipts, isFalse);
  });

  test('an upload count keeps its step message', () {
    const step = ModInstallProgress(step: 'mlv2_sync', message: 'Pushing');
    const up = ModInstallProgress(
      step: 'upload',
      path: '/tmp_bt/mods/.MenuTouchFull.mod.part',
      done: 1,
      total: 2,
    );
    final merged = step.withUpload(up);
    expect(merged.step, 'mlv2_sync');
    expect(merged.message, 'Pushing');
    expect(merged.done, 1);
    expect(merged.total, 2);
    expect(merged.isUpload, isFalse);
  });
}
