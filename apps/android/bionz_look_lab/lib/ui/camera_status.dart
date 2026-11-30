import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import 'motion.dart';
import 'tokens.dart';

/// Where the camera stands, in the photographer's terms. The service's own
/// states ("Waiting (10000 ms)", "Connecting"...) never reach the screen:
/// between "sync is on" and "connected" it is [searching], unless the last
/// error is a real failure once the camera was reached ([failing]: phone
/// full, photo not saved, photo damaged, camera refusing a photo).
enum CameraPhase { off, searching, connected, receiving, failing }

/// What blocks the photos once the camera is reached.
enum SyncTrouble { storageFull, saveRefused, damaged, cameraError, other }

/// [SyncTrouble] for an error message from the sync service, or null for a
/// plain network error (camera asleep, out of range, WiFiSync off): those
/// read as "Looking for your camera…".
SyncTrouble? syncTroubleOf(String error) {
  final e = error.toLowerCase();
  if (e.isEmpty) return null;
  bool any(List<String> words) => words.any(e.contains);
  if (any(['enospc', 'no space left'])) return SyncTrouble.storageFull;
  if (any([
    'mediastore',
    'eacces',
    'erofs',
    'permission denied',
    'read-only',
    'failed to stage',
  ])) {
    return SyncTrouble.saveRefused;
  }
  if (any(['crc-32 mismatch', 'size mismatch', 'content-length mismatch'])) {
    return SyncTrouble.damaged;
  }
  if (any([
    '/file/',
    '/ack/',
    '/manifest failed',
    'range not satisfiable',
    '/status failed',
  ])) {
    return SyncTrouble.cameraError;
  }
  if (any([
    'connect',
    'timed out',
    'timeout',
    'unreachable',
    'refused',
    'reset',
    'abort',
    'broken pipe',
    'eof',
    'socket',
    'network',
    'host',
    'not bound',
    'shutting down',
    'short transfer',
  ])) {
    return null;
  }
  return SyncTrouble.other;
}

extension CameraPhaseOf on SyncSnapshot {
  CameraPhase get phase {
    if (!serviceRunning) return CameraPhase.off;
    if (connectionState != 'Connected') {
      return trouble == null ? CameraPhase.searching : CameraPhase.failing;
    }
    // Only while a file is coming in: the camera's queue is refreshed
    // between long waits and stays stale for a while after a batch.
    return activeFile.isNotEmpty
        ? CameraPhase.receiving
        : CameraPhase.connected;
  }

  /// The failure behind [CameraPhase.failing], else null.
  SyncTrouble? get trouble => !serviceRunning || connectionState == 'Connected'
      ? null
      : syncTroubleOf(lastError);

  /// A "Sync now" the connected camera has not answered yet: the button
  /// waits (while searching, nothing can answer, so it never waits).
  bool get syncNowBusy =>
      syncNowAsked > syncNowAnswered &&
      (phase == CameraPhase.connected || phase == CameraPhase.receiving);

  /// The camera's Wi-Fi went away while photos were still to come: most
  /// likely the camera went to sleep (power save drops its Wi-Fi). Home and
  /// the camera page then say how to wake it, until the link is back.
  bool get cameraMayBeAsleep =>
      serviceRunning &&
      (cameraLink == 'searching' || cameraLink == 'lost') &&
      (queueLen > 0 || live.active);

  /// Photos still to come from the camera while receiving.
  int get photosToReceive => queueLen > 0 ? queueLen : 1;
}

extension CameraStatusText on AppLocalizations {
  /// "Connected · receiving 3 photos", "Looking for your camera…",
  /// "Phone storage is full".
  String cameraState(SyncSnapshot s) => switch (s.phase) {
    CameraPhase.off => cameraStateOff,
    CameraPhase.searching => stateWaiting,
    CameraPhase.connected => stateConnected,
    CameraPhase.receiving => cameraStateReceiving(s.photosToReceive),
    CameraPhase.failing => troubleTitle(s.trouble!),
  };

  String troubleTitle(SyncTrouble t) => switch (t) {
    SyncTrouble.storageFull => troubleStorageFull,
    SyncTrouble.saveRefused => troubleSaveRefused,
    SyncTrouble.damaged => troubleDamaged,
    SyncTrouble.cameraError => troubleCamera,
    SyncTrouble.other => troubleOther,
  };

  /// What to do about [t], in one sentence.
  String troubleHint(SyncTrouble t) => switch (t) {
    SyncTrouble.storageFull => troubleStorageFullHint,
    SyncTrouble.saveRefused => troubleSaveRefusedHint,
    SyncTrouble.damaged => troubleDamagedHint,
    SyncTrouble.cameraError => troubleCameraHint,
    SyncTrouble.other => troubleOtherHint,
  };

  /// "just now", "4 min ago", "2 h ago", else the date.
  String sinceLabel(BuildContext context, int ms) {
    final minutes = labClock()
        .difference(DateTime.fromMillisecondsSinceEpoch(ms))
        .inMinutes;
    if (minutes < 1) return sinceJustNow;
    if (minutes < 60) return sinceMinutes(minutes);
    if (minutes < 24 * 60) return sinceHours(minutes ~/ 60);
    return LabFormat.date(context, ms);
  }
}

/// The current time; tests pin it so relative times are stable.
DateTime Function() labClock = DateTime.now;

Color cameraPhaseColor(CameraPhase phase) => switch (phase) {
  CameraPhase.off => LabColors.tick,
  CameraPhase.searching => LabColors.warning,
  CameraPhase.connected || CameraPhase.receiving => LabColors.live,
  CameraPhase.failing => LabColors.danger,
};

/// The status dot. While the app looks for the camera, a soft ring breathes
/// out of it (no spinner, no counter); with animations off it stays still.
class CameraStatusDot extends StatefulWidget {
  const CameraStatusDot({super.key, required this.phase, this.size = 7});

  final CameraPhase phase;
  final double size;

  @override
  State<CameraStatusDot> createState() => _CameraStatusDotState();
}

class _CameraStatusDotState extends State<CameraStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  bool get _searching => widget.phase == CameraPhase.searching;

  void _sync() {
    final run = _searching && !Motion.still(context);
    if (run && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!run && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CameraStatusDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = cameraPhaseColor(widget.phase);
    final settled =
        widget.phase == CameraPhase.connected ||
        widget.phase == CameraPhase.receiving;
    final dot = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: settled
            ? [BoxShadow(color: color.withValues(alpha: 0.22), spreadRadius: 3)]
            : null,
      ),
    );
    final box = widget.size * 3;
    return SizedBox.square(
      dimension: widget.size,
      child: OverflowBox(
        maxWidth: box,
        maxHeight: box,
        child: SizedBox.square(
          dimension: box,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (_, child) {
              final t = Curves.easeOutCubic.transform(_pulse.value);
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (_pulse.isAnimating)
                    Container(
                      width: widget.size + (box - widget.size) * t,
                      height: widget.size + (box - widget.size) * t,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.28 * (1 - t)),
                      ),
                    ),
                  child!,
                ],
              );
            },
            child: dot,
          ),
        ),
      ),
    );
  }
}
