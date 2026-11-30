import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import 'motion.dart';
import 'tokens.dart';

/// Where the camera stands, in the photographer's terms. The service's own
/// states ("Waiting (10000 ms)", "Connecting"...) never reach the screen:
/// anything between "sync is on" and "connected" is [searching].
enum CameraPhase { off, searching, connected, receiving }

extension CameraPhaseOf on SyncSnapshot {
  CameraPhase get phase {
    if (!serviceRunning) return CameraPhase.off;
    if (connectionState != 'Connected') return CameraPhase.searching;
    return activeFile.isNotEmpty || queueLen > 0
        ? CameraPhase.receiving
        : CameraPhase.connected;
  }

  /// A "Sync now" the connected camera has not answered yet: the button
  /// waits (while searching, nothing can answer, so it never waits).
  bool get syncNowBusy =>
      syncNowAsked > syncNowAnswered &&
      (phase == CameraPhase.connected || phase == CameraPhase.receiving);

  /// Photos still to come from the camera while receiving.
  int get photosToReceive =>
      queueLen > 0 ? queueLen : (activeFile.isNotEmpty ? 1 : 0);
}

extension CameraStatusText on AppLocalizations {
  /// "Connected · receiving 3 photos", "Looking for your camera…"
  String cameraState(SyncSnapshot s) => switch (s.phase) {
    CameraPhase.off => cameraStateOff,
    CameraPhase.searching => stateWaiting,
    CameraPhase.connected => stateConnected,
    CameraPhase.receiving => cameraStateReceiving(s.photosToReceive),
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
