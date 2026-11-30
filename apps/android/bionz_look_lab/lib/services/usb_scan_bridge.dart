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

  /// The Mac's execute_install() of the last scan's plan.
  Future<ModInstallResult> installTouchMod({
    void Function(ModInstallProgress)? onProgress,
  }) async => ModInstallResult.failed('Installing is not available here.');

  /// Shares the receipts and logs kept on the phone; how many files.
  Future<int> exportReceipts() async => 0;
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
    void Function(ModInstallProgress)? onProgress,
  }) async {
    final sub = _progress.stream.listen(onProgress);
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'installTouchMod',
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
  Future<int> exportReceipts() async {
    try {
      return await _channel.invokeMethod<int>('exportReceipts') ?? 0;
    } on MissingPluginException {
      return 0;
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
