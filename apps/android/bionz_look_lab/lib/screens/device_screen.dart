import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_art.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Live sync details and logs, laid out as the camera's product page.
/// Same data and actions as the former details sheet.
class DeviceScreen extends StatelessWidget {
  const DeviceScreen({
    super.key,
    required this.bridge,
    required this.snapshot,
    required this.batteryExempt,
    required this.onBatteryRefresh,
    required this.thumbFor,
  });

  final SyncBridge bridge;
  final SyncSnapshot snapshot;
  final bool batteryExempt;
  final VoidCallback onBatteryRefresh;
  final ThumbLookup thumbFor;

  @override
  Widget build(BuildContext context) {
    final running = snapshot.serviceRunning;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.gutter,
                Space.xs,
                Space.gutter,
                0,
              ),
              child: Row(
                children: [
                  RoundIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Expanded(
                    child: Text(
                      'Live Sync Details & Logs',
                      textAlign: TextAlign.center,
                      style: LabType.label,
                    ),
                  ),
                  RoundIconButton(
                    icon: Icons.wifi_rounded,
                    tooltip: 'Wi-Fi settings',
                    onPressed: bridge.openWifiSettings,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  const SizedBox(height: Space.md),
                  const Center(child: CameraArt(width: 280)),
                  const SizedBox(height: Space.lg),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.gutter,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _InfoTile(
                            value: snapshot.chanspec,
                            label: '5 GHz band',
                          ),
                        ),
                        const SizedBox(width: Space.xs),
                        Expanded(
                          child: _InfoTile(
                            value: snapshot.speedMbps.toStringAsFixed(2),
                            label: 'MB/s',
                          ),
                        ),
                        const SizedBox(width: Space.xs),
                        Expanded(
                          child: _InfoTile(
                            value: '${snapshot.queueLen}',
                            label: 'pending',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  _Sheet(
                    snapshot: snapshot,
                    batteryExempt: batteryExempt,
                    thumbFor: thumbFor,
                    onAllowBattery: () async {
                      await bridge.requestBatteryOptimizationExemption();
                      onBatteryRefresh();
                    },
                    onClearLogs: bridge.clearLogs,
                  ),
                ],
              ),
            ),
            _ActionBar(
              running: running,
              onStart: bridge.startService,
              onStop: bridge.stopService,
              onSyncNow: bridge.syncNow,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      decoration: const BoxDecoration(
        color: LabColors.surface,
        borderRadius: Radii.mdAll,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: LabType.heading.copyWith(fontFeatures: LabType.tabular),
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: LabType.caption),
        ],
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.snapshot,
    required this.batteryExempt,
    required this.thumbFor,
    required this.onAllowBattery,
    required this.onClearLogs,
  });

  final SyncSnapshot snapshot;
  final bool batteryExempt;
  final ThumbLookup thumbFor;
  final VoidCallback onAllowBattery;
  final VoidCallback onClearLogs;

  @override
  Widget build(BuildContext context) {
    final isConnected = snapshot.connectionState == 'Connected';
    final recent = snapshot.recentFiles.take(4).toList(growable: false);
    return Container(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg)),
      ),
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.lg,
        Space.gutter,
        Space.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ILCE-6400', style: LabType.title),
                    const SizedBox(height: Space.xxs),
                    Row(
                      children: [
                        StatusDot(
                          color: isConnected
                              ? LabColors.live
                              : (snapshot.serviceRunning
                                    ? LabColors.warning
                                    : LabColors.muted),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            snapshot.connectionState,
                            style: LabType.label.copyWith(
                              fontSize: 13,
                              color: LabColors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    snapshot.ssid,
                    style: LabType.label.copyWith(fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${snapshot.host}:${snapshot.port}',
                    style: LabType.caption.copyWith(
                      fontFeatures: LabType.tabular,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          const Divider(),
          _kv(
            'Camera',
            snapshot.cameraId.isEmpty
                ? 'Waiting for camera...'
                : '${snapshot.cameraId} (${snapshot.powerState})',
          ),
          const Divider(),
          _kv('Pipeline', snapshot.hookName),
          if (snapshot.lastError.isNotEmpty) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: Text(
                'Last error: ${snapshot.lastError}',
                style: LabType.caption.copyWith(color: LabColors.danger),
              ),
            ),
          ],
          if (!batteryExempt) ...[
            const SizedBox(height: Space.sm),
            Container(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.xs,
                Space.xs,
                Space.xs,
              ),
              decoration: BoxDecoration(
                border: Border.all(color: LabColors.line),
                borderRadius: Radii.mdAll,
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Allow Unrestricted battery usage for locked-screen transfers.',
                      style: LabType.caption,
                    ),
                  ),
                  TextButton(
                    onPressed: onAllowBattery,
                    child: const Text('Allow'),
                  ),
                ],
              ),
            ),
          ],
          if (recent.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            const Eyebrow('Recent photos'),
            const SizedBox(height: Space.xs),
            Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: Space.xxs),
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: i < recent.length
                          ? PhotoThumb(
                              bytes: thumbFor(recent[i].dcfName),
                              borderRadius: Radii.smAll,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: Space.lg),
          Row(
            children: [
              const Expanded(child: Eyebrow('Transfer Logs')),
              TextLink('Clear', onTap: onClearLogs),
            ],
          ),
          const SizedBox(height: Space.xs),
          if (snapshot.logs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.md),
              child: Text('No transfer logs yet.', style: LabType.caption),
            )
          else
            for (final line in snapshot.logs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(line, style: LabType.log),
              ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        children: [
          SizedBox(width: 84, child: Text(k, style: LabType.caption)),
          Expanded(
            child: Text(
              v,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LabType.caption.copyWith(
                color: LabColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom bar: the main action in flat orange, the other one outlined.
/// Stopped: Start (main) and Sync Now. Running: Sync Now (main) and Stop.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.running,
    required this.onStart,
    required this.onStop,
    required this.onSyncNow,
  });

  final bool running;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final secondary = running
        ? OutlinedButton(
            onPressed: onStop,
            child: const Text('Stop Background Sync'),
          )
        : OutlinedButton(onPressed: onSyncNow, child: const Text('Sync Now'));
    final primary = running
        ? FilledButton(onPressed: onSyncNow, child: const Text('Sync Now'))
        : FilledButton(
            onPressed: onStart,
            child: const Text('Start Background Sync'),
          );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        border: Border(top: BorderSide(color: LabColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.gutter,
            Space.sm,
          ),
          child: Row(
            children: [
              Expanded(flex: running ? 3 : 2, child: secondary),
              const SizedBox(width: Space.xs),
              Expanded(flex: running ? 2 : 3, child: primary),
            ],
          ),
        ),
      ),
    );
  }
}
