import 'package:flutter/services.dart';

import '../models/phone_mods.dart';
import 'usb_scan_bridge.dart';

/// The answer to a custom .mod import: added, refused with the Mac's own
/// reason, or cancelled; with the state after it.
class CustomImport {
  const CustomImport(this.state, {this.added, this.error});

  final PhoneModsState state;
  final CustomModEntry? added;
  final String? error;

  bool get cancelled => added == null && error == null;
}

/// The phone's mod catalog on the native side: files in this build, custom
/// .mod files, the install preview and the install itself.
abstract class PhoneModsBridge {
  const PhoneModsBridge();

  Future<PhoneModsState> state();

  /// Android's file picker, then the Mac's "+ Add Custom .mod" checks.
  Future<CustomImport> importCustomMod();

  Future<PhoneModsState> removeCustomMod(String id);

  /// plan_install() for [mods] (ids in order) on [camera] (detect_camera() keys).
  Future<ModPlanPreview> planMods(
    List<String> mods,
    Map<String, Object?> camera,
  );

  /// Mod Loader v2 once, then the confirmed plan, in one USB session.
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required ModPlanPreview confirmed,
    required bool acknowledged,
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  });
}

/// com.bionz.looklab/mods_catalog, and installMods() on com.bionz.looklab/mods.
class PlatformPhoneModsBridge extends PhoneModsBridge {
  const PlatformPhoneModsBridge([this.usb = const PlatformUsbScanBridge()]);

  final UsbScanBridge usb;

  static const MethodChannel _channel = MethodChannel(
    'com.bionz.looklab/mods_catalog',
  );

  Future<Map<dynamic, dynamic>> _call(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>(method, args) ??
          const {};
    } on MissingPluginException {
      return const {'error': 'Only available in the Android app.'};
    } on PlatformException catch (e) {
      return {'error': '${e.code}: ${e.message ?? ''}'};
    }
  }

  @override
  Future<PhoneModsState> state() async =>
      PhoneModsState.fromMap(await _call('catalogState'));

  @override
  Future<CustomImport> importCustomMod() async {
    final m = await _call('importCustomMod');
    return CustomImport(
      PhoneModsState.fromMap(m),
      added: m['added'] is Map
          ? CustomModEntry.fromMap(m['added'] as Map)
          : null,
      error: m['error'] as String?,
    );
  }

  @override
  Future<PhoneModsState> removeCustomMod(String id) async =>
      PhoneModsState.fromMap(await _call('removeCustomMod', {'id': id}));

  @override
  Future<ModPlanPreview> planMods(
    List<String> mods,
    Map<String, Object?> camera,
  ) async {
    final m = await _call('planMods', {'mods': mods, 'camera': camera});
    final error = m['error'];
    return error is String
        ? ModPlanPreview.failed(error)
        : ModPlanPreview.fromMap(m);
  }

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required ModPlanPreview confirmed,
    required bool acknowledged,
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) => usb.installMods(
    mods: mods,
    push: confirmed.push,
    remove: confirmed.remove,
    acknowledged: acknowledged,
    fallbackModel: fallbackModel,
    onProgress: onProgress,
  );
}
