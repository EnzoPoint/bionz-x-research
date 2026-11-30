import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/tokens.dart';
import 'mods_tab.dart';

/// Install Menu Touch Full from the phone: an explanation (what happens,
/// what is written where, how to undo, and the plan the Mac's
/// plan_install() made), a confirm dialog, then a progress view that cannot
/// be dismissed while the camera is being written (the Mac's own step
/// messages), and the result with the Mac's receipt and logs.
Future<void> startTouchModInstall(
  BuildContext context,
  ModsController controller,
) async {
  final go = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Explanation(plan: controller.status?.usb),
  );
  if (go != true || !context.mounted) return;
  final l = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.installConfirmTitle),
      content: Text(l.installConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.cancel),
        ),
        FilledButton(
          key: const ValueKey('installConfirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.modsInstall),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final running = controller.installTouchMod();
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Progress(controller: controller),
  );
  await running;
}

class _Explanation extends StatefulWidget {
  const _Explanation({required this.plan});

  /// The scan whose plan is about to run.
  final CameraScan? plan;

  @override
  State<_Explanation> createState() => _ExplanationState();
}

class _ExplanationState extends State<_Explanation> {
  bool _battery = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scan = widget.plan;
    String files(String key) => scan?.planFiles(key).join(', ') ?? '';
    final add = files('mods_to_add');
    final update = files('mods_to_update');
    final remove = files('mods_to_remove');
    final blocks = [
      l.installWhat,
      if (add.isNotEmpty) l.installPlanAdd(add),
      if (update.isNotEmpty) l.installPlanUpdate(update),
      if (remove.isNotEmpty) l.installPlanRemove(remove),
      l.installWhere,
      l.installUndo,
      l.installChecked,
      l.installRules,
    ];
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
            Text(l.installTitle, style: LabType.heading.copyWith(fontSize: 18)),
            const SizedBox(height: Space.sm),
            for (final b in blocks) ...[
              Text(b, style: LabType.body),
              const SizedBox(height: Space.sm),
            ],
            CheckboxListTile(
              key: const ValueKey('installBattery'),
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
                  key: const ValueKey('installContinue'),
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
  const _Progress({required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) {
        final l = ctx.l10n;
        final result = controller.installResult;
        final busy = controller.installing || result == null;
        return PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: Text(
              busy
                  ? l.installProgressTitle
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
                  key: const ValueKey('installClose'),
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
        controller.installProgress ?? const ModInstallProgress(step: 'scan');
    final upload = p.total > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.installStep(p.step), style: LabType.label),
        if (p.message.isNotEmpty) ...[
          const SizedBox(height: Space.xxs),
          // The Mac's own step message, as its Guided Setup shows it.
          Text(p.message, style: LabType.caption),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.success)
          Text(l.installDoneBody, style: LabType.body)
        else ...[
          Text(r.message, style: LabType.body),
          const SizedBox(height: Space.xs),
          Text(l.installFailedRam, style: LabType.caption),
        ],
        if (r.receiptPath != null) ...[
          const SizedBox(height: Space.xs),
          Text(l.installReceiptSaved, style: LabType.caption),
        ],
        const SizedBox(height: Space.sm),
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
