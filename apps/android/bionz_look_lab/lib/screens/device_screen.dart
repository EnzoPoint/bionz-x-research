import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../onboarding/setup_store.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_art.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Live sync details and logs, laid out as the camera's product page (the
/// mockup's second screen). Same data and actions as the former sheet.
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
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (ctx, c) =>
              c.maxWidth >= Breakpoints.wide ? _wide(ctx) : _single(ctx, c),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.xxs, Space.xs, 0),
      child: Row(
        children: [
          _PlainIconButton(
            glyph: LabGlyph.back,
            tooltip: context.l10n.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Text(
              context.l10n.deviceTitle,
              textAlign: TextAlign.center,
              style: LabType.caption.copyWith(
                color: LabColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _PlainIconButton(
            glyph: LabGlyph.wifi,
            tooltip: context.l10n.wifiSettings,
            onPressed: bridge.openWifiSettings,
          ),
        ],
      ),
    );
  }

  Widget _stage(BuildContext context, double maxWidth) {
    final camera = SetupScope.cameraOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, Space.md, 0, Space.lg),
      child: Center(
        child: CameraArt(
          width: math.min(maxWidth * 0.8, 360),
          asset: camera.localAsset,
          prism: camera.prism,
        ),
      ),
    );
  }

  Widget _tiles(BuildContext context) => Row(
    children: [
      Expanded(
        child: _InfoTile(
          top: const LabIcon(LabGlyph.wifi, size: 24),
          value: snapshot.chanspec,
          label: context.l10n.tileBand,
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: _InfoTile(
          top: Text(
            LabFormat.decimal(context, snapshot.speedMbps, digits: 2),
            style: LabType.tileFigure,
          ),
          label: context.l10n.unitMbps,
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: _InfoTile(
          top: Text('${snapshot.queueLen}', style: LabType.tileFigure),
          label: context.l10n.tilePending,
        ),
      ),
    ],
  );

  _Details get _details => _Details(
    snapshot: snapshot,
    batteryExempt: batteryExempt,
    thumbFor: thumbFor,
    onAllowBattery: () async {
      await bridge.requestBatteryOptimizationExemption();
      onBatteryRefresh();
    },
    onClearLogs: bridge.clearLogs,
  );

  _ActionBar get _actions => _ActionBar(
    running: snapshot.serviceRunning,
    queueLen: snapshot.queueLen,
    onStart: bridge.startService,
    onStop: bridge.stopService,
    onSyncNow: bridge.syncNow,
  );

  /// Phone, and a centered 600 dp column on portrait tablets.
  Widget _single(BuildContext context, BoxConstraints c) {
    final width = math.min(c.maxWidth, 600.0);
    return MaxWidth(
      maxWidth: 600,
      child: Column(
        children: [
          _topBar(context),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _stage(context, width),
                Gutter(child: _tiles(context)),
                const SizedBox(height: Space.md),
                const _SheetTop(),
                ColoredBox(color: LabColors.surface, child: _details),
              ],
            ),
          ),
          ColoredBox(color: LabColors.surface, child: _actions),
        ],
      ),
    );
  }

  /// Wide screens: the camera and its tiles on the left, the sheet on the
  /// right running to the bottom.
  Widget _wide(BuildContext context) {
    return Column(
      children: [
        _topBar(context),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [_stage(context, 460), _tiles(context)],
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: 440,
                margin: const EdgeInsets.only(top: Space.xs, right: Space.lg),
                decoration: const BoxDecoration(
                  color: LabColors.surface,
                  borderRadius: Radii.lgTop,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(
                          top: Space.lg - Space.xs,
                        ),
                        child: _details,
                      ),
                    ),
                    _actions,
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Plain icon button without a ring, as in the mockup's top bar.
class _PlainIconButton extends StatelessWidget {
  const _PlainIconButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
  });

  final LabGlyph glyph;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Center(child: LabIcon(glyph, size: 22)),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.top, this.value = '', required this.label});

  final Widget top;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 96,
      color: LabColors.surface,
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 30, child: Center(child: top)),
          const SizedBox(height: 6),
          if (value.isNotEmpty)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: LabType.code.copyWith(
                  color: LabColors.ink,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: LabType.caption.copyWith(fontSize: 11.5, height: 1.25),
          ),
        ],
      ),
    );
  }
}

/// The rounded top edge of the white sheet (phone layout).
class _SheetTop extends StatelessWidget {
  const _SheetTop();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: Space.lg,
      decoration: const BoxDecoration(
        color: LabColors.surface,
        borderRadius: Radii.lgTop,
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        0,
        Space.gutter,
        Space.lg,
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
                    Text(
                      SetupScope.cameraOf(context).code,
                      style: LabType.product.copyWith(fontSize: 34),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        StatusDot(
                          color: isConnected
                              ? LabColors.live
                              : (snapshot.serviceRunning
                                    ? LabColors.warning
                                    : LabColors.tick),
                          halo: isConnected,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            context.l10n.connectionState(
                              snapshot.connectionState,
                            ),
                            style: LabType.label.copyWith(
                              fontSize: 15,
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
              Padding(
                padding: const EdgeInsets.only(top: Space.xxs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(snapshot.ssid, style: LabType.label),
                    const SizedBox(height: 3),
                    Text(
                      '${snapshot.host}:${snapshot.port}',
                      style: LabType.code.copyWith(
                        fontSize: 11,
                        color: LabColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: i < recent.length
                          ? PhotoThumb(bytes: thumbFor(recent[i].dcfName))
                          : const ColoredBox(color: LabColors.sunken),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: Space.sm),
          _kv(
            context.l10n.kvCamera,
            snapshot.cameraId.isEmpty
                ? context.l10n.cameraWaiting
                : '${snapshot.cameraId} (${context.l10n.powerState(snapshot.powerState)})',
          ),
          const Divider(),
          _kv(context.l10n.kvPipeline, snapshot.hookName),
          if (snapshot.lastError.isNotEmpty) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: Text(
                context.l10n.lastError(snapshot.lastError),
                style: LabType.caption.copyWith(color: LabColors.danger),
              ),
            ),
          ],
          if (!batteryExempt) ...[
            const SizedBox(height: Space.xs),
            Container(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.xs,
                Space.xs,
                Space.xs,
              ),
              decoration: BoxDecoration(
                border: Border.all(color: LabColors.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.batteryNotice,
                      style: LabType.caption,
                    ),
                  ),
                  TextButton(
                    onPressed: onAllowBattery,
                    child: Text(context.l10n.allow),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Space.lg),
          Row(
            children: [
              Expanded(child: DividerLabel(context.l10n.transferLogs)),
              const SizedBox(width: Space.xs),
              TextLink(context.l10n.clear, onTap: onClearLogs),
            ],
          ),
          const SizedBox(height: Space.xs),
          if (snapshot.logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Text(context.l10n.noLogs, style: LabType.caption),
            )
          else
            for (final line in snapshot.logs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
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
              style: LabType.code.copyWith(
                color: LabColors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The mockup's "buy" bar: what is waiting on the left, the main action as
/// a flat orange rectangle on the right. Stopped: Start Background Sync,
/// with Sync Now beside it. Running: Sync Now, with Stop beside it.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.running,
    required this.queueLen,
    required this.onStart,
    required this.onStop,
    required this.onSyncNow,
  });

  final bool running;
  final int queueLen;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.l10n.photoCount(queueLen),
                    style: LabType.label.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      fontFeatures: LabType.tabular,
                    ),
                  ),
                  Text(context.l10n.pendingLabel, style: LabType.caption),
                ],
              ),
            ),
            Tooltip(
              message: running
                  ? context.l10n.stopBackgroundSync
                  : context.l10n.syncNow,
              child: OutlinedButton(
                onPressed: running ? onStop : onSyncNow,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
                child: LabIcon(
                  running ? LabGlyph.stop : LabGlyph.sync,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: Space.xs),
            FilledButton(
              onPressed: running ? onSyncNow : onStart,
              child: Text(
                running
                    ? context.l10n.syncNow
                    : context.l10n.startBackgroundSync,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
