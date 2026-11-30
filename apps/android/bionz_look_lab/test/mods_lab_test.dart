import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/screens/mods_lab_screen.dart';
import 'package:bionz_look_lab/services/usb_scan_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What ScanReport.toMap() sends for the owner's camera (fields as the
/// platform channel delivers them: ints, bools, lists, a map).
final _doneMap = <dynamic, dynamic>{
  'stage': 'done',
  'message': null,
  'usbVendorId': 0x054C,
  'usbProductId': 0x0CA8,
  'usbDevices': [
    '054c:0ca8 /dev/bus/usb/002/004\n  interface 0: class 08/06/50, endpoints 81b,02b',
  ],
  'inquiry': 'Sony DSC 1.00',
  'model': 'ILCE-6400',
  'productCode': '0032858730',
  'firmware': null,
  'firmwareNote': 'Not read.',
  'debuggerReachable': true,
  'debuggerVersion': 'A6400_USB_DEBUG_V1, protocol 1',
  'debuggerPid': 1793,
  'debuggerProblems': <dynamic>[],
  'usbStateNote': 'Not available.',
  'imElfPid': 152,
  'uptimeSeconds': '42.17',
  'viewBias': '-0x61000',
  'testcmdBias': '+0x27b8000',
  'hookStateNote': 'Not checked.',
  'tmpBtMount': 'tmpfs /tmp_bt tmpfs rw,relatime 0 0',
  'tmpBtIsRam': true,
  'modLoaderStaged': false,
  'modLoaderLogTail': null,
  'pocModName': 'MenuTouchFull.mod',
  'pocModStaged': false,
  'pocModMatchesRelease': null,
  'commandsSent': <dynamic, dynamic>{'scsi_inquiry': 1, 'debugger_request': 9},
  'log': [
    '+    0 ms  Read-only scan',
    '+   12 ms  Debugger INFO: A6400_USB_DEBUG_V1',
  ],
};

class _FakeUsbScan extends UsbScanBridge {
  _FakeUsbScan(this.result);

  final CameraScan result;
  int calls = 0;

  @override
  Future<CameraScan> scanCamera() async {
    calls++;
    return result;
  }
}

/// The safety notice can push the button below the test window.
Future<void> _detect(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('modsDetect')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('modsDetect')));
}

Finder _logContaining(String text) => find.byWidgetPredicate(
  (w) => w is SelectableText && (w.data ?? '').contains(text),
);

Widget _app(UsbScanBridge bridge, {String language = 'en'}) => MaterialApp(
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: ModsLabScreen(bridge: bridge),
);

void main() {
  test('CameraScan reads the native map', () {
    final scan = CameraScan.fromMap(_doneMap);
    expect(scan.done, isTrue);
    expect(scan.usbId, '054c:0ca8');
    expect(scan.model, 'ILCE-6400');
    expect(scan.imElfPid, 152);
    expect(scan.tmpBtIsRam, isTrue);
    expect(scan.commandsSent, {'scsi_inquiry': 1, 'debugger_request': 9});
    expect(scan.log, hasLength(2));
    expect(CameraScan.fromMap(const {}).stage, 'error');
  });

  testWidgets('Detect shows the camera in plain words, log folded', (
    tester,
  ) async {
    final bridge = _FakeUsbScan(CameraScan.fromMap(_doneMap));
    await tester.pumpWidget(_app(bridge));
    expect(find.text('Mods (lab)'), findsOneWidget);
    expect(find.text('ILCE-6400'), findsNothing);

    await _detect(tester);
    await tester.pumpAndSettle();
    expect(bridge.calls, 1);
    expect(find.text('Camera read.'), findsOneWidget);
    expect(find.text('ILCE-6400'), findsOneWidget);
    expect(
      find.text('Reachable: A6400_USB_DEBUG_V1, protocol 1'),
      findsOneWidget,
    );
    expect(find.text('Running, process 152'), findsOneWidget);
    expect(find.text('In RAM, erased at power off'), findsOneWidget);
    expect(find.text('Nothing was written to the camera.'), findsOneWidget);
    expect(_logContaining('Debugger INFO'), findsNothing);

    await tester.ensureVisible(find.text('Raw log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raw log'));
    await tester.pumpAndSettle();
    expect(_logContaining('Debugger INFO'), findsOneWidget);
    expect(_logContaining('Commands sent: scsi_inquiry 1'), findsOneWidget);
  });

  testWidgets('An unreachable debugger and a missing camera read plainly', (
    tester,
  ) async {
    final noDebugger = Map<dynamic, dynamic>.of(_doneMap)
      ..['debuggerReachable'] = false
      ..['debuggerError'] = 'The debugger is not running.';
    await tester.pumpWidget(_app(_FakeUsbScan(CameraScan.fromMap(noDebugger))));
    await _detect(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Not reachable\nThe debugger is not running.'),
      findsOneWidget,
    );
    expect(find.text('Running, process 152'), findsNothing);

    await tester.pumpWidget(
      _app(
        _FakeUsbScan(
          const CameraScan(
            stage: 'no_camera',
            message: 'No Sony camera on USB.',
          ),
        ),
        language: 'fr',
      ),
    );
    await _detect(tester);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Aucun appareil trouvé. Vérifiez le câble et que l\'appareil est allumé.',
      ),
      findsOneWidget,
    );
    expect(find.text('Rien n\'a été écrit sur l\'appareil.'), findsOneWidget);
  });

  testWidgets('Without the Android side, the scan says it is unavailable', (
    tester,
  ) async {
    // The channel exists in the test binding but nothing implements it.
    const channel = MethodChannel('com.bionz.looklab/mods');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => throw MissingPluginException(),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpWidget(_app(const PlatformUsbScanBridge()));
    await _detect(tester);
    await tester.pumpAndSettle();
    expect(find.text('Detection is not available here.'), findsOneWidget);
    expect(
      find.text('USB is only available in the Android app.'),
      findsOneWidget,
    );
  });
}
