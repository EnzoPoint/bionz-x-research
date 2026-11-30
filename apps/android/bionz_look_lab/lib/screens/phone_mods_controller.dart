import 'package:flutter/foundation.dart';

import '../models/mods_models.dart';
import '../models/phone_mods.dart';
import '../services/phone_mods_bridge.dart';
import '../services/usb_mods_bridge.dart';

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

  /// The mods switched on (catalog ids and `custom:<file>`).
  final Set<String> selected = {};

  bool importing = false;

  /// The last import: the file added, or the Mac's reason for refusing it.
  String? importedName;
  String? importError;

  bool installing = false;
  ModInstallProgress? progress;
  ModInstallResult? result;

  /// The confirmed preview of the last install, for its per-mod status.
  ModPlanPreview? installedPlan;

  Future<void>? _opening;
  bool _defaultsApplied = false;
  String? _lastStaged;
  bool _disposed = false;

  /// Loads the manifest and the native state once.
  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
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
    } catch (_) {
      // Keeps the last state: the native side answers again next time.
    }
    _notify();
  }

  /// A catalog mod has a file published for this camera build, in this app build.
  bool installable(String id) =>
      (manifest?.pin(id)?.available ?? false) &&
      !state.missingFiles.containsKey(id);

  /// Why [id] cannot be installed from the phone, or null.
  String? unavailableReason(String id) {
    final pin = manifest?.pin(id);
    if (pin == null) return null;
    if (!pin.available) return pin.reason;
    return state.missingFiles[id];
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
    final key = scan.stagedModFiles.join('|');
    if (key == _lastStaged) return;
    _lastStaged = key;
    for (final file in scan.stagedModFiles) {
      final id = _idFor(file);
      if (id != null) selected.add(id);
    }
  }

  String? _idFor(String filename) {
    final lower = filename.toLowerCase();
    for (final p in manifest?.mods ?? const <PhoneModPin>[]) {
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
    for (final p in manifest?.mods ?? const <PhoneModPin>[])
      if (selected.contains(p.id) && installable(p.id)) p.id,
    for (final c in state.custom)
      if (selected.contains(c.id)) c.id,
  ];

  Future<void> importCustom() async {
    if (importing) return;
    importing = true;
    importError = null;
    importedName = null;
    _notify();
    try {
      final r = await bridge.importCustomMod();
      state = r.state;
      importError = r.error;
      final added = r.added;
      if (added != null) {
        importedName = added.filename;
        // As the Mac does: a freshly added mod is switched on.
        selected.add(added.id);
      }
    } catch (e) {
      importError = '$e';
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

  /// plan_install() for the mods switched on and the last camera read.
  Future<ModPlanPreview> plan(ModsCameraStatus? status) async {
    final usb = status?.usb;
    if (usb == null || !usb.done) {
      return ModPlanPreview.failed('The camera was not read.');
    }
    try {
      return await bridge.planMods(
        orderedSelection,
        planCamera(detectCameraMap(usb), usb),
      );
    } catch (e) {
      return ModPlanPreview.failed('$e');
    }
  }

  /// One USB session: Mod Loader v2, then the confirmed plan.
  Future<ModInstallResult> install(
    ModsCameraStatus? status,
    ModPlanPreview confirmed,
  ) async {
    final read = status?.usb;
    installing = true;
    progress = const ModInstallProgress(ModInstallStep.checkFiles);
    result = null;
    installedPlan = confirmed;
    _notify();
    ModInstallResult r;
    try {
      r = await bridge.installMods(
        mods: orderedSelection,
        confirmed: confirmed,
        acknowledged: true,
        fallbackModel: read?.modelSource == 'usb_product_name'
            ? read?.model
            : null,
        onProgress: (p) {
          progress = p;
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
    super.dispose();
  }
}
