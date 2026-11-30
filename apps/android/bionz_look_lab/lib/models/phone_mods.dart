import 'dart:convert';

import 'package:flutter/services.dart';

import 'usb_scan.dart';

/// Where a pinned mod file comes from: a release asset or a file of the
/// repository at a pinned commit (tool/fetch_mods.py).
class ModSource {
  const ModSource({
    required this.kind,
    required this.repository,
    required this.url,
    this.tag,
    this.asset,
    this.commit,
    this.path,
  });

  final String kind;
  final String repository;
  final String url;
  final String? tag;
  final String? asset;
  final String? commit;
  final String? path;

  /// "mlv2-layout-build-5 / MenuTouchFull.mod" or "mods/... @ f958fd4e".
  String get label {
    final c = commit;
    if (kind == 'release') return '$tag / $asset';
    return c == null || c.length < 8 ? '$path' : '$path @ ${c.substring(0, 8)}';
  }

  factory ModSource.fromMap(Map<String, dynamic> m) => ModSource(
    kind: m['kind'] as String? ?? '',
    repository: m['repository'] as String? ?? '',
    url: m['url'] as String? ?? '',
    tag: m['tag'] as String?,
    asset: m['asset'] as String?,
    commit: m['commit'] as String?,
    path: m['path'] as String?,
  );
}

/// One catalog mod as assets/mods/phone_mods.json pins it for the owner's
/// camera build: the published file (size, SHA-256, source), or why there is
/// none yet.
class PhoneModPin {
  const PhoneModPin({
    required this.id,
    required this.filename,
    required this.available,
    this.size,
    this.sha256,
    this.version,
    this.source,
    this.reason,
    this.catalogReason,
    this.computerOnly = false,
  });

  final String id;
  final String filename;

  /// A file is published for this camera build.
  final bool available;

  /// Published, but left to the computer for now (the reason says why).
  final bool computerOnly;
  final int? size;
  final String? sha256;
  final String? version;
  final ModSource? source;

  /// Why not, when not [available].
  final String? reason;

  /// What the Mod Manager's build_catalog() says when the file is missing.
  final String? catalogReason;

  factory PhoneModPin.fromMap(Map<String, dynamic> m) => PhoneModPin(
    id: m['id'] as String,
    filename: m['filename'] as String? ?? '',
    available: m['available'] == true,
    size: (m['size'] as num?)?.toInt(),
    sha256: m['sha256'] as String?,
    version: m['version'] as String?,
    source: m['source'] is Map
        ? ModSource.fromMap((m['source'] as Map).cast<String, dynamic>())
        : null,
    reason: m['reason'] as String?,
    catalogReason: m['catalog_reason'] as String?,
    computerOnly: m['computer_only'] == true,
  );
}

/// assets/mods/phone_mods.json: what the phone can install on the owner's
/// camera (ILCE-6400, FW 2.00, build 8.2.5.7), written by tool/fetch_mods.py.
class PhoneModsManifest {
  const PhoneModsManifest({
    required this.targetId,
    required this.model,
    required this.firmware,
    required this.build,
    required this.loaderRelease,
    required this.mods,
  });

  static const String assetPath = 'assets/mods/phone_mods.json';

  final String targetId;
  final String model;
  final String firmware;
  final String build;
  final String loaderRelease;
  final List<PhoneModPin> mods;

  PhoneModPin? pin(String id) => mods.where((m) => m.id == id).firstOrNull;

  factory PhoneModsManifest.fromJson(String text) {
    final m = (json.decode(text) as Map).cast<String, dynamic>();
    return PhoneModsManifest(
      targetId: m['target_id'] as String? ?? '',
      model: m['model'] as String? ?? '',
      firmware: m['firmware_version'] as String? ?? '',
      build: m['build'] as String? ?? '',
      loaderRelease: m['loader_release'] as String? ?? '',
      mods: [
        for (final e in (m['mods'] as List? ?? const []))
          PhoneModPin.fromMap((e as Map).cast<String, dynamic>()),
      ],
    );
  }

  static Future<PhoneModsManifest> load([AssetBundle? bundle]) async {
    final data = await (bundle ?? rootBundle).load(assetPath);
    return PhoneModsManifest.fromJson(utf8.decode(data.buffer.asUint8List()));
  }
}

/// A user-imported .mod, as the Mac's catalog lists custom mods.
class CustomModEntry {
  const CustomModEntry({
    required this.id,
    required this.title,
    required this.filename,
    required this.summary,
    required this.targetNote,
    this.version = 2,
    this.sha256 = '',
    this.autoOn = false,
  });

  final String id;
  final String title;
  final String filename;
  final String summary;
  final String targetNote;
  final int version;
  final String sha256;

  /// The mod switches itself on when Mod Loader loads it (SMOD AUTO_ON).
  final bool autoOn;

  factory CustomModEntry.fromMap(Map<dynamic, dynamic> m) {
    final smod = (m['smod'] as Map?) ?? const {};
    return CustomModEntry(
      id: '${m['id']}',
      title: '${m['title'] ?? m['filename']}',
      filename: '${m['filename']}',
      summary: '${m['summary'] ?? ''}',
      targetNote: '${m['target_note'] ?? ''}',
      version: (smod['version'] as num?)?.toInt() ?? 2,
      sha256: '${smod['sha256'] ?? ''}',
      autoOn: smod['auto_on'] == true,
    );
  }
}

/// What the native side knows beyond the manifest: catalog files this build
/// lacks, Mod Loader files that do not match, and the custom mods.
class PhoneModsState {
  const PhoneModsState({
    this.missingFiles = const {},
    this.loaderProblems = const [],
    this.custom = const [],
    this.importedLate,
    this.importErrorLate,
  });

  /// Catalog id -> why its file cannot be used from this build.
  final Map<String, String> missingFiles;
  final List<String> loaderProblems;
  final List<CustomModEntry> custom;

  /// An import that finished while the app was being recreated: the file
  /// added, or the Mac's reason for refusing it.
  final String? importedLate;
  final String? importErrorLate;

  factory PhoneModsState.fromMap(Map<dynamic, dynamic> m) => PhoneModsState(
    missingFiles: {
      for (final e in ((m['missingFiles'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
    loaderProblems: [
      for (final p in (m['loaderProblems'] as List? ?? const [])) '$p',
    ],
    custom: [
      for (final c in (m['custom'] as List? ?? const []))
        CustomModEntry.fromMap(c as Map),
    ],
    importedLate: switch (m['lastImport']) {
      {'added': final Map added} => '${added['filename']}',
      _ => null,
    },
    importErrorLate: switch (m['lastImport']) {
      {'error': final String error} => error,
      _ => null,
    },
  );
}

/// One mod in a plan list (plan_install()'s entries).
class PlannedMod {
  const PlannedMod(this.id, this.title, this.filename);

  final String id;
  final String title;
  final String filename;

  factory PlannedMod.fromMap(Map<dynamic, dynamic> m) => PlannedMod(
    '${m['id'] ?? ''}',
    '${m['title'] ?? m['filename']}',
    '${m['filename']}',
  );
}

/// The preview of an install: plan_install()'s answer for the mods switched
/// on and the last camera read, plus what only the phone cannot do.
class ModPlanPreview {
  const ModPlanPreview({
    this.hasChanges = false,
    this.blockingErrors = const [],
    this.warnings = const [],
    this.requiresConfirmation = false,
    this.add = const [],
    this.update = const [],
    this.keep = const [],
    this.remove = const [],
    this.phoneBlockers = const [],
    this.keptFromComputer = const [],
  });

  /// Staged from the computer, mods the phone cannot install: kept, not removed.
  final List<String> keptFromComputer;

  final bool hasChanges;
  final List<String> blockingErrors;
  final List<String> warnings;
  final bool requiresConfirmation;
  final List<PlannedMod> add;
  final List<PlannedMod> update;
  final List<PlannedMod> keep;

  /// File names switched off that are in the camera's memory.
  final List<String> remove;
  final List<String> phoneBlockers;

  /// Why this cannot be installed now, first the Mac's own reasons.
  List<String> get blockers => [...blockingErrors, ...phoneBlockers];

  /// File names the session may copy (added or updated).
  List<String> get push => [
    for (final m in [...add, ...update]) m.filename,
  ];

  factory ModPlanPreview.fromMap(Map<dynamic, dynamic> m) {
    List<String> texts(String k) => [
      for (final e in (m[k] as List? ?? const [])) '$e',
    ];
    List<PlannedMod> mods(String k) => [
      for (final e in (m[k] as List? ?? const [])) PlannedMod.fromMap(e as Map),
    ];
    return ModPlanPreview(
      hasChanges: m['has_changes'] == true,
      blockingErrors: texts('blocking_errors'),
      warnings: texts('warnings'),
      requiresConfirmation: m['requires_confirmation'] == true,
      add: mods('mods_to_add'),
      update: mods('mods_to_update'),
      keep: mods('mods_to_keep'),
      remove: [
        for (final e in (m['mods_to_remove'] as List? ?? const []))
          '${(e as Map)['filename']}',
      ],
      phoneBlockers: texts('phone_blockers'),
      keptFromComputer: texts('phone_kept'),
    );
  }

  factory ModPlanPreview.failed(String message) =>
      ModPlanPreview(blockingErrors: [message]);
}

/// What happened to one mod in the last install.
enum ModOutcome {
  installed,
  alreadyThere,
  removed,

  /// Staged from the computer, a mod the phone cannot install: kept.
  keptFromComputer,

  /// Hot reload: the new file is in place, the camera's MENU loads it.
  openMenu,
  notDone,
}

/// Per-mod status after an install, from the receipt's mlv2_sync lists
/// (mods_pushed, mods_reloaded, mods_removed) and the plan's keep list.
Map<String, ModOutcome> modOutcomes(ModInstallResult r, ModPlanPreview plan) {
  final sync = (r.receipt?['mlv2_sync'] as Map?) ?? const {};
  List<String> names(Object? v) => [
    for (final e in (v as List? ?? const []))
      e is Map ? '${e['filename']}' : '$e',
  ];
  final installed = {
    ...names(sync['mods_pushed']),
    ...names(sync['mods_reloaded']),
  };
  final removed = names(sync['mods_removed']).toSet();
  final out = <String, ModOutcome>{};
  for (final m in [...plan.add, ...plan.update]) {
    out[m.filename] = switch (m.filename) {
      final f when r.success && r.reloadPending.contains(f) =>
        ModOutcome.openMenu,
      final f when r.success && installed.contains(f) => ModOutcome.installed,
      _ => ModOutcome.notDone,
    };
  }
  for (final f in plan.keptFromComputer) {
    out[f] = ModOutcome.keptFromComputer;
  }
  for (final m in plan.keep) {
    out[m.filename] = r.success ? ModOutcome.alreadyThere : ModOutcome.notDone;
  }
  for (final f in plan.remove) {
    out[f] = r.success && removed.contains(f)
        ? ModOutcome.removed
        : ModOutcome.notDone;
  }
  return out;
}
