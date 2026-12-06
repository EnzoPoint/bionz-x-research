import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the licences of bundled native code that Flutter does not list by itself
/// (FFmpeg for the ProRes export, LGPL 2.1) to the app's licence list.
void registerBundledLicenses({AssetBundle? bundle}) {
  final assets = bundle ?? rootBundle;
  LicenseRegistry.addLicense(() async* {
    final notice = await assets.loadString('assets/licenses/FFmpeg-NOTICE.txt');
    final lgpl = await assets.loadString('assets/licenses/FFmpeg-LGPL-2.1.txt');
    yield LicenseEntryWithLineBreaks(const ['FFmpeg'], '$notice\n\n$lgpl');
  });
}
