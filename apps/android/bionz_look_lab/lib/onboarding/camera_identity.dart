import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'camera_catalog.dart';
import 'wifisync_packages.g.dart';

/// How the app learned which camera it talks to.
enum DetectionSource {
  /// WiFiSync's GET /status, read on every sync.
  wifi,

  /// The read-only USB scan (Mods): model from GetModelInfo, firmware from
  /// the updater's QUERY_VERSION, build from the libInfraFsys.so
  /// fingerprint when the scan reads it.
  usb,
}

/// One WiFiSync package (a `build_wsl.sh --target`), from the mod's sources
/// by tool/gen_wifisync_builds.py (see [wifiSyncPackages]).
///
/// WiFiSync sets camera_id to `0xA6400000 | (LIBFSYS_FNV4096 & 0x00FFFFFF)`
/// when it switches ON (`mods/wifisync/wifisync_mod.c`) and prints it as 8
/// lower-case hex digits. LIBFSYS_FNV4096 is the FNV-1a of the first 4 KiB
/// of `/usr/lib/libInfraFsys.so` that the package pins, one per build, so
/// the id names the package, hence the build, not the camera body: two
/// cameras of the same build report the same id. A `camera_id=` line in
/// wifisync.cfg does not change it (the mod overwrites it after reading
/// the file).
@immutable
class WifiSyncPackage {
  const WifiSyncPackage({
    required this.cameraId,
    required this.libFsysFnv4096,
    required this.target,
    required this.modelCode,
    required this.firmware,
    required this.build,
  });

  /// As /status prints it ("a6e41f02").
  final String cameraId;

  /// The libInfraFsys.so fingerprint the package pins ("61e41f02"): a
  /// camera whose own file gives it runs this build.
  final String libFsysFnv4096;

  /// `mods/wifisync/build_wsl.sh --target` of the package.
  final String target;

  /// Sony's model code ("ILCE-6400").
  final String modelCode;

  /// Firmware shown in the camera's menu ("2.00").
  final String firmware;

  /// Sony CE Linux build behind that firmware ("8.2.5.7").
  final String build;
}

/// What the app read from a camera: model, firmware and build, and how.
/// Read-only facts; the user types nothing, and nothing is guessed: a field
/// the camera did not give stays empty.
@immutable
class CameraIdentity {
  const CameraIdentity({
    required this.source,
    this.modelCode = '',
    this.firmware = '',
    this.build = '',
    this.target = '',
    this.cameraId = '',
    this.seenAtMs = 0,
  });

  final DetectionSource source;

  /// Sony's model code ("ILCE-6400"); empty when unknown (a WiFiSync
  /// package this app does not know).
  final String modelCode;

  /// "2.00"; empty when unknown (the USB scan does not ask the updater of
  /// every body, see PmcaIdentity.detectMscCamera()).
  final String firmware;

  /// "8.2.5.7"; empty when unknown.
  final String build;

  /// WiFiSync package: the one that ran (Wi-Fi), or the one made for the
  /// camera's build (USB); empty when none is known.
  final String target;

  /// WiFiSync's camera_id, when the camera was seen over Wi-Fi.
  final String cameraId;

  /// When it was read (ms since epoch); 0 when unknown.
  final int seenAtMs;

  /// The project's entry for this body, or null when it does not list it.
  CameraModel? get model => CameraCatalog.byCode(modelCode);

  bool get knowsModel => modelCode.isNotEmpty;

  /// The same facts, whatever the time they were read.
  bool sameFactsAs(CameraIdentity? other) =>
      other != null &&
      other.source == source &&
      other.modelCode == modelCode &&
      other.firmware == firmware &&
      other.build == build &&
      other.target == target &&
      other.cameraId == cameraId;

  /// [other] is the same body and version as far as both readings tell:
  /// the same model, and no firmware or build that differ.
  bool agreesWith(CameraIdentity other) {
    bool same(String a, String b) => a.isEmpty || b.isEmpty || a == b;
    return knowsModel &&
        modelCode == other.modelCode &&
        same(firmware, other.firmware) &&
        same(build, other.build);
  }

  /// This reading, with what [other] knows and this one does not, when
  /// both agree (see [agreesWith]).
  CameraIdentity completedWith(CameraIdentity? other) {
    if (other == null || !agreesWith(other)) return this;
    String pick(String a, String b) => a.isNotEmpty ? a : b;
    return CameraIdentity(
      source: source,
      modelCode: modelCode,
      firmware: pick(firmware, other.firmware),
      build: pick(build, other.build),
      target: pick(target, other.target),
      cameraId: pick(cameraId, other.cameraId),
      seenAtMs: seenAtMs,
    );
  }

  Map<String, Object> toJson() => {
    'source': source.name,
    'model': modelCode,
    'firmware': firmware,
    'build': build,
    'target': target,
    'cameraId': cameraId,
    'seenAtMs': seenAtMs,
  };

  /// Null for anything that is not a saved identity.
  static CameraIdentity? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final source = DetectionSource.values
        .where((s) => s.name == raw['source'])
        .firstOrNull;
    if (source == null) return null;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    return CameraIdentity(
      source: source,
      modelCode: text('model'),
      firmware: text('firmware'),
      build: text('build'),
      target: text('target'),
      cameraId: text('cameraId'),
      seenAtMs: raw['seenAtMs'] is int ? raw['seenAtMs'] as int : 0,
    );
  }

  @override
  String toString() => 'CameraIdentity(${toJson()})';
}

/// The WiFiSync package a camera last ran and the build it last read over
/// USB, kept apart: each tells something the other cannot, and together
/// they show a package made for another build (after a firmware update).
@immutable
class CameraReadings {
  const CameraReadings({this.wifi, this.usb});

  static const none = CameraReadings();

  /// The last /status read (the WiFiSync package that ran).
  final CameraIdentity? wifi;

  /// The last USB read.
  final CameraIdentity? usb;

  bool get isEmpty => wifi == null && usb == null;

  /// With [reading] in its slot.
  CameraReadings withReading(CameraIdentity reading) =>
      reading.source == DetectionSource.wifi
      ? CameraReadings(wifi: reading, usb: usb)
      : CameraReadings(wifi: wifi, usb: reading);

  /// The camera as the app knows it: the latest reading, completed with
  /// the other one when they agree. Null before any reading.
  CameraIdentity? get latest {
    final w = wifi;
    final u = usb;
    if (w == null) return u;
    if (u == null) return w;
    return u.seenAtMs > w.seenAtMs ? u.completedWith(w) : w.completedWith(u);
  }

  /// The camera read a build over USB after its WiFiSync last answered,
  /// and that package was made for another build: it will not switch ON
  /// any more (the mod checks the build and stays OFF). Null otherwise; a
  /// WiFiSync that answered after the USB read proves its own build.
  BuildMismatch? get mismatch {
    final w = wifi;
    final u = usb;
    if (w == null || u == null) return null;
    if (u.seenAtMs <= w.seenAtMs) return null;
    if (u.modelCode != w.modelCode || u.build.isEmpty || w.build.isEmpty) {
      return null;
    }
    if (u.build == w.build) return null;
    return BuildMismatch(
      cameraBuild: u.build,
      packageBuild: w.build,
      neededTarget: CameraIdentities.packageForBuild(
        u.modelCode,
        u.build,
      )?.target,
    );
  }

  String encode() => jsonEncode({
    if (wifi case final w?) 'wifi': w.toJson(),
    if (usb case final u?) 'usb': u.toJson(),
  });

  /// [CameraReadings.none] for anything that is not saved readings.
  static CameraReadings decode(String? text) {
    if (text == null || text.isEmpty) return none;
    try {
      final raw = jsonDecode(text);
      if (raw is! Map) return none;
      return CameraReadings(
        wifi: CameraIdentity.fromJson(raw['wifi']),
        usb: CameraIdentity.fromJson(raw['usb']),
      );
    } on FormatException {
      return none;
    }
  }
}

/// A WiFiSync package made for another build than the camera's.
@immutable
class BuildMismatch {
  const BuildMismatch({
    required this.cameraBuild,
    required this.packageBuild,
    this.neededTarget,
  });

  /// The build the camera reads over USB.
  final String cameraBuild;

  /// The build the WiFiSync it last ran was made for.
  final String packageBuild;

  /// The package for [cameraBuild]; null when none is made for it.
  final String? neededTarget;
}

/// The mapping from what a camera reports to its model, firmware and build.
abstract final class CameraIdentities {
  /// Every WiFiSync package, read from the mod's sources.
  static const packages = wifiSyncPackages;

  /// What the USB scan says when the camera did not name itself
  /// (MacDetect.detectCamera(), as the Mac's detect_camera()).
  static const _unnamed = 'Unknown Sony Camera';

  /// [text] as the camera prints hex: trimmed, lower case.
  static String normalize(String text) => text.trim().toLowerCase();

  static WifiSyncPackage? packageOf(String cameraId) {
    final id = normalize(cameraId);
    return id.isEmpty
        ? null
        : packages.where((p) => p.cameraId == id).firstOrNull;
  }

  static WifiSyncPackage? packageOfTarget(String target) =>
      packages.where((p) => p.target == target.trim()).firstOrNull;

  static WifiSyncPackage? packageOfFingerprint(String fnv) {
    final hex = normalize(fnv).replaceFirst('0x', '');
    return hex.isEmpty
        ? null
        : packages.where((p) => p.libFsysFnv4096 == hex).firstOrNull;
  }

  /// The package made for [build] of [modelCode]; null when none is.
  static WifiSyncPackage? packageForBuild(String modelCode, String build) =>
      packages
          .where((p) => p.modelCode == modelCode && p.build == build)
          .firstOrNull;

  /// The camera behind a WiFiSync /status. Its own "model", "firmware",
  /// "build" and "target" fields come first, when the mod sends them; then
  /// the package its camera_id (or target) names. A package this app does
  /// not know still counts as a WiFiSync camera, of unknown model and
  /// build: never guessed. Null without an id ("" before a camera
  /// answered, "unknown" when /status had none).
  static CameraIdentity? fromWifi(
    String cameraId, {
    String model = '',
    String firmware = '',
    String build = '',
    String target = '',
    int seenAtMs = 0,
  }) {
    final id = normalize(cameraId);
    if (id.isEmpty || id == 'unknown') return null;
    final p = packageOfTarget(target) ?? packageOf(id);
    String pick(String own, String? known) =>
        own.trim().isNotEmpty ? own.trim() : (known ?? '');
    return CameraIdentity(
      source: DetectionSource.wifi,
      modelCode: pick(model, p?.modelCode).toUpperCase(),
      firmware: pick(firmware, p?.firmware),
      build: pick(build, p?.build),
      target: pick(target, p?.target),
      cameraId: id,
      seenAtMs: seenAtMs,
    );
  }

  /// The camera the USB scan read: its model name ("ILCE-6400"), its
  /// firmware ("2.00") when the scan asked the updater, and its build when
  /// the scan read the libInfraFsys.so fingerprint ([fingerprint], the
  /// same FNV as the mod's) or gave the build itself. Null when the scan
  /// did not name a camera.
  static CameraIdentity? fromUsb({
    String? model,
    String? firmware,
    String? fingerprint,
    String? build,
    int seenAtMs = 0,
  }) {
    final code = model?.trim().toUpperCase() ?? '';
    if (code.isEmpty || code == _unnamed.toUpperCase()) return null;
    final byPrint = packageOfFingerprint(fingerprint ?? '');
    final p = byPrint != null && byPrint.modelCode == code ? byPrint : null;
    final ownBuild = build?.trim() ?? '';
    final theBuild = p?.build ?? ownBuild;
    return CameraIdentity(
      source: DetectionSource.usb,
      modelCode: code,
      firmware: firmware?.trim() ?? '',
      build: theBuild,
      target: (p ?? packageForBuild(code, theBuild))?.target ?? '',
      seenAtMs: seenAtMs,
    );
  }
}
