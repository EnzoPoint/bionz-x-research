// Golden screenshots of every first-run setup step, for design review: a
// 393 x 852 phone and the unfolded foldable in landscape (932 x 704).
// Rendered with the bundled fonts; no local preview image is bundled, so
// the camera is the painted one and the prints show film speeds, except in
// "welcome_replay", which uses the synthetic sample photos (TEST ASSET) as
// the user's own synced photos. macOS only, like the other goldens.
//
// Regenerate:  flutter test --update-goldens test/onboarding_golden_test.dart
// Portrait foldable too (704 x 932, git-ignored test/goldens/local/):
//   flutter test --update-goldens --dart-define=ALL_SIZES=true \
//     test/onboarding_golden_test.dart
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/onboarding/onboarding_flow.dart';
import 'package:bionz_look_lab/onboarding/permission_bridge.dart';
import 'package:bionz_look_lab/onboarding/setup_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/local_images_guard.dart';
import 'support/setup_fakes.dart';

const _allSizes = bool.fromEnvironment('ALL_SIZES');
final _skip = !Platform.isMacOS;

class _Window {
  const _Window(this.name, this.size, this.dpr, this.top, this.bottom);

  final String name;
  final Size size;
  final double dpr;
  final double top;
  final double bottom;
}

const _phone = _Window('phone', Size(393, 852), 2.0, 28, 18);
const _landscape = _Window('landscape', Size(932, 704), 1.25, 24, 16);
const _portrait = _Window('portrait', Size(704, 932), 1.25, 24, 16);

const _steps = [
  'welcome',
  'language',
  'camera',
  'install',
  'wifi',
  'permissions',
  'look',
  'done',
];

Future<void> _loadFonts() async {
  final manifest = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  ) as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// Lets thumbnails decode for real.
Future<void> _settleImages(WidgetTester tester) async {
  for (var pass = 0; pass < 3; pass++) {
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e, onError: (_, _) {});
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pumpAndSettle();
  }
}

Future<void> _pumpSetup(
  WidgetTester tester,
  _Window w, {
  String language = 'en',
  bool replay = false,
}) async {
  tester.view.physicalSize = w.size * w.dpr;
  tester.view.devicePixelRatio = w.dpr;
  tester.view.padding = FakeViewPadding(
    top: w.top * w.dpr,
    bottom: w.bottom * w.dpr,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: w.top * w.dpr,
    bottom: w.bottom * w.dpr,
  );
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    BionzLookLabApp(
      bridge: SetupSyncBridge(withPhotos: replay),
      initialLanguage: language,
      initialSetup: replay ? SetupState.done : SetupState.fresh,
      // A mix, so both renderings show: one allowed, one to ask, and the
      // battery exemption still to allow.
      permissions: FakePermissionBridge(
        const PermissionSnapshot(
          notifications: PermissionState.granted,
          nearbyWifi: PermissionState.denied,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (replay) {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Transfer'), const Offset(0, -4000));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }
  await _settleImages(tester);
}

Future<void> _advance(WidgetTester tester, int steps) async {
  for (var i = 0; i < steps; i++) {
    await tester.tap(find.byKey(OnboardingFlow.primaryKey));
    await tester.pumpAndSettle();
  }
  await _settleImages(tester);
}

Future<void> _expect(_Window w, String name) => expectLater(
  find.byType(BionzLookLabApp),
  matchesGoldenFile(
    w == _portrait
        ? 'goldens/local/onboarding/${w.name}/$name.png'
        : 'goldens/onboarding/${w.name}/$name.png',
  ),
);

void main() {
  if (!committedGoldensMayRun()) return;
  setUpAll(_loadFonts);

  for (final w in [_phone, _landscape, if (_allSizes) _portrait]) {
    for (final (i, step) in _steps.indexed) {
      final name = '${(i + 1).toString().padLeft(2, '0')}_$step';
      testWidgets('${w.name} $name', skip: _skip, (tester) async {
        await _pumpSetup(tester, w);
        await _advance(tester, i);
        await _expect(w, name);
      });
    }

    testWidgets('${w.name} done_wifi_later', skip: _skip, (tester) async {
      await _pumpSetup(tester, w);
      await _advance(tester, 4);
      await tester.tap(find.text('Set up later'));
      await tester.pumpAndSettle();
      await _advance(tester, 2);
      await _expect(w, '08_done_wifi_later');
    });

    testWidgets('${w.name} home_connect_hint', skip: _skip, (tester) async {
      await _pumpSetup(tester, w);
      await _advance(tester, 4);
      await tester.tap(find.text('Set up later'));
      await tester.pumpAndSettle();
      await _advance(tester, 2);
      await tester.tap(find.text('Open the app'));
      await tester.pumpAndSettle();
      await _settleImages(tester);
      await _expect(w, '09_home_connect_hint');
    });

    testWidgets('${w.name} welcome_replay', skip: _skip, (tester) async {
      await _pumpSetup(tester, w, replay: true);
      await _expect(w, '01_welcome_replay');
    });

    // An unsupported body: the camera step says so plainly.
    testWidgets('${w.name} camera_not_supported', skip: _skip, (tester) async {
      await _pumpSetup(tester, w);
      await _advance(tester, 2);
      await tester.ensureVisible(find.text('ILCE-7M3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ILCE-7M3'));
      await tester.pumpAndSettle();
      await tester.drag(find.text('ILCE-7M3').last, const Offset(0, 4000));
      await tester.pumpAndSettle();
      await _expect(w, '03_camera_not_supported');
    });

    // No WiFiSync for it: what works with it, in place of the install.
    testWidgets('${w.name} compat_mods_only', skip: _skip, (tester) async {
      await _pumpSetup(tester, w);
      await _advance(tester, 2);
      await tester.ensureVisible(find.text('ILCE-6400A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ILCE-6400A'));
      await tester.pumpAndSettle();
      await _advance(tester, 1);
      await _expect(w, '04_compat_mods_only');
    });
  }

  // French: the steps with the most copy, on the phone.
  for (final (i, step) in _steps.indexed) {
    if (!const {'welcome', 'install', 'permissions'}.contains(step)) continue;
    final name = 'fr_${(i + 1).toString().padLeft(2, '0')}_$step';
    testWidgets('phone $name', skip: _skip, (tester) async {
      await _pumpSetup(tester, _phone, language: 'fr');
      await _advance(tester, i);
      await _expect(_phone, name);
    });
  }
}
