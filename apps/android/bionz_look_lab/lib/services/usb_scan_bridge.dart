import 'dart:async';

import 'package:flutter/services.dart';

import '../models/usb_scan.dart';

export '../models/usb_scan.dart';

/// Read-only camera access over USB: the com.bionz.looklab/mods channel.
abstract class UsbScanBridge {
  const UsbScanBridge();

  /// The read-only scan behind "Detect camera".
  Future<CameraScan> scanCamera();

  /// Passive check: USB device list only, nothing sent to the camera.
  Future<CameraScan> peekCamera() => scanCamera();

  /// Fires when a USB device is plugged in or out.
  Stream<void> get changes => const Stream.empty();

  /// Installs Mod Loader v2 and MenuTouchFull.mod into the camera's RAM.
  Future<ModInstallResult> installTouchMod({
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) async => ModInstallResult.failed('Installing is not available here.');

  /// Installs Mod Loader v2 once, then the plan of [mods] (ids in order):
  /// [push] and [remove] are the file names the confirmed preview listed.
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required List<String> push,
    required List<String> remove,
    required bool acknowledged,
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) async => ModInstallResult.failed('Installing is not available here.');
}

class PlatformUsbScanBridge extends UsbScanBridge {
  const PlatformUsbScanBridge();

  static const MethodChannel _channel = MethodChannel('com.bionz.looklab/mods');

  static final StreamController<void> _changes =
      StreamController<void>.broadcast(onListen: _listen);
  static final StreamController<ModInstallProgress> _progress =
      StreamController<ModInstallProgress>.broadcast(onListen: _listen);

  static void _listen() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'usbChanged':
          _changes.add(null);
        case 'installProgress':
          if (call.arguments is Map) {
            _progress.add(ModInstallProgress.fromMap(call.arguments as Map));
          }
      }
    });
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<ModInstallResult> installTouchMod({
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) async {
    final sub = _progress.stream.listen(onProgress);
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'installTouchMod',
        {'fallbackModel': fallbackModel},
      );
      return raw == null
          ? ModInstallResult.failed('No answer from the USB layer.')
          : ModInstallResult.fromMap(raw);
    } on MissingPluginException {
      return ModInstallResult.failed(
        'USB is only available in the Android app.',
      );
    } on PlatformException catch (e) {
      return ModInstallResult.failed('${e.code}: ${e.message ?? ''}');
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required List<String> push,
    required List<String> remove,
    required bool acknowledged,
    String? fallbackModel,
    void Function(ModInstallProgress)? onProgress,
  }) => _install('installMods', {
    'mods': mods,
    'push': push,
    'remove': remove,
    'acknowledged': acknowledged,
    'fallbackModel': fallbackModel,
  }, onProgress);

  Future<ModInstallResult> _install(
    String method,
    Map<String, Object?> args,
    void Function(ModInstallProgress)? onProgress,
  ) async {
    final sub = _progress.stream.listen(onProgress);
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        method,
        args,
      );
      return raw == null
          ? ModInstallResult.failed('No answer from the USB layer.')
          : ModInstallResult.fromMap(raw);
    } on MissingPluginException {
      return ModInstallResult.failed(
        'USB is only available in the Android app.',
      );
    } on PlatformException catch (e) {
      return ModInstallResult.failed('${e.code}: ${e.message ?? ''}');
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<CameraScan> scanCamera() => _call('scanCamera');

  @override
  Future<CameraScan> peekCamera() => _call('peekCamera');

  Future<CameraScan> _call(String method) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(method);
      return raw == null
          ? CameraScan.failed('No answer from the USB layer.')
          : CameraScan.fromMap(raw);
    } on MissingPluginException {
      return CameraScan.failed('USB is only available in the Android app.');
    } on PlatformException catch (e) {
      return CameraScan.failed('${e.code}: ${e.message ?? ''}');
    }
  }
}
