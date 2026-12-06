import 'package:bionz_look_lab/licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('FFmpeg notice and LGPL text are in the licence list', () async {
    registerBundledLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    final ffmpeg = entries.where((e) => e.packages.contains('FFmpeg')).toList();
    expect(ffmpeg, hasLength(1));
    final text = ffmpeg.single.paragraphs.map((p) => p.text).join('\n');
    expect(text, contains('FFmpeg 9.0.3'));
    expect(text, contains('GNU LESSER GENERAL PUBLIC LICENSE'));
    expect(text, contains('Version 2.1'));
  });
}
