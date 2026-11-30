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

  /// plan_install() of [mods] (catalog ids and `custom:<file>`) on the last
  /// read, plus "phone_blockers". Nothing is sent to the camera.
  Future<Map<dynamic, dynamic>> planMods(List<String> mods) async => const {
    'blocking_errors': ['Installing is not available here.'],
  };

  /// The Mac's start_install() of the plan [planMods] showed for the same
  /// [mods]. [acknowledged]: the owner's own tick for the plan's warnings
  /// (the Mac's confirmed_permanent).
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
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
  Future<Map<dynamic, dynamic>> planMods(List<String> mods) async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>('planMods', {
            'mods': mods,
          }) ??
          const {
            'blocking_errors': ['No answer from the USB layer.'],
          };
    } on MissingPluginException {
      return const {
        'blocking_errors': ['USB is only available in the Android app.'],
      };
    } on PlatformException catch (e) {
      return {
        'blocking_errors': ['${e.code}: ${e.message ?? ''}'],
        'blocking_error_codes': [e.code == 'BUSY' ? 'busy' : 'generic'],
      };
    }
  }

  @override
  Future<ModInstallResult> installMods({
    required List<String> mods,
    required bool acknowledged,
    void Function(ModInstallProgress)? onProgress,
  }) async {
    final sub = _progress.stream.listen(onProgress);
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'installMods',
        {'mods': mods, 'acknowledged': acknowledged},
      );
      return raw == null
          ? ModInstallResult.failed('No answer from the USB layer.')
          : ModInstallResult.fromMap(raw);
    } on MissingPluginException {
      return ModInstallResult.failed(
        'USB is only available in the Android app.',
      );
    } on PlatformException catch (e) {
      return ModInstallResult.failed(
        '${e.code}: ${e.message ?? ''}',
        code: e.code == 'BUSY' ? 'busy' : 'generic',
      );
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
