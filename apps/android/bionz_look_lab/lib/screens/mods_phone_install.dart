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

/// "Your own .mod files": the button that adds one (Android's file picker,
/// then the Mac's "+ Add Custom .mod" checks), what it does, and the files
/// added, each ticked or not for the next install.
class PhoneOwnMods extends StatelessWidget {
  const PhoneOwnMods({super.key, required this.phone, required this.ui});

  final PhoneModsController phone;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final busy = phone.importing;
    // A Material, so the rows' ink shows on the white card.
    return Material(
      key: const ValueKey('ownMods'),
      color: LabColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
              style: LabType.caption.copyWith(color: LabColors.ink),
            ),
            const SizedBox(height: Space.xxs),
            Text(
              l.phoneModsCustomNote,
              style: LabType.caption.copyWith(color: LabColors.warning),
            ),
            if (phone.importError != null) ...[
              const SizedBox(height: Space.xs),
              Text(
                l.phoneModsRefused(phone.importError!),
                key: const ValueKey('customRefused'),
                style: LabType.caption.copyWith(color: LabColors.danger),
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
              _CustomChoice(entry: c, phone: phone, ui: ui),
            ],
          ],
        ),
      ),
    );
  }
}

/// The install of everything ticked above, catalog mods and own files: one
/// button, off until a camera read says the phone can install, and why not.
class PhoneInstallPanel extends StatelessWidget {
  const PhoneInstallPanel({super.key, required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phone = controller.phoneMods;
    final target = phone.target;
    final build = phone.build;
    final ready = controller.canInstallMods;
    final count = phone.orderedSelection.length;
    final go = ready && count > 0;
    return Material(
      key: const ValueKey('phoneMods'),
      color: LabColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                l.phoneModsTitle,
                style: LabType.heading.copyWith(fontSize: 18),
              ),
            ),
            if (target != null) ...[
              const SizedBox(height: Space.xxs),
              Text(
                build == null || build.isEmpty
                    ? l.phoneModsForModel(target.model, target.firmware)
                    : l.phoneModsFor(target.model, target.firmware, build),
                style: LabType.caption,
              ),
            ],
            const SizedBox(height: Space.xs),
            Text(l.phoneModsIntro, style: LabType.body),
            const SizedBox(height: Space.md),
            FilledButton(
              key: const ValueKey('installMods'),
              onPressed: go
                  ? () => startPhoneModsInstall(context, controller)
                  : null,
              child: Text(l.phoneModsInstallSelected(count)),
            ),
            const SizedBox(height: Space.xs),
            Text(
              _note(l, ready, count),
              style: LabType.label.copyWith(
                color: go ? LabColors.live : LabColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _note(AppLocalizations l, bool ready, int count) {
    final usb = controller.status?.usb;
    if (usb == null || !usb.done) return l.phoneModsNeedsScan;
    final t = controller.phoneMods.target;
    if (usb.detect != null &&
        t != null &&
        t.loaderRelease != null &&
        !usb.identityConfirmed(t.model, t.firmware)) {
      return l.phoneModsIdentityUnconfirmed(t.model, t.firmware);
    }
    if (!ready) {
      return usb.installBlockers.isEmpty
          ? l.phoneModsNeedsScan
          : l.phoneModsBlockedNote(usb.installBlockers.first);
    }
    return count == 0 ? l.phoneModsNoneSelected : l.phoneModsReadyNote;
  }
}

/// "ILCE-6400, firmware 2.00, build 8.2.5.7": the camera the files must be
/// made for, as far as the phone knows it.
String _cameraWords(PhoneModsController phone) {
  final t = phone.target;
  if (t == null) return '';
  final b = phone.build;
  return '${t.model}, firmware ${t.firmware}'
      '${b == null || b.isEmpty ? '' : ', build $b'}';
}

/// One of the owner's own .mod files: its tick, name, the Mod Manager's
/// "Custom" label, its header facts and the phone's check note.
class _CustomChoice extends StatelessWidget {
  const _CustomChoice({
    required this.entry,
    required this.phone,
    required this.ui,
  });

  final CustomModEntry entry;
  final PhoneModsController phone;
  final ModManagerUi ui;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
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
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.filename,
                        style: LabType.code.copyWith(
                          fontSize: 13,
                          color: LabColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    LabBadge(
                      ui.status('custom', l.localeName),
                      background: LabColors.surface,
                      color: LabColors.inkSoft,
                      outlined: true,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${entry.title} · ${entry.summary}',
                  locale: const Locale('en'),
                  style: LabType.caption,
                ),
                const SizedBox(height: Space.xxs),
                Wrap(
                  spacing: Space.xxs,
                  runSpacing: Space.xxs,
                  children: [
                    LabBadge(
                      'SMOD v${entry.version}',
                      background: entry.version == 1
                          ? LabColors.warning
                          : LabColors.surface,
                      color: entry.version == 1
                          ? LabColors.surface
                          : LabColors.inkSoft,
                      outlined: entry.version != 1,
                    ),
                    if (entry.autoOn)
                      LabBadge(
                        l.phoneModsAutoOn,
                        background: LabColors.warning,
                        color: LabColors.surface,
                      ),
                  ],
                ),
                const SizedBox(height: Space.xxs),
                Text(
                  l.phoneModsCustomCheck(_cameraWords(phone)),
                  style: LabType.caption.copyWith(color: LabColors.warning),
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

/// The install: the preview (plan_install() on the last camera read), an
/// explanation with the plan (what is copied, kept and REMOVED from the
/// camera's memory), the battery check, a separate tick for the plan's
/// warnings, a confirm dialog that repeats them, then a progress view that
/// cannot be dismissed while the camera is written, and each mod's status.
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
  final acknowledged = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Explanation(plan: plan),
  );
  if (acknowledged == null || !context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.installConfirmTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.phoneModsConfirmBody(plan.push.length, plan.remove.length)),
            if (plan.remove.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              _RemoveList(names: plan.remove),
            ],
            if (plan.warnings.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              _Warnings(warnings: plan.warnings),
            ],
          ],
        ),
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
  // The camera may have left while the dialogs were open: then the refusal
  // is the result the progress dialog shows, and nothing is sent.
  final running = phone.install(
    controller.status,
    plan,
    acknowledged: acknowledged,
    ready: controller.canInstallMods,
  );
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Progress(phone: phone),
  );
  await running;
  // The camera changed: read it again before offering anything else.
  await controller.scan();
}

/// The mods an install deletes from the camera's memory, in red.
class _RemoveList extends StatelessWidget {
  const _RemoveList({required this.names});

  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      key: const ValueKey('phoneModsRemoveList'),
      padding: const EdgeInsets.all(Space.sm),
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: LabColors.danger, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.phoneModsRemoveTitle(names.length),
            style: LabType.label.copyWith(color: LabColors.danger),
          ),
          for (final n in names)
            Text(
              '· $n',
              style: LabType.code.copyWith(
                fontSize: 12,
                color: LabColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          const SizedBox(height: Space.xxs),
          Text(l.phoneModsRemoveExplain, style: LabType.caption),
        ],
      ),
    );
  }
}

/// The plan's warnings (catalog and custom mods), in the catalog's English.
class _Warnings extends StatelessWidget {
  const _Warnings({required this.warnings});

  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      key: const ValueKey('phoneModsWarnings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.phoneModsWarnings,
          style: LabType.label.copyWith(color: LabColors.warning),
        ),
        for (final w in warnings)
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: Text(
              w,
              locale: const Locale('en'),
              style: LabType.caption.copyWith(color: LabColors.warning),
            ),
          ),
      ],
    );
  }
}

/// Pops true or false (the owner's tick for the warnings), or null to stop.
class _Explanation extends StatefulWidget {
  const _Explanation({required this.plan});

  final ModPlanPreview plan;

  @override
  State<_Explanation> createState() => _ExplanationState();
}

class _ExplanationState extends State<_Explanation> {
  bool _battery = false;
  bool _warningsRead = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = widget.plan;
    final needsAck = p.requiresConfirmation;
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
    final canGo = _battery && (!needsAck || _warningsRead);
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
            if (p.remove.isNotEmpty) ...[
              _RemoveList(names: p.remove),
              const SizedBox(height: Space.sm),
            ],
            if (p.push.isNotEmpty) list(l.phoneModsCopy, p.push),
            if (p.keep.isNotEmpty)
              list(l.phoneModsKeep, [for (final m in p.keep) m.filename]),
            if (p.keptFromComputer.isNotEmpty)
              list(l.phoneModsKeptTitle, p.keptFromComputer),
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
              _Warnings(warnings: p.warnings),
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
            if (needsAck)
              CheckboxListTile(
                key: const ValueKey('phoneModsAcknowledge'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _warningsRead,
                onChanged: (v) => setState(() => _warningsRead = v ?? false),
                title: Text(l.phoneModsAcknowledge, style: LabType.label),
              ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l.cancel),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('phoneModsContinue'),
                  onPressed: canGo
                      ? () => Navigator.of(context).pop(_warningsRead)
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
    final p = phone.progress ?? const ModInstallProgress(step: 'scan');
    final upload = p.total > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.installStep(p.step), style: LabType.label),
        if (p.message.isNotEmpty) ...[
          const SizedBox(height: Space.xxs),
          // The Mac's own step message, as its Guided Setup shows it.
          Text(p.message, locale: const Locale('en'), style: LabType.caption),
        ],
        if (upload)
          Text(
            l.installUploaded(p.path ?? '', p.done, p.total),
            style: LabType.caption,
          ),
        const SizedBox(height: Space.sm),
        LinearProgressIndicator(value: upload ? p.done / p.total : null),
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
    final log = [...r.logs, if (r.logs.isNotEmpty) '', ...r.log].join('\n');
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
          if (r.step != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              l.installStoppedAt(r.step!),
              locale: const Locale('en'),
              style: LabType.caption,
            ),
          ],
          const SizedBox(height: Space.xs),
          Text(
            r.wrote ? l.installFailedRam : l.installFailedNothing,
            style: LabType.caption,
          ),
        ],
        for (final name in r.reloadPending) ...[
          const SizedBox(height: Space.xs),
          Text(
            l.phoneModsReloadPending(name),
            style: LabType.caption.copyWith(color: LabColors.warning),
          ),
        ],
        if (r.receiptPath != null) ...[
          const SizedBox(height: Space.xs),
          Text(l.installReceiptSaved, style: LabType.caption),
        ],
        if (plan.warnings.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          _Warnings(warnings: plan.warnings),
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
          key: const ValueKey('installLog'),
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
