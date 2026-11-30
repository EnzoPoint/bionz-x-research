import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../services/mods_bridge.dart';
import '../services/phone_mods_bridge.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';
import 'mods_catalog.dart';
import 'mods_guides.dart';
import 'mods_phone_install.dart';
import 'mods_setup.dart';
import 'phone_mods_controller.dart';

/// Keeps the Mods tab's state while other tabs are shown: the catalog
/// (loaded once) and the last camera check.
class ModsController extends ChangeNotifier {
  ModsController(
    this.bridge, {
    Future<ModsCatalog> Function()? loadCatalog,
    PhoneModsController? phoneMods,
  }) : _loadCatalog = loadCatalog ?? ModsCatalog.load,
       phoneMods =
           phoneMods ?? PhoneModsController(const PlatformPhoneModsBridge()) {
    this.phoneMods.addListener(_notify);
  }

  final ModsBridge bridge;
  final Future<ModsCatalog> Function() _loadCatalog;

  /// Several mods at once from the phone, and the custom .mod files.
  final PhoneModsController phoneMods;

  ModsCatalog? catalog;

  /// Last answer, or null until the first one.
  ModsCameraStatus? status;

  /// A look at the cable or a check of the camera is running.
  bool scanning = false;

  /// "Check the camera" is running: the camera is being read over USB (a
  /// look at the cable alone is not a check).
  bool reading = false;

  /// The last check says the phone can install on this camera (see
  /// CameraScan.installReady), and nothing else runs on it.
  bool get canInstallMods =>
      !scanning &&
      !phoneMods.installing &&
      (status?.usb?.installReady ?? false);

  Future<void>? _catalogLoad;
  StreamSubscription<void>? _usbChanges;
  bool _peekAfterScan = false;
  bool _disposed = false;

  /// The catalog of the connected camera (ILCE-6400 when there is none).
  ModsTarget? get target => catalog?.forModel(status?.model);

  /// The phone has files for the catalog on screen (its manifest serves
  /// this body): its mods get a tick.
  bool get onPhone {
    final t = target;
    return t != null && phoneMods.manifest?.forModel(t.model) != null;
  }

  /// Keeps the phone's ticks in step with the catalog on screen and the last
  /// check, before the list and the install bar are built. It does not
  /// notify (called while building).
  void syncPhoneMods() {
    final t = target;
    if (t == null || !onPhone) return;
    phoneMods.noteTarget(t.model);
    phoneMods.noteCameraRead(status?.usb);
    phoneMods.applyDefaults(t.mods);
  }

  /// Called when the tab shows: loads the catalog once, looks at the
  /// camera without reading it, and follows the cable from then on.
  void open() {
    phoneMods.open();
    _catalogLoad ??= _loadCatalog()
        .catchError((Object _) => const ModsCatalog([]))
        .then((c) {
          catalog = c;
          _notify();
        });
    _usbChanges ??= bridge.changes.listen((_) {
      if (scanning) {
        _peekAfterScan = true;
      } else {
        _read(bridge.peek);
      }
    });
    _read(bridge.peek);
  }

  /// "Check the camera": the read-only camera check.
  Future<void> scan() => _read(bridge.scanCamera, check: true);

  /// "Share install reports": shares what the phone kept; how many files.
  Future<int> exportReceipts() => bridge.exportReceipts();

  /// A failed read reads as "no camera", as the Mod Manager's
  /// detect_camera() does.
  Future<void> _read(
    Future<ModsCameraStatus> Function() read, {
    bool check = false,
  }) async {
    if (scanning) return;
    scanning = true;
    reading = check;
    _notify();
    try {
      status = await read();
    } catch (_) {
      status = ModsCameraStatus.offline;
    } finally {
      scanning = false;
      reading = false;
      _notify();
    }
    if (_peekAfterScan && !_disposed) {
      _peekAfterScan = false;
      await _read(bridge.peek);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _usbChanges?.cancel();
    phoneMods.removeListener(_notify);
    phoneMods.dispose();
    super.dispose();
  }
}

/// Mods: install camera mods from the phone instead of the Mac Mod
/// Manager, on one screen (suivi/AUDIT-MODS-UI.md section 3): the camera
/// card (where it stands and the next step), the mods to choose, the
/// owner's own .mod files, the permanent changes, and a bar fixed at the
/// bottom whose one action says what happens next ("Check the camera",
/// then "Install 2 mods"). On unfolded screens the card and the help sit
/// on the left, the mods on the right.
class ModsTab extends StatefulWidget {
  const ModsTab({super.key, required this.controller});

  final ModsController controller;

  @override
  State<ModsTab> createState() => _ModsTabState();
}

class _ModsTabState extends State<ModsTab> {
  ModsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.open();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (ctx, _) {
        // The ticks in step before the list and the bar read them.
        _c.syncPhoneMods();
        return Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, c) =>
                    c.maxWidth >= Breakpoints.wide ? _wide(ctx) : _single(ctx),
              ),
            ),
            ModsInstallBar(controller: _c),
          ],
        );
      },
    );
  }

  Widget _header(AppLocalizations l, {bool help = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(l.modsTitle, style: LabType.headline)),
          if (help)
            TextLink(
              '${l.modsSectionGuides} ›',
              key: const ValueKey('modsHelp'),
              onTap: () => openModsHelp(context),
            ),
        ],
      ),
      const SizedBox(height: Space.xxs),
      Text(l.modsSubtitle, style: LabType.caption),
    ],
  );

  ModsMods get _mods => ModsMods(
    target: _c.target,
    ui: _c.catalog?.ui ?? const ModManagerUi(),
    controller: _c,
  );

  /// Phone composition; a centered column on portrait tablets.
  Widget _single(BuildContext context) {
    final l = context.l10n;
    return ListView(
      key: const ValueKey('modsScroll'),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.xl,
      ),
      children: [
        MaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(l),
              const SizedBox(height: Space.md),
              ModsCameraCard(controller: _c),
              const SizedBox(height: Space.lg),
              _mods,
            ],
          ),
        ),
      ],
    );
  }

  /// Unfolded screens: the camera card and the help on the left, the mods
  /// on the right; the same content.
  Widget _wide(BuildContext context) {
    final l = context.l10n;
    return MaxWidth(
      maxWidth: 1180,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 380,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                0,
                Space.xl,
              ),
              children: [
                _header(l, help: false),
                const SizedBox(height: Space.md),
                ModsCameraCard(controller: _c),
                const SizedBox(height: Space.lg),
                const ModsGuidesSection(),
              ],
            ),
          ),
          const SizedBox(width: Space.lg + Space.xxs),
          Expanded(
            child: ListView(
              key: const ValueKey('modsScroll'),
              padding: const EdgeInsets.fromLTRB(
                0,
                Space.md + 6,
                Space.lg,
                Space.xl,
              ),
              children: [MaxWidth(child: _mods)],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Mod Manager's sidebar note "Safe by default": what can be undone.
class ModsSafeNote extends StatelessWidget {
  const ModsSafeNote({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: const BoxDecoration(color: LabColors.sunken),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.modsSafeTitle, style: LabType.label),
          const SizedBox(height: Space.xxs),
          Text(
            l.modsSafeBody,
            style: LabType.caption.copyWith(color: LabColors.inkSoft),
          ),
        ],
      ),
    );
  }
}
