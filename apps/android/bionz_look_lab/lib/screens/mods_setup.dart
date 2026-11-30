import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/mods_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import '../ui/usb_scan_widgets.dart';
import 'mods_guides.dart';
import 'mods_tab.dart';

/// The camera card, at the top of the Mods tab: where the camera stands in
/// one line, what to do next, the card warning when it matters, and folded
/// under "Technical details" everything the phone read (the Mod Manager's
/// camera pill, Guided Setup step 1 and its Tools & Setup facts), its full
/// log and the install reports to share.
class ModsCameraCard extends StatelessWidget {
  const ModsCameraCard({super.key, required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final status = c.status;
    final phase = ModsPhase.of(status);
    // The headline and the steps change together when a check answers.
    return Container(
      key: const ValueKey('modsCameraCard'),
      padding: const EdgeInsets.all(Space.md),
      color: LabColors.surface,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.base),
        switchInCurve: Motion.curve,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topLeft,
          children: [...previous, ?current],
        ),
        child: c.reading
            ? const _Checking(key: ValueKey('checking'))
            : _State(key: ValueKey((phase, status?.usb?.stage)), controller: c),
      ),
    );
  }
}

/// Dot and headline, the dot level with the first line.
class _Headline extends StatelessWidget {
  const _Headline({required this.color, required this.text, this.halo = false});

  final Color color;
  final String text;
  final bool halo;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: StatusDot(color: color, size: 9, halo: halo),
      ),
      const SizedBox(width: Space.xs),
      Expanded(
        child: Semantics(
          header: true,
          liveRegion: true,
          child: Text(text, style: LabType.heading.copyWith(fontSize: 18)),
        ),
      ),
    ],
  );
}

const double _indent = 9 + Space.xs;

/// "Checking the camera…": the read runs, do not unplug.
class _Checking extends StatelessWidget {
  const _Checking({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Headline(color: LabColors.warning, text: l.modsChecking),
        const Padding(
          padding: EdgeInsets.only(left: _indent, top: Space.sm),
          child: LinearProgressIndicator(),
        ),
        Padding(
          padding: const EdgeInsets.only(left: _indent, top: Space.sm),
          child: Text(
            l.usbReading,
            style: LabType.caption.copyWith(
              color: LabColors.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _State extends StatelessWidget {
  const _State({super.key, required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = controller.status;
    final phase = ModsPhase.of(status);
    final usb = status?.usb;
    final stage = usb?.stage;
    // A check that answered (not only a look at the cable).
    final checked = usb != null && usb.done;
    final stopped =
        phase == ModsPhase.attached && stage != null && stage != 'not_read';
    final cardMounted = stopped && stage == 'card_mounted';
    final hint = l.modsHintFor(status);
    final steps = l.modsNextFor(status);
    final numbered = switch (phase) {
      ModsPhase.offline ||
      ModsPhase.attached ||
      ModsPhase.found ||
      ModsPhase.unavailable => true,
      _ => false,
    };
    final onCamera = status?.stagedMods ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Headline(
          color: cardMounted || stopped ? LabColors.danger : phase.color,
          text: l.modsHeadline(phase, status?.model, stage: stage),
          halo: phase == ModsPhase.ready,
        ),
        Padding(
          padding: const EdgeInsets.only(left: _indent),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hint != null) ...[
                const SizedBox(height: Space.xxs),
                Text(
                  hint,
                  key: const ValueKey('modsCardHint'),
                  style: LabType.body.copyWith(
                    color: cardMounted ? LabColors.danger : LabColors.inkSoft,
                    fontWeight: cardMounted ? FontWeight.w700 : null,
                  ),
                ),
              ],
              // The card warning in one line whenever a camera is plugged in
              // (in full before, and in the "card opened" refusal).
              if ((status?.connected ?? false) && !cardMounted) ...[
                const SizedBox(height: Space.xs),
                const UsbSafetyReminder(),
              ],
              if (phase == ModsPhase.ready || phase == ModsPhase.helper) ...[
                const SizedBox(height: Space.xs),
                Text(
                  onCamera.isEmpty
                      ? l.modsOnCameraNone
                      : l.modsOnCameraNow(
                          [for (final f in onCamera) _modName(l, controller, f)]
                              .join(', '),
                        ),
                  key: const ValueKey('modsOnCamera'),
                  style: LabType.caption.copyWith(color: LabColors.ink),
                ),
              ],
              if (checked && !stopped) ...[
                const SizedBox(height: Space.xxs),
                Text(
                  l.usbDone,
                  style: LabType.caption.copyWith(
                    color: LabColors.live,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (phase == ModsPhase.offline) ...[
                const SizedBox(height: Space.sm),
                const UsbSafetyNotice(),
              ],
              if (steps.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                ModsSteps(lines: steps, numbered: numbered),
              ],
              if (phase == ModsPhase.offline)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextLink(
                    '${l.guideNotFoundTitle} ›',
                    onTap: () => openModsGuide(context, ModsGuide.notFound),
                  ),
                ),
              if (phase == ModsPhase.found) ...[
                const SizedBox(height: Space.xs),
                const _ComputerStep(done: false),
              ],
              if (checked && phase != ModsPhase.attached)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextLink(
                    l.modsCheckAgain,
                    key: const ValueKey('modsCheckAgain'),
                    onTap: controller.scanning ? null : controller.scan,
                  ),
                ),
              if (phase != ModsPhase.checking)
                ModsTechnicalDetails(controller: controller),
            ],
          ),
        ),
      ],
    );
  }
}

/// A mod file on the camera, by its plain title when the catalog has it.
String _modName(AppLocalizations l, ModsController c, String filename) {
  final lower = filename.toLowerCase();
  for (final m in c.target?.mods ?? const <CatalogMod>[]) {
    if (m.filename.toLowerCase() == lower) return l.modTitle(m.id) ?? m.title;
  }
  return filename;
}

/// "Technical details": for asking for help or reporting a bug. What the
/// phone read (all the Settings "Mods (lab)" screen showed), read only;
/// the full log with "Copy log"; "Share install reports".
class ModsTechnicalDetails extends StatelessWidget {
  const ModsTechnicalDetails({super.key, required this.controller});

  final ModsController controller;

  Future<void> _export(BuildContext context) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    var count = 0;
    try {
      count = await controller.exportReceipts();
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
    final s = controller.status;
    final usb = s?.usb;
    final phase = ModsPhase.of(s);
    final installLog = switch (controller.phoneMods.result) {
      final r? => [...r.logs, if (r.logs.isNotEmpty) '', ...r.log].join('\n'),
      null => null,
    };
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: ModsFold(
        key: const ValueKey('modsTechDetails'),
        title: l.techDetails,
        children: [
          Text(
            l.modsTroubleNote,
            style: LabType.caption.copyWith(color: LabColors.inkSoft),
          ),
          const SizedBox(height: Space.xs),
          for (final (label, value) in _facts(l, s)) ModsFactRow(label, value),
          if (usb != null) ...[
            const SizedBox(height: Space.xs),
            Text(l.modsNothingWritten, style: LabType.caption),
          ],
          if (phase != ModsPhase.found) ...[
            const SizedBox(height: Space.sm),
            _ComputerStep(done: s?.debuggerInstalled ?? false),
          ],
          if (usb != null) ...[
            const SizedBox(height: Space.sm),
            UsbRawLog(scan: usb, installLog: installLog),
          ],
          if (controller.bridge.keepsReceipts)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('modsExportReceipts'),
                onPressed: () => _export(context),
                child: Text(l.modsExportReceipts),
              ),
            ),
        ],
      ),
    );
  }

  /// What the phone read, label and value; "—" when it was not read.
  List<(String, String)> _facts(AppLocalizations l, ModsCameraStatus? s) {
    const none = '—';
    final usb = s?.usb;
    var camera = l.modsValueNotRead;
    if (s != null && s.state != ModsCameraState.unavailable) {
      camera = s.state == ModsCameraState.attached
          ? l.modsValuePlugged
          : (s.connected ? l.modsValueConnected : l.modsValueNotConnected);
    }
    final connected = s != null && s.connected;
    final read = s != null && s.readOverUsb;
    final facts = usb?.camera;
    final rows = <(String, String)>[
      (l.modsFactCamera, camera),
      (l.modsFactModel, connected ? s.model ?? none : none),
      (l.modsFactFirmware, connected ? s.firmware ?? none : none),
    ];
    if (facts != null) {
      final fp = facts.fingerprint;
      switch (facts.buildStatus) {
        case BuildStatus.known:
          rows.add((l.modsFactBuild, facts.build ?? none));
        case BuildStatus.unknown:
          rows.add((
            l.modsFactBuild,
            fp == null ? l.modsValueUnknown : '${l.modsValueUnknown} ($fp)',
          ));
        case BuildStatus.single || BuildStatus.notRead:
          break;
      }
    }
    final info = usb?.debuggerInfo;
    rows.add((
      l.modsFactDebugger,
      switch (s?.state) {
        ModsCameraState.ready =>
          info == null
              ? l.modsValueInstalled
              : '${l.modsValueInstalled}\n${l.modsReachable(info)}',
        ModsCameraState.found when read => l.modsNotReachable,
        _ when connected => l.modsValueNotInstalled,
        _ => none,
      },
    ));
    // Only the debugger can tell whether Mod Loader runs.
    rows.add((
      l.modsFactLoader,
      s != null && s.debuggerInstalled ? l.loaderValue(s.loader) : none,
    ));
    if (read && s.debuggerInstalled) {
      final pid = usb?.imPid;
      rows.add((
        l.modsCameraProgram,
        pid != null ? l.modsRunning(pid) : l.modsUnknown,
      ));
      if (usb?.hookState case final hooks?) rows.add((l.modsHooks, hooks));
    }
    if (s != null && s.debuggerInstalled) {
      rows.add((
        l.modsFactModFiles,
        s.stagedMods.isEmpty ? l.modsAbsent : s.stagedMods.join('\n'),
      ));
    }
    if (usb?.uptime case final up?) rows.add((l.modsUptime, up));
    if (usb?.usbId case final id?) {
      rows.add((l.modsUsb, [id, ...usb!.usbDevices.skip(1)].join('\n')));
    }
    final t = controller.phoneMods.target;
    if (t != null) {
      final b = controller.phoneMods.build;
      rows.add((
        l.modsFactPhoneFiles,
        b == null || b.isEmpty
            ? l.phoneModsForModel(t.model, t.firmware)
            : l.phoneModsFor(t.model, t.firmware, b),
      ));
    }
    return rows;
  }
}

/// The one-time setup, which stays on the computer for now: what it puts
/// on the camera and how "Restore camera to stock" removes it.
class _ComputerStep extends StatelessWidget {
  const _ComputerStep({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      key: const ValueKey('modsComputerStep'),
      padding: const EdgeInsets.all(Space.sm),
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
