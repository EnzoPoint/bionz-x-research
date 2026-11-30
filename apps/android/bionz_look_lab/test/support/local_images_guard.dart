// Committed goldens must never show a local-only image.
//
// assets/local/ holds third-party photos for a private preview build (see
// assets/local/README.md), and pubspec.yaml bundles that folder with the app,
// tests included. A golden rendered while one is there shows it, and
// `--update-goldens` would write it into a committed PNG.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _image = RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false);

/// The local-only images a test could load: those in assets/local/, and those
/// still in the test asset bundle from an earlier run (flutter test copies the
/// folder there and never deletes a file from it).
List<String> localOnlyImages() {
  final bundle = Platform.environment['UNIT_TEST_ASSETS'];
  final images = <String>[];
  for (final path in [
    'assets/local',
    if (bundle != null) '$bundle/assets/local',
  ]) {
    final dir = Directory(path);
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (_image.hasMatch(f.path)) images.add(f.path);
    }
  }
  return images..sort();
}

/// True when the committed goldens of a test file may run. Otherwise one
/// failing test names the images, and the caller registers no golden test, so
/// `--update-goldens` writes nothing.
bool committedGoldensMayRun() {
  final images = localOnlyImages();
  if (images.isEmpty) return true;
  test('no local-only image is bundled with committed goldens', () {
    fail(
      'Local-only images would be rendered into committed goldens:\n'
      '${images.map((p) => '  $p').join('\n')}\n'
      'Move them out of assets/local/ and delete build/unit_test_assets/ '
      '(it keeps old copies), then run the goldens again. To see the local '
      'images, render the git-ignored local preview instead:\n'
      '  flutter test --update-goldens --dart-define=LOCAL_PREVIEW=true '
      'test/screens_golden_test.dart',
    );
  });
  return false;
}
