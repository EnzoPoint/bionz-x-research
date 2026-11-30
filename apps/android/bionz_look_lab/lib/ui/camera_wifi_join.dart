import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/camera_wifi.dart';
import 'lab_icons.dart';
import 'lab_widgets.dart';
import 'tokens.dart';

/// "Connect to the camera's Wi-Fi" and, under it, where the request stands
/// in plain words: what is happening, or what to do next.
class CameraWifiJoinPanel extends StatelessWidget {
  const CameraWifiJoinPanel({
    super.key,
    required this.state,
    required this.ssid,
    required this.onJoin,
    this.detail = '',
    this.pendingFiles = 0,
  });

  final CameraLinkState state;
  final String ssid;
  final VoidCallback onJoin;

  /// Error text from Android, for [CameraLinkState.error].
  final String detail;

  /// Files still waiting to be sent; with a lost link, shows the wake-up hint.
  final int pendingFiles;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final joining = state == CameraLinkState.joining;
    final (message, color, dot) = switch (state) {
      CameraLinkState.idle => (l.cameraLinkHelp, LabColors.muted, null),
      CameraLinkState.joining => (
        l.cameraLinkJoining(ssid),
        LabColors.inkSoft,
        LabColors.warning,
      ),
      CameraLinkState.connected => (
        l.cameraLinkConnected(ssid),
        LabColors.inkSoft,
        LabColors.live,
      ),
      CameraLinkState.searching => (
        l.cameraLinkSearching(ssid),
        LabColors.inkSoft,
        LabColors.warning,
      ),
      CameraLinkState.notFound => (
        l.cameraLinkNotFound(ssid),
        LabColors.warning,
        null,
      ),
      CameraLinkState.notJoined => (
        l.cameraLinkNotJoined(ssid),
        LabColors.warning,
        null,
      ),
      CameraLinkState.refused => (
        l.cameraLinkRefused(ssid),
        LabColors.warning,
        null,
      ),
      CameraLinkState.timeout => (
        l.cameraLinkTimeout(ssid),
        LabColors.warning,
        null,
      ),
      CameraLinkState.badPassword => (
        l.cameraLinkBadPassword,
        LabColors.warning,
        null,
      ),
      CameraLinkState.needsPermission => (
        l.cameraLinkNeedsPermission,
        LabColors.warning,
        null,
      ),
      CameraLinkState.lost => (l.cameraLinkLost, LabColors.warning, null),
      CameraLinkState.error => (
        l.cameraLinkError(detail.isEmpty ? '-' : detail),
        LabColors.warning,
        null,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: joining ? null : onJoin,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LabIcon(
                LabGlyph.wifi,
                size: 18,
                color: joining ? LabColors.muted : LabColors.ink,
              ),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  joining ? l.cameraLinkConnecting : l.cameraLinkAction,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xs),
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dot != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: StatusDot(
                    color: dot,
                    halo: state == CameraLinkState.connected,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  message,
                  style: LabType.caption.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
        if (pendingFiles > 0 &&
            (state == CameraLinkState.searching ||
                state == CameraLinkState.lost)) ...[
          const SizedBox(height: Space.xxs),
          Text(l.cameraLinkAsleepHint, style: LabType.caption),
        ],
        if (state.mayBeSavedNetwork) ...[
          const SizedBox(height: Space.xxs),
          Text(l.cameraLinkSavedTip, style: LabType.caption),
        ],
      ],
    );
  }
}
