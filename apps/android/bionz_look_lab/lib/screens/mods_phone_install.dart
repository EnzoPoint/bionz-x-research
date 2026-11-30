import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../models/phone_mods.dart';
import '../ui/lab_icons.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'mods_tab.dart';
import 'phone_mods_controller.dart';

/// "Install from the phone": every catalog mod with a file published for
/// this camera build, and the custom .mod files, each switched on or off;
/// one install copies Mod Loader once, then each mod (the Mac's
/// _sync_mlv2_and_mods()). Mods with no file for this build say why.
class PhoneModsSection extends StatelessWidget {
  const PhoneModsSection({
    super.key,
    required this.controller,
    required this.target,
  });

  final ModsController controller;
  final ModsTarget target;

  @override
  Widget build(BuildContext context) {
    final phone = controller.phoneMods;
    return ListenableBuilder(
      listenable: phone,
      builder: (ctx, _) {
        final l = ctx.l10n;
        final manifest = phone.manifest;
        // Only the body and build the manifest was made for (not the 6400A).
        if (manifest == null || manifest.model != target.model) {
          return const SizedBox.shrink();
        }
        phone.applyDefaults(target.mods);
        phone.noteCameraRead(controller.status?.usb);
        final mods = [
          for (final m in target.mods)
            if (manifest.pin(m.id) != null) m,
        ];
        final ready = controller.canInstallMods;
        final count = phone.orderedSelection.length;
        // A Material, so the checkbox rows' ink shows on the white card.
        return Material(
          key: const ValueKey('phoneMods'),
          color: LabColors.surface,
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l.phoneModsTitle,
                  style: LabType.heading.copyWith(fontSize: 18),
                ),
                const SizedBox(height: Space.xxs),
                Text(
                  l.phoneModsFor(
                    manifest.model,
                    manifest.firmware,
                    manifest.build,
                  ),
                  style: LabType.caption,
                ),
                const SizedBox(height: Space.xs),
                Text(l.phoneModsIntro, style: LabType.body),
                const SizedBox(height: Space.sm),
                for (final m in mods) _CatalogChoice(mod: m, phone: phone),
                const SizedBox(height: Space.sm),
                Text(l.phoneModsCustomTitle, style: LabType.label),
                const SizedBox(height: 2),
                Text(l.phoneModsCustomNote, style: LabType.caption),
                for (final c in phone.state.custom)
                  _CustomChoice(entry: c, phone: phone),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('addCustomMod'),
                    onPressed: phone.importing ? null : phone.importCustom,
                    child: Text(l.phoneModsAddCustom),
                  ),
                ),
                if (phone.importError != null)
                  Text(
                    l.phoneModsRefused(phone.importError!),
                    key: const ValueKey('customRefused'),
                    style: LabType.caption.copyWith(color: LabColors.danger),
                  )
                else if (phone.importedName != null)
                  Text(
                    l.phoneModsAdded(phone.importedName!),
                    style: LabType.caption.copyWith(color: LabColors.live),
                  ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    FilledButton(
                      key: const ValueKey('installMods'),
                      onPressed: ready && count > 0
                          ? () => startPhoneModsInstall(context, controller)
                          : null,
                      child: Text(l.phoneModsInstallSelected(count)),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        _note(l, ready, count),
                        style: LabType.label.copyWith(
                          color: ready && count > 0
                              ? LabColors.live
                              : LabColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _note(AppLocalizations l, bool ready, int count) {
    final usb = controller.status?.usb;
    if (usb == null || !usb.done) return l.phoneModsNeedsScan;
    if (!ready) {
      return usb.installBlockers.isEmpty
          ? l.phoneModsNeedsScan
          : l.phoneModsBlockedNote(usb.installBlockers.first);
    }
    return count == 0 ? l.phoneModsNoneSelected : l.phoneModsReadyNote;
  }
}

class _CatalogChoice extends StatelessWidget {
  const _CatalogChoice({required this.mod, required this.phone});

  final CatalogMod mod;
  final PhoneModsController phone;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ok = phone.installable(mod.id);
    final reason = phone.unavailableReason(mod.id);
    final pin = phone.manifest?.pin(mod.id);
    final published = pin?.available ?? false;
    return CheckboxListTile(
      key: ValueKey('phoneMod-${mod.id}'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: ok && phone.selected.contains(mod.id),
      onChanged: ok ? (v) => phone.toggle(mod.id, v ?? false) : null,
      // The file name: the catalog below has the title and plain words.
      title: Text(
        mod.filename,
        style: LabType.code.copyWith(fontSize: 13, color: LabColors.ink),
      ),
      subtitle: ok
          ? Text(
              '${mod.title} · ${pin?.version ?? ''}',
              locale: const Locale('en'),
              style: LabType.caption,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  published ? l.phoneModsNotInBuild : l.phoneModsNotForCamera,
                  style: LabType.caption.copyWith(
                    color: LabColors.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (reason != null)
                  Text(
                    reason,
                    // The catalog's reasons are in English.
                    locale: const Locale('en'),
                    style: LabType.caption,
                  ),
              ],
            ),
    );
  }
}

class _CustomChoice extends StatelessWidget {
  const _CustomChoice({required this.entry, required this.phone});

  final CustomModEntry entry;
  final PhoneModsController phone;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return CheckboxListTile(
      key: ValueKey('phoneMod-${entry.id}'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: phone.selected.contains(entry.id),
      onChanged: (v) => phone.toggle(entry.id, v ?? false),
      title: Row(
        children: [
          Flexible(
            child: Text(
              entry.filename,
              style: LabType.code.copyWith(fontSize: 13, color: LabColors.ink),
            ),
          ),
          const SizedBox(width: Space.xs),
          LabBadge(
            l.phoneModsCustomBadge,
            background: LabColors.surface,
            color: LabColors.inkSoft,
            outlined: true,
          ),
        ],
      ),
      subtitle: Text(
        '${entry.title} · ${entry.summary}',
        locale: const Locale('en'),
        style: LabType.caption,
      ),
      secondary: IconButton(
        key: ValueKey('removeCustom-${entry.id}'),
        tooltip: l.phoneModsRemoveCustom(entry.filename),
        onPressed: () => phone.removeCustom(entry.id),
        icon: const LabIcon(LabGlyph.close, size: 18, color: LabColors.muted),
      ),
    );
  }
}

/// The several-mod install: the preview (plan_install), an explanation
/// with the plan, the battery check and the catalog's warnings, a confirm
/// dialog, then a progress view that cannot be dismissed while the camera
/// is written, and each mod's status.
Future<void> startPhoneModsInstall(
  BuildContext context,
  ModsController controller,
) async {
  final phone = controller.phoneMods;
  final l = context.l10n;
  final plan = await phone.plan(controller.status);
  if (!context.mounted) return;
  if (plan.blockers.isNotEmpty || !plan.hasChanges) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('phoneModsBlocked'),
        title: Text(l.phoneModsBlockedTitle),
        content: SingleChildScrollView(
          child: Text(
            plan.blockers.isEmpty
                ? l.phoneModsNothingToDo
                : plan.blockers.join('\n\n'),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.close),
          ),
        ],
      ),
    );
    return;
  }
  final go = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Explanation(plan: plan),
  );
  if (go != true || !context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.installConfirmTitle),
      content: Text(
        l.phoneModsConfirmBody(plan.push.length, plan.remove.length),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const ValueKey('phoneModsConfirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.modsInstall),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final running = phone.install(controller.status, plan);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Progress(phone: phone),
  );
  await running;
  // The camera changed: read it again before offering anything else.
  await controller.scan();
}

class _Explanation extends StatefulWidget {
  const _Explanation({required this.plan});

  final ModPlanPreview plan;

  @override
  State<_Explanation> createState() => _ExplanationState();
}

class _ExplanationState extends State<_Explanation> {
  bool _battery = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = widget.plan;
    Widget list(String title, List<String> names) => Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: LabType.label),
          for (final n in names)
            Text('· $n', style: LabType.code.copyWith(fontSize: 12)),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          0,
          Space.gutter,
          Space.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.phoneModsPlanTitle,
              style: LabType.heading.copyWith(fontSize: 18),
            ),
            const SizedBox(height: Space.sm),
            if (p.push.isNotEmpty) list(l.phoneModsCopy, p.push),
            if (p.keep.isNotEmpty)
              list(l.phoneModsKeep, [for (final m in p.keep) m.filename]),
            if (p.remove.isNotEmpty) list(l.phoneModsRemove, p.remove),
            for (final b in [
              l.phoneModsWhat,
              l.installWhere,
              l.phoneModsUndo,
              l.phoneModsChecked,
              l.installRules,
            ]) ...[
              Text(b, style: LabType.body),
              const SizedBox(height: Space.sm),
            ],
            if (p.warnings.isNotEmpty) ...[
              Text(
                l.phoneModsWarnings,
                style: LabType.label.copyWith(color: LabColors.warning),
              ),
              for (final w in p.warnings)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xxs),
                  child: Text(
                    w,
                    locale: const Locale('en'),
                    style: LabType.caption.copyWith(color: LabColors.warning),
                  ),
                ),
              const SizedBox(height: Space.sm),
            ],
            CheckboxListTile(
              key: const ValueKey('phoneModsBattery'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _battery,
              onChanged: (v) => setState(() => _battery = v ?? false),
              title: Text(l.installBatteryOk, style: LabType.label),
            ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(l.cancel),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('phoneModsContinue'),
                  onPressed: _battery
                      ? () => Navigator.of(context).pop(true)
                      : null,
                  child: Text(l.installContinue),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.phone});

  final PhoneModsController phone;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: phone,
      builder: (ctx, _) {
        final l = ctx.l10n;
        final result = phone.result;
        final busy = phone.installing || result == null;
        return PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: Text(
              busy
                  ? l.phoneModsProgressTitle
                  : (result.success
                        ? l.installDoneTitle
                        : l.installFailedTitle),
            ),
            content: SingleChildScrollView(
              child: busy ? _running(ctx) : _result(ctx, result),
            ),
            actions: [
              if (!busy)
                FilledButton(
                  key: const ValueKey('phoneModsClose'),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(l.close),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _running(BuildContext context) {
    final l = context.l10n;
    final p =
        phone.progress ?? const ModInstallProgress(ModInstallStep.checkFiles);
    final detail = p.total > 1 ? ' (${p.done}/${p.total})' : '';
    final label = p.step == ModInstallStep.pushMod
        ? l.phoneModsStepMods
        : l.installStep(p.step.wire);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$label$detail', style: LabType.label),
        const SizedBox(height: Space.sm),
        LinearProgressIndicator(value: p.overall),
        const SizedBox(height: Space.sm),
        Text(
          l.installDoNotUnplug,
          style: LabType.caption.copyWith(
            color: LabColors.danger,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _result(BuildContext context, ModInstallResult r) {
    final l = context.l10n;
    final log = r.log.join('\n');
    final plan = phone.installedPlan ?? const ModPlanPreview();
    final outcomes = modOutcomes(r, plan);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.success)
          Text(l.phoneModsDoneBody, style: LabType.body)
        else ...[
          Text(r.message, style: LabType.body),
          const SizedBox(height: Space.xs),
          Text(
            r.wrote ? l.installFailedRam : l.installFailedNothing,
            style: LabType.caption,
          ),
          if (r.cleanup != 'not needed')
            Text(l.installCleanup(r.cleanup), style: LabType.caption),
        ],
        const SizedBox(height: Space.sm),
        for (final e in outcomes.entries)
          Padding(
            key: ValueKey('outcome-${e.key}'),
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.key,
                    style: LabType.code.copyWith(fontSize: 12),
                  ),
                ),
                Text(
                  l.phoneModsOutcome(e.value.name),
                  style: LabType.caption.copyWith(
                    color: e.value == ModOutcome.notDone
                        ? LabColors.warning
                        : LabColors.live,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(l.modsRawLog, style: LabType.label),
          children: [
            SelectableText(log, style: LabType.code.copyWith(fontSize: 10)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Clipboard.setData(ClipboardData(text: log)),
                child: Text(l.modsCopyLog),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
