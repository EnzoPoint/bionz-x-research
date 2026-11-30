import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'mods_guides.dart';
import 'mods_phone_install.dart';
import 'mods_tab.dart';
import 'phone_mods_controller.dart';

/// Mods & Tweaks, in three titled parts, each named as on the computer's
/// Mod Manager and in its own words (catalog.json, from catalog.py and
/// tools/mod_manager_ui by tool/gen_mods_catalog.py):
///
/// 1. Mods that run in memory ("Runtime Camera Mods"): every catalog mod,
///    with a tick when the phone can install it, else why not, with the
///    Mod Manager's own reason when it has no file either;
/// 2. Your own .mod files ("+ Add Custom .mod"), then the install of
///    everything ticked;
/// 3. Permanent tweaks ("Permanent Firmware Tweaks"): never from the phone
///    (its installs are undone by a restart), with the steps on the computer.
class ModsCatalogSection extends StatefulWidget {
  const ModsCatalogSection({
    super.key,
    required this.target,
    this.ui = const ModManagerUi(),
    this.controller,
  });

  /// The catalog of the connected camera, null while it loads.
  final ModsTarget? target;

  /// The Mod Manager window's words (status labels, button names).
  final ModManagerUi ui;

  /// For the ticks and the install; without it nothing is installable.
  final ModsController? controller;

  @override
  State<ModsCatalogSection> createState() => _ModsCatalogSectionState();
}

class _ModsCatalogSectionState extends State<ModsCatalogSection> {
  final Set<String> _open = {};

  void _toggle(String key) => setState(() {
    if (!_open.remove(key)) _open.add(key);
  });

  @override
  Widget build(BuildContext context) {
    final t = widget.target;
    if (t == null) return const SizedBox(height: Space.xxl);
    final l = context.l10n;
    final ui = widget.ui;
    final c = widget.controller;
    final phone = c?.phoneMods;
    // The phone serves the bodies of its manifest (ILCE-6400, ILCE-6400A).
    final onPhone = c != null && phone?.manifest?.forModel(t.model) != null;
    if (onPhone) {
      phone!.noteTarget(t.model);
      phone.noteCameraRead(c.status?.usb);
      phone.applyDefaults(t.mods);
    }
    final buildLine = onPhone ? _buildLine(l, phone!) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PartHeader(
          title: l.modsRuntimeTitle,
          computer:
              '${ui.label('runtime_section')} (${ui.label('runtime_pill')})',
          tag: ModPersistence.ramOnly,
        ),
        const SizedBox(height: Space.xs),
        Text(l.modsRuntimeNote, style: LabType.caption),
        const SizedBox(height: 2),
        Text(
          l.modsForTarget(t.model, t.firmware, t.maxActiveMods),
          style: LabType.caption,
        ),
        if (buildLine != null) ...[
          const SizedBox(height: 2),
          Text(
            buildLine,
            key: const ValueKey('cameraBuild'),
            style: LabType.caption.copyWith(color: LabColors.ink),
          ),
        ],
        const SizedBox(height: 2),
        Text(l.modsMacWords, style: LabType.caption),
        if (onPhone) ...[
          const SizedBox(height: Space.xs),
          Text(
            l.modsTickToInstall,
            style: LabType.label.copyWith(color: LabColors.ink),
          ),
        ],
        const SizedBox(height: Space.sm),
        RowGroup(
          children: [
            for (final m in t.mods)
              _ModRow(
                key: ValueKey('mod-${m.id}'),
                mod: m,
                ui: ui,
                where: _where(t, m.id),
                phone: onPhone ? phone : null,
                open: _open.contains('mod-${m.id}'),
                onToggle: () => _toggle('mod-${m.id}'),
              ),
          ],
        ),
        if (onPhone) ...[
          const SizedBox(height: Space.xl),
          _PartHeader(
            title: l.phoneModsCustomTitle,
            computer: ui.label('add_custom'),
          ),
          const SizedBox(height: Space.sm),
          PhoneOwnMods(phone: phone!, ui: ui),
          const SizedBox(height: Space.md),
          PhoneInstallPanel(controller: c),
        ],
        const SizedBox(height: Space.xl),
        _PartHeader(
          title: l.modsTweaksTitle,
          computer:
              '${ui.label('tweaks_section')} (${ui.label('tweaks_pill')})',
          tag: ModPersistence.permanent,
        ),
        const SizedBox(height: Space.sm),
        _PermanentHowTo(ui: ui, tweaks: t.tweaks),
        const SizedBox(height: Space.sm),
        RowGroup(
          children: [
            for (final w in t.tweaks)
              _TweakRow(
                key: ValueKey('tweak-${w.id}'),
                tweak: w,
                ui: ui,
                open: _open.contains('tweak-${w.id}'),
                onToggle: () => _toggle('tweak-${w.id}'),
              ),
          ],
        ),
      ],
    );
  }

  /// The camera's build, for a body that has several: read and known, read
  /// and unknown, or not read yet.
  String? _buildLine(AppLocalizations l, PhoneModsController phone) {
    final t = phone.target;
    if (t == null || !t.buildProbe) return null;
    if (!phone.buildRead) {
      return l.modsBuildNotRead(t.firmware, t.builds.join(', '));
    }
    final b = phone.build;
    return b == null ? l.modsBuildUnknown : l.modsBuildRead(b);
  }

  /// Where [id] installs from, for the camera's target and build.
  _Where _where(ModsTarget t, String id) {
    final phone = widget.controller?.phoneMods;
    final target = phone?.target;
    if (phone == null || target == null) {
      return const _Where(_WhereKind.unknown);
    }
    final pin = phone.pin(id);
    if (pin == null) return const _Where(_WhereKind.unknown);
    if (pin.computerOnly) {
      return _Where(_WhereKind.computerOnly, phone: phone, note: pin.reason);
    }
    if (!phone.loaderPublished) {
      return _Where(
        _WhereKind.noLoader,
        phone: phone,
        note: target.loaderReason,
      );
    }
    if (!pin.available) {
      if (phone.buildRead && phone.build == null) {
        return _Where(_WhereKind.unknownBuild, phone: phone);
      }
      final reason =
          pin.reason ??
          target
              .entry(id)
              ?.files
              .where((f) => f.reason != null)
              .firstOrNull
              ?.reason;
      return _Where(_WhereKind.noFile, phone: phone, note: reason);
    }
    if (!phone.installable(id)) {
      return _Where(
        _WhereKind.notInBuild,
        phone: phone,
        note: phone.unavailableReason(id),
      );
    }
    return _Where(
      _WhereKind.phone,
      phone: phone,
      file: pin.version,
      note: pin.note,
      // Before the build is read: the builds that have this file.
      builds: target.buildProbe && !phone.buildRead
          ? target.entry(id)?.builds
          : null,
    );
  }
}

enum _WhereKind {
  /// Ticked here and installed from the phone (or from the computer).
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

  /// No phone manifest.
  unknown,
}

/// Where a catalog mod installs from, with the phone's own facts about its
/// file (English, from phone_mods.json or the native side).
class _Where {
  const _Where(this.kind, {this.phone, this.file, this.note, this.builds});

  final _WhereKind kind;
  final PhoneModsController? phone;

  /// Before the camera's build is read: the builds that have a file.
  final List<String>? builds;

  /// The phone's file ("MTF2 for 8.2.5.7, release mlv2-layout-build-5").
  final String? file;

  /// Why the phone cannot install it, in the phone tools' words.
  final String? note;
}

/// A part's title, with the name of the same part on the computer.
class _PartHeader extends StatelessWidget {
  const _PartHeader({required this.title, required this.computer, this.tag});

  final String title;
  final String computer;
  final ModPersistence? tag;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: SectionHeader(
            title,
            trailing: tag == null ? null : _PersistenceTag(tag!),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          context.l10n.modsOnComputer(computer),
          style: LabType.caption.copyWith(color: LabColors.inkSoft),
        ),
      ],
    );
  }
}

/// `Computer Mod Manager says: <its text>`.
class _MacSays extends StatelessWidget {
  const _MacSays(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = LabType.caption.copyWith(color: LabColors.inkSoft);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${context.l10n.modsMacSays} ',
            style: style.copyWith(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: text),
        ],
      ),
      style: style,
    );
  }
}

/// A catalog mod: the tick (when the phone can install it), its Mod
/// Manager title, summary, warning, status and compatibility, then where
/// it installs from and, if not from the phone, why. Tap for the details.
class _ModRow extends StatelessWidget {
  const _ModRow({
    super.key,
    required this.mod,
    required this.ui,
    required this.where,
    required this.open,
    required this.onToggle,
    this.phone,
  });

  final CatalogMod mod;
  final ModManagerUi ui;
  final _Where where;
  final bool open;
  final VoidCallback onToggle;

  /// Set when the phone can install on this body: the row has a tick.
  final PhoneModsController? phone;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = l.localeName;
    final p = phone;
    final installable = where.kind == _WhereKind.phone;
    final warning = mod.warningIn(lang);
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            p == null ? Space.md : Space.xxs,
            Space.sm + 2,
            Space.sm,
            Space.sm + 2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p != null)
                Checkbox(
                  key: ValueKey('phoneMod-${mod.id}'),
                  value: installable && p.selected.contains(mod.id),
                  onChanged: installable
                      ? (v) => p.toggle(mod.id, v ?? false)
                      : null,
                  semanticLabel: mod.title,
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: p == null ? 0 : Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(mod.title, style: LabType.label),
                      const SizedBox(height: 2),
                      Text(mod.summaryIn(lang), style: LabType.caption),
                      if (warning != null) ...[
                        const SizedBox(height: Space.xxs),
                        Text(
                          warning,
                          style: LabType.caption.copyWith(
                            color: LabColors.warning,
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.xs),
                      Wrap(
                        spacing: Space.xxs,
                        runSpacing: Space.xxs,
                        children: [
                          if (mod.recommended)
                            LabBadge(
                              l.modsBadgeRecommended,
                              background: LabColors.ink,
                              color: LabColors.surface,
                            ),
                          _Tag(
                            ui.status(mod.statusKey, lang),
                            color: modStatusColor(mod.status),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.xxs),
                      Text(
                        '${l.modsWorksWith} ${mod.targetNoteIn(lang)}',
                        style: LabType.caption,
                      ),
                      const SizedBox(height: Space.xs),
                      _WhereLine(mod: mod, where: where),
                      EasedSize(
                        child: open
                            ? Padding(
                                padding: const EdgeInsets.only(top: Space.sm),
                                child: _ModDetails(
                                  mod: mod,
                                  ui: ui,
                                  where: where,
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Space.xs),
              Padding(
                padding: EdgeInsets.only(top: p == null ? 0 : Space.sm),
                child: _Chevron(open: open),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where a mod installs from, in green or amber, and why not from the
/// phone: the phone's reason in plain words, then the Mod Manager's own
/// when it has no file either.
class _WhereLine extends StatelessWidget {
  const _WhereLine({required this.mod, required this.where});

  final CatalogMod mod;
  final _Where where;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phone = where.phone;
    final target = phone?.target;
    final build = phone?.build;
    final (status, why) = switch (where.kind) {
      _WhereKind.phone => (
        l.phoneModsOnPhone,
        where.builds == null
            ? null
            : l.phoneModsBuildsBeforeRead(where.builds!.join(', ')),
      ),
      _WhereKind.noFile => (
        l.phoneModsNotForCamera,
        target == null
            ? null
            : (build == null || build.isEmpty
                  ? l.phoneModsNoFileModel(target.model, target.firmware)
                  : l.phoneModsNoFileYet(target.firmware, build)),
      ),
      _WhereKind.unknownBuild => (
        l.phoneModsNotForCamera,
        l.phoneModsUnknownBuild,
      ),
      _WhereKind.noLoader => (
        l.phoneModsNotForCamera,
        l.phoneModsNoLoader(target?.model ?? ''),
      ),
      _WhereKind.computerOnly => (
        l.modsComputerOnly,
        l.phoneModsComputerOnlyWhy,
      ),
      _WhereKind.notInBuild => (
        l.phoneModsNotInBuild,
        l.phoneModsNotInBuildWhy,
      ),
      _WhereKind.unknown => (l.modsComputerOnly, null),
    };
    final color = where.kind == _WhereKind.phone
        ? LabColors.live
        : LabColors.warning;
    final reason = where.kind == _WhereKind.noFile
        ? mod.unavailableReasonIn(l.localeName)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatusDot(color: color, size: 6),
            const SizedBox(width: Space.xs),
            Expanded(
              child: Text(
                status,
                style: LabType.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (why != null)
          Padding(
            padding: const EdgeInsets.only(left: 14, top: 2),
            child: Text(
              why,
              style: LabType.caption.copyWith(color: LabColors.ink),
            ),
          ),
        if (reason != null)
          Padding(
            padding: const EdgeInsets.only(left: 14, top: 2),
            child: _MacSays(reason),
          ),
      ],
    );
  }
}

/// The Mod Manager's permanent tweak: its title and summary, never ticked
/// here; tap for its details.
class _TweakRow extends StatelessWidget {
  const _TweakRow({
    super.key,
    required this.tweak,
    required this.ui,
    required this.open,
    required this.onToggle,
  });

  final CatalogTweak tweak;
  final ModManagerUi ui;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.md,
            Space.sm + 2,
            Space.sm,
            Space.sm + 2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tweak.title, style: LabType.label),
                    const SizedBox(height: 2),
                    Text(tweak.summaryIn(l.localeName), style: LabType.caption),
                    const SizedBox(height: Space.xs),
                    Wrap(
                      spacing: Space.xs,
                      runSpacing: Space.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _PersistenceTag(tweak.persistence),
                        Text(
                          l.modsTweaksComputerOnly,
                          style: LabType.caption.copyWith(
                            color: LabColors.inkSoft,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    EasedSize(
                      child: open
                          ? Padding(
                              padding: const EdgeInsets.only(top: Space.sm),
                              child: _TweakDetails(tweak: tweak, ui: ui),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.xs),
              _Chevron(open: open),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why permanent tweaks are not installed from the phone, and how to
/// install or undo them on the computer, with the names its window shows
/// (index.html and app.js, copied into catalog.json).
class _PermanentHowTo extends StatelessWidget {
  const _PermanentHowTo({required this.ui, required this.tweaks});

  final ModManagerUi ui;
  final List<CatalogTweak> tweaks;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String q(String key) => ui.label(key);
    final body = LabType.body.copyWith(color: LabColors.ink);
    final small = LabType.caption.copyWith(color: LabColors.inkSoft);
    // Guided Setup's preset covers these tweaks only (PRESETS.ram_rec).
    final preset = [
      for (final id in ui.presetRecordingTweaks)
        ?tweaks.where((w) => w.id == id).firstOrNull?.title,
    ];
    return Container(
      key: const ValueKey('tweaksHowTo'),
      padding: const EdgeInsets.all(Space.md),
      decoration: const BoxDecoration(
        color: LabColors.sunken,
        border: Border(left: BorderSide(color: LabColors.warning, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.modsPermMeaningTitle, style: LabType.label),
          const SizedBox(height: Space.xxs),
          Text(l.modsPermMeaning, style: body),
          const SizedBox(height: Space.xxs),
          _MacSays(ui.permanentMessageIn(l.localeName)),
          const SizedBox(height: Space.md),
          Text(l.modsPermWhyTitle, style: LabType.label),
          const SizedBox(height: Space.xxs),
          Text(l.modsPermWhy, style: body),
          const SizedBox(height: Space.md),
          Text(l.modsPermHowTitle, style: LabType.label),
          const SizedBox(height: Space.xs),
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
          if (preset.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(
              l.modsPermShortcut(
                preset.join(', '),
                q('guided_setup'),
                q('preset_recording'),
                q('wizard_install'),
                q('preset_recommended'),
              ),
              style: small,
            ),
          ],
          const SizedBox(height: Space.sm),
          Text(
            l.modsPermUndo(
              q('guided_setup'),
              q('undo_section'),
              q('undo_last'),
              q('restore_stock'),
            ),
            style: small.copyWith(
              color: LabColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModDetails extends StatelessWidget {
  const _ModDetails({required this.mod, required this.ui, required this.where});

  final CatalogMod mod;
  final ModManagerUi ui;
  final _Where where;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = l.localeName;
    final group = mod.exclusiveGroup;
    final file = where.file;
    final note = where.note;
    return _Details(
      macText: mod.detailsIn(lang),
      facts: [
        (l.modsFile, mod.filename, true),
        (l.modsPersistence, ui.persistenceRamIn(lang), false),
      ],
      phoneFacts: [
        if (file != null) (l.modsPhoneFile, file),
        if (note != null) (l.modsPhoneNote, note),
      ],
      plain: [?l.modPlain(mod.id), ?l.modWarning(mod.id)],
      notes: [
        if (mod.requiresAck) l.modsAsksFirst,
        if (group != null) l.modsExclusive(exclusiveGroupName(group)),
      ],
      english: lang != 'en' && mod.translations.containsKey(lang)
          ? [
              mod.summary,
              mod.details,
              ?mod.warning,
              mod.targetNote,
              if (where.kind == _WhereKind.noFile) ?mod.unavailableReason,
            ]
          : const [],
    );
  }
}

class _TweakDetails extends StatelessWidget {
  const _TweakDetails({required this.tweak, required this.ui});

  final CatalogTweak tweak;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = l.localeName;
    return _Details(
      macText: tweak.detailsIn(lang),
      facts: const [],
      phoneFacts: const [],
      plain: [?l.tweakPlain(tweak.id)],
      notes: [
        if (tweak.requiresAck) l.modsAsksFirst,
        if (tweak.persistence == ModPersistence.permanent)
          l.modsUndoable(ui.label('restore_stock')),
      ],
      english: lang != 'en' && tweak.translations.containsKey(lang)
          ? [tweak.summary, tweak.details]
          : const [],
    );
  }
}

/// Folded part of a row: the Mod Manager's details, a few facts, the
/// phone's own facts (English, technical), plain words, notes, and in a
/// translated app the Mod Manager's English as the computer shows it.
class _Details extends StatelessWidget {
  const _Details({
    required this.macText,
    required this.facts,
    required this.phoneFacts,
    required this.plain,
    required this.notes,
    required this.english,
  });

  final String macText;
  final List<(String, String, bool)> facts;
  final List<(String, String)> phoneFacts;
  final List<String> plain;
  final List<String> notes;
  final List<String> english;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final soft = LabType.caption.copyWith(color: LabColors.inkSoft);
    final heading = LabType.caption.copyWith(fontWeight: FontWeight.w700);
    Widget fact(String label, String value, {bool mono = false, Locale? as}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: Space.xxs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: Text(label, style: LabType.caption)),
              Expanded(
                child: Text(
                  value,
                  locale: as,
                  style: mono
                      ? LabType.code.copyWith(fontSize: 11.5)
                      : LabType.caption.copyWith(color: LabColors.ink),
                ),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.modsCatalogText, style: heading),
        const SizedBox(height: 2),
        Text(macText, style: soft),
        const SizedBox(height: Space.sm),
        for (final (label, value, mono) in facts)
          fact(label, value, mono: mono),
        // The phone tools' own words, in English.
        for (final (label, value) in phoneFacts)
          fact(label, value, as: const Locale('en')),
        if (plain.isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Text(l.modsPlainWords, style: heading),
          const SizedBox(height: 2),
          for (final p in plain) Text(p, style: soft),
        ],
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: Text(note, style: soft),
          ),
        if (english.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(l.modsInEnglish, style: heading),
          const SizedBox(height: 2),
          for (final text in english)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xxs),
              child: Text(text, locale: const Locale('en'), style: soft),
            ),
        ],
      ],
    );
  }
}

/// The open / closed arrow of a row.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: context.l10n.modsMoreDetails,
      excludeFromSemantics: true,
      child: AnimatedRotation(
        turns: open ? 0.25 : -0.25,
        duration: Motion.of(context, Motion.fast),
        curve: Motion.curve,
        child: const LabIcon(LabGlyph.back, size: 16, color: LabColors.muted),
      ),
    );
  }
}

/// Small outlined mono tag (Verified, Memory only, Permanent).
class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => LabBadge(
    text,
    background: LabColors.surface,
    color: color,
    outlined: true,
  );
}

/// Memory only in ink, Permanent in amber.
class _PersistenceTag extends StatelessWidget {
  const _PersistenceTag(this.persistence);

  final ModPersistence persistence;

  @override
  Widget build(BuildContext context) => _Tag(
    context.l10n.persistenceBadge(persistence),
    color: persistence == ModPersistence.permanent
        ? LabColors.warning
        : LabColors.ink,
  );
}
