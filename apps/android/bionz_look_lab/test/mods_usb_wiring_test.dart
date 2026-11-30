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

/// The Mac's detect_camera() dict, as MacDetect.kt computes it (shapes
/// from android/app/src/test/resources/parity/*.json).
Map<String, Object?> _detect({
  bool debugger = true,
  String hooks = 'v2_core_staged',
  String model = 'ILCE-6400',
  List<String> staged = const [],
}) => {
  'connected': true,
  'state': debugger
      ? 'debugger_ready'
      : (model == 'ILCE-6400' ? 'msc_verified' : 'msc_unsupported'),
  'transport': debugger ? 'native_debugger' : 'msc',
  'debugger_active': debugger,
  'model_name': model,
  'firmware_version': '2.00',
  'mlv2_hook_state': debugger ? hooks : 'none',
  'staged_mods': [
    for (final f in staged)
      {
        'filename': f,
        'remote_path': '/tmp_bt/mods/$f',
        'bytes': 908,
        'sha256': 'de8396e3',
      },
  ],
  if (debugger) ...{
    'uptime': '42.17',
    'im_pid': 152,
    'im_comm': 'im.elf',
    'debugger_info': 'A6400_USB_DEBUG_V1\npid=1793',
  },
  'detail': debugger
      ? 'Native USB debugger active in normal Mass Storage mode.'
      : 'The debugger is not running.',
};

/// ScanReport.toMap() after a full read of the owner's camera.
Map<String, Object?> _read({
  bool debugger = true,
  String hooks = 'v2_core_staged',
  String model = 'ILCE-6400',
  List<String> staged = const [],
}) => {
  'stage': 'done',
  'usbVendorId': 0x054C,
  'usbProductId': 0x0CA8,
  'usbDevices': ['054c:0ca8 /dev/bus/usb/002/004'],
  'interfaceHeld': true,
  'detect': _detect(
    debugger: debugger,
    hooks: hooks,
    model: model,
    staged: staged,
  ),
  'commandsSent': {'scsi_inquiry': 2},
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

Future<void> _tapKey(WidgetTester tester, String key) async {
  final button = find.byKey(ValueKey(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// "Check the camera", in the bar at the bottom.
Future<void> _tapDetect(WidgetTester tester) =>
    _tapKey(tester, 'modsCheckCamera');

/// The camera card's "Technical details" fold.
Future<void> _openDetails(WidgetTester tester) =>
    _tapKey(tester, 'modsTechDetails');

void main() {
  group('detectCameraMap is the Mac\'s detect_camera()', () {
    test('a read passes the Mac\'s dict through unchanged', () {
      final read = _read(staged: ['MenuTouchFull.mod']);
      final m = detectCameraMap(_scan(read));
      expect(m, read['detect']);

      final status = statusFromUsbScan(_scan(read));
      expect(status.state, ModsCameraState.ready);
      expect(status.model, 'ILCE-6400');
      expect(status.firmware, '2.00');
      expect(status.loader, ModLoaderState.staged);
      expect(status.stagedMods, ['MenuTouchFull.mod']);
      expect(status.readOverUsb, isTrue);
    });

    test('the hook state is the Mac\'s, from its hook reads', () {
      for (final (hooks, state) in [
        ('v2', ModLoaderState.running),
        ('v2_core_staged', ModLoaderState.staged),
        ('unknown', ModLoaderState.unknown),
      ]) {
        expect(
          statusFromUsbScan(_scan(_read(hooks: hooks))).loader,
          state,
          reason: hooks,
        );
      }
    });

    test('no debugger answer: as detect_camera() after a failed session', () {
      expect(
        statusFromUsbScan(_scan(_read(debugger: false))).state,
        ModsCameraState.found,
      );
      expect(
        statusFromUsbScan(_scan(_read(debugger: false, model: 'ILCE-6400A')))
            .state,
        ModsCameraState.unsupported,
      );
      expect(
        statusFromUsbScan(_scan(_read(debugger: false))).loader,
        ModLoaderState.none,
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
      for (final stage in ['no_camera', 'unplugged']) {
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
      expect(statusFromUsbScan(_scan(_stage('not_read'))).readOverUsb, isFalse);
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

  group('The camera card over the USB channel', () {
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
      expect(find.text('Plug in your camera'), findsOneWidget);
      expect(
        find.text(
          "Turn the camera on, plug a USB-C OTG adapter into the phone, then "
          "the camera's cable into it.",
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('usbSafetyNotice')), findsOneWidget);
      expect(
        find.textContaining('Never accept: it would erase your photos.'),
        findsOneWidget,
      );
      // Nothing to check without a camera: the bar waits.
      expect(find.byKey(const ValueKey('modsCheckCamera')), findsNothing);
      expect(find.text('Check the camera first.'), findsOneWidget);
      expect(find.textContaining('Check done.'), findsNothing);
    });

    testWidgets('plugged in, then Check the camera reads it', (tester) async {
      final native = _FakeNative(
        _stage('not_read'),
        _read(staged: ['MenuTouchFull.mod']),
      );
      await _pumpSetup(tester, native);
      expect(find.text('Camera plugged in'), findsOneWidget);
      expect(find.text('Tap Check the camera.'), findsOneWidget);
      expect(find.byKey(const ValueKey('usbSafetyReminder')), findsOneWidget);
      await _openDetails(tester);
      expect(find.text('Plugged in'), findsOneWidget);
      expect(find.text('Not checked yet'), findsNothing);

      await _tapDetect(tester);
      expect(native.calls, ['peekCamera', 'scanCamera']);
      expect(find.text('ILCE-6400 is ready: choose your mods'), findsOneWidget);
      expect(find.text('On the camera now: MenuTouchFull.mod'), findsOneWidget);
      expect(
        find.text('Check done. You can unplug the camera, or install mods.'),
        findsOneWidget,
      );
      await _openDetails(tester);
      // The Mac's facts, from its own detect_camera() dict.
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('2.00'), findsOneWidget);
      expect(find.textContaining('Installed\nAnswers: '), findsOneWidget);
      expect(find.text('Copied, not started'), findsOneWidget);
      expect(find.text('Running, process 152'), findsOneWidget);
      expect(find.text('MenuTouchFull.mod'), findsOneWidget);
      expect(
        find.text('Read only: nothing was written to the camera.'),
        findsOneWidget,
      );
      // The full log stays folded until asked for.
      expect(find.text('Full log'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText && (w.data ?? '').contains('Debugger INFO'),
        ),
        findsNothing,
      );
      await _tapKey(tester, 'modsRawLog');
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText && (w.data ?? '').contains('Debugger INFO'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a running loader, from the hook bytes', (tester) async {
      final native = _FakeNative(
        _stage('not_read'),
        _read(hooks: 'v2', staged: ['MenuTouchFull.mod']),
      );
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      expect(find.text('ILCE-6400 is ready'), findsOneWidget);
      await _openDetails(tester);
      expect(find.text('Running'), findsOneWidget);
    });

    testWidgets('hooks that could not be read read as unknown', (tester) async {
      final native = _FakeNative(_stage('not_read'), _read(hooks: 'unknown'));
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      await _openDetails(tester);
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('Not running'), findsNothing);
    });

    testWidgets('Share install reports asks the phone and says how many', (
      tester,
    ) async {
      final native = _FakeNative(_stage('not_read'));
      await _pumpSetup(tester, native);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        native.calls.add(call.method);
        return call.method == 'exportReceipts' ? 2 : native.peek;
      });
      await _openDetails(tester);
      expect(find.text('Share install reports'), findsOneWidget);
      await _tapKey(tester, 'modsExportReceipts');
      expect(native.calls, contains('exportReceipts'));
      expect(find.text('2 files ready to share.'), findsOneWidget);
    });

    testWidgets('a card Android opened: left alone, and why (C)', (
      tester,
    ) async {
      final native = _FakeNative(
        _stage('not_read'),
        _stage('card_mounted', message: 'Android has the camera card mounted.'),
      );
      await _pumpSetup(tester, native, language: 'fr');
      await _tapDetect(tester);
      expect(
        find.text("Éjectez d'abord la carte de l'appareil"),
        findsOneWidget,
      );
      expect(
        find.textContaining("Android a ouvert la carte de l'appareil"),
        findsOneWidget,
      );
      expect(find.textContaining('cela formaterait la carte'), findsOneWidget);
    });

    testWidgets('USB access refused', (tester) async {
      final native = _FakeNative(
        _stage('not_read'),
        _stage('permission_denied', message: 'USB access was refused.'),
      );
      await _pumpSetup(tester, native);
      await _tapDetect(tester);
      expect(find.text('Camera plugged in'), findsOneWidget);
      expect(
        find.text(
          'USB access was refused. Unplug the camera, plug it back in, and '
          'choose OK when Android asks.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('modsCheckCamera')), findsOneWidget);
    });

    testWidgets('the debugger does not answer', (tester) async {
      final native = _FakeNative(_stage('not_read'), _read(debugger: false));
      await _pumpSetup(tester, native, language: 'fr');
      await _tapDetect(tester);
      expect(
        find.text("ILCE-6400\u00a0: une préparation unique d'abord"),
        findsOneWidget,
      );
      expect(
        find.text(
          "Préparation sur ordinateur déjà faite sur cet appareil\u00a0? "
          "Désactivez le mode avion de l'appareil, redémarrez-le, puis "
          'vérifiez-le à nouveau.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Vos photos seraient effacées'),
        findsOneWidget,
      );
      expect(
        find.text(
          "Vérification terminée. Vous pouvez débrancher l'appareil, ou "
          'installer des mods.',
        ),
        findsOneWidget,
      );
      // As the Mac after a failed debugger session: MSC facts only.
      await _openDetails(tester);
      expect(find.text('Pas de réponse'), findsOneWidget);
      expect(find.text('2.00'), findsOneWidget);
    });

    testWidgets('plugging the camera in updates the card by itself', (
      tester,
    ) async {
      final native = _FakeNative(_stage('no_camera'));
      await _pumpSetup(tester, native);
      expect(find.text('Plug in your camera'), findsOneWidget);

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
      expect(find.text('Camera plugged in'), findsOneWidget);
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
