import 'dart:convert';

import 'package:flutter/services.dart';

import 'usb_scan.dart';

export 'usb_scan.dart'
    show
        BuildStatus,
        CameraFacts,
        CameraScan,
        ModInstallProgress,
        ModInstallResult;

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

/// The recommended mod: the touch mod, first in the Mod Manager's list.
const String firstPhoneModId = 'menu_touch_full';

/// The committed translations of the Mod Manager's English texts
/// ("translations" in catalog.json: language -> field -> text).
typedef MacTranslations = Map<String, Map<String, String>>;

MacTranslations _translations(Object? raw) => {
  if (raw is Map)
    for (final e in raw.entries)
      if (e.value is Map)
        '${e.key}': {
          for (final f in (e.value as Map).entries) '${f.key}': '${f.value}',
        },
};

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
    this.statusKey = '',
    this.exclusiveGroup,
    this.requiresAck = false,
    this.warning,
    this.unavailableReason,
    this.defaultEnabled = false,
    this.translations = const {},
  });

  final String id;
  final String title;
  final String filename;
  final String summary;
  final String details;
  final ModStatus status;

  /// The status as catalog.py writes it ("verified"), for the Mod
  /// Manager's own label.
  final String statusKey;

  /// Compatibility, as the catalog writes it ("ILCE-6400 (FW 2.00)").
  final String targetNote;
  final ModPersistence persistence;

  /// Mods of the same group cannot be on together (the Open Gate stages).
  final String? exclusiveGroup;

  /// The Mod Manager asks for an explicit confirmation before installing.
  final bool requiresAck;
  final String? warning;

  /// What the Mod Manager says when it has no file for this mod
  /// (build_catalog(): the mod's own reason, else `Missing <file>`).
  final String? unavailableReason;
  final bool defaultEnabled;

  /// The Mod Manager's texts in other languages (tool/mods_catalog_fr.json).
  final MacTranslations translations;

  /// The Mod Manager's "Recommended" choice: verified and on by default
  /// (presetMods() in tools/mod_manager_ui/app.js).
  bool get recommended => status == ModStatus.verified && defaultEnabled;

  /// The texts are translated into [language] (English always is).
  bool translatedTo(String language) =>
      language == 'en' || translations.containsKey(language);

  String _in(String language, String field, String english) =>
      translations[language]?[field] ?? english;

  /// The Mod Manager's summary, details, compatibility, warning and reason
  /// in [language]: the committed translation, else its English.
  String summaryIn(String language) => _in(language, 'summary', summary);
  String detailsIn(String language) => _in(language, 'details', details);
  String targetNoteIn(String language) =>
      _in(language, 'target_note', targetNote);
  String? warningIn(String language) =>
      warning == null ? null : _in(language, 'warning', warning!);
  String? unavailableReasonIn(String language) => unavailableReason == null
      ? null
      : _in(language, 'unavailable_reason', unavailableReason!);

  factory CatalogMod.fromMap(Map<String, dynamic> m) => CatalogMod(
    id: m['id'] as String,
    title: m['title'] as String,
    filename: m['filename'] as String? ?? '',
    summary: m['summary'] as String? ?? '',
    details: m['details'] as String? ?? '',
    status: ModStatus.parse(m['status']),
    statusKey: m['status'] as String? ?? '',
    targetNote: m['target_note'] as String? ?? '',
    persistence: ModPersistence.parse(m['persistence']),
    exclusiveGroup: m['exclusive_group'] as String?,
    requiresAck: m['requires_ack'] == true,
    warning: m['warning'] as String?,
    unavailableReason: m['unavailable_reason'] as String?,
    defaultEnabled: m['default_enabled'] == true,
    translations: _translations(m['translations']),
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
    this.translations = const {},
  });

  final String id;
  final String title;
  final String summary;
  final String details;
  final ModPersistence persistence;
  final bool requiresAck;
  final MacTranslations translations;

  bool translatedTo(String language) =>
      language == 'en' || translations.containsKey(language);

  String summaryIn(String language) =>
      translations[language]?['summary'] ?? summary;
  String detailsIn(String language) =>
      translations[language]?['details'] ?? details;

  factory CatalogTweak.fromMap(Map<String, dynamic> m) => CatalogTweak(
    id: m['id'] as String,
    title: m['title'] as String,
    summary: m['summary'] as String? ?? '',
    details: m['details'] as String? ?? '',
    persistence: ModPersistence.parse(m['persistence']),
    requiresAck: m['requires_ack'] != false,
    translations: _translations(m['translations']),
  );
}

/// Words of the Mod Manager's window (tools/mod_manager_ui), copied by
/// tool/gen_mods_catalog.py: its status labels, the names of its pages,
/// sections and buttons (English, as the owner sees them on the
/// computer) and two of its explanations.
class ModManagerUi {
  const ModManagerUi({
    this.labels = const {},
    this.statusLabels = const {},
    this.presetRecordingTweaks = const [],
    this.persistenceRam = '',
    this.permanentMessage = '',
    this.translations = const {},
  });

  final Map<String, String> labels;
  final Map<String, String> statusLabels;

  /// The tweaks Guided Setup's "Recommended + unlimited recording" sets.
  final List<String> presetRecordingTweaks;

  /// A mod card's "Persistence" line: "RAM-only (cleared on reboot)".
  final String persistenceRam;

  /// What its confirmation says of a permanent tweak.
  final String permanentMessage;
  final Map<String, Map<String, Object?>> translations;

  /// A page, section or button name; the key itself if the catalog lacks it.
  String label(String key) => labels[key] ?? key;

  /// The Mod Manager's pill for [statusKey] ("Verified"), in [language];
  /// an unknown status reads as itself, as statusPill() shows it.
  String status(String statusKey, String language) {
    final tr = translations[language]?['status_labels'];
    final translated = tr is Map ? tr[statusKey] : null;
    return translated is String
        ? translated
        : (statusLabels[statusKey] ?? statusKey);
  }

  String _text(String language, String field, String english) {
    final v = translations[language]?[field];
    return v is String ? v : english;
  }

  String persistenceRamIn(String language) =>
      _text(language, 'persistence_ram', persistenceRam);
  String permanentMessageIn(String language) =>
      _text(language, 'permanent_message', permanentMessage);

  factory ModManagerUi.fromMap(Map<String, dynamic> m) {
    Map<String, String> strings(Object? raw) => {
      if (raw is Map)
        for (final e in raw.entries) '${e.key}': '${e.value}',
    };
    return ModManagerUi(
      labels: strings(m['labels']),
      statusLabels: strings(m['status_labels']),
      presetRecordingTweaks: [
        for (final t in (m['preset_recording_tweaks'] as List? ?? const []))
          '$t',
      ],
      persistenceRam: m['persistence_ram'] as String? ?? '',
      permanentMessage: m['permanent_message'] as String? ?? '',
      translations: {
        if (m['translations'] case final Map t)
          for (final e in t.entries)
            if (e.value is Map)
              '${e.key}': (e.value as Map).cast<String, Object?>(),
      },
    );
  }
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
  const ModsCatalog(this.targets, {this.ui = const ModManagerUi()});

  static const String assetPath = 'assets/mods/catalog.json';

  final List<ModsTarget> targets;

  /// The Mod Manager window's words, for the steps on the computer.
  final ModManagerUi ui;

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
    final ui = root['mod_manager_ui'];
    return ModsCatalog(
      [
        for (final t in (root['targets'] as List? ?? const []))
          ModsTarget.fromMap((t as Map).cast<String, dynamic>()),
      ],
      ui: ui is Map
          ? ModManagerUi.fromMap(ui.cast<String, dynamic>())
          : const ModManagerUi(),
    );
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
