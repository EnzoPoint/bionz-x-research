import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../services/camera_wifi.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_wifi_join.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'camera_catalog.dart';
import 'camera_detection.dart';
import 'camera_identity.dart';
import 'onboarding_steps.dart';
import 'onboarding_widgets.dart';
import 'permission_bridge.dart';
import 'setup_store.dart';

/// Shows the first-run setup until it is done (or while Settings replays
/// it), then [child]. The app is built fresh after the setup, so it reads
/// what the setup saved.
///
/// It also reads the camera behind every sync, setup or not: WiFiSync's
/// camera_id names its package, so the model, firmware and build (see
/// [CameraIdentities.fromWifi]); a body other than the chosen one becomes
/// the chosen camera.
class SetupGate extends StatefulWidget {
  const SetupGate({
    super.key,
    required this.bridge,
    required this.permissions,
    required this.child,
  });

  final SyncBridge bridge;
  final PermissionBridge permissions;
  final Widget child;

  @override
  State<SetupGate> createState() => _SetupGateState();
}

class _SetupGateState extends State<SetupGate> {
  StreamSubscription<SyncSnapshot>? _events;

  /// What /status said of the camera last in this run: each new answer is
  /// noted once.
  String _seen = '';

  @override
  void initState() {
    super.initState();
    _events = widget.bridge.events.listen(_onSnapshot);
    widget.bridge.getSnapshot().then((s) {
      if (mounted) _onSnapshot(s);
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  void _onSnapshot(SyncSnapshot snap) {
    if (snap.cameraId.isEmpty) return;
    final seen = [
      snap.cameraId,
      snap.wifiSyncModel,
      snap.wifiSyncFirmware,
      snap.wifiSyncBuild,
      snap.wifiSyncTarget,
    ].join('|');
    if (seen == _seen) return;
    _seen = seen;
    noteCameraReading(
      context,
      CameraIdentities.fromWifi(
        snap.cameraId,
        model: snap.wifiSyncModel,
        firmware: snap.wifiSyncFirmware,
        build: snap.wifiSyncBuild,
        target: snap.wifiSyncTarget,
        seenAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final setup = SetupScope.of(context);
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      child: setup.showSetup
          ? OnboardingFlow(
              key: const ValueKey('setup'),
              bridge: widget.bridge,
              permissions: widget.permissions,
              startAt: setup.replaying ? setup.replayFrom : null,
            )
          : KeyedSubtree(key: const ValueKey('app'), child: widget.child),
    );
  }
}

/// The first-run setup: welcome, language, camera, WiFiSync install,
/// camera Wi-Fi, permissions, film look, summary. Every step can be left
/// as it is; nothing needs an account or the internet. A camera WiFiSync
/// is not built for gets "what works" in place of the install, and no
/// camera Wi-Fi or sync permissions (see [SetupStep.stepsFor]).
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({
    super.key,
    required this.bridge,
    required this.permissions,
    this.startAt,
  });

  final SyncBridge bridge;
  final PermissionBridge permissions;

  /// The step to open on ("Change camera": the camera step); the first
  /// one when null.
  final SetupStep? startAt;

  /// The bottom bar's main button (Continue, Start syncing...).
  static const primaryKey = ValueKey('setup-primary');

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow>
    with WidgetsBindingObserver {
  late SetupStep _current = widget.startAt ?? SetupStep.welcome;
  bool _forward = true;
  bool _busy = false;

  SyncConfig _config = const SyncConfig();
  final _ssid = TextEditingController(text: const SyncConfig().ssid);
  final _psk = TextEditingController(text: const SyncConfig().psk);
  bool _showPassword = false;

  LookCatalog? _catalog;
  PermissionSnapshot? _perms;
  bool? _battery;
  List<Uint8List> _photos = const [];

  /// "Set up later" on the Wi-Fi step; Continue there clears it.
  bool _wifiLater = false;

  // Where the camera Wi-Fi request stands (Wi-Fi step), from the snapshots.
  CameraLinkState _link = CameraLinkState.idle;
  String _linkDetail = '';
  StreamSubscription<SyncSnapshot>? _events;

  /// The steps for the chosen camera.
  List<SetupStep> get _steps =>
      SetupStep.stepsFor(SetupScope.of(context).camera);

  /// Where [_current] stands in [_steps]. A step the camera no longer
  /// shows (the camera changed under it) stands where the next shown one
  /// does.
  int get _step {
    final steps = _steps;
    for (final s in SetupStep.values.skip(_current.index)) {
      final i = steps.indexOf(s);
      if (i >= 0) return i;
    }
    return steps.length - 1;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final c in [_ssid, _psk]) {
      c.addListener(_onTyped);
    }
    _load();
    _events = widget.bridge.events.listen((snap) {
      final link = CameraLinkState.parse(snap.cameraLink);
      if (!mounted || (link == _link && snap.cameraLinkDetail == _linkDetail)) {
        return;
      }
      setState(() {
        _link = link;
        _linkDetail = snap.cameraLinkDetail;
      });
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _ssid.dispose();
    _psk.dispose();
    super.dispose();
  }

  void _onTyped() {
    if (mounted) setState(() {});
  }

  /// Back from Android's dialogs or settings: read the states again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _load() async {
    final b = widget.bridge;
    final results = await Future.wait<Object>([
      b.getConfig(),
      b.getLookCatalog(),
      widget.permissions.check(),
      b.isIgnoringBatteryOptimizations(),
    ]);
    if (!mounted) return;
    setState(() {
      _config = results[0] as SyncConfig;
      _ssid.text = _config.ssid;
      _psk.text = _config.psk;
      _catalog = results[1] as LookCatalog;
      _perms = results[2] as PermissionSnapshot;
      _battery = results[3] as bool;
    });
    _loadPhotos();
  }

  /// The user's own latest photos for the welcome prints, when the app has
  /// some (the setup opened again from Settings).
  Future<void> _loadPhotos() async {
    final files = await widget.bridge.getRecentFiles(limit: 3) ?? const [];
    final thumbs = await Future.wait(
      files.take(3).map((f) => widget.bridge.loadPhotoThumbnail(f.dcfName)),
    );
    if (!mounted) return;
    setState(() => _photos = thumbs.nonNulls.toList(growable: false));
  }

  Future<void> _refreshPermissions() async {
    final perms = await widget.permissions.check();
    final battery = await widget.bridge.isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() {
      _perms = perms;
      _battery = battery;
    });
  }

  void _go(SetupStep step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = step.index >= _current.index;
      _current = step;
    });
  }

  /// The step [offset] places after (or before) the current one.
  void _move(int offset) {
    final steps = _steps;
    _go(steps[(_step + offset).clamp(0, steps.length - 1)]);
  }

  Future<void> _next() async {
    if (_current == SetupStep.wifi) {
      _wifiLater = false;
      await _saveWifi();
    }
    if (!mounted) return;
    _move(1);
  }

  void _back() {
    if (_step > 0) _move(-1);
  }

  bool get _wifiDirty => _ssid.text != _config.ssid || _psk.text != _config.psk;

  /// Same rules as Settings > Camera connection (SyncConfig.withTypedFields).
  Future<void> _saveWifi() async {
    if (!_wifiDirty) return;
    setState(() => _busy = true);
    final saved = await widget.bridge.saveConfig(
      _config.withTypedFields(ssid: _ssid.text, psk: _psk.text),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _config = saved;
      _ssid.text = saved.ssid;
      _psk.text = saved.psk;
    });
  }

  /// Saved at once, like the switch in Settings; typed fields stay typed.
  Future<void> _setAutoSuggest(bool value) async {
    final updated = _config.copyWith(autoSuggestWifi: value);
    setState(() => _config = updated);
    final saved = await widget.bridge.saveConfig(updated);
    if (mounted) setState(() => _config = saved);
  }

  /// Same as Settings: typed fields are saved first, so Android is asked
  /// for what the fields show.
  Future<void> _joinCameraWifi(CameraWifiJoining joiner) async {
    await _saveWifi();
    if (!mounted) return;
    await joiner.joinCameraWifi();
  }

  /// "Set up later": nothing typed is saved and nothing is joined; the
  /// camera is usually off during the setup. On a first run the automatic
  /// join (on by default, never chosen) is turned off, so the app does not
  /// ask Android for the camera behind the user's back; a replayed setup
  /// leaves the saved settings as they were.
  Future<void> _setUpWifiLater(SetupController setup) async {
    _ssid.text = _config.ssid;
    _psk.text = _config.psk;
    setState(() => _wifiLater = true);
    if (!setup.replaying && _config.autoSuggestWifi) {
      await _setAutoSuggest(false);
    }
    if (mounted) _move(1);
  }

  void _useDefaults() {
    const defaults = SyncConfig();
    _ssid.text = defaults.ssid;
    _psk.text = defaults.psk;
  }

  Future<void> _request(AppPermission p) async {
    final perms = await widget.permissions.request(p);
    if (mounted) setState(() => _perms = perms);
  }

  Future<void> _openSettings(AppPermission p) =>
      widget.permissions.openSettings(p);

  Future<void> _allowBattery() async {
    await widget.bridge.requestBatteryOptimizationExemption();
    await _refreshPermissions();
  }

  Future<void> _selectLook(String? id) async {
    final catalog = await widget.bridge.setAutoApplyPreset(id);
    if (mounted) setState(() => _catalog = catalog);
  }

  Future<void> _openGuide() async {
    final opened = await widget.permissions.openUrl(
      CameraCatalog.installGuideUrl,
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.obInstallGuideFailed(
            CameraCatalog.installGuideUrl.replaceFirst('https://', ''),
          ),
        ),
      ),
    );
  }

  /// Ends the setup and opens the app, starting the sync the same way the
  /// Home camera card does when asked to. A camera without WiFiSync has no
  /// camera Wi-Fi to connect later: Home does not ask for it.
  Future<void> _finish({required bool start}) async {
    final setup = SetupScope.of(context);
    if (start) {
      setState(() => _busy = true);
      await widget.bridge.startService();
    }
    setup.finish(wifiLater: _wifiLater && setup.camera.supported);
  }

  bool get _permissionsOk =>
      (_perms?.notifications.ok ?? true) &&
      (_perms?.nearbyWifi.ok ?? true) &&
      (_battery ?? true);

  int get _grantedCount => [
    _perms?.notifications.ok ?? false,
    _perms?.nearbyWifi.ok ?? false,
    _battery ?? false,
  ].where((ok) => ok).length;

  @override
  Widget build(BuildContext context) {
    final setup = SetupScope.of(context);
    return PopScope(
      canPop: _step == 0 && !setup.replaying,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_step > 0) {
          _back();
        } else {
          setup.close();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _topBar(setup),
              Expanded(child: _animatedStep(setup)),
              _bottomBar(setup),
            ],
          ),
        ),
      ),
    );
  }

  /// Wide windows: the bars line up with the step's side padding.
  bool get _wide => MediaQuery.sizeOf(context).width >= Breakpoints.wide;

  Widget _topBar(SetupController setup) {
    final l = context.l10n;
    final side = _wide ? Space.md : Space.xxs;
    return MaxWidth(
      maxWidth: 1100,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, Space.xxs, side, 0),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              _step > 0
                  ? _BarIcon(
                      glyph: LabGlyph.back,
                      tooltip: l.obBack,
                      onPressed: _back,
                    )
                  : const SizedBox(width: 48),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  child: SetupProgress(step: _step, total: _steps.length),
                ),
              ),
              setup.replaying
                  ? _BarIcon(
                      glyph: LabGlyph.close,
                      tooltip: l.obClose,
                      onPressed: setup.close,
                    )
                  : const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }

  Widget _animatedStep(SetupController setup) {
    final dx = _forward ? 0.04 : -0.04;
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(dx, 0),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      // Each step fills the space between the bars (top-aligned), instead
      // of the default centred stack.
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: KeyedSubtree(key: ValueKey(_current), child: _stepContent(setup)),
    );
  }

  Widget _stepContent(SetupController setup) {
    final l = context.l10n;
    final eyebrow = l.obStepOf(_step + 1, _steps.length);
    final camera = setup.camera;
    switch (_current) {
      case SetupStep.welcome:
        return WelcomeStep(camera: camera, photos: _photos);
      case SetupStep.language:
        return LanguageStep(eyebrow: eyebrow);
      case SetupStep.camera:
        return CameraStep(
          eyebrow: eyebrow,
          selected: camera,
          detected: setup.detected,
          onSelect: (m) => setup.selectCamera(m.id),
        );
      case SetupStep.install:
        return camera.supported
            ? InstallStep(
                eyebrow: eyebrow,
                camera: camera,
                detected: setup.detected,
                mismatch: setup.buildMismatch,
                onOpenGuide: _openGuide,
              )
            : CompatibilityStep(eyebrow: eyebrow, camera: camera);
      case SetupStep.wifi:
        const defaults = SyncConfig();
        return WifiStep(
          eyebrow: eyebrow,
          camera: camera,
          ssid: _ssid,
          psk: _psk,
          showPassword: _showPassword,
          onTogglePassword: () =>
              setState(() => _showPassword = !_showPassword),
          autoSuggest: _config.autoSuggestWifi,
          onAutoSuggest: _setAutoSuggest,
          onUseDefaults: _useDefaults,
          usingDefaults:
              _ssid.text == defaults.ssid && _psk.text == defaults.psk,
          join: switch (widget.bridge) {
            final CameraWifiJoining joiner => CameraWifiJoinPanel(
              state: _link,
              detail: _linkDetail,
              ssid: _config.ssid,
              onJoin: () => _joinCameraWifi(joiner),
            ),
            _ => null,
          },
        );
      case SetupStep.permissions:
        return PermissionsStep(
          eyebrow: eyebrow,
          perms: _perms,
          batteryExempt: _battery,
          onRequest: _request,
          onOpenSettings: _openSettings,
          onAllowBattery: _allowBattery,
        );
      case SetupStep.look:
        return LookStep(
          eyebrow: eyebrow,
          catalog: _catalog,
          onSelect: _selectLook,
        );
      case SetupStep.done:
        return DoneStep(
          eyebrow: eyebrow,
          camera: camera,
          wifiLater: _wifiLater,
          items: _summary(camera),
          onChange: _go,
        );
    }
  }

  List<SummaryItem> _summary(CameraModel camera) {
    final l = context.l10n;
    final code = AppLanguage.of(context).code;
    final language = code == null
        ? '${l.languageSystem} (${phoneLanguageName()})'
        : lookupAppLocalizations(Locale(code)).languageName;
    final look = _catalog?.findPreset(_catalog?.autoApplyPresetId);
    return [
      SummaryItem(l.obSumLanguage, language, SetupStep.language),
      SummaryItem(
        l.obSumCamera,
        camera.supported ? camera.code : '${camera.code} · ${l.obGroupNotYet}',
        SetupStep.camera,
        warn: !camera.supported,
      ),
      // Camera Wi-Fi and permissions only serve WiFiSync.
      if (camera.supported) ...[
        _wifiLater
            ? SummaryItem(
                l.obSumWifi,
                l.obSumWifiLater,
                SetupStep.wifi,
                warn: true,
                link: l.obSetUpNow,
              )
            : SummaryItem(l.obSumWifi, _config.ssid, SetupStep.wifi),
        SummaryItem(
          l.obSumPermissions,
          l.obSumPermsCount(_grantedCount, 3),
          SetupStep.permissions,
          warn: !_permissionsOk,
        ),
      ],
      SummaryItem(l.obSumLook, look?.name ?? l.autoApplyOff, SetupStep.look),
    ];
  }

  Widget _bottomBar(SetupController setup) {
    final l = context.l10n;
    final camera = setup.camera;
    Widget? secondary;
    String label;
    VoidCallback action = _next;
    switch (_current) {
      case SetupStep.welcome:
        label = l.obWelcomeStart;
        if (!setup.replaying) {
          secondary = TextButton(
            onPressed: _busy
                ? null
                : () {
                    // Nothing set up, Wi-Fi included: Home will offer it.
                    _wifiLater = true;
                    _finish(start: false);
                  },
            child: Text(
              l.obSkipSetup,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }
      case SetupStep.wifi:
        label = l.obContinue;
        secondary = TextButton(
          onPressed: _busy ? null : () => _setUpWifiLater(setup),
          child: Text(
            l.obWifiLater,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      case SetupStep.permissions:
        label = _permissionsOk ? l.obContinue : l.obPermSkipNow;
      case SetupStep.done:
        // Nothing to sync with yet: no camera Wi-Fi, or WiFiSync does not
        // run on this camera.
        if (camera.supported && !_wifiLater) {
          label = l.obStartSyncing;
          action = () => _finish(start: true);
          secondary = TextButton(
            onPressed: _busy ? null : () => _finish(start: false),
            child: Text(
              l.obLater,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        } else {
          label = l.obOpenApp;
          action = () => _finish(start: false);
        }
      default:
        label = l.obContinue;
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        border: Border(top: BorderSide(color: LabColors.line)),
      ),
      child: MaxWidth(
        maxWidth: 1100,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: _wide ? Space.xl : Space.gutter,
            vertical: Space.sm,
          ),
          // Long labels (French) shrink before they can overflow: the main
          // button may take three quarters of the row.
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child:
                    secondary ??
                    Text(
                      '${_step + 1} / ${_steps.length}',
                      style: LabType.code.copyWith(color: LabColors.muted),
                    ),
              ),
              const SizedBox(width: Space.sm),
              Flexible(
                flex: 3,
                child: FilledButton(
                  key: OnboardingFlow.primaryKey,
                  onPressed: _busy ? null : action,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plain icon button without a ring, as in the device page's top bar.
class _BarIcon extends StatelessWidget {
  const _BarIcon({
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
