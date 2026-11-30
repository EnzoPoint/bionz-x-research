import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'mods_guides.dart';

/// Setup: where the camera stands (the Mod Manager's camera pill and
/// Guided Setup step 1), the five facts its Tools & Setup page checks, the
/// next step in plain words, and the one-time computer step.
class ModsSetupSection extends StatelessWidget {
  const ModsSetupSection({
    super.key,
    required this.status,
    required this.scanning,
    required this.onCheckAgain,
  });

  /// Last scan, null until the first one answers.
  final ModsCameraStatus? status;
  final bool scanning;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phase = ModsPhase.of(status);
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
          ),
        ),
        const SizedBox(height: Space.lg),
        _Facts(status: status),
        const SizedBox(height: Space.lg),
        if (phase != ModsPhase.checking) ...[
          Eyebrow(l.modsNextStep),
          const SizedBox(height: Space.xs),
          ModsSteps(lines: l.modsNext(phase), numbered: true),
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
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: scanning ? null : onCheckAgain,
            child: Text(scanning ? l.modsChecking : l.modsCheckAgain),
          ),
        ),
        const SizedBox(height: Space.xl),
        _ComputerStep(done: status?.debuggerInstalled ?? false),
      ],
    );
  }
}

/// Dot, headline and one hint line, like the camera page's state line.
class _StateLine extends StatelessWidget {
  const _StateLine({super.key, required this.phase, required this.model});

  final ModsPhase phase;
  final String? model;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final hint = l.modsHint(phase);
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
      camera = s.connected ? l.modsValueConnected : l.modsValueNotConnected;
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
    return Column(
      children: [
        const Divider(height: 1),
        for (final (label, value) in rows) ...[
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(child: Text(label, style: LabType.body)),
                Text(
                  value,
                  style: LabType.label.copyWith(
                    fontSize: 15,
                    fontFeatures: LabType.tabular,
                    color: value == '—' || value == l.modsValueNotRead
                        ? LabColors.muted
                        : LabColors.ink,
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
