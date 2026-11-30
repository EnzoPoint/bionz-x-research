/// The phone's USB camera scan, as the native side reports it
/// (ScanReport.toMap() in android/.../mods/CameraScanner.kt): the Mac Mod
/// Manager's own dicts (detect_camera(), plan_install(),
/// validate_mlv2_build()) plus the phone's USB facts and raw log.
library;

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? {for (final e in v.entries) '${e.key}': e.value} : null;

List<String> _strings(Object? v) =>
    (v as List?)?.map((e) => '$e').toList() ?? const [];

/// How the scan knows the camera's Sony build (CameraBuild.kt).
enum BuildStatus {
  /// The camera's target has one build (the ILCE-6400A).
  single,

  /// Not read: no USB debugger, the identity not read, or no catalog.
  notRead,

  /// Read, but the fingerprint is not in the table (or the file was not
  /// read whole): no file made for one build is sent.
  unknown,

  /// Read and known (8.2.5.7 or 8.2.6.0).
  known;

  static BuildStatus parse(Object? raw) => switch (raw) {
    'single' => single,
    'unknown' => unknown,
    'known' => known,
    _ => notRead,
  };
}

/// What a scan knows of the camera (ScanReport "camera"): the identity as
/// read, empty when it was not read (no fallback, unlike detect_camera()'s
/// model); the Mod Manager target; the Sony build and the fingerprint it
/// comes from (FNV-1a 32 of the first 4096 bytes of libInfraFsys.so).
class CameraFacts {
  const CameraFacts({
    this.identityRead = false,
    this.model = '',
    this.modelCode = '',
    this.firmware = '',
    this.target,
    this.hasCatalog = false,
    this.build,
    this.buildStatus = BuildStatus.notRead,
    this.fingerprint,
    this.fingerprintSource,
    this.buildProblem,
  });

  final bool identityRead;
  final String model;
  final String modelCode;
  final String firmware;

  /// The Mod Manager target ("ilce_6400"), null for an unknown body.
  final String? target;

  /// The phone has a mods catalog for this camera.
  final bool hasCatalog;

  /// "8.2.5.7" or "8.2.6.0" when [buildStatus] is known.
  final String? build;
  final BuildStatus buildStatus;

  /// The fingerprint read, 8 hex digits.
  final String? fingerprint;
  final String? fingerprintSource;

  /// Why no build: the file could not be read, or an unknown fingerprint.
  final String? buildProblem;

  factory CameraFacts.fromMap(Map<String, dynamic> m) {
    String? t(String k) {
      final v = m[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    return CameraFacts(
      identityRead: m['identity_read'] == true,
      model: t('model') ?? '',
      modelCode: t('model_code') ?? '',
      firmware: t('firmware') ?? '',
      target: t('target'),
      hasCatalog: m['catalog'] == true,
      build: t('build'),
      buildStatus: BuildStatus.parse(m['build_status']),
      fingerprint: t('fingerprint'),
      fingerprintSource: t('fingerprint_source'),
      buildProblem: t('build_problem'),
    );
  }
}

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
    this.installBlockerCodes = const [],
    this.camera,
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

  /// The native side's stable code of each of [installBlockers]
  /// (ModsErrors.kt): the app's plain words hang on it.
  final List<String> installBlockerCodes;

  /// The code of [installBlockers]' first, "generic" when none was sent.
  String get firstBlockerCode =>
      installBlockerCodes.isEmpty ? 'generic' : installBlockerCodes.first;

  /// The camera's identity, target and Sony build, after a read.
  final CameraFacts? camera;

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
      installBlockerCodes: _strings(m['installBlockerCodes']),
      camera: switch (_map(m['camera'])) {
        final c? => CameraFacts.fromMap(c),
        null => null,
      },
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
    this.code = 'generic',
  });

  /// The native side's stable code of a failure (ModsErrors.kt), or the
  /// app's own ("not_ready", "busy"); "generic" when unknown.
  final String code;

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
    code: m['code'] as String? ?? 'generic',
  );

  factory ModInstallResult.failed(String message, {String code = 'generic'}) =>
      ModInstallResult(
        success: false,
        message: message,
        log: [message],
        code: code,
      );
}
