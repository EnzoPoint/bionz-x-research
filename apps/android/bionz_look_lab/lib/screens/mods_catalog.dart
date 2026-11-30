import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../models/phone_mods.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/mods_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'mods_guides.dart';
import 'mods_tab.dart';
import 'phone_mods_controller.dart';

/// The mods, below the camera card: what each one changes for the photos
/// or the videos first, its test level in human words, the Mod Manager's
/// exact texts folded in its sheet (catalog.json, from catalog.py and
/// tools/mod_manager_ui by tool/gen_mods_catalog.py). Then the owner's own
/// .mod files (folded, advanced) and the permanent changes, which stay on
/// the computer.
class ModsMods extends StatelessWidget {
  const ModsMods({
    super.key,
    required this.target,
    required this.controller,
    this.ui = const ModManagerUi(),
  });

  /// The catalog of the connected camera, null while it loads.
  final ModsTarget? target;

  /// The Mod Manager window's words (status labels, button names).
  final ModManagerUi ui;

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final t = target;
    if (t == null) return const SizedBox(height: Space.xxl);
    final l = context.l10n;
    final c = controller;
    final onPhone = c.onPhone;
    final phone = onPhone ? c.phoneMods : null;
    final rows = [
      for (final m in t.mods) (mod: m, where: modWhere(c.phoneMods, t, m.id)),
    ];
    final installable = [
      for (final r in rows)
        if (r.where.kind == WhereKind.phone &&
            !devTestModIds.contains(r.mod.id))
          r,
    ];
    final dev = [
      for (final r in rows)
        if (devTestModIds.contains(r.mod.id)) r,
    ];
    final other = [
      for (final r in rows)
        if (r.where.kind != WhereKind.phone &&
            !devTestModIds.contains(r.mod.id))
          r,
    ];
    Widget row(({CatalogMod mod, ModWhere where}) r) => _ModRow(
      key: ValueKey('mod-${r.mod.id}'),
      mod: r.mod,
      where: r.where,
      ui: ui,
      phone: r.where.kind == WhereKind.phone ? phone : null,
      onOpen: () =>
          showModSheet(context, controller: c, target: t, mod: r.mod, ui: ui),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SectionHeader(
            l.modsRuntimeTitle,
            trailing: ModsTag(l.modsBadgeMemory),
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(l.modsRuntimeNote, style: LabType.caption),
        if (installable.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            l.modsTickToInstall,
            style: LabType.caption.copyWith(color: LabColors.ink),
          ),
        ],
        const SizedBox(height: Space.sm),
        if (installable.isNotEmpty)
          RowGroup(children: [for (final r in installable) row(r)]),
        if (other.isNotEmpty)
          _Group(
            key: const ValueKey('modsNotAvailable'),
            title: l.modsNotAvailableGroup(other.length),
            // Nothing to tick: the reasons are the content, shown open.
            open: installable.isEmpty,
            children: [for (final r in other) row(r)],
          ),
        if (dev.isNotEmpty)
          _Group(
            key: const ValueKey('modsDevTests'),
            title: l.modsDevGroup,
            children: [for (final r in dev) row(r)],
          ),
        if (phone != null) ...[
          const SizedBox(height: Space.lg),
          Container(
            color: LabColors.surface,
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            child: ModsFold(
              key: const ValueKey('ownModsFold'),
              title: l.phoneModsCustomTitle,
              children: [PhoneOwnMods(phone: phone, ui: ui)],
            ),
          ),
        ],
        const SizedBox(height: Space.xl),
        _PermanentChanges(target: t, ui: ui),
      ],
    );
  }
}

/// A folded group of rows under the list (mods not available here, the
/// developer tests).
class _Group extends StatelessWidget {
  const _Group({
    super.key,
    required this.title,
    required this.children,
    this.open = false,
  });

  final String title;
  final List<Widget> children;
  final bool open;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: ColoredBox(
      color: LabColors.surface,
      child: Padding(
        padding: const EdgeInsets.only(left: Space.md, right: Space.xs),
        child: ModsFold(title: title, open: open, children: children),
      ),
    ),
  );
}

enum WhereKind {
  /// Ticked here and installed from the phone.
  phone,

  /// No file is published for this camera build.
  noFile,

  /// A file is published, but the phone leaves it to the computer.
  computerOnly,

  /// Published, but this copy of the app was built without the file.
  notInBuild,

  /// The camera's build was read but is not one the phone has files for.
  unknownBuild,

  /// No Mod Loader v2 is published for this body (the ILCE-6400A).
  noLoader,

  /// No phone manifest for this body.
  unknown,
}

/// Where a catalog mod installs from, with the phone's own facts about its
/// file (English, from phone_mods.json or the native side).
class ModWhere {
  const ModWhere(
    this.kind, {
    this.phone,
    this.pin,
    this.file,
    this.note,
    this.builds,
  });

  final WhereKind kind;
  final PhoneModsController? phone;

  /// The phone's file for this mod, when it has one (its version and note
  /// say "emulator only" when that is all it was tried on).
  final PhoneModPin? pin;

  /// Before the camera's build is read: the builds that have a file.
  final List<String>? builds;

  /// The phone's file ("MTF2 for 8.2.5.7, release mlv2-layout-build-5").
  final String? file;

  /// Why the phone cannot install it, in the phone tools' words.
  final String? note;
}

/// Where [id] installs from, for the camera's target and build.
ModWhere modWhere(PhoneModsController phone, ModsTarget t, String id) {
  final target = phone.target;
  if (target == null || phone.manifest?.forModel(t.model) == null) {
    return const ModWhere(WhereKind.unknown);
  }
  final pin = phone.pin(id);
  if (pin == null) return const ModWhere(WhereKind.unknown);
  if (pin.computerOnly) {
    return ModWhere(
      WhereKind.computerOnly,
      phone: phone,
      pin: pin,
      note: pin.reason,
    );
  }
  if (!phone.loaderPublished) {
    return ModWhere(
      WhereKind.noLoader,
      phone: phone,
      pin: pin,
      note: target.loaderReason,
    );
  }
  if (!pin.available) {
    if (phone.buildRead && phone.build == null) {
      return ModWhere(WhereKind.unknownBuild, phone: phone, pin: pin);
    }
    final reason =
        pin.reason ??
        target
            .entry(id)
            ?.files
            .where((f) => f.reason != null)
            .firstOrNull
            ?.reason;
    return ModWhere(WhereKind.noFile, phone: phone, pin: pin, note: reason);
  }
  if (!phone.installable(id)) {
    return ModWhere(
      WhereKind.notInBuild,
      phone: phone,
      pin: pin,
      note: phone.unavailableReason(id),
    );
  }
  return ModWhere(
    WhereKind.phone,
    phone: phone,
    pin: pin,
    file: pin.version,
    note: pin.note,
    // Before the build is read: the builds that have this file.
    builds: target.buildProbe && !phone.buildRead
        ? target.entry(id)?.builds
        : null,
  );
}

extension on AppLocalizations {
  /// A row's one-line "why not here".
  String whereShort(WhereKind kind) => switch (kind) {
    WhereKind.phone => modsDetailOnPhone,
    WhereKind.computerOnly || WhereKind.unknown => modsComputerOnly,
    WhereKind.notInBuild => phoneModsNotInBuild,
    _ => phoneModsNotForCamera,
  };

  /// The sheet's "Where to install it", in one sentence.
  String whereLong(ModWhere w) {
    final phone = w.phone;
    final target = phone?.target;
    final build = phone?.build;
    return switch (w.kind) {
      WhereKind.phone =>
        w.builds == null
            ? modsDetailOnPhone
            : '$modsDetailOnPhone. ${phoneModsBuildsBeforeRead(w.builds!.join(', '))}',
      WhereKind.noFile =>
        target == null
            ? phoneModsNotForCamera
            : (build == null || build.isEmpty
                  ? phoneModsNoFileModel(target.model, target.firmware)
                  : phoneModsNoFileYet(target.firmware, build)),
      WhereKind.unknownBuild => phoneModsUnknownBuild,
      WhereKind.noLoader => phoneModsNoLoader(target?.model ?? ''),
      WhereKind.computerOnly => phoneModsComputerOnlyWhy,
      WhereKind.notInBuild => phoneModsNotInBuildWhy,
      WhereKind.unknown => switch (phone?.manifest?.targets.firstOrNull) {
        final t? => phoneModsOtherBody(
          t.model,
          t.firmware,
          t.builds.join(', '),
        ),
        null => modsComputerOnly,
      },
    };
  }
}

/// A catalog mod: its tick when the phone can install it, the plain title
/// in bold, the Mod Manager's name small and grey (the one on the camera's
/// MENU → Mods), what it does in one line, its test level, its short
/// warning; or, when the phone cannot install it, why in one line. Tap for
/// its sheet.
class _ModRow extends StatelessWidget {
  const _ModRow({
    super.key,
    required this.mod,
    required this.where,
    required this.ui,
    required this.onOpen,
    this.phone,
  });

  final CatalogMod mod;
  final ModWhere where;
  final ModManagerUi ui;
  final VoidCallback onOpen;

  /// Set when the phone can install it: the row has a tick.
  final PhoneModsController? phone;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = phone;
    final plainTitle = l.modTitle(mod.id);
    final title = plainTitle ?? mod.title;
    final installable = where.kind == WhereKind.phone;
    final warning = installable ? l.modShortWarning(mod) : null;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            p == null ? Space.md : Space.xxs,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p != null)
                Checkbox(
                  key: ValueKey('phoneMod-${mod.id}'),
                  value: p.selected.contains(mod.id),
                  onChanged: (v) => p.toggle(mod.id, v ?? false),
                  semanticLabel: title,
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: p == null ? 0 : Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: Space.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: LabType.label),
                          if (mod.recommended)
                            LabBadge(
                              l.modsBadgeRecommended,
                              background: LabColors.ink,
                              color: LabColors.surface,
                            ),
                        ],
                      ),
                      if (plainTitle != null)
                        Text(
                          mod.title,
                          locale: const Locale('en'),
                          style: LabType.caption.copyWith(
                            color: LabColors.muted,
                            fontSize: 11.5,
                          ),
                        ),
                      if (installable) ...[
                        const SizedBox(height: Space.xxs),
                        Text(
                          l.modPlain(mod.id) ?? mod.summaryIn(l.localeName),
                          style: LabType.caption.copyWith(
                            color: LabColors.inkSoft,
                          ),
                        ),
                        const SizedBox(height: Space.xxs),
                        Text(
                          l.modTestLevels(mod, ui, pin: where.pin).join(' · '),
                          key: ValueKey('modTest-${mod.id}'),
                          style: LabType.caption.copyWith(
                            color: modTestColor(mod, pin: where.pin),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (warning != null) ...[
                          const SizedBox(height: Space.xxs),
                          Text(
                            warning,
                            style: LabType.caption.copyWith(
                              color: LabColors.warning,
                            ),
                          ),
                        ],
                      ] else ...[
                        const SizedBox(height: 2),
                        Text(
                          l.whereShort(where.kind),
                          style: LabType.caption.copyWith(
                            color: LabColors.warning,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Space.xs),
              Padding(
                padding: EdgeInsets.only(top: p == null ? 2 : Space.sm + 2),
                child: const ModsChevron(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A mod's sheet: what it does, what to know, how well it is tested, where
/// to install it and how it goes away; the Mod Manager's exact texts
/// folded; a button to tick it.
Future<void> showModSheet(
  BuildContext context, {
  required ModsController controller,
  required ModsTarget target,
  required CatalogMod mod,
  required ModManagerUi ui,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) => ListenableBuilder(
    listenable: controller,
    builder: (ctx, _) =>
        _ModSheet(controller: controller, target: target, mod: mod, ui: ui),
  ),
);

class _ModSheet extends StatelessWidget {
  const _ModSheet({
    required this.controller,
    required this.target,
    required this.mod,
    required this.ui,
  });

  final ModsController controller;
  final ModsTarget target;
  final CatalogMod mod;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = l.localeName;
    final where = modWhere(controller.phoneMods, target, mod.id);
    final phone = controller.phoneMods;
    final installable = where.kind == WhereKind.phone && controller.onPhone;
    final ticked = phone.selected.contains(mod.id);
    final plainTitle = l.modTitle(mod.id);
    final know = <String>[
      ?l.modWarning(mod.id),
      ?l.modKnow(mod.id),
      if (l.modWarning(mod.id) == null && l.modKnow(mod.id) == null)
        ?mod.warningIn(lang),
      if (mod.requiresAck) l.modsAsksFirst,
    ];
    final body = LabType.body.copyWith(color: LabColors.ink);
    return _SheetFrame(
      key: ValueKey('modSheet-${mod.id}'),
      children: [
        Text(
          plainTitle ?? mod.title,
          style: LabType.heading.copyWith(fontSize: 22),
        ),
        if (plainTitle != null)
          Text(
            mod.title,
            locale: const Locale('en'),
            style: LabType.caption.copyWith(color: LabColors.muted),
          ),
        ModsHeading(l.modsDetailWhat),
        Text(l.modPlain(mod.id) ?? mod.summaryIn(lang), style: body),
        if (know.isNotEmpty) ...[
          ModsHeading(l.modsDetailKnow),
          for (final k in know)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xxs),
              child: Text(
                k,
                style: body.copyWith(
                  color: k == l.modsAsksFirst
                      ? LabColors.inkSoft
                      : LabColors.warning,
                ),
              ),
            ),
        ],
        ModsHeading(l.modsDetailTested),
        Text(
          l.modTestLevels(mod, ui, pin: where.pin).join(' · '),
          style: body.copyWith(
            color: modTestColor(mod, pin: where.pin),
            fontWeight: FontWeight.w700,
          ),
        ),
        ModsHeading(l.modsDetailWhere),
        Text(l.whereLong(where), style: body),
        if (mod.persistence == ModPersistence.ramOnly) ...[
          const SizedBox(height: Space.sm),
          Text(
            l.modsDetailPowerOff,
            style: LabType.caption.copyWith(color: LabColors.inkSoft),
          ),
          if (installable)
            Text(
              l.modsDetailRemove,
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
        ],
        const SizedBox(height: Space.xs),
        ModsFold(
          key: const ValueKey('modMacFold'),
          title: l.modsCatalogText,
          children: [
            Text(l.modsMacWords, style: LabType.caption),
            Text(
              l.modsOnComputer(
                '${ui.label('runtime_section')} (${ui.label('runtime_pill')})',
              ),
              style: LabType.caption,
            ),
            _MacText(l.modsMacTitle, mod.title),
            _MacText(l.modsMacSummary, mod.summaryIn(lang)),
            _MacText(l.modsMoreDetails, mod.detailsIn(lang)),
            if (mod.warningIn(lang) case final w?)
              _MacText(l.modsMacWarning, w),
            _MacText(l.modsWorksWith, mod.targetNoteIn(lang)),
            _MacText(l.modsMacStatus, ui.status(mod.statusKey, lang)),
            _MacText(l.modsPersistence, ui.persistenceRamIn(lang)),
            _MacText(l.modsFile, mod.filename, mono: true),
            if (where.kind == WhereKind.noFile &&
                mod.unavailableReasonIn(lang) != null)
              _MacText(l.modsMacSays, mod.unavailableReasonIn(lang)!),
            if (where.file case final f?)
              _MacText(l.modsPhoneFile, f, english: true),
            if (where.note case final n?)
              _MacText(l.modsPhoneNote, n, english: true),
            const SizedBox(height: Space.xxs),
            Text(
              l.modsForTarget(
                target.model,
                target.firmware,
                target.maxActiveMods,
              ),
              style: LabType.caption,
            ),
            if (mod.exclusiveGroup case final g?)
              Text(
                l.modsExclusive(exclusiveGroupName(g)),
                style: LabType.caption,
              ),
            if (lang != 'en' && mod.translatedTo(lang))
              ModsFold(
                key: const ValueKey('modEnglishFold'),
                title: l.modsInEnglish,
                dense: true,
                children: [
                  for (final text in [
                    mod.summary,
                    mod.details,
                    ?mod.warning,
                    mod.targetNote,
                    if (where.kind == WhereKind.noFile) ?mod.unavailableReason,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xxs),
                      child: Text(
                        text,
                        locale: const Locale('en'),
                        style: LabType.caption,
                      ),
                    ),
                ],
              ),
          ],
        ),
        if (installable) ...[
          const SizedBox(height: Space.sm),
          OutlinedButton(
            key: const ValueKey('modSheetTick'),
            onPressed: () {
              phone.toggle(mod.id, !ticked);
              Navigator.of(context).pop();
            },
            child: Text(ticked ? l.modsDetailUntick : l.modsDetailTick),
          ),
        ],
      ],
    );
  }
}

/// A label over its text: the Mod Manager's own words in a fold.
class _MacText extends StatelessWidget {
  const _MacText(
    this.label,
    this.text, {
    this.mono = false,
    this.english = false,
  });

  final String label;
  final String text;
  final bool mono;

  /// The phone tools' own words, always English.
  final bool english;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: LabType.caption.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          text,
          locale: english ? const Locale('en') : null,
          style: mono
              ? LabType.code.copyWith(fontSize: 11.5)
              : LabType.caption.copyWith(color: LabColors.inkSoft),
        ),
      ],
    ),
  );
}

/// A sheet's scrolling body, inside the screen's width and safe area.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.max(320, height * 0.88)),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.lg,
          ),
          child: MaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Your own .mod files (advanced)": for a mod someone sent, or built at
/// home. What a file cannot say (its camera), the button that adds one
/// (Android's file picker, then the Mac's "+ Add Custom .mod" checks), and
/// the files added, each ticked or not for the next install.
class PhoneOwnMods extends StatelessWidget {
  const PhoneOwnMods({super.key, required this.phone, required this.ui});

  final PhoneModsController phone;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final busy = phone.importing;
    final t = phone.target;
    final b = phone.build;
    final error = phone.importError;
    return Column(
      key: const ValueKey('ownMods'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.phoneModsCustomIntro,
          style: LabType.caption.copyWith(color: LabColors.ink),
        ),
        Text(l.modsOnComputer(ui.label('add_custom')), style: LabType.caption),
        if (t != null) ...[
          const SizedBox(height: Space.xs),
          ModsRuleBlock(
            color: LabColors.warning,
            background: LabColors.background,
            child: Text(
              b == null || b.isEmpty
                  ? l.phoneModsCustomNoteModel(t.model, t.firmware)
                  : l.phoneModsCustomNote(t.model, t.firmware, b),
              style: LabType.caption.copyWith(color: LabColors.warning),
            ),
          ),
        ],
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('addCustomMod'),
          onPressed: busy ? null : phone.importCustom,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            side: BorderSide(
              color: busy ? LabColors.line : LabColors.ink,
              width: 1.5,
            ),
          ),
          icon: LabIcon(
            LabGlyph.filePlus,
            size: 20,
            color: busy ? LabColors.muted : LabColors.ink,
          ),
          label: Text(l.phoneModsAddCustom),
        ),
        const SizedBox(height: Space.xs),
        Text(
          l.phoneModsAddCustomHelp,
          style: LabType.caption.copyWith(color: LabColors.inkSoft),
        ),
        if (error != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            l.phoneModsRefused(l.modsImportRefusal(phone.importErrorCode)),
            key: const ValueKey('customRefused'),
            style: LabType.caption.copyWith(color: LabColors.danger),
          ),
          ModsFold(
            key: const ValueKey('customRefusedDetails'),
            title: l.techDetails,
            dense: true,
            children: [
              SelectableText(error, style: LabType.code.copyWith(fontSize: 11)),
            ],
          ),
        ] else if (phone.importedName != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            l.phoneModsAdded(phone.importedName!),
            style: LabType.caption.copyWith(color: LabColors.live),
          ),
        ],
        for (final c in phone.state.custom) ...[
          const SizedBox(height: Space.xs),
          const Divider(height: 1),
          _CustomChoice(entry: c, phone: phone),
        ],
      ],
    );
  }
}

/// One of the owner's own .mod files: its tick, name, size, what sets it
/// apart (not from the official release, switches on by itself, old
/// format), its parser facts folded, and a button to remove it.
class _CustomChoice extends StatelessWidget {
  const _CustomChoice({required this.entry, required this.phone});

  final CustomModEntry entry;
  final PhoneModsController phone;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final size = LabFormat.bytes(context, math.max(entry.fileSize, 1024));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: ValueKey('phoneMod-${entry.id}'),
          value: phone.selected.contains(entry.id),
          onChanged: (v) => phone.toggle(entry.id, v ?? false),
          semanticLabel: entry.filename,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.filename,
                  style: LabType.code.copyWith(
                    fontSize: 13,
                    color: LabColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(l.phoneModsCustomSummary(size), style: LabType.caption),
                const SizedBox(height: Space.xxs),
                Wrap(
                  spacing: Space.xxs,
                  runSpacing: Space.xxs,
                  children: [
                    LabBadge(
                      l.phoneModsNotOfficial,
                      background: LabColors.surface,
                      color: LabColors.warning,
                      outlined: true,
                    ),
                    if (entry.autoOn)
                      LabBadge(
                        l.phoneModsAutoOn,
                        background: LabColors.warning,
                        color: LabColors.surface,
                      ),
                    if (entry.version == 1)
                      LabBadge(
                        l.phoneModsOldFormat,
                        background: LabColors.warning,
                        color: LabColors.surface,
                      ),
                  ],
                ),
                ModsFold(
                  title: l.modsMoreDetails,
                  dense: true,
                  children: [
                    for (final text in [
                      '${entry.title} · ${entry.summary}',
                      entry.targetNote,
                      if (entry.sha256.isNotEmpty) 'SHA-256 ${entry.sha256}',
                    ])
                      Text(
                        text,
                        locale: const Locale('en'),
                        style: LabType.caption,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        IconButton(
          key: ValueKey('removeCustom-${entry.id}'),
          tooltip: l.phoneModsRemoveCustom(entry.filename),
          onPressed: () => phone.removeCustom(entry.id),
          icon: const LabIcon(LabGlyph.close, size: 18, color: LabColors.muted),
        ),
      ],
    );
  }
}

/// "Permanent changes": they stay in the camera after it is turned off,
/// and are made and undone from a computer only. The rows first, then how
/// to do it on the computer (folded, the shortcut first), then how to undo
/// it, always in sight.
class _PermanentChanges extends StatelessWidget {
  const _PermanentChanges({required this.target, required this.ui});

  final ModsTarget target;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String q(String key) => ui.label(key);
    final small = LabType.caption.copyWith(color: LabColors.inkSoft);
    final tweaks = target.tweaks;
    // Guided Setup's preset covers these tweaks only (PRESETS.ram_rec).
    final preset = [
      for (final id in ui.presetRecordingTweaks)
        ?tweaks.where((w) => w.id == id).firstOrNull?.title,
    ];
    return Column(
      key: const ValueKey('modsPermanent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SectionHeader(
            l.modsTweaksTitle,
            trailing: ModsTag(l.modsBadgePermanent, color: LabColors.warning),
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(l.modsTweaksIntro, style: LabType.caption),
        const SizedBox(height: Space.sm),
        RowGroup(
          children: [
            for (final w in tweaks)
              _TweakRow(
                key: ValueKey('tweak-${w.id}'),
                tweak: w,
                onOpen: () => _showTweakSheet(context, w, ui),
              ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Container(
          color: LabColors.surface,
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          child: ModsFold(
            key: const ValueKey('tweaksHowTo'),
            title: l.modsPermHowTitle,
            children: [
              if (preset.isNotEmpty) ...[
                Text(
                  l.modsPermShortcut(
                    preset.join(', '),
                    q('guided_setup'),
                    q('preset_recording'),
                    q('wizard_install'),
                    q('preset_recommended'),
                  ),
                  style: LabType.body.copyWith(color: LabColors.ink),
                ),
                const SizedBox(height: Space.sm),
              ],
              ModsSteps(
                numbered: true,
                lines: [
                  l.modsPermStepConnect(q('guided_setup'), q('connect_step')),
                  l.modsPermStepAdvanced(
                    q('safe_title'),
                    q('advanced_toggle'),
                    q('mods_tab'),
                  ),
                  l.modsPermStepSwitch(q('tweaks_section'), q('install_bar')),
                  l.modsPermStepConfirm(
                    q('confirm_title'),
                    q('confirm_check'),
                    q('confirm_button'),
                  ),
                ],
              ),
              Text(l.modsPermFirstTime(q('first_time_setup')), style: small),
              ModsFold(
                key: const ValueKey('tweaksWhy'),
                title: l.modsPermWhyTitle,
                dense: true,
                children: [Text(l.modsPermWhy, style: small)],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          l.modsPermUndo(
            q('guided_setup'),
            q('undo_section'),
            q('undo_last'),
            q('restore_stock'),
          ),
          key: const ValueKey('tweaksUndo'),
          style: LabType.caption.copyWith(
            color: LabColors.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// A permanent change: its plain title, the Mod Manager's name, what it
/// does, "On a computer"; tap for its sheet.
class _TweakRow extends StatelessWidget {
  const _TweakRow({super.key, required this.tweak, required this.onOpen});

  final CatalogTweak tweak;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final plainTitle = l.tweakTitle(tweak.id);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.md,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(plainTitle ?? tweak.title, style: LabType.label),
                    if (plainTitle != null)
                      Text(
                        tweak.title,
                        locale: const Locale('en'),
                        style: LabType.caption.copyWith(
                          color: LabColors.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l.tweakPlain(tweak.id) ?? tweak.summaryIn(l.localeName),
                      style: LabType.caption.copyWith(color: LabColors.inkSoft),
                    ),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l.modsTweaksComputerOnly,
                      style: LabType.caption.copyWith(
                        color: LabColors.warning,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.xs),
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: ModsChevron(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showTweakSheet(
  BuildContext context,
  CatalogTweak tweak,
  ModManagerUi ui,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) {
    final l = ctx.l10n;
    final lang = l.localeName;
    final plainTitle = l.tweakTitle(tweak.id);
    final body = LabType.body.copyWith(color: LabColors.ink);
    return _SheetFrame(
      key: ValueKey('tweakSheet-${tweak.id}'),
      children: [
        Text(
          plainTitle ?? tweak.title,
          style: LabType.heading.copyWith(fontSize: 22),
        ),
        if (plainTitle != null)
          Text(
            tweak.title,
            locale: const Locale('en'),
            style: LabType.caption.copyWith(color: LabColors.muted),
          ),
        ModsHeading(l.modsDetailWhat),
        Text(l.tweakPlain(tweak.id) ?? tweak.summaryIn(lang), style: body),
        ModsHeading(l.modsDetailKnow),
        for (final k in [
          ?l.tweakKnow(tweak.id),
          if (tweak.requiresAck) l.modsAsksFirst,
          if (tweak.persistence == ModPersistence.permanent)
            l.modsUndoable(ui.label('restore_stock')),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xxs),
            child: Text(k, style: body.copyWith(color: LabColors.inkSoft)),
          ),
        ModsHeading(l.modsDetailWhere),
        Text('${l.modsTweaksComputerOnly}. ${l.modsTweaksIntro}', style: body),
        const SizedBox(height: Space.xs),
        ModsFold(
          key: const ValueKey('tweakMacFold'),
          title: l.modsCatalogText,
          children: [
            Text(l.modsMacWords, style: LabType.caption),
            Text(
              l.modsOnComputer(
                '${ui.label('tweaks_section')} (${ui.label('tweaks_pill')})',
              ),
              style: LabType.caption,
            ),
            _MacText(l.modsMacTitle, tweak.title),
            _MacText(l.modsMacSummary, tweak.summaryIn(lang)),
            _MacText(l.modsMoreDetails, tweak.detailsIn(lang)),
            _MacText(l.modsPersistence, ui.permanentMessageIn(lang)),
            if (lang != 'en' && tweak.translatedTo(lang))
              ModsFold(
                title: l.modsInEnglish,
                dense: true,
                children: [
                  for (final text in [
                    tweak.summary,
                    tweak.details,
                    ui.permanentMessage,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xxs),
                      child: Text(
                        text,
                        locale: const Locale('en'),
                        style: LabType.caption,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  },
);
