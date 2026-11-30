import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import 'camera_status.dart';
import 'lab_icons.dart';
import 'lab_widgets.dart';
import 'motion.dart';
import 'tokens.dart';

/// What the sync is doing right now, shown above the photos (Home, Gallery).
/// Built only from the snapshot: service state, connection, file in flight,
/// progress, speed and the camera's queue.
class SyncActivity extends StatelessWidget {
  const SyncActivity({
    super.key,
    required this.snapshot,
    required this.onStartService,
  });

  final SyncSnapshot snapshot;
  final VoidCallback onStartService;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final l = context.l10n;
    final connected = s.connectionState == 'Connected';
    final receiving = s.activeFile.isNotEmpty;
    final Widget body;
    if (!s.serviceRunning) {
      body = _Line(
        dot: LabColors.tick,
        text: l.syncOff,
        trailing: TextLink(l.start, onTap: onStartService),
      );
    } else if (receiving) {
      body = _Receiving(snapshot: s);
    } else if (s.trouble case final trouble?) {
      // Reached, but photos are blocked: say what and what to do.
      body = _Line(
        dot: LabColors.danger,
        text: '${l.troubleTitle(trouble)}. ${l.troubleHint(trouble)}',
      );
    } else if (s.queueLen > 0) {
      body = _Line(
        dot: LabColors.warning,
        text: l.syncFilesWaiting(s.queueLen),
      );
    } else if (connected) {
      body = _Line(dot: LabColors.live, halo: true, text: l.syncUpToDate);
    } else {
      body = _Line(
        dot: LabColors.warning,
        text: l.syncWaitingWifi(s.ssid),
        leading: const CameraStatusDot(phase: CameraPhase.searching),
      );
    }

    return EasedSize(
      child: Container(
        color: LabColors.surface,
        padding: const EdgeInsets.fromLTRB(
          Space.sm,
          Space.sm,
          Space.sm,
          Space.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              child: KeyedSubtree(
                key: ValueKey(
                  '${s.serviceRunning}-$receiving-${s.trouble}-'
                  '${s.queueLen > 0}-$connected',
                ),
                child: body,
              ),
            ),
            if (s.serviceRunning && s.queueLen > 0) ...[
              const SizedBox(height: Space.xs),
              Text(l.syncRawJpegNote, style: LabType.caption),
            ],
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.dot,
    required this.text,
    this.halo = false,
    this.trailing,
    this.leading,
  });

  final Color dot;
  final String text;
  final bool halo;
  final Widget? trailing;

  /// Replaces the plain dot (the searching pulse).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: 2),
        leading ?? StatusDot(color: dot, halo: halo),
        const SizedBox(width: Space.xs + 2),
        Expanded(
          child: Text(
            text,
            style: LabType.caption.copyWith(
              color: LabColors.inkSoft,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// The file in flight: name, eased progress, speed, and how many follow.
class _Receiving extends StatelessWidget {
  const _Receiving({required this.snapshot});

  final SyncSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final pct = (s.progress.clamp(0.0, 1.0) * 100).round();
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          color: LabColors.background,
          alignment: Alignment.center,
          child: const LabIcon(LabGlyph.download, size: 20),
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.syncReceiving(s.activeFile),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LabType.label.copyWith(fontSize: 13),
                    ),
                  ),
                  AnimatedValueText(
                    '$pct%',
                    style: LabType.code.copyWith(color: LabColors.ink),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              EasedProgress(
                value: s.progress,
                builder: (_, v) =>
                    LinearProgressIndicator(value: v, minHeight: 3),
              ),
              const SizedBox(height: 5),
              Text(
                s.queueLen > 0
                    ? context.l10n.syncMoreWaiting(
                        LabFormat.speed(context, s.speedMbps),
                        s.queueLen,
                      )
                    : LabFormat.speed(context, s.speedMbps),
                style: LabType.code.copyWith(
                  fontSize: 11,
                  color: LabColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
