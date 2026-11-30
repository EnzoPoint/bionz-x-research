import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../ui/lab_icons.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'setup_store.dart';

/// Home, after the camera Wi-Fi was left for later in the setup: one calm
/// line, "Connect your camera", that opens Settings > Camera connection.
/// Gone for good once the phone has reached the camera.
class ConnectCameraHint extends StatelessWidget {
  const ConnectCameraHint({
    super.key,
    required this.snapshot,
    required this.onTap,
  });

  final SyncSnapshot snapshot;
  final VoidCallback? onTap;

  bool get _connected =>
      snapshot.connectionState == 'Connected' ||
      snapshot.cameraLink == 'connected';

  @override
  Widget build(BuildContext context) {
    final setup = SetupScope.maybeOf(context);
    final open = onTap;
    if (setup == null || !setup.wifiPending || open == null) {
      return const SizedBox.shrink();
    }
    if (_connected) {
      // Saved after this frame; the controller ignores a second call.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => setup.connectionSucceeded(),
      );
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Semantics(
        button: true,
        child: GestureDetector(
          onTap: open,
          behavior: HitTestBehavior.opaque,
          child: Pressable(
            child: Container(
              color: LabColors.surface,
              padding: const EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: Space.sm,
              ),
              child: Row(
                children: [
                  const LabIcon(LabGlyph.wifi, size: 18),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      context.l10n.connectCameraHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LabType.label,
                    ),
                  ),
                  const LabIcon(
                    LabGlyph.arrowUpRight,
                    size: 16,
                    color: LabColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
