/// The phone's USB camera scan, as the native side reports it
/// (ScanReport.toMap() in android/.../mods/CameraScanner.kt): the Mac Mod
/// Manager's own dicts (detect_camera(), plan_install(),
/// validate_mlv2_build()) plus the phone's USB facts and raw log.
library;

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? {for (final e in v.entries) '${e.key}': e.value} : null;

List<String> _strings(Object? v) =>
    (v as List?)?.map((e) => '$e').toList() ?? const [];

class CameraScan {
  const CameraScan({
    required this.stage,
    this.message,
    this.usbVendorId,
    this.usbProductId,
    this.usbDevices = const [],
    this.interfaceHeld = false,
    this.storageVolumes = const [],
    this.detect,
    this.mlv2Status,
    this.plan,
    this.installReady = false,
    this.installBlockers = const [],
    this.commandsSent = const {},
    this.log = const [],
  });

  /// done (detect_camera() ran), not_read (passive check only), no_camera,
  /// unsupported_mode, permission_denied, unplugged, open_failed,
  /// transport_error; "error" when the scan could not run at all.
  final String stage;
  final String? message;
  final int? usbVendorId;
  final int? usbProductId;
  final List<String> usbDevices;

  /// The phone holds the camera's USB interface (Android's storage driver
  /// is kept off the card).
  final bool interfaceHeld;

  /// Android's removable volumes, "description: state", as logged.
  final List<String> storageVolumes;

  /// CameraService.detect_camera()'s dict, as on the Mac.
  final Map<String, dynamic>? detect;

  /// validate_mlv2_build() of the build the app carries.
  final Map<String, dynamic>? mlv2Status;

  /// plan_install() for "Menu Touch Full ON", as the Mac's Guided Setup.
  final Map<String, dynamic>? plan;

  /// The phone can run execute_install() of [plan].
  final bool installReady;

  /// Why not: the plan's blocking errors, Senser-only steps, nothing to do.
  final List<String> installBlockers;

  /// USB commands sent, by kind (scsi_inquiry, debugger_request, ...).
  final Map<String, int> commandsSent;
  final List<String> log;

  factory CameraScan.fromMap(Map<dynamic, dynamic> m) {
    int? i(String k) => (m[k] as num?)?.toInt();
    return CameraScan(
      stage: m['stage'] as String? ?? 'error',
      message: m['message'] as String?,
      usbVendorId: i('usbVendorId'),
      usbProductId: i('usbProductId'),
      usbDevices: _strings(m['usbDevices']),
      interfaceHeld: m['interfaceHeld'] == true,
      storageVolumes: _strings(m['storageVolumes']),
      detect: _map(m['detect']),
      mlv2Status: _map(m['mlv2Status']),
      plan: _map(m['plan']),
      installReady: m['installReady'] == true,
      installBlockers: _strings(m['installBlockers']),
      commandsSent: {
        for (final e in ((m['commandsSent'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      },
      log: _strings(m['log']),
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

  // detect_camera() fields, read as the Mac's GUI reads them.
  String? _text(String key) {
    final v = detect?[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  String? get model => _text('model_name');
  String? get firmware => _text('firmware_version');

  /// FNV-1a (32-bit, hex) of the first 4096 bytes of the camera's
  /// /usr/lib/libInfraFsys.so, read only: the value WiFiSync pins per build
  /// (LIBFSYS_FNV4096), so it names the camera's build. Null until the
  /// scan reads it.
  String? get libFsysFnv4096 => _text('libfsys_fnv4096');

  /// The camera's firmware build ("8.2.5.7") when the scan names it; null
  /// otherwise.
  String? get build => _text('build');
  String? get state => _text('state');
  String? get hookState => _text('mlv2_hook_state');
  String? get uptime => _text('uptime');
  String? get logTail => _text('log_tail');
  String? get detail => _text('detail');
  String? get debuggerInfo => _text('debugger_info');
  bool get debuggerActive => detect?['debugger_active'] == true;
  int? get imPid => (detect?['im_pid'] as num?)?.toInt();

  /// The model, product code and firmware were read and are [model] and
  /// [firmware]: the phone writes nothing otherwise.
  bool identityConfirmed(String model, String firmware) =>
      (detect?['model_code'] as String? ?? '').isNotEmpty &&
      this.model == model &&
      this.firmware == firmware;

  /// File names in /tmp_bt/mods, from the Mac's listing.
  List<String> get stagedMods => [
    for (final s in (detect?['staged_mods'] as List? ?? const []))
      if (s is Map && s['filename'] is String) s['filename'] as String,
  ];

  /// File names of one plan list (mods_to_add, mods_to_update, ...).
  List<String> planFiles(String key) => [
    for (final s in (plan?[key] as List? ?? const []))
      if (s is Map && s['filename'] is String) s['filename'] as String,
  ];
}

/// One installProgress() event: the Mac's emit(step, status, message), or
/// "upload" with a chunk count.
class ModInstallProgress {
  const ModInstallProgress({
    required this.step,
    this.status = 'running',
    this.message = '',
    this.path,
    this.done = 0,
    this.total = 0,
  });

  final String step;
  final String status;
  final String message;
  final String? path;
  final int done;
  final int total;

  bool get isUpload => step == 'upload';

  /// This step's message with [upload]'s chunk count.
  ModInstallProgress withUpload(ModInstallProgress upload) =>
      ModInstallProgress(
        step: step,
        status: status,
        message: message,
        path: upload.path,
        done: upload.done,
        total: upload.total,
      );

  factory ModInstallProgress.fromMap(Map<dynamic, dynamic> m) =>
      ModInstallProgress(
        step: '${m['step'] ?? ''}',
        status: '${m['status'] ?? 'running'}',
        message: '${m['message'] ?? ''}',
        path: m['path'] as String?,
        done: (m['done'] as num?)?.toInt() ?? 0,
        total: (m['total'] as num?)?.toInt() ?? 0,
      );
}

/// What installMods() did: the Mac's receipt and logs, or its error.
class ModInstallResult {
  const ModInstallResult({
    required this.success,
    required this.message,
    this.receipt,
    this.receiptPath,
    this.logs = const [],
    this.log = const [],
    this.wrote = false,
    this.step,
    this.reloadPending = const [],
  });

  /// Hot reloads the camera's MENU did not pick up in time: the new file is
  /// in place, opening MENU loads it.
  final List<String> reloadPending;

  final bool success;

  /// "Installed", or the Mac's error text.
  final String message;

  /// A write command was sent to the camera (RAM only), even if it failed.
  final bool wrote;

  /// The Mac's last step message before it stopped, "[mlv2_sync] ...".
  final String? step;

  /// The receipt, as the Mac writes install-receipt-*.json.
  final Map<String, dynamic>? receipt;
  final String? receiptPath;

  /// The Mac's "[step] message" lines.
  final List<String> logs;

  /// The phone's raw USB log.
  final List<String> log;

  factory ModInstallResult.fromMap(Map<dynamic, dynamic> m) => ModInstallResult(
    success: m['success'] == true,
    message: '${m['message'] ?? ''}',
    receipt: _map(m['receipt']),
    receiptPath: m['receipt_path'] as String?,
    logs: _strings(m['logs']),
    log: _strings(m['log']),
    wrote: m['wrote'] == true,
    step: m['step'] as String?,
    reloadPending: _strings(m['reload_pending']),
  );

  factory ModInstallResult.failed(String message) =>
      ModInstallResult(success: false, message: message, log: [message]);
}
