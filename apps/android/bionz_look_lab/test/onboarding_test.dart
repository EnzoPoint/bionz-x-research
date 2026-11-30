import 'package:bionz_look_lab/l10n/l10n.dart';
import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/onboarding/camera_catalog.dart';
import 'package:bionz_look_lab/onboarding/camera_identity.dart';
import 'package:bionz_look_lab/onboarding/onboarding_flow.dart';
import 'package:bionz_look_lab/onboarding/permission_bridge.dart';
import 'package:bionz_look_lab/onboarding/setup_store.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/setup_fakes.dart';

const _titles = [
  'BIONZ Look Lab',
  'Language',
  'Your camera',
  'Put WiFiSync on the camera',
  'Camera Wi-Fi',
  'Permissions',
  'Film look on arrival',
  'Ready',
];

final _primary = find.byKey(OnboardingFlow.primaryKey);

Future<void> _pump(
  WidgetTester tester, {
  SetupSyncBridge? bridge,
  FakePermissionBridge? permissions,
  MemorySetupStore? store,
  LanguageStore? languages,
  String? language = 'en',
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final s = store ?? MemorySetupStore(SetupState.fresh);
  await tester.pumpWidget(
    BionzLookLabApp(
      bridge: bridge ?? SetupSyncBridge(),
      permissions: permissions ?? FakePermissionBridge(),
      setupStore: s,
      initialSetup: await s.load(),
      languageStore: languages,
      initialLanguage: language,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _next(WidgetTester tester, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.tap(_primary);
    await tester.pumpAndSettle();
  }
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('first launch shows the setup, steps in order', (tester) async {
    await _pump(tester);
    for (final (i, title) in _titles.indexed) {
      expect(find.text(title), findsWidgets, reason: 'step ${i + 1}');
      if (i > 0) expect(find.text('Step ${i + 1} of 8'), findsOneWidget);
      if (i < _titles.length - 1) await _next(tester);
    }
    expect(find.text('Start syncing'), findsOneWidget);
  });

  testWidgets('already set up: the app opens on Home', (tester) async {
    await _pump(tester, store: MemorySetupStore());
    expect(find.text('Set up'), findsNothing);
    expect(find.byTooltip('Home'), findsOneWidget);
  });

  testWidgets('the language step switches the app live and saves it', (
    tester,
  ) async {
    final languages = MemoryLanguageStore();
    await _pump(tester, languages: languages, language: null);
    await _next(tester);
    expect(find.text('Same as the phone (English)'), findsOneWidget);

    await _tapText(tester, 'Français');
    expect(await languages.load(), 'fr');
    expect(find.text('Langue'), findsOneWidget);
    expect(find.text('Étape 2 sur 8'), findsOneWidget);
    expect(find.text('Continuer'), findsOneWidget);

    await _tapText(tester, 'Système');
    expect(await languages.load(), isNull);
    expect(find.text('Language'), findsOneWidget);
  });

  testWidgets('the camera choice is saved and names the camera on Home', (
    tester,
  ) async {
    final store = MemorySetupStore(SetupState.fresh);
    final bridge = SetupSyncBridge();
    await _pump(tester, store: store, bridge: bridge);
    await _next(tester, 2);
    // ILCE-6400 is preselected: the only body WiFiSync supports.
    expect(find.text('Works with WiFiSync'), findsWidgets);
    expect(find.textContaining('8.2.6.0 and 8.2.5.7'), findsOneWidget);
    expect(
      find.textContaining('build 8.2.5.7, including a sync'),
      findsOneWidget,
    );
    expect(find.textContaining('not run on a camera yet'), findsNothing);

    await _tapText(tester, 'ZV-E10');
    expect(store.cameraModel, 'zv_e10');
    expect(find.textContaining("can't send photos to the app"), findsOneWidget);

    // No WiFiSync to install: what works with it instead, then no camera
    // Wi-Fi and no sync permissions (6 steps, not 8).
    await _next(tester);
    expect(find.text('What works with the ZV-E10'), findsOneWidget);
    expect(find.text('Step 4 of 6'), findsOneWidget);
    expect(
      find.textContaining('WiFiSync is not built for the ZV-E10'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Mod Manager has no mods for the ZV-E10'),
      findsOneWidget,
    );
    expect(find.text('Put WiFiSync on the camera'), findsNothing);
    await _next(tester);
    expect(find.text('Film look on arrival'), findsOneWidget);

    // The last step opens the app without syncing, and asks for no Wi-Fi.
    await _next(tester);
    expect(find.text('Step 6 of 6'), findsOneWidget);
    expect(find.textContaining("doesn't run on the ZV-E10"), findsOneWidget);
    expect(find.text('Start syncing'), findsNothing);
    expect(find.text('Camera Wi-Fi'), findsNothing);
    expect(find.text('Permissions'), findsNothing);
    await tester.tap(find.text('Open the app'));
    await tester.pumpAndSettle();

    expect(store.completed, isTrue);
    expect(store.wifiPending, isFalse); // no "Connect your camera" dead end
    expect(bridge.started, isFalse);
    expect(find.text('ZV-E10'), findsOneWidget); // Home camera card
    expect(find.text('No WiFiSync for this camera yet'), findsOneWidget);

    // The card does not start a sync that cannot find anything: it says
    // why, offers another camera, and still lets the user sync anyway.
    await tester.tap(find.text('No WiFiSync for this camera yet'));
    await tester.pumpAndSettle();
    expect(bridge.started, isFalse);
    expect(
      find.text("WiFiSync isn't built for the ZV-E10 yet"),
      findsOneWidget,
    );
    expect(find.text('Chosen in the setup, not detected yet'), findsOneWidget);
    await _tapText(tester, 'Change camera');
    expect(
      find.text('Your camera'),
      findsWidgets,
    ); // the setup, on its camera step
    await _tapText(tester, 'ILCE-6400');
    await tester.tap(find.byTooltip('Close setup'));
    await tester.pumpAndSettle();
    expect(store.cameraModel, 'ilce_6400');
    expect(find.text('Tap to start background sync'), findsOneWidget);
  });

  testWidgets('every camera of the list gets its own path, none a dead end', (
    tester,
  ) async {
    for (final m in CameraCatalog.models) {
      final store = MemorySetupStore(
        SetupState(completed: false, cameraModel: m.id),
      );
      await _pump(tester, store: store);
      await _next(tester, 3);
      if (m.supported) {
        expect(
          find.text('Put WiFiSync on the camera'),
          findsOneWidget,
          reason: m.code,
        );
        expect(find.text('Step 4 of 8'), findsOneWidget, reason: m.code);
        await _next(tester, 4);
        expect(find.text('Start syncing'), findsOneWidget, reason: m.code);
      } else {
        expect(
          find.text('What works with the ${m.code}'),
          findsOneWidget,
          reason: m.code,
        );
        expect(find.text('Step 4 of 6'), findsOneWidget, reason: m.code);
        expect(
          find.textContaining(
            m.hasMods
                ? 'Mod Manager has mods for the ${m.code} at firmware ${m.modsFirmware}'
                : 'Mod Manager has no mods for the ${m.code}',
          ),
          findsOneWidget,
          reason: m.code,
        );
        await _next(tester, 2);
        expect(find.text('Open the app'), findsOneWidget, reason: m.code);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the ILCE-6400A is listed with its mods, not with nothing', (
    tester,
  ) async {
    await _pump(tester);
    await _next(tester, 2);
    expect(find.text('Mods only, from a computer'), findsOneWidget);
    expect(
      find.text('Mods for firmware 1.01, from a computer'),
      findsOneWidget,
    );
  });

  testWidgets('permission states come from the bridge; asking updates them', (
    tester,
  ) async {
    final permissions = FakePermissionBridge(
      const PermissionSnapshot(
        notifications: PermissionState.granted,
        nearbyWifi: PermissionState.denied,
      ),
    );
    final bridge = SetupSyncBridge();
    await _pump(tester, bridge: bridge, permissions: permissions);
    await _next(tester, 5);

    expect(find.text('Nearby Wi-Fi devices'), findsOneWidget);
    expect(find.text('Allowed'), findsOneWidget);
    expect(find.text('Allow'), findsNWidgets(2));
    expect(find.textContaining('Without it'), findsNWidgets(2));
    expect(find.text('Skip for now'), findsOneWidget);

    await tester.tap(find.text('Allow').first);
    await tester.pumpAndSettle();
    expect(permissions.requested, [AppPermission.nearbyWifi]);
    expect(find.text('Allowed'), findsNWidgets(2));

    // The battery exemption goes through the existing bridge call.
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(bridge.batteryRequests, 1);
    expect(find.text('Allowed'), findsNWidgets(3));
    expect(find.textContaining('Without it'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('refused for good: the row opens the settings instead', (
    tester,
  ) async {
    final permissions = FakePermissionBridge(
      const PermissionSnapshot(
        notifications: PermissionState.blocked,
        nearbyWifi: PermissionState.granted,
        wifiIsLocation: true,
      ),
    );
    await _pump(
      tester,
      permissions: permissions,
      bridge: SetupSyncBridge(batteryExempt: true),
    );
    await _next(tester, 5);

    // Android 12 and lower ask for location instead of nearby devices.
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Turned off in Android settings.'), findsOneWidget);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(permissions.settingsOpened, [AppPermission.notifications]);
    expect(permissions.requested, isEmpty);
  });

  testWidgets('steps can be skipped, and so can the whole setup', (
    tester,
  ) async {
    final store = MemorySetupStore(SetupState.fresh);
    final bridge = SetupSyncBridge();
    await _pump(
      tester,
      store: store,
      bridge: bridge,
      permissions: FakePermissionBridge(
        const PermissionSnapshot(
          notifications: PermissionState.denied,
          nearbyWifi: PermissionState.denied,
        ),
      ),
    );
    await _next(tester, 5);
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.text('Film look on arrival'), findsOneWidget);
    await _next(tester);
    expect(find.text('0 of 3 allowed'), findsOneWidget);

    // Back to the start, then skip everything.
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Skip setup'));
    await tester.pumpAndSettle();
    expect(store.completed, isTrue);
    expect(store.wifiPending, isTrue);
    expect(find.text('Connect your camera'), findsOneWidget);
    expect(bridge.started, isFalse);
    expect(find.byTooltip('Home'), findsOneWidget);
  });

  testWidgets('finishing starts the sync like the Home card and is saved', (
    tester,
  ) async {
    final store = MemorySetupStore(SetupState.fresh);
    final bridge = SetupSyncBridge();
    await _pump(tester, store: store, bridge: bridge);
    await _next(tester, 6);
    // The look picked here is the auto-apply look.
    await _tapText(tester, 'CineStill 800T');
    expect(bridge.catalog.autoApplyPresetId, 'builtin_cinestill_800t');
    await _next(tester);
    expect(find.text('CineStill 800T'), findsOneWidget); // summary

    await tester.tap(find.text('Start syncing'));
    await tester.pumpAndSettle();
    expect(bridge.started, isTrue);
    expect(store.completed, isTrue);
    expect(store.cameraModel, CameraCatalog.defaultModel.id);
    expect(find.text('ILCE-6400'), findsOneWidget);
    expect(find.byTooltip('Home'), findsOneWidget);
  });

  testWidgets('the summary goes back to a step', (tester) async {
    await _pump(tester);
    await _next(tester, 7);
    await tester.tap(find.text('Change').at(2)); // Camera Wi-Fi
    await tester.pumpAndSettle();
    expect(find.text('Camera Wi-Fi'), findsOneWidget);
    expect(find.text('Step 5 of 8'), findsOneWidget);
  });

  testWidgets('the Wi-Fi step saves with the Settings rules', (tester) async {
    final bridge = SetupSyncBridge();
    await _pump(tester, bridge: bridge);
    await _next(tester, 4);
    expect(find.text('A6400-5G-SYNC'), findsWidgets); // prefilled + diagram

    await tester.enterText(find.byType(EditableText).first, '  MY-CAM ');
    await tester.enterText(find.byType(EditableText).at(1), '');
    await tester.pump();
    expect(find.text('MY-CAM'), findsOneWidget); // diagram follows typing

    // The switch saves at once.
    await tester.tap(find.text('Join the camera Wi-Fi automatically'));
    await tester.pumpAndSettle();
    expect(bridge.config.autoSuggestWifi, isFalse);

    await _next(tester);
    expect(find.text('Permissions'), findsOneWidget);
    // Trimmed name; an empty password keeps the saved one.
    expect(bridge.config.ssid, 'MY-CAM');
    expect(bridge.config.psk, 'a6400-wifisync');
    expect(bridge.config.autoSuggestWifi, isFalse);

    // Defaults come back with one tap.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Use defaults');
    expect(find.text('A6400-5G-SYNC'), findsWidgets);
  });

  testWidgets('the Wi-Fi step connects to the camera, saving typed fields '
      'first', (tester) async {
    final bridge = SetupSyncBridge();
    await _pump(tester, bridge: bridge);
    await _next(tester, 4);
    await tester.enterText(find.byType(EditableText).first, 'CAM-2');
    await tester.pump();
    await _tapText(tester, "Connect to the camera's Wi-Fi");
    expect(bridge.calls, ['save:CAM-2', 'join']);

    // The outcome comes back in the snapshot.
    bridge.link(CameraLinkState.connected);
    await tester.pumpAndSettle();
    expect(find.textContaining('Connected to CAM-2'), findsOneWidget);
    bridge.link(CameraLinkState.notFound);
    await tester.pumpAndSettle();
    expect(find.textContaining('CAM-2 was not found'), findsOneWidget);
  });

  testWidgets('the Wi-Fi step can be set up later: nothing saved or joined', (
    tester,
  ) async {
    // Home ends up looking for the camera: its status dot breathes forever.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final store = MemorySetupStore(SetupState.fresh);
    final bridge = SetupSyncBridge();
    await _pump(tester, store: store, bridge: bridge);
    await _next(tester, 4);
    // Typed but left for later: never saved, and no join.
    await tester.enterText(find.byType(EditableText).first, 'TYPED-ONLY');
    await tester.pump();
    await tester.tap(find.text('Set up later'));
    await tester.pumpAndSettle();
    expect(find.text('Permissions'), findsOneWidget);
    expect(bridge.joins, 0);
    expect(bridge.config.ssid, 'A6400-5G-SYNC');
    // First run: the automatic join (on by default) is turned off.
    expect(bridge.config.autoSuggestWifi, isFalse);
    expect(bridge.calls, ['save:A6400-5G-SYNC']);

    // The summary says it is left to do; there is nothing to sync yet.
    await _next(tester, 2);
    expect(find.text('To do later'), findsOneWidget);
    expect(find.textContaining('connect it from Home'), findsOneWidget);
    expect(find.text('Start syncing'), findsNothing);
    await tester.tap(find.text('Open the app'));
    await tester.pumpAndSettle();
    expect(bridge.started, isFalse);
    expect(store.completed, isTrue);
    expect(store.wifiPending, isTrue);

    // Home: one calm hint, which opens Settings > Camera connection.
    expect(find.text('Connect your camera'), findsOneWidget);
    await tester.tap(find.text('Connect your camera'));
    await tester.pumpAndSettle();
    expect(find.text('Camera connection'), findsOneWidget);

    // Once the phone reaches the camera, the hint is gone for good.
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    bridge.link(CameraLinkState.connected);
    await tester.pumpAndSettle();
    expect(find.text('Connect your camera'), findsNothing);
    expect(store.wifiPending, isFalse);
  });

  testWidgets('the summary link brings the Wi-Fi step back; Continue there '
      'makes it done', (tester) async {
    await _pump(tester);
    await _next(tester, 4);
    await tester.tap(find.text('Set up later'));
    await tester.pumpAndSettle();
    await _next(tester, 2);
    await tester.tap(find.text('Set up'));
    await tester.pumpAndSettle();
    expect(find.text('Camera Wi-Fi'), findsOneWidget);
    await _next(tester, 3);
    expect(find.text('To do later'), findsNothing);
    expect(find.text('A6400-5G-SYNC'), findsOneWidget);
    expect(find.text('Start syncing'), findsOneWidget);
  });

  testWidgets('a replayed setup that leaves Wi-Fi for later keeps the saved '
      'settings', (tester) async {
    final bridge = SetupSyncBridge();
    await _pump(tester, store: MemorySetupStore(), bridge: bridge);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Transfer'), const Offset(0, -4000));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Open');
    await _next(tester, 4);
    await tester.tap(find.text('Set up later'));
    await tester.pumpAndSettle();
    expect(bridge.config.autoSuggestWifi, isTrue);
    expect(bridge.saved, isEmpty);
  });

  testWidgets('without a skipped Wi-Fi, Home shows no hint', (tester) async {
    await _pump(tester, store: MemorySetupStore());
    expect(find.text('Connect your camera'), findsNothing);
  });

  testWidgets('a password Android cannot use is flagged', (tester) async {
    await _pump(tester);
    await _next(tester, 4);
    await tester.enterText(find.byType(EditableText).at(1), 'short');
    await tester.pump();
    expect(
      find.text(
        'A Wi-Fi password has 8 to 63 characters, without accented letters.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the install guide opens the repository page', (tester) async {
    final permissions = FakePermissionBridge();
    await _pump(tester, permissions: permissions);
    await _next(tester, 3);
    await _tapText(tester, 'Open the install guide');
    expect(permissions.urls, [CameraCatalog.installGuideUrl]);

    permissions.urlOpens = false;
    await _tapText(tester, 'Open the install guide');
    expect(find.textContaining("Couldn't open the link"), findsOneWidget);
  });

  testWidgets('Settings replays the setup; closing it returns to the app', (
    tester,
  ) async {
    final store = MemorySetupStore();
    await _pump(tester, store: store);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Transfer'), const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(find.text('Run the setup again'), findsOneWidget);
    expect(find.textContaining('Camera: ILCE-6400.'), findsOneWidget);
    await _tapText(tester, 'Open');

    expect(find.text('Set up'), findsOneWidget);
    expect(find.text('Skip setup'), findsNothing); // replay: close instead
    await tester.tap(find.byTooltip('Close setup'));
    await tester.pumpAndSettle();
    expect(find.text('Set up'), findsNothing);
    expect(find.byTooltip('Home'), findsOneWidget);
    expect(store.completed, isTrue);

    // Android back on a later step goes one step back, then closes.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Transfer'), const Offset(0, -4000));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Open');
    await _next(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Set up'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Set up'), findsNothing);
  });

  testWidgets('with animations off, the next step shows at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester);
    await tester.tap(_primary);
    await tester.pump();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Set up'), findsNothing);
    for (final fade in tester.widgetList<FadeTransition>(
      find.ancestor(
        of: find.text('Language'),
        matching: find.byType(FadeTransition),
      ),
    )) {
      expect(fade.opacity.value, 1);
    }
  });

  for (final size in const [Size(393, 852), Size(932, 704), Size(704, 932)]) {
    for (final language in const ['en', 'fr']) {
      testWidgets('every step fits ${size.width.toInt()}x'
          '${size.height.toInt()} ($language)', (tester) async {
        await _pump(
          tester,
          size: size,
          language: language,
          permissions: FakePermissionBridge(
            const PermissionSnapshot(
              notifications: PermissionState.blocked,
              nearbyWifi: PermissionState.denied,
            ),
          ),
        );
        for (var i = 0; i < 7; i++) {
          await _next(tester);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  group('saved through the app channel', () {
    const channel = MethodChannel('com.bionz.looklab/sync');
    final calls = <MethodCall>[];
    Map<String, Object?> prefs = {};

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls.clear();
      prefs = {'completed': false, 'cameraModel': null};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            final args = call.arguments as Map?;
            switch (call.method) {
              case 'getSetupState':
                return prefs;
              case 'setOnboardingCompleted':
                prefs['completed'] = args!['completed'];
              case 'setCameraModel':
                prefs['cameraModel'] = args!['model'];
              case 'getPermissionStates':
                return {
                  'sdk': 31,
                  'notifications': 'granted',
                  'nearbyWifi': 'blocked',
                  'nearbyWifiKind': 'location',
                };
              case 'openUrl':
                return true;
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('setup flag and camera model', () async {
      final store = ChannelSetupStore();
      expect((await store.load()).completed, isFalse);
      await store.saveCameraModel('ilce_6400');
      await store.saveCompleted(true);
      final state = await loadSetupState(store);
      expect(state.completed, isTrue);
      expect(state.cameraModel, 'ilce_6400');
    });

    test('permission states and links', () async {
      const permissions = ChannelPermissionBridge();
      final snap = await permissions.check();
      expect(snap.notifications, PermissionState.granted);
      expect(snap.nearbyWifi, PermissionState.blocked);
      expect(snap.wifiIsLocation, isTrue);
      expect(await permissions.openUrl(CameraCatalog.installGuideUrl), isTrue);
      expect(calls.last.arguments, {'url': CameraCatalog.installGuideUrl});
    });
  });

  test('a broken store never traps the app in the setup', () async {
    expect((await loadSetupState(_BrokenStore())).completed, isTrue);
  });

  test('the compatibility list follows the repository', () {
    final supported = CameraCatalog.models.where((m) => m.supported).toList();
    expect(supported.map((m) => m.code), ['ILCE-6400']);
    expect(CameraCatalog.supportedBuilds, ['8.2.6.0', '8.2.5.7']);
    // Every body of src/a6400/targets/catalog.py, once.
    expect(CameraCatalog.models.map((m) => m.code).toSet(), {
      'ILCE-6400',
      'ILCE-6400A',
      'ZV-E10',
      'ILCE-6100',
      'ILCE-6600',
      'ILCE-7C',
      'ILCE-7M3',
      'ILCE-7RM4A',
      'ILCE-6000',
    });
    // ILCE-6400 keeps the existing local photo slot.
    expect(CameraCatalog.defaultModel.localAsset, 'assets/local/a6400.png');
    expect(CameraCatalog.byId('zv_e10')!.localAsset, 'assets/local/zv-e10.png');
  });
}

class _BrokenStore implements SetupStore {
  @override
  Future<SetupState> load() async => throw const FormatException('bad prefs');

  @override
  Future<void> saveCameraModel(String? id) async {}

  @override
  Future<void> saveCompleted(bool completed) async {}

  @override
  Future<void> saveWifiPending(bool pending) async {}

  @override
  Future<void> saveCameraReadings(CameraReadings readings) async {}
}
