// The camera the app reads, in the app: over Wi-Fi when WiFiSync answers,
// over USB when the Mods tab reads it. It names the camera, replaces a
// wrong choice, picks the WiFiSync package and says when the package was
// made for another build.
import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/models/mods_models.dart';
import 'package:bionz_look_lab/models/sync_models.dart';
import 'package:bionz_look_lab/onboarding/camera_identity.dart';
import 'package:bionz_look_lab/onboarding/onboarding_flow.dart';
import 'package:bionz_look_lab/onboarding/setup_store.dart';
import 'package:bionz_look_lab/services/mods_bridge.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/setup_fakes.dart';

class _HistoryBridge extends SetupSyncBridge {
  @override
  Future<List<CameraHistory>> getCameraHistory() async => const [
    CameraHistory(cameraId: 'a6e41f02', count: 12, lastSyncedAtMs: 0),
    CameraHistory(cameraId: 'a6400001', count: 2, lastSyncedAtMs: 0),
  ];
}

Future<void> _pump(
  WidgetTester tester, {
  required MemorySetupStore store,
  SetupSyncBridge? bridge,
  ModsBridge? mods,
}) async {
  tester.view.physicalSize = const Size(393, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    BionzLookLabApp(
      bridge: bridge ?? SetupSyncBridge(),
      modsBridge: mods,
      permissions: FakePermissionBridge(),
      setupStore: store,
      initialSetup: await store.load(),
      initialLanguage: 'en',
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> _openSetupAt(WidgetTester tester, String step) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
  await _tapText(tester, 'Change camera');
  if (step == 'camera') return;
  await tester.tap(find.byKey(OnboardingFlow.primaryKey));
  await tester.pumpAndSettle();
}

CameraIdentity _wifi(String id, int at) =>
    CameraIdentities.fromWifi(id, seenAtMs: at)!;

void main() {
  testWidgets('WiFiSync answering names the camera and replaces a wrong '
      'choice', (tester) async {
    final store = MemorySetupStore(
      const SetupState(completed: true, cameraModel: 'zv_e10'),
    );
    final bridge = SetupSyncBridge();
    await _pump(tester, store: store, bridge: bridge);
    expect(find.text('ZV-E10'), findsOneWidget);

    bridge.emit(
      const SyncSnapshot(
        serviceRunning: true,
        connectionState: 'Connected',
        cameraId: 'a6e41f02',
      ),
    );
    await tester.pumpAndSettle();

    expect(store.cameraModel, 'ilce_6400');
    expect(store.readings.wifi!.build, '8.2.5.7');
    expect(find.text('ILCE-6400'), findsOneWidget);
    expect(
      find.text(
        'ILCE-6400 · FW 2.00 (build 8.2.5.7) detected: the app now uses it '
        'instead of the ZV-E10.',
      ),
      findsOneWidget,
    );

    // The note goes after a few seconds.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // The camera page says what was read, and the technical details too.
    await tester.tap(find.byTooltip('Sync Details & Logs'));
    await tester.pumpAndSettle();
    expect(
      find.text('Detected over Wi-Fi: ILCE-6400 · FW 2.00 (build 8.2.5.7)'),
      findsOneWidget,
    );
    await _tapText(tester, 'Technical details');
    await tester.drag(find.text('Technical details'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('8.2.5.7'), findsOneWidget);
    expect(find.text('ilce_6400_8257'), findsOneWidget);
  });

  testWidgets("a package the app does not know is shown as such, and the "
      'choice stays', (tester) async {
    final store = MemorySetupStore(
      const SetupState(completed: true, cameraModel: 'ilce_6400a'),
    );
    final bridge = SetupSyncBridge();
    await _pump(tester, store: store, bridge: bridge);
    bridge.emit(const SyncSnapshot(cameraId: 'a6400001'));
    await tester.pumpAndSettle();
    expect(store.cameraModel, 'ilce_6400a');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(
      find.text('WiFiSync, build unknown to this app\nDetected over Wi-Fi'),
      findsOneWidget,
    );
  });

  testWidgets('a USB read in the Mods tab names the camera and its build', (
    tester,
  ) async {
    final store = MemorySetupStore(
      const SetupState(completed: true, cameraModel: 'ilce_6400a'),
    );
    // ScanReport.toMap(): the Mac's detect dict, and the phone's own
    // CameraFacts ("camera": identity, target, build and fingerprint).
    final usb = CameraScan.fromMap({
      'stage': 'done',
      'detect': {
        'model_name': 'ILCE-6400',
        'model_code': '0032858730',
        'firmware_version': '2.00',
      },
      'camera': {
        'identity_read': true,
        'model': 'ILCE-6400',
        'model_code': '0032858730',
        'firmware': '2.00',
        'target': 'ilce_6400',
        'catalog': true,
        'build': '8.2.5.7',
        'build_status': 'known',
        'fingerprint': '61e41f02',
      },
    });
    await _pump(
      tester,
      store: store,
      mods: FakeModsBridge(
        ModsCameraStatus(
          state: ModsCameraState.found,
          model: 'ILCE-6400',
          firmware: '2.00',
          usb: usb,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    expect(store.cameraModel, 'ilce_6400');
    expect(store.readings.usb!.build, '8.2.5.7');
    expect(store.readings.usb!.target, 'ilce_6400_8257');
  });

  testWidgets('a USB read that did not get the model code is not the camera', (
    tester,
  ) async {
    final store = MemorySetupStore(
      const SetupState(completed: true, cameraModel: 'ilce_6400a'),
    );
    final usb = CameraScan.fromMap({
      'stage': 'done',
      // The debugger answered, the mass storage side did not: the Mac's
      // detect_camera() then names its default model, a guess, and the
      // phone's facts say the identity was not read.
      'detect': {'model_name': 'ILCE-6400', 'model_code': ''},
      'camera': {
        'identity_read': false,
        'build_status': 'not_read',
        'fingerprint': '61e41f02',
      },
    });
    await _pump(
      tester,
      store: store,
      mods: FakeModsBridge(
        ModsCameraStatus(
          state: ModsCameraState.ready,
          model: 'ILCE-6400',
          usb: usb,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Mods'));
    await tester.pumpAndSettle();
    expect(store.cameraModel, 'ilce_6400a');
    expect(store.readings.isEmpty, isTrue);
  });

  testWidgets('the camera step shows the detected camera and offers it back', (
    tester,
  ) async {
    final store = MemorySetupStore(
      SetupState(
        completed: true,
        readings: CameraReadings(wifi: _wifi('a6e41f02', 1)),
      ),
    );
    await _pump(tester, store: store);
    await _openSetupAt(tester, 'camera');
    expect(
      find.text('Detected over Wi-Fi: ILCE-6400 · FW 2.00 (build 8.2.5.7)'),
      findsOneWidget,
    );
    await _tapText(tester, 'ZV-E10');
    expect(store.cameraModel, 'zv_e10');
    expect(
      find.text(
        'The app read a ILCE-6400 from this camera, not the one chosen here.',
      ),
      findsOneWidget,
    );
    await _tapText(tester, 'Use the ILCE-6400');
    expect(store.cameraModel, 'ilce_6400');
    expect(find.text('Use the ILCE-6400'), findsNothing);
  });

  testWidgets('the install step names the package of the detected build', (
    tester,
  ) async {
    final store = MemorySetupStore(
      SetupState(
        completed: true,
        readings: CameraReadings(wifi: _wifi('a6e41f02', 1)),
      ),
    );
    await _pump(tester, store: store);
    await _openSetupAt(tester, 'install');
    expect(
      find.text(
        'Your camera runs build 8.2.5.7: use the WiFiSync package made for it '
        '(build target ilce_6400_8257).',
      ),
      findsOneWidget,
    );
  });

  testWidgets('without a detected build it explains the two builds', (
    tester,
  ) async {
    await _pump(tester, store: MemorySetupStore());
    await _openSetupAt(tester, 'install');
    expect(
      find.textContaining('two builds: 8.2.6.0, and 8.2.5.7'),
      findsOneWidget,
    );
  });

  testWidgets('a package made for another build than the camera reads is '
      'flagged', (tester) async {
    final store = MemorySetupStore(
      SetupState(
        completed: true,
        readings: CameraReadings(
          wifi: _wifi('a6c5b626', 1),
          usb: CameraIdentities.fromUsb(
            model: 'ILCE-6400',
            firmware: '2.00',
            fingerprint: '61e41f02',
            seenAtMs: 2,
          ),
        ),
      ),
    );
    await _pump(tester, store: store);
    await _openSetupAt(tester, 'install');
    expect(
      find.textContaining(
        'it will not switch on. Install the package for '
        'build 8.2.5.7 (target ilce_6400_8257).',
      ),
      findsOneWidget,
    );
    // The package line follows the camera's own build.
    expect(find.textContaining('runs build 8.2.5.7'), findsOneWidget);
  });

  testWidgets('Settings names the camera and each camera of the history', (
    tester,
  ) async {
    final store = MemorySetupStore(
      SetupState(
        completed: true,
        readings: CameraReadings(wifi: _wifi('a6e41f02', 1)),
      ),
    );
    await _pump(tester, store: store, bridge: _HistoryBridge());
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Your camera'), findsOneWidget);
    expect(
      find.text('ILCE-6400 · FW 2.00 (build 8.2.5.7)\nDetected over Wi-Fi'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.textContaining('Camera a6e41f02'));
    expect(
      find.text('ILCE-6400 · FW 2.00 (build 8.2.5.7) · 12 photos · last on -'),
      findsOneWidget,
    );
    // An id the app does not know: no model is made up.
    expect(find.text('2 photos · last on -'), findsOneWidget);
  });
}
