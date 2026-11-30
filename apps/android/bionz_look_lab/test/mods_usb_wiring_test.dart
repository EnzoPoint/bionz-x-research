import 'dart:async';

import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/screens/mods_tab.dart';
import 'package:bionz_look_lab/services/usb_mods_bridge.dart';
import 'package:bionz_look_lab/services/usb_scan_bridge.dart';
import 'package:bionz_look_lab/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('com.bionz.looklab/mods');

/// ScanReport.toMap() after a full read of the owner's camera: debugger
/// answering, Mod Loader core copied, MenuTouchFull.mod not staged.
Map<String, Object?> _read({
  bool debugger = true,
  bool? core = true,
  String? model = 'ILCE-6400',
  bool? poc = false,
  bool? logLoaded,
  int? modsOn,
}) => {
  'stage': 'done',
  'usbVendorId': 0x054C,
  'usbProductId': 0x0CA8,
  'usbDevices': ['054c:0ca8 /dev/bus/usb/002/004'],
  'inquiry': 'Sony DSC 1.00',
  'model': model,
  'productCode': '0032858730',
  'debuggerReachable': debugger,
  'debuggerVersion': debugger ? 'A6400_USB_DEBUG_V1, protocol 1' : null,
  'debuggerError': debugger ? null : 'The debugger is not running.',
  'imElfPid': debugger ? 152 : null,
  'uptimeSeconds': debugger ? '42.17' : null,
  'tmpBtIsRam': debugger ? true : null,
  'modLoaderStaged': debugger ? core : null,
  'pocModName': 'MenuTouchFull.mod',
  'pocModStaged': debugger ? poc : null,
  'pocModMatchesRelease': poc == true ? true : null,
  'stagedModFiles': [if (poc == true) 'MenuTouchFull.mod'],
  'loaderLogSeen': logLoaded != null,
  'loaderSeenInLog': logLoaded,
  'modsSwitchedOn': modsOn,
  'interfaceHeld': true,
  'commandsSent': {'scsi_inquiry': 1},
  'log': ['+    0 ms  Read-only scan', '+   12 ms  Debugger INFO'],
};

Map<String, Object?> _stage(String stage, {String? message}) => {
  'stage': stage,
  'message': message,
  if (stage != 'no_camera') ...{'usbVendorId': 0x054C, 'usbProductId': 0x0CA8},
  'log': ['+    0 ms  Passive check'],
};

CameraScan _scan(Map<String, Object?> m) => CameraScan.fromMap(m);

/// Native side of the channel: answers peekCamera and scanCamera.
class _FakeNative {
  _FakeNative(this.peek, [this.scan]);

  Map<String, Object?> peek;
  Map<String, Object?>? scan;
  final calls = <String>[];

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call.method);
      return call.method == 'peekCamera' ? peek : scan;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        null,
      ),
    );
  }
}

Future<ModsController> _pumpSetup(
  WidgetTester tester,
  _FakeNative native, {
  String language = 'en',
}) async {
  native.install(tester);
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ModsController(
    UsbModsBridge(),
    loadCatalog: () async => const ModsCatalog([]),
  );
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

Future<void> _tapDetect(WidgetTester tester) async {
  final button = find.byKey(const ValueKey('modsDetectCamera'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  group('detectCameraMap says only what the phone read', () {
    test('debugger answering, core copied, no log: staged, not "v2"', () {
      final m = detectCameraMap(_scan(_read(poc: true)));
      expect(m['state'], 'debugger_ready');
      expect(m['model_name'], 'ILCE-6400');
      expect(m['firmware_version'], '', reason: 'firmware is not read');
      expect(m['mlv2_hook_state'], 'v2_core_staged');
      expect(m['staged_mods'], [
        {'filename': 'MenuTouchFull.mod', 'matches_release': true},
      ]);
      expect(m['transport'], 'native_debugger');
      expect(m['im_pid'], 152);

      final status = statusFromUsbScan(_scan(_read(poc: true)));
      expect(status.state, ModsCameraState.ready);
      expect(status.firmware, isNull);
      expect(status.loader, ModLoaderState.staged);
      expect(status.loaderRunning, isFalse);
      expect(status.stagedMods, ['MenuTouchFull.mod']);
      expect(status.readOverUsb, isTrue);
    });

    test('the loader\'s own log in RAM shows it ran: "v2", from the log', () {
      final m = detectCameraMap(
        _scan(_read(core: false, logLoaded: true, modsOn: 2)),
      );
      expect(m['mlv2_hook_state'], 'v2');
      expect(m['hook_evidence'], 'mod_loader.log');
      expect(m['mods_switched_on'], 2);
      expect(
        statusFromUsbScan(_scan(_read(core: false, logLoaded: true)))
            .loaderRunning,
        isTrue,
      );

      // A log outside a RAM /tmp_bt could be from another boot: not proof.
      final notRam = _read(core: false, logLoaded: true)
        ..['tmpBtIsRam'] = false;
      expect(detectCameraMap(_scan(notRam))['mlv2_hook_state'], 'unknown');
      // A log without core_load / core_init proves nothing either.
      expect(
        detectCameraMap(
          _scan(_read(core: false, logLoaded: false)),
        )['mlv2_hook_state'],
        'unknown',
      );
    });

    test('debugger answering without the core: hook state unknown', () {
      final m = detectCameraMap(_scan(_read(core: false)));
      expect(m['mlv2_hook_state'], 'unknown');
      expect(m['staged_mods'], isEmpty);
      expect(
        detectCameraMap(_scan(_read(core: null)))['mlv2_hook_state'],
        'unknown',
      );
    });

    test('no debugger answer: like detect_camera() after a failed session', () {
      expect(
        detectCameraMap(_scan(_read(debugger: false)))['state'],
        'msc_verified',
      );
      expect(
        detectCameraMap(
          _scan(_read(debugger: false, model: 'ILCE-6400A')),
        )['state'],
        'msc_unsupported',
      );
      expect(
        detectCameraMap(_scan(_read(debugger: false, model: null)))['state'],
        'usb_attached',
      );
      expect(
        detectCameraMap(_scan(_read(debugger: false)))['mlv2_hook_state'],
        'none',
      );
    });

    test('a camera on the cable that was not read', () {
      for (final stage in [
        'not_read',
        'permission_denied',
        'unsupported_mode',
        'open_failed',
        'transport_error',
      ]) {
        expect(
          detectCameraMap(_scan(_stage(stage)))['state'],
          'usb_attached',
          reason: stage,
        );
      }
      for (final stage in ['no_camera', 'unplugged', 'not_a_camera']) {
        expect(
          detectCameraMap(_scan(_stage(stage)))['state'],
          'offline',
          reason: stage,
        );
      }
      expect(
        detectCameraMap(
          CameraScan.failed('USB is only available in the Android app.'),
        )['state'],
        'unavailable',
      );
      expect(
        statusFromUsbScan(_scan(_stage('not_read'))).state,
        ModsCameraState.attached,
      );
    });
  });

  group('UsbModsBridge', () {
    test(
      'keeps the last read while the same camera stays plugged in',
      () async {
        final usb = _FakeUsb(peek: _stage('not_read'), scan: _read());
        final bridge = UsbModsBridge(usb);
        expect((await bridge.peek()).state, ModsCameraState.attached);
        expect((await bridge.scanCamera()).state, ModsCameraState.ready);
        expect((await bridge.peek()).state, ModsCameraState.ready);

        // Unplugged and plugged back: read again.
        bridge.changes.listen((_) {});
        usb.emitChange();
        await Future<void>.delayed(Duration.zero);
        expect((await bridge.peek()).state, ModsCameraState.attached);

        await bridge.scanCamera();
        usb.peekMap = _stage('no_camera');
        expect((await bridge.peek()).state, ModsCameraState.offline);
        usb.peekMap = _stage('not_read');
        expect((await bridge.peek()).state, ModsCameraState.attached);
      },
    );
  });

  group('Setup over the USB channel', () {
    testWidgets('no camera: the cable steps and the card warning', (
      tester,
    ) async {
      final native = _FakeNative(
        _stage('no_camera', message: 'No Sony camera on USB.'),
      );
      await _pumpSetup(tester, native);
      expect(native.calls, [
        'peekCamera',
      ], reason: 'opening the tab reads nothing');
      expect(find.text('No camera connected'), findsOneWidget);
      expect(
        find.text(
          'Plug a USB-C OTG adapter into the phone, then the camera\'s USB cable.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('usbSafetyNotice')), findsOneWidget);
      expect(
        find.textContaining('Never accept: it would erase your photos.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('“USB controlled by” must be “This device”'),
        findsOneWidget,
      );
      expect(find.text('Detect camera'), findsOneWidget);
      expect(find.text('Done. You can unplug the camera.'), findsNothing);
    });

    testWidgets('plugged in, then Detect camera reads it', (tester) async {
      final native = _FakeNative(_stage('not_read'), _read(poc: true));
      await _pumpSetup(tester, native);
      expect(find.text('Camera plugged in, not read yet'), findsOneWidget);
      expect(find.text('Plugged in'), findsOneWidget);
      expect(find.text('Tap Detect camera.'), findsOneWidget);

      await _tapDetect(tester);
      expect(native.calls, ['peekCamera', 'scanCamera']);
      expect(find.text('ILCE-6400 is set up'), findsOneWidget);
      expect(find.text('Not read in this step'), findsOneWidget);
      expect(find.text('Answers'), findsOneWidget);
      expect(find.text('In memory, not checked'), findsOneWidget);
      expect(find.text('Running, process 152'), findsOneWidget);
      expect(find.text('In RAM, erased at power off'), findsOneWidget);
      expect(find.text('Done. You can unplug the camera.'), findsOneWidget);
      expect(find.text('Nothing was written to the camera.'), findsOneWidget);
      // The raw log stays folded until asked for.
      expect(find.text('Raw log'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText && (w.data ?? '').contains('Debugger INFO'),
        ),
        findsNothing,
      );
    });

    testWidgets('a running loader, seen in its log', (tester) async {
      final native = _FakeNative(
        _stage('not_read'),
        _read(core: false, poc: true, logLoaded: true, modsOn: 2),
      );
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      expect(find.text('ILCE-6400 is ready for mods'), findsOneWidget);
      expect(find.text('Running (seen in its log)'), findsOneWidget);
      final modsOnRow = find.ancestor(
        of: find.text('Mods switched on'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: modsOnRow.first, matching: find.text('2')),
        findsOneWidget,
      );
      expect(find.text('MenuTouchFull.mod'), findsOneWidget);
    });

    testWidgets('no trace of the loader reads as unknown', (tester) async {
      final native = _FakeNative(_stage('not_read'), _read(core: false));
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      expect(find.text('Unknown: no trace found'), findsOneWidget);
      expect(find.text('Not in memory'), findsNothing);
    });

    testWidgets('USB access refused', (tester) async {
      final native = _FakeNative(
        _stage('not_read'),
        _stage('permission_denied', message: 'USB access was refused.'),
      );
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      expect(find.text('Camera plugged in, not read yet'), findsOneWidget);
      expect(find.text('USB access was refused.'), findsOneWidget);
      expect(
        find.text('If Android asks for USB access, choose OK.'),
        findsOneWidget,
      );
    });

    testWidgets('the debugger does not answer', (tester) async {
      final native = _FakeNative(_stage('not_read'), _read(debugger: false));
      await _pumpSetup(tester, native, language: 'fr');
      await _tapDetect(tester);
      expect(find.text('Ne répond pas'), findsOneWidget);
      expect(find.text('Non lu à cette étape'), findsOneWidget);
      expect(
        find.text(
          'Étape ordinateur déjà faite sur cet appareil ? Désactivez le mode avion, '
          'redémarrez l\'appareil, puis détectez à nouveau.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('N\'acceptez jamais'), findsOneWidget);
      expect(
        find.text('Terminé. Vous pouvez débrancher l\'appareil.'),
        findsOneWidget,
      );
    });

    testWidgets('plugging the camera in updates Setup by itself', (
      tester,
    ) async {
      final native = _FakeNative(_stage('no_camera'));
      await _pumpSetup(tester, native);
      expect(find.text('No camera connected'), findsOneWidget);

      native.peek = _stage('not_read');
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('usbChanged'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(native.calls, ['peekCamera', 'peekCamera']);
      expect(find.text('Camera plugged in, not read yet'), findsOneWidget);
    });
  });
}

class _FakeUsb extends UsbScanBridge {
  _FakeUsb({required Map<String, Object?> peek, required this.scan})
    : peekMap = peek;

  Map<String, Object?> peekMap;
  Map<String, Object?> scan;
  final _changes = StreamController<void>.broadcast();

  void emitChange() => _changes.add(null);

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<CameraScan> peekCamera() async => CameraScan.fromMap(peekMap);

  @override
  Future<CameraScan> scanCamera() async => CameraScan.fromMap(scan);
}
