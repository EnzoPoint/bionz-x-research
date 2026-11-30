/// The phone's read-only USB camera scan, as the native side reports it
/// (ScanReport.toMap() in android/.../mods/CameraScanner.kt).
library;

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
    this.modelSource,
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
    this.stagedModFiles = const [],
    this.stagedModHashes = const {},
    this.loaderLogSeen,
    this.loaderSeenInLog,
    this.modsSwitchedOn,
    this.loaderLogProblems = const [],
    this.interfaceHeld = false,
    this.installReady = false,
    this.installBlockers = const [],
    this.storageVolumes = const [],
    this.commandsSent = const {},
    this.log = const [],
  });

  /// done, not_read (passive check only), no_camera, unsupported_mode,
  /// permission_denied, unplugged, open_failed, not_a_camera,
  /// transport_error; "error" when the scan could not run at all.
  final String stage;
  final String? message;
  final int? usbVendorId;
  final int? usbProductId;
  final List<String> usbDevices;
  final String? inquiry;
  final String? model;

  /// Where the model came from: "sony_model_info" (GetModelInfo) or
  /// "usb_product_name" (Android's USB product string, as a fallback).
  final String? modelSource;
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

  /// Catalog mod files found in /tmp_bt/mods (read by name).
  final List<String> stagedModFiles;

  /// SHA-256 of each of [stagedModFiles], for the install plan.
  final Map<String, String> stagedModHashes;

  /// /tmp_bt/mods/mod_loader.log exists.
  final bool? loaderLogSeen;

  /// The loader's log shows the core loaded this boot (core_load/core_init).
  final bool? loaderSeenInLog;

  /// Mods switched on according to the log (mod_on minus mod_off).
  final int? modsSwitchedOn;

  /// The log's last error lines (core_bad, tgl_err, ...).
  final List<String> loaderLogProblems;

  /// The phone holds the camera's USB interface (Android's storage driver
  /// is kept off the card).
  final bool interfaceHeld;

  /// The touch-mod install from the phone can be offered for this read.
  final bool installReady;

  /// Why not, in English from the native side.
  final List<String> installBlockers;

  /// Android's removable volumes, "description: state", as logged.
  final List<String> storageVolumes;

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
      modelSource: s('modelSource'),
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
      stagedModFiles: l('stagedModFiles'),
      stagedModHashes: {
        for (final e in ((m['stagedModHashes'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
      loaderLogSeen: b('loaderLogSeen'),
      loaderSeenInLog: b('loaderSeenInLog'),
      modsSwitchedOn: i('modsSwitchedOn'),
      loaderLogProblems: l('loaderLogProblems'),
      interfaceHeld: b('interfaceHeld') ?? false,
      installReady: b('installReady') ?? false,
      installBlockers: l('installBlockers'),
      storageVolumes: l('storageVolumes'),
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

/// The install steps, as installProgress() names them (InstallStep.kt).
enum ModInstallStep {
  checkFiles('check_files'),
  preflight('preflight'),
  stage('stage'),
  pushGuard('push_guard'),
  pushRequest('push_request'),
  guardCheck('guard_check'),
  pushCore('push_core'),
  guardInstall('guard_install'),
  verifyHooks('verify_hooks'),
  cleanup('cleanup'),
  pushMod('push_mod'),
  verify('verify'),
  done('done');

  const ModInstallStep(this.wire);
  final String wire;

  static ModInstallStep parse(Object? wire) => values.firstWhere(
    (s) => s.wire == wire,
    orElse: () => ModInstallStep.preflight,
  );
}

/// One installProgress() event: [done] of [total] inside [step].
class ModInstallProgress {
  const ModInstallProgress(this.step, [this.done = 0, this.total = 1]);

  final ModInstallStep step;
  final int done;
  final int total;

  /// The whole install, 0 to 1.
  double get overall {
    final steps = ModInstallStep.values.length - 1;
    final inside = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    return ((step.index + inside) / steps).clamp(0.0, 1.0);
  }

  factory ModInstallProgress.fromMap(Map<dynamic, dynamic> m) =>
      ModInstallProgress(
        ModInstallStep.parse(m['step']),
        (m['done'] as num?)?.toInt() ?? 0,
        (m['total'] as num?)?.toInt() ?? 1,
      );
}

/// What installTouchMod() did (InstallResult.toMap() and the receipt path).
class ModInstallResult {
  const ModInstallResult({
    required this.success,
    required this.step,
    required this.message,
    this.wrote = false,
    this.cleanup = 'not needed',
    this.log = const [],
    this.receipt,
    this.facts = const {},
  });

  final bool success;
  final ModInstallStep step;
  final String message;

  /// What the install did (ModInstaller.facts): for several mods, the Mac's
  /// receipt lists mods_pushed, mods_removed, mods_reloaded, plus mods_kept.
  final Map<String, dynamic> facts;

  /// Something was written to the camera's RAM.
  final bool wrote;

  /// "done", "not needed", or "failed: ...".
  final String cleanup;
  final List<String> log;
  final String? receipt;

  factory ModInstallResult.fromMap(Map<dynamic, dynamic> m) => ModInstallResult(
    success: m['success'] == true,
    step: ModInstallStep.parse(m['step']),
    message: '${m['message'] ?? ''}',
    wrote: m['wrote'] == true,
    cleanup: '${m['cleanup'] ?? 'not needed'}',
    log: (m['log'] as List?)?.map((e) => '$e').toList() ?? const [],
    receipt: m['receipt'] as String?,
    facts: ((m['facts'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', v)),
  );

  factory ModInstallResult.failed(String message) => ModInstallResult(
    success: false,
    step: ModInstallStep.checkFiles,
    message: message,
    log: [message],
  );
}
