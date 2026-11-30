import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:bionz_look_lab/services/usb_mods_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

CameraScan _read({bool ready = true, List<String> blockers = const []}) =>
    CameraScan(
      stage: 'done',
      usbVendorId: 0x054C,
      usbProductId: 0x0CA8,
      model: 'ILCE-6400',
      debuggerReachable: true,
      imElfPid: 152,
      tmpBtIsRam: true,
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
    onProgress(const ModInstallProgress(ModInstallStep.pushGuard, 451, 902));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onProgress(const ModInstallProgress(ModInstallStep.done));
    return result;
  }
}

const _ok = ModInstallResult(
  success: true,
  step: ModInstallStep.done,
  message: 'Installed',
  wrote: true,
  cleanup: 'done',
  log: ['+    0 ms  Install of Mod Loader v2'],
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
      _read(ready: false, blockers: ['/tmp_bt is not in RAM']),
      _ok,
    );
    await _openCatalog(tester, bridge);
    expect(_enabled(tester), isFalse);
    expect(
      find.text('Not possible now: /tmp_bt is not in RAM'),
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
    expect(
      find.textContaining('Copying the installer (451/902)'),
      findsOneWidget,
    );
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
        step: ModInstallStep.cleanup,
        message: 'mlv2_guard install failed: GUARD_EXIT=1',
        wrote: true,
        cleanup: 'done',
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
        'Rien de permanent n\'a été modifié. Redémarrez l\'appareil pour effacer ce qui a été copié.',
      ),
      findsOneWidget,
    );
    expect(find.text('Nettoyage : done'), findsOneWidget);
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
            'step': 'push_core',
            'done': 2,
            'total': 15,
          }),
        ),
        (_) {},
      );
      return {
        'success': true,
        'step': 'done',
        'message': 'Installed',
        'wrote': true,
        'cleanup': 'done',
        'log': ['a', 'b'],
        'receipt': '/data/receipt.json',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final seen = <ModInstallProgress>[];
    final result = await UsbModsBridge().installTouchMod(seen.add);
    expect(calls.single.method, 'installTouchMod');
    expect(result.success, isTrue);
    expect(result.receipt, '/data/receipt.json');
    expect(seen.single.step, ModInstallStep.pushCore);
    expect(seen.single.done, 2);
  });

  test('progress runs from 0 to 1 over the steps', () {
    expect(const ModInstallProgress(ModInstallStep.checkFiles).overall, 0);
    expect(const ModInstallProgress(ModInstallStep.done).overall, 1);
    final half = const ModInstallProgress(ModInstallStep.pushGuard, 451, 902);
    expect(half.overall, greaterThan(0.2));
    expect(half.overall, lessThan(0.4));
  });
}
