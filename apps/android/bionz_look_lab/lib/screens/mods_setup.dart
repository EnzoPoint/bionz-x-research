import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import '../ui/usb_scan_widgets.dart';
import 'mods_guides.dart';

/// Setup: where the camera stands (the Mod Manager's camera pill and
/// Guided Setup step 1), the five facts its Tools & Setup page checks, the
/// next step in plain words, and the one-time computer step. On the phone
/// it also carries the USB cable warnings, "Detect camera" (a read-only
/// scan) and that scan's raw log.
class ModsSetupSection extends StatelessWidget {
  const ModsSetupSection({
    super.key,
    required this.status,
    required this.scanning,
    required this.onCheckAgain,
    this.onExportReceipts,
    this.installLog,
  });

  /// Last scan, null until the first one answers.
  final ModsCameraStatus? status;
  final bool scanning;
  final VoidCallback onCheckAgain;

  /// "Export receipts": shares the install receipts and logs the phone
  /// kept (the Mac's install-receipt-*.json), so they reach the computer.
  final Future<int> Function()? onExportReceipts;

  /// The raw log of the last install from the phone, for troubleshooting
  /// (it was Settings > Mods (lab)'s); null when there was none.
  final String? installLog;

  Future<void> _export(BuildContext context) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    var count = 0;
    try {
      count = await onExportReceipts!();
    } catch (_) {
      count = 0;
    }
    messenger?.showSnackBar(
      SnackBar(content: Text(l.modsExportedReceipts(count))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phase = ModsPhase.of(status);
    final usb = status?.usb;
    final finished =
        !scanning &&
        usb != null &&
        usb.stage != 'not_read' &&
        usb.usbId != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The headline and the steps change together when a scan answers.
        AnimatedSwitcher(
          duration: Motion.of(context, Motion.base),
          switchInCurve: Motion.curve,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topLeft,
            children: [...previous, ?current],
          ),
          child: _StateLine(
            key: ValueKey(phase),
            phase: phase,
            model: status?.model,
            hint: l.modsHintFor(status),
          ),
        ),
        if (phase != ModsPhase.unavailable) ...[
          const SizedBox(height: Space.md),
          const UsbSafetyNotice(),
        ],
        const SizedBox(height: Space.lg),
        _Facts(status: status),
        const SizedBox(height: Space.lg),
        if (phase != ModsPhase.checking) ...[
          Eyebrow(l.modsNextStep),
          const SizedBox(height: Space.xs),
          ModsSteps(lines: l.modsNextFor(status), numbered: true),
          if (phase == ModsPhase.offline)
            Align(
              alignment: Alignment.centerLeft,
              child: TextLink(
                l.guideNotFoundTitle,
                onTap: () => openModsGuide(context, ModsGuide.notFound),
              ),
            ),
          const SizedBox(height: Space.md),
        ],
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            OutlinedButton(
              key: const ValueKey('modsDetectCamera'),
              onPressed: scanning ? null : onCheckAgain,
              child: Text(scanning ? l.modsChecking : l.modsDetect),
            ),
            if (onExportReceipts != null)
              TextButton(
                key: const ValueKey('modsExportReceipts'),
                onPressed: () => _export(context),
                child: Text(l.modsExportReceipts),
              ),
          ],
        ),
        if (usb != null) ...[
          const SizedBox(height: Space.xs),
          if (scanning)
            Text(l.usbReading, style: LabType.caption)
          else if (finished)
            Text(
              l.usbDone,
              style: LabType.caption.copyWith(
                color: LabColors.live,
                fontWeight: FontWeight.w700,
              ),
            ),
          Text(l.modsNothingWritten, style: LabType.caption),
          const SizedBox(height: Space.md),
          UsbRawLog(scan: usb, installLog: installLog),
        ],
        const SizedBox(height: Space.xl),
        _ComputerStep(done: status?.debuggerInstalled ?? false),
      ],
    );
  }
}

/// Dot, headline and one hint line, like the camera page's state line.
class _StateLine extends StatelessWidget {
  const _StateLine({
    super.key,
    required this.phase,
    required this.model,
    required this.hint,
  });

  final ModsPhase phase;
  final String? model;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final hint = this.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: StatusDot(
                color: phase.color,
                size: 9,
                halo: phase == ModsPhase.ready,
              ),
            ),
            const SizedBox(width: Space.xs),
            Expanded(
              child: Text(
                l.modsHeadline(phase, model),
                style: LabType.heading.copyWith(fontSize: 18),
              ),
            ),
          ],
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(left: 9 + Space.xs, top: Space.xxs),
            child: Text(
              hint,
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ),
      ],
    );
  }
}

/// Camera, model, firmware, debugger, Mod Loader: label left, value right,
/// hairlines between, as on the camera page.
class _Facts extends StatelessWidget {
  const _Facts({required this.status});

  final ModsCameraStatus? status;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = status;
    var camera = l.modsValueNotRead;
    var model = '—', firmware = '—', debugger = '—', loader = '—';
    if (s != null && s.state != ModsCameraState.unavailable) {
      camera = s.state == ModsCameraState.attached
          ? l.modsValuePlugged
          : (s.connected ? l.modsValueConnected : l.modsValueNotConnected);
    }
    if (s != null && s.connected) {
      model = s.model ?? '—';
      firmware = s.firmware ?? '—';
      debugger = s.debuggerInstalled
          ? l.modsValueInstalled
          : l.modsValueNotInstalled;
      // Only the debugger can tell whether Mod Loader runs.
      if (s.debuggerInstalled) loader = l.loaderValue(s.loader);
    }
    final rows = [
      (l.modsFactCamera, camera),
      (l.modsFactModel, model),
      (l.modsFactFirmware, firmware),
      (l.modsFactDebugger, debugger),
      (l.modsFactLoader, loader),
    ];
    // Read over USB by the phone: the same detect_camera() dict as the
    // Mac's, so the same five facts; plus what its debugger session saw.
    final imPid = s?.usb?.imPid;
    if (s != null && s.readOverUsb && s.debuggerInstalled) {
      rows.addAll([
        (
          l.modsCameraProgram,
          imPid != null ? l.modsRunning(imPid) : l.modsUnknown,
        ),
        if (s.stagedMods.isNotEmpty)
          (l.modsFactModFiles, s.stagedMods.join('\n')),
      ]);
    }
    return Column(
      children: [
        const Divider(height: 1),
        for (final (label, value) in rows) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            // Value on the right; a long one wraps instead of overflowing.
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(label, style: LabType.body)),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: LabType.label.copyWith(
                      fontSize: 15,
                      fontFeatures: LabType.tabular,
                      color: value == '—' || value == l.modsValueNotRead
                          ? LabColors.muted
                          : LabColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ],
    );
  }
}

/// The one-time debugger install, which stays on the computer for now.
class _ComputerStep extends StatelessWidget {
  const _ComputerStep({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(border: Border.all(color: LabColors.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.modsComputerTitle, style: LabType.label),
          const SizedBox(height: Space.xxs),
          Text(
            l.modsComputerBody,
            style: LabType.caption.copyWith(color: LabColors.inkSoft),
          ),
          if (done) ...[
            const SizedBox(height: Space.xs),
            Row(
              children: [
                const StatusDot(color: LabColors.live),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l.modsComputerDone,
                    style: LabType.caption.copyWith(
                      color: LabColors.live,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
