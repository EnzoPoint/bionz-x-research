// Golden screenshots of Settings > Camera connection with "Connect to the
// camera's Wi-Fi", in the states a camera owner meets most: before the
// first tap, connected, looking for the camera, and not joined. Phone size,
// bundled fonts, macOS only like the other goldens.
//
// Regenerate:  flutter test --update-goldens test/camera_wifi_golden_test.dart
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:bionz_look_lab/main.dart';
import 'package:bionz_look_lab/services/camera_wifi.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/join_fakes.dart';
import 'support/local_images_guard.dart';

final _skip = !Platform.isMacOS;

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

void main() {
  if (!committedGoldensMayRun()) return;
  setUpAll(_loadFonts);

  const scenes = {
    'idle': CameraLinkState.idle,
    'connected': CameraLinkState.connected,
    'searching': CameraLinkState.searching,
    'not_joined': CameraLinkState.notJoined,
  };
  for (final language in const ['en', 'fr']) {
    for (final MapEntry(key: name, value: state) in scenes.entries) {
      if (language == 'fr' && state != CameraLinkState.notJoined) continue;
      final file = language == 'en'
          ? 'camera_wifi_$name'
          : 'fr_camera_wifi_$name';
      testWidgets('phone $file', skip: _skip, (tester) async {
        // The round-4 searching dot breathes forever: capture it still.
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        tester.view.physicalSize = const Size(393, 852) * 2;
        tester.view.devicePixelRatio = 2;
        tester.view.padding = const FakeViewPadding(top: 56, bottom: 36);
        tester.view.viewPadding = const FakeViewPadding(top: 56, bottom: 36);
        addTearDown(tester.view.reset);
        // The searching status dot breathes forever; capture it still.
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final bridge = JoinBridge();
        await tester.pumpWidget(
          BionzLookLabApp(bridge: bridge, initialLanguage: language),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip(language == 'en' ? 'Settings' : 'Réglages'),
        );
        await tester.pumpAndSettle();
        bridge.link(state);
        await tester.pumpAndSettle();
        // The panel sits under the Wi-Fi fields: scroll it into view.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(BionzLookLabApp),
          matchesGoldenFile('goldens/phone/$file.png'),
        );
      });
    }
  }
}
