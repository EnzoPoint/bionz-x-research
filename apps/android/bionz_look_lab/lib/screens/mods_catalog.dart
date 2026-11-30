import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'mods_install_flow.dart';
import 'mods_phone_install.dart';
import 'mods_tab.dart';

/// Mods & Tweaks, grouped as on the Mod Manager's page of that name:
/// "Runtime Camera Mods" (RAM-only) then "Permanent Firmware Tweaks" (PMCA
/// flash). The touch mod comes first on its own, as the first mod the
/// phone will install; its Install button stays off until then. Everything
/// else is installed from the computer for now.
class ModsCatalogSection extends StatefulWidget {
  const ModsCatalogSection({super.key, required this.target, this.controller});

  /// The catalog of the connected camera, null while it loads.
  final ModsTarget? target;

  /// For the touch mod's Install button; without it the button stays off.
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
    final first = t.mods.where((m) => m.id == firstPhoneModId).firstOrNull;
    final others = t.mods.where((m) => m != first).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first != null) ...[
          Eyebrow(l.modsFirstOnPhone),
          const SizedBox(height: Space.xs),
          _FirstMod(mod: first, controller: widget.controller),
          const SizedBox(height: Space.xl),
        ],
        if (widget.controller case final c?) ...[
          PhoneModsSection(controller: c, target: t),
          const SizedBox(height: Space.xl),
        ],
        SectionHeader(
          l.modsRuntimeTitle,
          trailing: const _PersistenceTag(ModPersistence.ramOnly),
        ),
        const SizedBox(height: Space.xxs),
        Text(l.modsRuntimeNote, style: LabType.caption),
        const SizedBox(height: 2),
        Text(
          l.modsForTarget(t.model, t.firmware, t.maxActiveMods),
          style: LabType.caption,
        ),
        const SizedBox(height: Space.sm),
        RowGroup(
          children: [
            for (final m in others)
              _CatalogRow(
                key: ValueKey('mod-${m.id}'),
                title: m.title,
                plain: l.modPlain(m.id) ?? m.summary,
                badges: [_StatusTag(m.status), _PersistenceTag(m.persistence)],
                warning: m.warning == null
                    ? null
                    : (l.modWarning(m.id) ?? m.warning),
                details: _ModDetails(mod: m),
                open: _open.contains('mod-${m.id}'),
                onToggle: () => _toggle('mod-${m.id}'),
                where: _phoneWhere(l, t, m.id),
              ),
          ],
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          l.modsTweaksTitle,
          trailing: const _PersistenceTag(ModPersistence.permanent),
        ),
        const SizedBox(height: Space.xxs),
        Text(l.modsTweaksNote, style: LabType.caption),
        const SizedBox(height: Space.sm),
        RowGroup(
          children: [
            for (final w in t.tweaks)
              _CatalogRow(
                key: ValueKey('tweak-${w.id}'),
                title: w.title,
                plain: l.tweakPlain(w.id) ?? w.summary,
                badges: [_PersistenceTag(w.persistence)],
                details: _TweakDetails(tweak: w),
                open: _open.contains('tweak-${w.id}'),
                onToggle: () => _toggle('tweak-${w.id}'),
              ),
          ],
        ),
      ],
    );
  }

  /// Where a mod installs from, for the body the phone's manifest is for:
  /// the phone when its file is published for this camera build and in this
  /// app build; null (computer only) otherwise.
  String? _phoneWhere(AppLocalizations l, ModsTarget t, String id) {
    final phone = widget.controller?.phoneMods;
    final pin = phone?.manifest?.pin(id);
    if (phone == null || pin == null || phone.manifest?.model != t.model) {
      return null;
    }
    if (!pin.available) return l.phoneModsNotForCamera;
    return phone.installable(id) ? l.phoneModsOnPhone : l.phoneModsNotInBuild;
  }
}

/// The touch mod on its own: what it does, its badges, and the Install
/// button, on only after a read-only scan of an ILCE-6400 that matches the
/// release (CameraScan.installReady).
class _FirstMod extends StatelessWidget {
  const _FirstMod({required this.mod, required this.controller});

  final CatalogMod mod;
  final ModsController? controller;

  /// Why the button is off, or the ready note.
  String _note(AppLocalizations l) {
    final c = controller;
    final usb = c?.status?.usb;
    if (c == null || usb == null || !usb.done) return l.installNeedsScan;
    if (c.canInstallTouchMod) return l.installReadyNote;
    if (usb.installBlockers.isEmpty) return l.installNeedsScan;
    return l.installBlocked(usb.installBlockers.first);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      key: ValueKey('mod-${mod.id}'),
      color: LabColors.surface,
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(mod.title, style: LabType.heading.copyWith(fontSize: 18)),
          const SizedBox(height: Space.xxs),
          Text(l.modPlain(mod.id) ?? mod.summary, style: LabType.body),
          const SizedBox(height: Space.sm),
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
              _StatusTag(mod.status),
              _PersistenceTag(mod.persistence),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text('${l.modsWorksWith} ${mod.targetNote}', style: LabType.caption),
          const SizedBox(height: Space.md),
          Row(
            children: [
              FilledButton(
                key: const ValueKey('installTouchMod'),
                onPressed: controller?.canInstallTouchMod ?? false
                    ? () => startTouchModInstall(context, controller!)
                    : null,
                child: Text(l.modsInstall),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  _note(l),
                  style: LabType.label.copyWith(
                    color: controller?.canInstallTouchMod ?? false
                        ? LabColors.live
                        : LabColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A mod or tweak: title, what it does, badges, where to install it; tap
/// for the catalog's details. A catalog warning stays visible.
class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    super.key,
    required this.title,
    required this.plain,
    required this.badges,
    required this.details,
    required this.open,
    required this.onToggle,
    this.warning,
    this.where,
  });

  final String title;
  final String plain;
  final List<Widget> badges;
  final String? warning;
  final Widget details;
  final bool open;
  final VoidCallback onToggle;

  /// Where it installs from; "Computer only for now" when null.
  final String? where;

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: LabType.label),
                        const SizedBox(height: 2),
                        Text(plain, style: LabType.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Tooltip(
                    message: l.modsMoreDetails,
                    excludeFromSemantics: true,
                    child: AnimatedRotation(
                      turns: open ? 0.25 : -0.25,
                      duration: Motion.of(context, Motion.fast),
                      curve: Motion.curve,
                      child: const LabIcon(
                        LabGlyph.back,
                        size: 16,
                        color: LabColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
              if (warning != null) ...[
                const SizedBox(height: Space.xs),
                Text(
                  warning!,
                  style: LabType.caption.copyWith(color: LabColors.warning),
                ),
              ],
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.xxs,
                runSpacing: Space.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ...badges,
                  const SizedBox(width: Space.xxs),
                  Text(
                    where ?? l.modsComputerOnly,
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
                        child: details,
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModDetails extends StatelessWidget {
  const _ModDetails({required this.mod});

  final CatalogMod mod;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final group = mod.exclusiveGroup;
    return _Details(
      facts: [
        (l.modsWorksWith, mod.targetNote, false),
        (l.modsFile, mod.filename, true),
      ],
      notes: [
        if (mod.requiresAck) l.modsAsksFirst,
        if (group != null) l.modsExclusive(exclusiveGroupName(group)),
      ],
      catalogText: [mod.details, ?mod.warning],
    );
  }
}

class _TweakDetails extends StatelessWidget {
  const _TweakDetails({required this.tweak});

  final CatalogTweak tweak;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _Details(
      facts: const [],
      notes: [
        if (tweak.requiresAck) l.modsAsksFirst,
        if (tweak.persistence == ModPersistence.permanent) l.modsUndoable,
      ],
      catalogText: [tweak.summary, tweak.details],
    );
  }
}

/// Folded part of a row: a few facts, plain notes, then the Mod Manager's
/// own (English, technical) description.
class _Details extends StatelessWidget {
  const _Details({
    required this.facts,
    required this.notes,
    required this.catalogText,
  });

  final List<(String, String, bool)> facts;
  final List<String> notes;
  final List<String> catalogText;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value, mono) in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xxs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: Text(label, style: LabType.caption),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: mono
                        ? LabType.code.copyWith(fontSize: 11.5)
                        : LabType.caption.copyWith(color: LabColors.ink),
                  ),
                ),
              ],
            ),
          ),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: Text(
              note,
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ),
        const SizedBox(height: Space.sm),
        Text(
          l.modsCatalogText,
          style: LabType.caption.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        for (final text in catalogText)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xxs),
            child: Text(
              text,
              // The catalog is written in English, whatever the app language.
              locale: const Locale('en'),
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ),
      ],
    );
  }
}

/// Small outlined mono tag (VERIFIED, MEMORY ONLY, PERMANENT).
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

/// The catalog's status: VERIFIED in green, EXPERIMENTAL in amber.
class _StatusTag extends StatelessWidget {
  const _StatusTag(this.status);

  final ModStatus status;

  @override
  Widget build(BuildContext context) =>
      _Tag(context.l10n.statusBadge(status), color: modStatusColor(status));
}

/// MEMORY ONLY in ink, PERMANENT in amber.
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
