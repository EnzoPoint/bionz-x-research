import 'package:flutter/services.dart';

/// Result of the read-only USB camera scan (native ScanReport.toMap()).
class CameraScan {
  const CameraScan({
    required this.stage,
    this.message,
    this.usbVendorId,
    this.usbProductId,
    this.usbDevices = const [],
    this.inquiry,
    this.model,
    this.productCode,
    this.modelError,
    this.firmwareNote,
    this.debuggerReachable = false,
    this.debuggerVersion,
    this.debuggerError,
    this.debuggerProblems = const [],
    this.usbStateNote,
    this.imElfPid,
    this.imElfNote,
    this.uptimeSeconds,
    this.viewBias,
    this.testcmdBias,
    this.hookStateNote,
    this.tmpBtMount,
    this.tmpBtIsRam,
    this.modLoaderStaged,
    this.modLoaderLogTail,
    this.pocModName,
    this.pocModStaged,
    this.pocModMatchesRelease,
    this.commandsSent = const {},
    this.log = const [],
  });

  /// done, no_camera, unsupported_mode, permission_denied, unplugged,
  /// open_failed, not_a_camera, transport_error; "error" when the scan
  /// could not run at all.
  final String stage;
  final String? message;
  final int? usbVendorId;
  final int? usbProductId;
  final List<String> usbDevices;
  final String? inquiry;
  final String? model;
  final String? productCode;
  final String? modelError;
  final String? firmwareNote;
  final bool debuggerReachable;
  final String? debuggerVersion;
  final String? debuggerError;
  final List<String> debuggerProblems;
  final String? usbStateNote;
  final int? imElfPid;
  final String? imElfNote;
  final String? uptimeSeconds;
  final String? viewBias;
  final String? testcmdBias;
  final String? hookStateNote;
  final String? tmpBtMount;
  final bool? tmpBtIsRam;
  final bool? modLoaderStaged;
  final String? modLoaderLogTail;
  final String? pocModName;
  final bool? pocModStaged;
  final bool? pocModMatchesRelease;

  /// USB commands sent, by kind (scsi_inquiry, debugger_request, ...).
  final Map<String, int> commandsSent;
  final List<String> log;

  factory CameraScan.fromMap(Map<dynamic, dynamic> m) {
    String? s(String k) => m[k] as String?;
    int? i(String k) => (m[k] as num?)?.toInt();
    bool? b(String k) => m[k] as bool?;
    List<String> l(String k) =>
        (m[k] as List?)?.map((e) => '$e').toList() ?? const [];
    return CameraScan(
      stage: s('stage') ?? 'error',
      message: s('message'),
      usbVendorId: i('usbVendorId'),
      usbProductId: i('usbProductId'),
      usbDevices: l('usbDevices'),
      inquiry: s('inquiry'),
      model: s('model'),
      productCode: s('productCode'),
      modelError: s('modelError'),
      firmwareNote: s('firmwareNote'),
      debuggerReachable: b('debuggerReachable') ?? false,
      debuggerVersion: s('debuggerVersion'),
      debuggerError: s('debuggerError'),
      debuggerProblems: l('debuggerProblems'),
      usbStateNote: s('usbStateNote'),
      imElfPid: i('imElfPid'),
      imElfNote: s('imElfNote'),
      uptimeSeconds: s('uptimeSeconds'),
      viewBias: s('viewBias'),
      testcmdBias: s('testcmdBias'),
      hookStateNote: s('hookStateNote'),
      tmpBtMount: s('tmpBtMount'),
      tmpBtIsRam: b('tmpBtIsRam'),
      modLoaderStaged: b('modLoaderStaged'),
      modLoaderLogTail: s('modLoaderLogTail'),
      pocModName: s('pocModName'),
      pocModStaged: b('pocModStaged'),
      pocModMatchesRelease: b('pocModMatchesRelease'),
      commandsSent: {
        for (final e in ((m['commandsSent'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      },
      log: l('log'),
    );
  }

  factory CameraScan.failed(String message) =>
      CameraScan(stage: 'error', message: message, log: [message]);

  bool get done => stage == 'done';

  /// "054c:0ca8", or null before a device was seen.
  String? get usbId => usbVendorId == null || usbProductId == null
      ? null
      : '${usbVendorId!.toRadixString(16).padLeft(4, '0')}:'
            '${usbProductId!.toRadixString(16).padLeft(4, '0')}';
}

/// Read-only camera access over USB: the native scanCamera() of the
/// com.bionz.looklab/mods channel, as it answers.
abstract class UsbScanBridge {
  Future<CameraScan> scanCamera();
}

class PlatformUsbScanBridge implements UsbScanBridge {
  const PlatformUsbScanBridge();

  static const MethodChannel _channel = MethodChannel('com.bionz.looklab/mods');

  @override
  Future<CameraScan> scanCamera() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'scanCamera',
      );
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
