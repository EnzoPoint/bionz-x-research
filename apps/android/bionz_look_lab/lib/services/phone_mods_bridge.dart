import 'dart:async';

import 'package:flutter/services.dart';

import '../models/phone_mods.dart';
import 'usb_scan_bridge.dart';

/// The answer to a custom .mod import: added, refused with the Mac's own
/// reason, or cancelled; with the state after it.
class CustomImport {
  const CustomImport(this.state, {this.added, this.error, this.errorCode});

  final PhoneModsState state;
  final CustomModEntry? added;
  final String? error;

  /// The native side's code of [error] (ModsErrors.importCode).
  final String? errorCode;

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

  /// plan_install() for [mods] (ids in order) on the last camera read.
  Future<ModPlanPreview> planMods(List<String> mods);

  /// The Mac's start_install() of the plan [planMods] showed for [mods]:
  /// Mod Loader v2 once, then that plan, in one USB session. [acknowledged]
  /// is the owner's own tick for the plan's warnings.
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
    void Function(ModInstallProgress)? onProgress,
  });

  /// Fires when the native side changed the custom mods on its own (a file
  /// picked while the app was being recreated).
  Stream<void> get changes => const Stream.empty();
}

/// com.bionz.looklab/mods_catalog, and installMods() on com.bionz.looklab/mods.
class PlatformPhoneModsBridge extends PhoneModsBridge {
  const PlatformPhoneModsBridge([this.usb = const PlatformUsbScanBridge()]);

  final UsbScanBridge usb;

  static const MethodChannel _channel = MethodChannel(
    'com.bionz.looklab/mods_catalog',
  );

  static final StreamController<void> _changes =
      StreamController<void>.broadcast(
        onListen: () => _channel.setMethodCallHandler((call) async {
          if (call.method == 'customModsChanged') _changes.add(null);
        }),
      );

  @override
  Stream<void> get changes => _changes.stream;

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
      errorCode: m['error_code'] as String?,
    );
  }

  @override
  Future<PhoneModsState> removeCustomMod(String id) async =>
      PhoneModsState.fromMap(await _call('removeCustomMod', {'id': id}));

  @override
  Future<ModPlanPreview> planMods(List<String> mods) async =>
      ModPlanPreview.fromMap(await usb.planMods(mods));

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
    void Function(ModInstallProgress)? onProgress,
  }) => usb.installMods(
    mods: mods,
    acknowledged: acknowledged,
    onProgress: onProgress,
  );
}
