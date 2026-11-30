import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../onboarding/camera_catalog.dart';
import '../onboarding/camera_detection.dart';
import '../onboarding/setup_store.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_art.dart';
import '../ui/camera_status.dart';
import '../ui/lab_icons.dart';
import '../ui/camera_log_panel.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// The camera's own page, opened from the camera card: the camera large on
/// its orange disc, its name, where it stands in plain words, the three
/// facts a photographer checks and one action. Everything technical sits
/// in a collapsed "Technical details" section at the bottom.
class DeviceScreen extends StatefulWidget {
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
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  bool _technicalOpen = false;

  // Keeps "2 min ago" current between snapshots (none while sync is off).
  Timer? _clockTick;

  @override
  void initState() {
    super.initState();
    _clockTick = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clockTick?.cancel();
    super.dispose();
  }

  SyncSnapshot get _s => widget.snapshot;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (ctx, c) =>
              c.maxWidth >= Breakpoints.wide ? _wide(c) : _single(c),
        ),
      ),
    );
  }

  Widget _backButton() => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.xxs, 0, 0),
      child: Tooltip(
        message: context.l10n.close,
        child: InkResponse(
          onTap: () => Navigator.of(context).pop(),
          radius: 24,
          child: const SizedBox.square(
            dimension: 48,
            child: Center(child: LabIcon(LabGlyph.back, size: 22)),
          ),
        ),
      ),
    ),
  );

  /// Name, state, facts and the action: the column next to (or under) the
  /// camera.
  List<Widget> _story() => [
    _NameBlock(),
    const SizedBox(height: Space.lg),
    _StateLine(snapshot: _s, onWifiSettings: widget.bridge.openWifiSettings),
    const SizedBox(height: Space.lg),
    _Facts(snapshot: _s, thumbFor: widget.thumbFor),
    const SizedBox(height: Space.lg),
    if (!SetupScope.cameraOf(context).supported && _s.phase == CameraPhase.off)
      _NoWifiSync(onStartAnyway: widget.bridge.startService)
    else
      _PrimaryAction(
        snapshot: _s,
        onStart: widget.bridge.startService,
        onStop: widget.bridge.stopService,
        onSyncNow: widget.bridge.syncNow,
      ),
    if (!widget.batteryExempt) ...[
      const SizedBox(height: Space.md),
      _BatteryNotice(
        onAllow: () async {
          await widget.bridge.requestBatteryOptimizationExemption();
          widget.onBatteryRefresh();
        },
      ),
    ],
    const SizedBox(height: Space.xl),
    _TechnicalDetails(
      snapshot: _s,
      open: _technicalOpen,
      onToggle: () => setState(() => _technicalOpen = !_technicalOpen),
      onWifiSettings: widget.bridge.openWifiSettings,
      onClearLogs: widget.bridge.clearLogs,
    ),
    const SizedBox(height: Space.xl),
  ];

  /// Phone, and a centered column on portrait tablets.
  Widget _single(BoxConstraints c) {
    final width = math.min(c.maxWidth, 560.0);
    // On short phones the art gives way, so the action stays in view.
    final art = math.min(
      width * 0.86,
      MediaQuery.sizeOf(context).height * 0.34 * CameraArt.aspect,
    );
    return MaxWidth(
      maxWidth: 560,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _backButton(),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, Space.xs, 0, Space.lg),
            child: Center(
              child: CameraArt(
                width: art,
                asset: SetupScope.cameraOf(context).localAsset,
                prism: SetupScope.cameraOf(context).prism,
              ),
            ),
          ),
          Gutter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _story(),
            ),
          ),
        ],
      ),
    );
  }

  /// Unfolded screens: the camera fills the left half, the story scrolls
  /// on the right.
  Widget _wide(BoxConstraints c) {
    final column = math.min(420.0, c.maxWidth * 0.45);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            children: [
              _backButton(),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, left) => Center(
                    child: CameraArt(
                      width: math.min(left.maxWidth * 0.86, 600),
                      asset: SetupScope.cameraOf(context).localAsset,
                      prism: SetupScope.cameraOf(context).prism,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: column + Space.xl,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              0,
              Space.xxl,
              Space.xl,
              Space.lg,
            ),
            children: _story(),
          ),
        ),
      ],
    );
  }
}

/// "SONY / a6400 / ILCE-6400 · APS-C 24 MP · Wi-Fi 5 GHz": a strong name
/// with a short spec line, as on the moodboard's product card; under it,
/// what the app read from the camera (model, firmware, build) or that it
/// has not read it yet.
class _NameBlock extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final camera = SetupScope.cameraOf(context);
    final setup = SetupScope.maybeOf(context);
    final detected = setup?.detected;
    final warning = mismatchWarning(l, setup?.buildMismatch);
    final isDefault = camera.code == CameraCatalog.defaultModel.code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.cameraBrand.toUpperCase(),
          style: LabType.caption.copyWith(
            color: LabColors.inkSoft,
            fontWeight: FontWeight.w700,
            letterSpacing: 3,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          isDefault ? l.cameraModel : camera.shortName,
          style: LabType.product.copyWith(
            fontSize: 64,
            height: 1.0,
            letterSpacing: -2.6,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          isDefault ? l.cameraSpecLine : camera.code,
          style: LabType.body.copyWith(fontSize: 13),
        ),
        const SizedBox(height: Space.xxs),
        Text(
          detected == null ? l.detectedNone : detectedLine(l, detected),
          style: LabType.caption,
        ),
        if (warning != null) ...[
          const SizedBox(height: Space.xxs),
          Text(
            warning,
            style: LabType.caption.copyWith(color: LabColors.warning),
          ),
        ],
      ],
    );
  }
}

/// In place of "Start syncing" for a camera WiFiSync is not built for:
/// why no photo can come, a way to change the camera, and a quiet way to
/// sync anyway (a camera that does run WiFiSync is then detected and
/// replaces the choice).
class _NoWifiSync extends StatelessWidget {
  const _NoWifiSync({required this.onStartAnyway});

  final VoidCallback onStartAnyway;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final camera = SetupScope.cameraOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.deviceNoWifiSyncTitle(camera.code),
          style: LabType.heading.copyWith(fontSize: 18),
        ),
        const SizedBox(height: Space.xxs),
        Text(l.deviceNoWifiSyncBody, style: LabType.body),
        const SizedBox(height: Space.md),
        FilledButton(
          onPressed: () {
            final setup = SetupScope.read(context);
            Navigator.of(context).pop();
            setup?.replay(from: SetupStep.camera);
          },
          style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
          child: Text(l.changeCamera),
        ),
        Padding(
          padding: const EdgeInsets.only(top: Space.xxs),
          child: Center(
            child: TextButton(
              onPressed: onStartAnyway,
              child: Text(
                l.syncAnyway,
                style: LabType.label.copyWith(color: LabColors.inkSoft),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Where the camera stands, in one line; a hint while it is not found yet.
class _StateLine extends StatelessWidget {
  const _StateLine({required this.snapshot, required this.onWifiSettings});

  final SyncSnapshot snapshot;
  final VoidCallback onWifiSettings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phase = snapshot.phase;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CameraStatusDot(phase: phase, size: 9),
            const SizedBox(width: Space.xs),
            Flexible(
              child: Text(
                l.cameraState(snapshot),
                style: LabType.heading.copyWith(fontSize: 18),
              ),
            ),
          ],
        ),
        if (phase == CameraPhase.searching)
          Padding(
            padding: const EdgeInsets.only(left: 9 + Space.xs, top: Space.xxs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  snapshot.cameraMayBeAsleep
                      ? l.cameraLinkAsleepHint
                      : l.searchingHint,
                  style: LabType.caption,
                ),
                TextLink(l.wifiSettings, onTap: onWifiSettings),
              ],
            ),
          ),
        if (snapshot.trouble case final trouble?)
          Padding(
            padding: const EdgeInsets.only(left: 9 + Space.xs, top: Space.xxs),
            child: Text(
              l.troubleHint(trouble),
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ),
      ],
    );
  }
}

/// Photos waiting, last photo received, speed: label on the left, value on
/// the right, hairlines between, like the key specs of a product page.
class _Facts extends StatelessWidget {
  const _Facts({required this.snapshot, required this.thumbFor});

  final SyncSnapshot snapshot;
  final ThumbLookup thumbFor;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final newest = snapshot.recentFiles.isEmpty
        ? null
        : snapshot.recentFiles.first;
    final speed = snapshot.speedMbps > 0
        ? LabFormat.speed(context, snapshot.speedMbps)
        : '—';
    return Column(
      children: [
        const Divider(height: 1),
        // The camera's queue is only known while connected.
        _fact(
          l.factWaiting,
          snapshot.phase == CameraPhase.connected ||
                  snapshot.phase == CameraPhase.receiving
              ? l.photoCount(snapshot.queueLen)
              : '—',
        ),
        const Divider(height: 1),
        _fact(
          l.factLastPhoto,
          newest == null
              ? l.factNone
              : l.sinceLabel(context, newest.syncedAtMs),
          trailing: newest == null
              ? null
              : SizedBox.square(
                  dimension: 30,
                  child: PhotoThumb(
                    bytes: thumbFor(newest.dcfName),
                    borderRadius: Radii.xsAll,
                  ),
                ),
        ),
        const Divider(height: 1),
        _fact(l.factSpeed, speed),
        const Divider(height: 1),
      ],
    );
  }

  Widget _fact(String label, String value, {Widget? trailing}) {
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          Expanded(child: Text(label, style: LabType.body)),
          Text(
            value,
            style: LabType.label.copyWith(
              fontSize: 16,
              fontFeatures: LabType.tabular,
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: Space.sm), trailing],
        ],
      ),
    );
  }
}

/// One clear action, depending on where the camera stands:
/// - off: "Start syncing";
/// - looking for the camera, or blocked: "Try again now" (cuts the wait
///   before the next try), with a quiet "Stop syncing";
/// - connected or receiving: a calm "Up to date" or nothing, and the quiet
///   "Stop syncing" (a sync request would only wait for the camera).
class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.snapshot,
    required this.onStart,
    required this.onStop,
    required this.onSyncNow,
  });

  final SyncSnapshot snapshot;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final phase = snapshot.phase;
    const big = Size(0, 54);
    final stop = Center(
      child: TextButton(
        onPressed: onStop,
        child: Text(
          l.stopSyncing,
          style: LabType.label.copyWith(color: LabColors.inkSoft),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...switch (phase) {
        CameraPhase.off => [
          FilledButton(
            onPressed: onStart,
            style: FilledButton.styleFrom(minimumSize: big),
            child: Text(l.startSyncing),
          ),
        ],
        CameraPhase.searching || CameraPhase.failing => [
          FilledButton(
            onPressed: onSyncNow,
            style: FilledButton.styleFrom(minimumSize: big),
            child: Text(l.tryAgainNow),
          ),
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: stop,
          ),
        ],
        CameraPhase.connected || CameraPhase.receiving => [
          if (phase == CameraPhase.connected && snapshot.queueLen == 0)
            Text(
              l.syncUpToDate,
              textAlign: TextAlign.center,
              style: LabType.body,
            ),
          stop,
        ],
      },
        // What "Try again now" found, for a few seconds.
        _SyncNowResult(snapshot: snapshot),
      ],
    );
  }
}

/// The camera's answer to "Try again now" (or "Sync now"), shown briefly
/// under the buttons: "Nothing new on the camera." or "3 photos coming".
class _SyncNowResult extends StatefulWidget {
  const _SyncNowResult({required this.snapshot});

  final SyncSnapshot snapshot;

  @override
  State<_SyncNowResult> createState() => _SyncNowResultState();
}

class _SyncNowResultState extends State<_SyncNowResult> {
  late int _seen = widget.snapshot.syncNowAnswered;
  String? _text;
  Timer? _hide;

  @override
  void didUpdateWidget(_SyncNowResult old) {
    super.didUpdateWidget(old);
    final s = widget.snapshot;
    if (s.syncNowAnswered <= _seen) return;
    _seen = s.syncNowAnswered;
    final l = context.l10n;
    _text = s.syncNowComing == 0
        ? l.syncNowNothing
        : l.syncNowComing(s.syncNowComing);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _text = null);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      child: text == null
          ? const SizedBox(key: ValueKey('none'), width: double.infinity)
          : Padding(
              key: ValueKey(text),
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: LabType.caption.copyWith(color: LabColors.inkSoft),
              ),
            ),
    );
  }
}

class _BatteryNotice extends StatelessWidget {
  const _BatteryNotice({required this.onAllow});

  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.md,
        Space.xs,
        Space.xs,
        Space.xs,
      ),
      decoration: BoxDecoration(border: Border.all(color: LabColors.line)),
      child: Row(
        children: [
          Expanded(
            child: Text(context.l10n.batteryNotice, style: LabType.caption),
          ),
          TextButton(onPressed: onAllow, child: Text(context.l10n.allow)),
        ],
      ),
    );
  }
}

/// Channel, address, camera id, pipeline, last error and the transfer logs,
/// folded away by default.
class _TechnicalDetails extends StatelessWidget {
  const _TechnicalDetails({
    required this.snapshot,
    required this.open,
    required this.onToggle,
    required this.onWifiSettings,
    required this.onClearLogs,
  });

  final SyncSnapshot snapshot;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onWifiSettings;
  final VoidCallback onClearLogs;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = snapshot;
    final detected = SetupScope.maybeOf(context)?.detected;
    String or(String v) => v.isEmpty ? '—' : v;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.techDetails,
                      style: LabType.label.copyWith(color: LabColors.inkSoft),
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? 0.25 : -0.25,
                    duration: Motion.of(context, Motion.fast),
                    child: const LabIcon(
                      LabGlyph.back,
                      size: 16,
                      color: LabColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        EasedSize(
          child: !open
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _kv(l.kvNetwork, s.ssid),
                    _kv(l.kvChannel, s.chanspec),
                    _kv(l.kvAddress, '${s.host}:${s.port}'),
                    _kv(l.kvCameraId, s.cameraId.isEmpty ? '—' : s.cameraId),
                    _kv(l.kvModel, or(detected?.modelCode ?? '')),
                    _kv(l.kvFirmware, or(detected?.firmware ?? '')),
                    _kv(l.kvBuild, or(detected?.build ?? '')),
                    _kv(l.kvPackage, or(detected?.target ?? '')),
                    _kv(
                      l.kvCardFolder,
                      s.allFolders ? l.cardFolderAll : or(s.cardFolder),
                    ),
                    _kv(l.kvPower, l.powerState(s.powerState)),
                    _kv(l.kvPipeline, s.hookName),
                    if (s.lastError.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: Space.xs),
                        child: Text(
                          l.lastError(s.lastError),
                          style: LabType.code.copyWith(
                            fontSize: 11,
                            color: LabColors.danger,
                          ),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextLink(l.wifiSettings, onTap: onWifiSettings),
                    ),
                    const SizedBox(height: Space.lg),
                    Row(
                      children: [
                        Expanded(child: DividerLabel(l.transferLogs)),
                        const SizedBox(width: Space.xs),
                        TextLink(l.clear, onTap: onClearLogs),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    if (s.logs.isEmpty)
                      Text(l.noLogs, style: LabType.caption)
                    else
                      for (final line in s.logs)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1.5),
                          child: Text(line, style: LabType.log),
                        ),
                    const SizedBox(height: Space.lg),
                    const CameraLogPanel(),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(k, style: LabType.caption)),
          Expanded(
            child: Text(
              v,
              style: LabType.code.copyWith(
                fontSize: 11.5,
                color: LabColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
