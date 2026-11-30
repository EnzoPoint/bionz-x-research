import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../services/mods_bridge.dart';
import '../services/phone_mods_bridge.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'mods_catalog.dart';
import 'mods_guides.dart';
import 'mods_setup.dart';
import 'phone_mods_controller.dart';

/// The Mods tab's three sections, after the desktop Mod Manager: its
/// help (Guided Setup checklists and docs/MOD_MANAGER_GUI.md), its camera
/// and tools state (Guided Setup step 1 and Tools & Setup), and its
/// "Mods & Tweaks" page.
enum ModsSection { guides, setup, catalog }

/// Keeps the Mods tab's state while other tabs are shown: the catalog
/// (loaded once), the last camera scan and the open section.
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

  /// Last scan, or null until the first one answers.
  ModsCameraStatus? status;
  bool scanning = false;

  /// Touch-mod install from the phone: running, its progress, its result.
  bool installing = false;
  ModInstallProgress? installProgress;
  ModInstallResult? installResult;

  /// The last read says the install can be offered (see CameraScan).
  bool get canInstallTouchMod =>
      !scanning && !installing && (status?.usb?.installReady ?? false);

  /// The same, for the several-mod install.
  bool get canInstallMods => canInstallTouchMod && !phoneMods.installing;

  /// Opens on Setup, as the Mod Manager opens on its Guided Setup.
  ModsSection section = ModsSection.setup;

  Future<void>? _catalogLoad;
  StreamSubscription<void>? _usbChanges;
  bool _peekAfterScan = false;
  bool _disposed = false;

  /// The catalog of the connected camera (ILCE-6400 when there is none).
  ModsTarget? get target => catalog?.forModel(status?.model);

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

  /// "Detect camera": the read-only camera scan.
  Future<void> scan() => _read(bridge.scanCamera);

  /// Writes Mod Loader v2 and MenuTouchFull.mod to the camera's RAM, then
  /// reads the camera again. Only after the explanation and the confirm
  /// dialog (mods_install_flow.dart).
  Future<ModInstallResult> installTouchMod() async {
    if (!canInstallTouchMod) {
      return ModInstallResult.failed(
        'The camera was not read, or cannot take the install.',
      );
    }
    installing = true;
    installProgress = const ModInstallProgress(step: 'scan');
    installResult = null;
    _notify();
    ModInstallResult result;
    try {
      result = await bridge.installTouchMod((p) {
        // An upload count keeps the Mac's step message it belongs to.
        installProgress = p.isUpload
            ? (installProgress?.withUpload(p) ?? p)
            : p;
        _notify();
      });
    } catch (e) {
      result = ModInstallResult.failed('$e');
    }
    installing = false;
    installResult = result;
    _notify();
    await scan();
    return result;
  }

  /// "Export receipts": shares what the phone kept; how many files.
  Future<int> exportReceipts() => bridge.exportReceipts();

  /// A failed read reads as "no camera", as the Mod Manager's
  /// detect_camera() does.
  Future<void> _read(Future<ModsCameraStatus> Function() read) async {
    if (scanning) return;
    scanning = true;
    _notify();
    try {
      status = await read();
    } catch (_) {
      status = ModsCameraStatus.offline;
    } finally {
      scanning = false;
      _notify();
    }
    if (_peekAfterScan && !_disposed) {
      _peekAfterScan = false;
      await _read(bridge.peek);
    }
  }

  void select(ModsSection s) {
    if (section == s) return;
    section = s;
    _notify();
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
/// Manager. This is the shell: it reads the catalog and the camera state;
/// installing is not wired yet. One column on phones, a section list and
/// the section side by side on unfolded screens.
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
      builder: (ctx, _) => LayoutBuilder(
        builder: (ctx, c) =>
            c.maxWidth >= Breakpoints.wide ? _wide(ctx) : _single(ctx),
      ),
    );
  }

  Widget _header(AppLocalizations l) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(l.modsTitle, style: LabType.headline),
      const SizedBox(height: Space.xxs),
      Text(l.modsSubtitle, style: LabType.caption),
    ],
  );

  /// Phone composition; a centered column on portrait tablets.
  Widget _single(BuildContext context) {
    final l = context.l10n;
    return ListView(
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
              _SectionTabs(section: _c.section, onSelect: _c.select),
              const SizedBox(height: Space.lg),
              _body(wide: false),
            ],
          ),
        ),
      ],
    );
  }

  /// Unfolded screens: the sections as a short list on the left, as in the
  /// Mod Manager's sidebar, with its "Safe by default" note under them.
  Widget _wide(BuildContext context) {
    final l = context.l10n;
    return MaxWidth(
      maxWidth: 1180,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 300,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                0,
                Space.xl,
              ),
              children: [
                _header(l),
                const SizedBox(height: Space.lg),
                for (final s in ModsSection.values)
                  _SectionListItem(
                    section: s,
                    selected: s == _c.section,
                    onTap: () => _c.select(s),
                  ),
                const SizedBox(height: Space.lg),
                const ModsSafeNote(),
              ],
            ),
          ),
          const SizedBox(width: Space.lg + Space.xxs),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                0,
                Space.md + 6,
                Space.lg,
                Space.xl,
              ),
              children: [MaxWidth(child: _body(wide: true))],
            ),
          ),
        ],
      ),
    );
  }

  /// The open section, cross-faded with a slight rise when it changes.
  Widget _body({required bool wide}) {
    final child = switch (_c.section) {
      ModsSection.guides => ModsGuidesSection(showSafeNote: !wide),
      ModsSection.setup => ModsSetupSection(
        status: _c.status,
        scanning: _c.scanning,
        onCheckAgain: _c.scan,
        onExportReceipts: _c.bridge.keepsReceipts ? _c.exportReceipts : null,
      ),
      ModsSection.catalog => ModsCatalogSection(
        target: _c.target,
        controller: _c,
      ),
    };
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.01),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(key: ValueKey(_c.section), child: child),
    );
  }
}

extension ModsSectionText on AppLocalizations {
  String modsSection(ModsSection s) => switch (s) {
    ModsSection.guides => modsSectionGuides,
    ModsSection.setup => modsSectionSetup,
    ModsSection.catalog => modsSectionCatalog,
  };

  String modsSectionDetail(ModsSection s) => switch (s) {
    ModsSection.guides => modsSectionGuidesDetail,
    ModsSection.setup => modsSectionSetupDetail,
    ModsSection.catalog => modsSectionCatalogDetail,
  };
}

/// The three sections as words, the open one in ink with a short rule
/// under it that grows in place.
class _SectionTabs extends StatelessWidget {
  const _SectionTabs({required this.section, required this.onSelect});

  final ModsSection section;
  final ValueChanged<ModsSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // Scrolls sideways when large text no longer fits the width.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final s in ModsSection.values) ...[
            if (s != ModsSection.values.first) const SizedBox(width: Space.lg),
            _SectionTab(
              label: l.modsSection(s),
              selected: s == section,
              onTap: () => onSelect(s),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTab extends StatelessWidget {
  const _SectionTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = Motion.of(context, Motion.base);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.xsAll,
        child: SizedBox(
          height: 44,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: d,
                curve: Motion.curve,
                style: LabType.label.copyWith(
                  fontSize: 15,
                  color: selected ? LabColors.ink : LabColors.muted,
                ),
                child: Text(label, maxLines: 1),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: d,
                curve: Motion.curve,
                height: 2,
                width: selected ? 22 : 0,
                color: LabColors.ink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section in the wide layout's list: its name and what it holds, a
/// short ink bar beside the open one.
class _SectionListItem extends StatelessWidget {
  const _SectionListItem({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final ModsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = Motion.of(context, Motion.base);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(
            children: [
              AnimatedContainer(
                duration: d,
                curve: Motion.curve,
                width: 2,
                height: selected ? 34 : 0,
                color: LabColors.ink,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: d,
                      curve: Motion.curve,
                      style: LabType.label.copyWith(
                        fontSize: 15,
                        color: selected ? LabColors.ink : LabColors.inkSoft,
                      ),
                      child: Text(l.modsSection(section)),
                    ),
                    const SizedBox(height: 2),
                    Text(l.modsSectionDetail(section), style: LabType.caption),
                  ],
                ),
              ),
            ],
          ),
        ),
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
