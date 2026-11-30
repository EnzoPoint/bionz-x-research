import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/mods_models.dart';
import '../models/phone_mods.dart';
import '../services/phone_mods_bridge.dart';

/// The phone's mod catalog and its several-mod install, kept with the Mods
/// tab: which mods the phone can install on this camera build, the custom
/// .mod files, the mods switched on, and the last install.
class PhoneModsController extends ChangeNotifier {
  PhoneModsController(
    this.bridge, {
    Future<PhoneModsManifest> Function()? loadManifest,
  }) : _loadManifest = loadManifest ?? PhoneModsManifest.load;

  final PhoneModsBridge bridge;
  final Future<PhoneModsManifest> Function() _loadManifest;

  PhoneModsManifest? manifest;
  PhoneModsState state = const PhoneModsState();

  /// The manifest's target for the catalog on screen ([noteTarget]).
  PhoneModsTarget? target;

  /// The camera the last read found ([noteCameraRead]): its build.
  CameraFacts? camera;

  /// The mods switched on (catalog ids and `custom:<file>`).
  final Set<String> selected = {};

  bool importing = false;

  /// The last import: the file added, or the Mac's reason for refusing it
  /// with the native side's code for it (plain words are chosen by it).
  String? importedName;
  String? importError;
  String? importErrorCode;

  bool installing = false;
  ModInstallProgress? progress;
  ModInstallResult? result;

  /// The confirmed preview of the last install, for its per-mod status.
  ModPlanPreview? installedPlan;

  Future<void>? _opening;
  bool _defaultsApplied = false;
  String? _lastStaged;
  bool _disposed = false;
  StreamSubscription<void>? _changes;

  /// Loads the manifest and the native state once, then follows the native
  /// side's own changes (a file picked while the app was recreated).
  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
    _changes ??= bridge.changes.listen((_) => refresh());
    try {
      manifest = await _loadManifest();
    } catch (_) {
      manifest = null;
    }
    await refresh();
  }

  Future<void> refresh() async {
    try {
      state = await bridge.state();
      // An import that ended while no call was waiting for it.
      final late = state.importedLate;
      if (late != null) {
        importedName = late;
        importError = null;
        final id = state.custom
            .where((c) => c.filename == late)
            .firstOrNull
            ?.id;
        if (id != null) selected.add(id);
      } else if (state.importErrorLate != null) {
        importError = state.importErrorLate;
        importErrorCode = state.importErrorCodeLate;
        importedName = null;
      }
    } catch (_) {
      // Keeps the last state: the native side answers again next time.
    }
    _notify();
  }

  /// The catalog on screen is for [model]: the manifest's target for it.
  /// Called while building, before anything is read: it does not notify.
  void noteTarget(String model) {
    final t = manifest?.forModel(model);
    if (t?.targetId == target?.targetId) return;
    target = t;
    _defaultsApplied = false;
    selected.clear();
    _lastStaged = null;
  }

  /// The build the phone may send files for: the target's one build, or the
  /// one the last read found on this camera; null before a read or when the
  /// build is unknown (never guessed).
  String? get build {
    final t = target;
    if (t == null) return null;
    final c = camera;
    return t.resolve(c != null && c.target == t.targetId ? c.build : null);
  }

  /// The camera was read for this target, whatever its build turned out.
  bool get buildRead {
    final t = target;
    final c = camera;
    if (t == null || !t.buildProbe) return true;
    return c != null &&
        c.target == t.targetId &&
        (c.buildStatus == BuildStatus.known ||
            c.buildStatus == BuildStatus.unknown);
  }

  /// [id]'s file as the phone would send it: for the build that was read,
  /// or before a read the first build that has one (to show and tick).
  PhoneModPin? pin(String id) => target?.pin(id, build, anyBuild: !buildRead);

  /// A Mod Loader v2 is published for this target.
  bool get loaderPublished => target?.loaderRelease != null;

  /// A catalog mod has a file the phone may send to this camera, in this
  /// app build.
  bool installable(String id) {
    final t = target;
    final p = pin(id);
    if (t == null || p == null || !p.available || !loaderPublished) {
      return false;
    }
    return state.missingFile(t.targetId, _fileBuild(t, id), id) == null;
  }

  /// The build whose file of [id] the screen shows (see [pin]).
  String _fileBuild(PhoneModsTarget t, String id) =>
      build ?? t.entry(id)?.builds.firstOrNull ?? '';

  /// Why [id] cannot be installed from the phone, in the phone tools' words
  /// (English), or null.
  String? unavailableReason(String id) {
    final t = target;
    final p = pin(id);
    if (t == null || p == null) return null;
    if (!p.available) return p.reason;
    if (!loaderPublished) return t.loaderReason;
    return state.missingFile(t.targetId, _fileBuild(t, id), id);
  }

  /// The Mac's initial selection: default_enabled and available. Called
  /// while building, before [selected] is read: it does not notify.
  void applyDefaults(List<CatalogMod> mods) {
    if (_defaultsApplied || manifest == null) return;
    _defaultsApplied = true;
    selected.addAll([
      for (final m in mods)
        if (m.defaultEnabled && installable(m.id)) m.id,
    ]);
  }

  /// A new camera read: mods already in its memory start switched on, so an
  /// install does not remove them unless the owner switches them off. Called
  /// while building, before [selected] is read: it does not notify.
  void noteCameraRead(CameraScan? scan) {
    if (scan == null || !scan.done || manifest == null) return;
    camera = scan.camera;
    final key = scan.stagedMods.join('|');
    if (key == _lastStaged) return;
    _lastStaged = key;
    for (final file in scan.stagedMods) {
      final id = _idFor(file);
      if (id != null) selected.add(id);
    }
  }

  String? _idFor(String filename) {
    final lower = filename.toLowerCase();
    for (final p in target?.mods ?? const <PhoneModEntry>[]) {
      if (p.filename.toLowerCase() == lower && installable(p.id)) return p.id;
    }
    for (final c in state.custom) {
      if (c.filename.toLowerCase() == lower) return c.id;
    }
    return null;
  }

  void toggle(String id, bool on) {
    if (on) {
      selected.add(id);
    } else {
      selected.remove(id);
    }
    _notify();
  }

  /// The ids switched on, in the catalog's order, then the custom mods.
  /// A catalog mod this build cannot install does not count, even ticked.
  List<String> get orderedSelection => [
    for (final p in target?.mods ?? const <PhoneModEntry>[])
      if (selected.contains(p.id) && installable(p.id)) p.id,
    for (final c in state.custom)
      if (selected.contains(c.id)) c.id,
  ];

  Future<void> importCustom() async {
    if (importing) return;
    importing = true;
    importError = null;
    importErrorCode = null;
    importedName = null;
    _notify();
    try {
      final r = await bridge.importCustomMod();
      state = r.state;
      importError = r.error;
      importErrorCode = r.errorCode;
      final added = r.added;
      if (added != null) {
        importedName = added.filename;
        // As the Mac does: a freshly added mod is switched on.
        selected.add(added.id);
      }
    } catch (e) {
      importError = '$e';
      importErrorCode = 'read';
    }
    importing = false;
    _notify();
  }

  Future<void> removeCustom(String id) async {
    try {
      state = await bridge.removeCustomMod(id);
      selected.remove(id);
    } catch (_) {}
    _notify();
  }

  /// plan_install() for the mods switched on, on the last camera read.
  Future<ModPlanPreview> plan(ModsCameraStatus? status) async {
    final usb = status?.usb;
    if (usb == null || !usb.done) {
      return ModPlanPreview.failed(
        'The camera was not read.',
        code: 'not_read',
      );
    }
    try {
      return await bridge.planMods(orderedSelection);
    } catch (e) {
      return ModPlanPreview.failed('$e');
    }
  }

  /// One USB session: the Mac's start_install() of the plan [confirmed]
  /// showed. [acknowledged] is the owner's own tick for its warnings. When
  /// the camera can no longer take it, the refusal is the result, so a
  /// progress dialog always ends.
  Future<ModInstallResult> install(
    ModsCameraStatus? status,
    ModPlanPreview confirmed, {
    required bool acknowledged,
    required bool ready,
  }) async {
    installedPlan = confirmed;
    if (!ready) {
      final refused = ModInstallResult.failed(
        'The camera was not read, or cannot take the install now. Nothing was written.',
        code: 'not_ready',
      );
      if (!installing) {
        progress = null;
        result = refused;
        _notify();
      }
      return refused;
    }
    installing = true;
    progress = const ModInstallProgress(step: 'scan');
    result = null;
    _notify();
    ModInstallResult r;
    try {
      r = await bridge.installMods(
        mods: orderedSelection,
        acknowledged: acknowledged,
        onProgress: (p) {
          // An upload count keeps the Mac's step message it belongs to.
          final current = progress;
          progress = p.isUpload && current != null ? current.withUpload(p) : p;
          _notify();
        },
      );
    } catch (e) {
      r = ModInstallResult.failed('$e');
    }
    installing = false;
    result = r;
    _notify();
    return r;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _changes?.cancel();
    super.dispose();
  }
}
