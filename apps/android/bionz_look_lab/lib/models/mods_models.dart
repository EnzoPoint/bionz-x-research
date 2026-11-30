import 'dart:convert';

import 'package:flutter/services.dart';

import 'usb_scan.dart';

export 'usb_scan.dart' show CameraScan, ModInstallProgress, ModInstallResult;

/// How long a change stays on the camera. The catalog says it in its own
/// words ("ram_only" for runtime mods, "permanent_flash" for PMCA tweaks,
/// as build_catalog() in src/a6400/mod_manager/catalog.py sets them).
enum ModPersistence {
  /// Lives in the camera's memory; turning the camera off clears it.
  ramOnly,

  /// Saved in the camera until it is undone.
  permanent;

  /// Anything the app does not recognise counts as permanent: the safe
  /// reading for a change on the camera.
  static ModPersistence parse(Object? raw) =>
      raw == 'ram_only' ? ramOnly : permanent;
}

/// The catalog's own status for a runtime mod (Verified, Usable,
/// Experimental in the Mod Manager).
enum ModStatus {
  verified,
  usable,
  experimental,
  other;

  static ModStatus parse(Object? raw) => switch (raw) {
    'verified' => verified,
    'usable' => usable,
    'experimental' => experimental,
    _ => other,
  };
}

/// The mod the phone will install first: the touch mod.
const String firstPhoneModId = 'menu_touch_full';

/// One runtime mod of the catalog (a .mod file run by Mod Loader v2).
class CatalogMod {
  const CatalogMod({
    required this.id,
    required this.title,
    required this.filename,
    required this.summary,
    required this.details,
    required this.status,
    required this.targetNote,
    required this.persistence,
    this.exclusiveGroup,
    this.requiresAck = false,
    this.warning,
    this.defaultEnabled = false,
  });

  final String id;
  final String title;
  final String filename;
  final String summary;
  final String details;
  final ModStatus status;

  /// Compatibility, as the catalog writes it ("ILCE-6400 (FW 2.00)").
  final String targetNote;
  final ModPersistence persistence;

  /// Mods of the same group cannot be on together (the Open Gate stages).
  final String? exclusiveGroup;

  /// The Mod Manager asks for an explicit confirmation before installing.
  final bool requiresAck;
  final String? warning;
  final bool defaultEnabled;

  /// The Mod Manager's "Recommended" choice: verified and on by default
  /// (presetMods() in tools/mod_manager_ui/app.js).
  bool get recommended => status == ModStatus.verified && defaultEnabled;

  factory CatalogMod.fromMap(Map<String, dynamic> m) => CatalogMod(
    id: m['id'] as String,
    title: m['title'] as String,
    filename: m['filename'] as String? ?? '',
    summary: m['summary'] as String? ?? '',
    details: m['details'] as String? ?? '',
    status: ModStatus.parse(m['status']),
    targetNote: m['target_note'] as String? ?? '',
    persistence: ModPersistence.parse(m['persistence']),
    exclusiveGroup: m['exclusive_group'] as String?,
    requiresAck: m['requires_ack'] == true,
    warning: m['warning'] as String?,
    defaultEnabled: m['default_enabled'] == true,
  );
}

/// One PMCA property tweak (written to the camera's backup settings).
class CatalogTweak {
  const CatalogTweak({
    required this.id,
    required this.title,
    required this.summary,
    required this.details,
    required this.persistence,
    this.requiresAck = true,
  });

  final String id;
  final String title;
  final String summary;
  final String details;
  final ModPersistence persistence;
  final bool requiresAck;

  factory CatalogTweak.fromMap(Map<String, dynamic> m) => CatalogTweak(
    id: m['id'] as String,
    title: m['title'] as String,
    summary: m['summary'] as String? ?? '',
    details: m['details'] as String? ?? '',
    persistence: ModPersistence.parse(m['persistence']),
    requiresAck: m['requires_ack'] != false,
  );
}

/// The catalog of one camera body and firmware.
class ModsTarget {
  const ModsTarget({
    required this.targetId,
    required this.model,
    required this.firmware,
    required this.maxActiveMods,
    required this.mods,
    required this.tweaks,
  });

  final String targetId;
  final String model;
  final String firmware;
  final int maxActiveMods;
  final List<CatalogMod> mods;
  final List<CatalogTweak> tweaks;

  factory ModsTarget.fromMap(Map<String, dynamic> m) => ModsTarget(
    targetId: m['target_id'] as String,
    model: m['target_model'] as String,
    firmware: m['firmware_version'] as String? ?? '',
    maxActiveMods: (m['max_active_runtime_mods'] as num?)?.toInt() ?? 0,
    mods: [
      for (final e in (m['runtime_mods'] as List? ?? const []))
        CatalogMod.fromMap((e as Map).cast<String, dynamic>()),
    ],
    tweaks: [
      for (final e in (m['pmca_tweaks'] as List? ?? const []))
        CatalogTweak.fromMap((e as Map).cast<String, dynamic>()),
    ],
  );
}

/// The Mods tab catalog: assets/mods/catalog.json, generated from the Mod
/// Manager's catalog.py by tool/gen_mods_catalog.py.
class ModsCatalog {
  const ModsCatalog(this.targets);

  static const String assetPath = 'assets/mods/catalog.json';

  final List<ModsTarget> targets;

  /// The catalog for [model] (the connected camera), else the first one
  /// (ILCE-6400, the Mod Manager's default target).
  ModsTarget? forModel(String? model) {
    if (targets.isEmpty) return null;
    for (final t in targets) {
      if (t.model == model) return t;
    }
    return targets.first;
  }

  factory ModsCatalog.fromJson(String text) {
    final root = (json.decode(text) as Map).cast<String, dynamic>();
    return ModsCatalog([
      for (final t in (root['targets'] as List? ?? const []))
        ModsTarget.fromMap((t as Map).cast<String, dynamic>()),
    ]);
  }

  /// Reads the bundled catalog. Decoded here rather than with loadString,
  /// which hands big files to another isolate.
  static Future<ModsCatalog> load([AssetBundle? bundle]) async {
    final data = await (bundle ?? rootBundle).load(assetPath);
    return ModsCatalog.fromJson(utf8.decode(data.buffer.asUint8List()));
  }
}

/// Where the camera stands for mods, in the terms of the Mod Manager's
/// CameraService.detect_camera().
enum ModsCameraState {
  /// This build of the app cannot talk to the camera over USB yet.
  unavailable,

  /// "offline": no camera found.
  offline,

  /// "usb_attached" (phone only): a camera is on USB but was not read,
  /// not yet or because the read stopped (USB access refused, wrong USB
  /// mode, USB error).
  attached,

  /// "msc_verified": a supported camera, without the USB debugger yet.
  found,

  /// "msc_blocked": this body and firmware cannot take the debugger.
  blocked,

  /// "msc_unsupported": a camera model the Mod Manager does not know yet.
  unsupported,

  /// "debugger_ready": the USB debugger answers.
  ready,
}

/// Mod Loader v2 on the camera ("mlv2_hook_state").
enum ModLoaderState {
  /// "v2": hooks in place.
  running,

  /// "v2_core_staged": copied to the camera, hooks not in place.
  staged,

  /// "unknown": the debugger answered, the hooks could not be read.
  unknown,

  /// "none".
  none;

  static ModLoaderState parse(Object? raw) => switch (raw) {
    'v2' => running,
    'v2_core_staged' => staged,
    'unknown' => unknown,
    _ => none,
  };
}

/// What a camera scan found. [ModsCameraStatus.fromMap] reads the map
/// that CameraService.detect_camera() returns (connected, state,
/// model_name, firmware_version, mlv2_hook_state, staged_mods), so the USB
/// transport can answer with the same keys.
class ModsCameraStatus {
  const ModsCameraStatus({
    required this.state,
    this.model,
    this.firmware,
    this.loader = ModLoaderState.none,
    this.stagedMods = const [],
    this.usb,
  });

  static const unavailable = ModsCameraStatus(
    state: ModsCameraState.unavailable,
  );
  static const offline = ModsCameraStatus(state: ModsCameraState.offline);

  final ModsCameraState state;
  final String? model;
  final String? firmware;
  final ModLoaderState loader;

  /// File names of the .mod files waiting in /tmp_bt/mods/.
  final List<String> stagedMods;

  /// The phone's own USB scan behind this status, with its details and
  /// raw log; null when the status comes from elsewhere.
  final CameraScan? usb;

  bool get connected =>
      state != ModsCameraState.unavailable && state != ModsCameraState.offline;

  /// The camera was read over USB (not only seen on the cable).
  bool get readOverUsb => (usb?.done ?? false) && usb?.detect != null;
  bool get debuggerInstalled => state == ModsCameraState.ready;
  bool get loaderRunning => loader == ModLoaderState.running;

  factory ModsCameraStatus.fromMap(Map<String, dynamic> m, {CameraScan? usb}) {
    final state = switch (m['state']) {
      'usb_attached' => ModsCameraState.attached,
      'msc_verified' => ModsCameraState.found,
      'msc_blocked' => ModsCameraState.blocked,
      'msc_unsupported' => ModsCameraState.unsupported,
      'debugger_ready' => ModsCameraState.ready,
      'unavailable' => ModsCameraState.unavailable,
      _ => ModsCameraState.offline,
    };
    String? text(String key) {
      final v = m[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    return ModsCameraStatus(
      state: state,
      model: text('model_name'),
      firmware: text('firmware_version'),
      loader: ModLoaderState.parse(m['mlv2_hook_state']),
      stagedMods: [
        for (final s in (m['staged_mods'] as List? ?? const []))
          if (s is Map && s['filename'] is String) s['filename'] as String,
      ],
      usb: usb,
    );
  }
}
