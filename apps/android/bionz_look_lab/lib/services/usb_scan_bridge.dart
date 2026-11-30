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
}

class PlatformUsbScanBridge extends UsbScanBridge {
  const PlatformUsbScanBridge();

  static const MethodChannel _channel = MethodChannel('com.bionz.looklab/mods');

  static final StreamController<void> _changes =
      StreamController<void>.broadcast(onListen: _listen);

  static void _listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'usbChanged') _changes.add(null);
    });
  }

  @override
  Stream<void> get changes => _changes.stream;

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
