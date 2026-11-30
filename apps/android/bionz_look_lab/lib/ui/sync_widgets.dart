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
/// progress, speed and the camera's queue. While files wait on the camera,
/// the whole session's progress leads (done / total, bytes left, time left).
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
    final live = s.serviceRunning && s.live.active;
    final Widget body;
    if (!s.serviceRunning) {
      body = _Line(
        dot: LabColors.tick,
        text: l.syncOff,
        trailing: TextLink(l.start, onTap: onStartService),
      );
    } else if (live) {
      body = _LiveProgress(snapshot: s);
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
                  live
                      ? 'live'
                      : '${s.serviceRunning}-$receiving-${s.trouble}-'
                            '${s.queueLen > 0}-$connected',
                ),
                child: body,
              ),
            ),
            // WiFiSync runs without its sleep protection on this build.
            if (s.serviceRunning && connected && s.suspendUnprotected) ...[
              const SizedBox(height: Space.xs),
              Text(
                l.syncSuspendUnprotected,
                key: const ValueKey('syncSuspendUnprotected'),
                style: LabType.caption.copyWith(color: LabColors.warning),
              ),
            ],
            if (s.serviceRunning && s.live.unreadable > 0) ...[
              const SizedBox(height: Space.xs),
              Text(
                l.liveUnreadable(s.live.unreadable),
                style: LabType.caption.copyWith(color: LabColors.warning),
              ),
            ],
            if (s.cameraMayBeAsleep) ...[
              const SizedBox(height: Space.xs),
              Text(l.cameraLinkAsleepHint, style: LabType.caption),
            ] else if (s.serviceRunning && s.queueLen > 0 && !live) ...[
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

/// The session: done / total, one bar for the whole batch, bytes and time
/// left, then the file in flight (or the preview pass) underneath.
class _LiveProgress extends StatelessWidget {
  const _LiveProgress({required this.snapshot});

  final SyncSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final live = s.live;
    final l = context.l10n;
    final connected = s.connectionState == 'Connected';
    final left = LabFormat.bytes(context, live.bytesRemaining);
    final eta = live.eta;
    final code = LabType.code.copyWith(fontSize: 11, color: LabColors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Line(
          dot: connected ? LabColors.live : LabColors.warning,
          halo: connected,
          text: connected ? l.liveSyncing : l.livePaused,
          // With two lanes, each lane line carries its own count.
          trailing: live.twoLanes
              ? null
              : AnimatedValueText(
                  l.liveCount(live.filesDone, live.filesTotal),
                  style: LabType.code.copyWith(color: LabColors.ink),
                ),
        ),
        const SizedBox(height: Space.xs),
        EasedProgress(
          value: live.fraction,
          builder: (_, v) => LinearProgressIndicator(value: v, minHeight: 4),
        ),
        const SizedBox(height: 6),
        if (live.twoLanes)
          _Lanes(live: live, style: code)
        else
          Text(
            eta == null
                ? l.liveRemaining(left)
                : l.liveRemainingEta(left, LabFormat.eta(context, eta)),
            style: code,
          ),
        if (s.activeFile.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          _Receiving(snapshot: s, compact: true),
        ] else if (live.loadingPreviews) ...[
          const SizedBox(height: Space.sm),
          Row(
            children: [
              const LabIcon(LabGlyph.gallery, size: 16, color: LabColors.muted),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  l.livePreviews(live.previewsDone, live.previewsTotal),
                  style: code,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The two lanes in plain words: "New photos: 1 arriving", then "Older
/// photos: 2,431 of 3,080 · 6.8 GB left".
class _Lanes extends StatelessWidget {
  const _Lanes({required this.live, required this.style});

  final LiveSession live;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ink = style.copyWith(color: LabColors.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (live.newArriving > 0)
          Text(l.liveLaneNew(live.newArriving), style: ink),
        if (live.askedArriving > 0)
          Text(l.liveLaneAsked(live.askedArriving), style: ink),
        if (live.olderTotal > live.olderDone)
          Text(
            l.liveLaneOlder(
              live.olderDone,
              live.olderTotal,
              LabFormat.bytes(context, live.olderBytesRemaining),
            ),
            style: style,
          ),
      ],
    );
  }
}

/// The file in flight: name, eased progress, speed, and how many follow.
/// [compact] inside the session block: smaller, speed only.
class _Receiving extends StatelessWidget {
  const _Receiving({required this.snapshot, this.compact = false});

  final SyncSnapshot snapshot;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final pct = (s.progress.clamp(0.0, 1.0) * 100).round();
    final box = compact ? 32.0 : 40.0;
    return Row(
      children: [
        Container(
          width: box,
          height: box,
          color: LabColors.background,
          alignment: Alignment.center,
          child: LabIcon(LabGlyph.download, size: compact ? 16 : 20),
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
              SizedBox(height: compact ? 5 : 6),
              EasedProgress(
                value: s.progress,
                builder: (_, v) => LinearProgressIndicator(
                  value: v,
                  minHeight: compact ? 2 : 3,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                s.queueLen > 0 && !compact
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
