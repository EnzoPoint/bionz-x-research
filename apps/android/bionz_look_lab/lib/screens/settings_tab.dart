import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../onboarding/camera_detection.dart';
import '../onboarding/camera_identity.dart';
import '../onboarding/onboarding_widgets.dart' show ReplaySetupRow;
import '../services/camera_wifi.dart';
import '../services/connection_test.dart';
import '../services/storage_bridge.dart';
import '../services/usb_scan_bridge.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_status.dart';
import '../ui/camera_wifi_join.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'mods_lab_screen.dart';
import 'storage_section.dart';

/// Settings, written for a photographer rather than a network engineer.
/// Same settings and the same save calls as before.
class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.bridge,
    required this.config,
    required this.batteryExempt,
    required this.snapshot,
    required this.onConfigSaved,
    required this.onBatteryRefresh,
    required this.history,
    required this.currentCameraId,
    required this.onForgetCamera,
    required this.onClearHistory,
    this.storage = const PlatformStorageBridge(),
    this.usbScan,
  });

  final SyncBridge bridge;
  final SyncConfig config;
  final bool batteryExempt;
  final SyncSnapshot snapshot;
  final ValueChanged<SyncConfig> onConfigSaved;
  final VoidCallback onBatteryRefresh;
  final List<CameraHistory> history;
  final String? currentCameraId;
  final Future<void> Function(String cameraId) onForgetCamera;
  final Future<void> Function() onClearHistory;

  /// Where photos are saved (Settings › Storage).
  final StorageBridge storage;

  /// Mods (lab) USB scan; the platform channel when null.
  final UsbScanBridge? usbScan;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late SyncConfig _cfg;
  late final TextEditingController _ssidCtrl;
  late final TextEditingController _pskCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  bool _saving = false;
  bool _showPassword = false;
  bool _advanced = false;
  bool _resetting = false;
  bool _testing = false;
  ConnectionTestResult? _testResult;

  /// The fields a shown answer was obtained with.
  String _testedFields = '';

  String get _fieldsNow =>
      '${_ssidCtrl.text}|${_pskCtrl.text}|${_hostCtrl.text}|${_portCtrl.text}';

  /// The camera always answers at its own address: 192.168.122.1, 8765.
  static const _defaults = SyncConfig();

  bool get _customAddress =>
      _cfg.host != _defaults.host || _cfg.port != _defaults.port;

  /// No answer at all on the camera's Wi-Fi with another address set: the
  /// address is the likely culprit. A busy camera (reached, serving sync)
  /// never points at the address.
  bool get _addressSuspect {
    final r = _testResult;
    return r != null &&
        r.problem == ConnectionProblem.noAnswer &&
        r.onCameraWifi &&
        _customAddress;
  }

  CameraWifiJoining? get _joiner => switch (widget.bridge) {
    final CameraWifiJoining joiner => joiner,
    _ => null,
  };

  /// Set when the bridge can test the connection; Settings then offers
  /// "Test connection" instead of a plain "Save".
  ConnectionTesting? get _tester => switch (widget.bridge) {
    final ConnectionTesting tester => tester,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _cfg = widget.config;
    _ssidCtrl = TextEditingController(text: _cfg.ssid);
    _pskCtrl = TextEditingController(text: _cfg.psk);
    _hostCtrl = TextEditingController(text: _cfg.host);
    _portCtrl = TextEditingController(text: '${_cfg.port}');
    for (final c in [_ssidCtrl, _pskCtrl, _hostCtrl, _portCtrl]) {
      c.addListener(_onEdited);
    }
  }

  @override
  void didUpdateWidget(covariant SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A save hands us a new config object; follow it unless the user is
    // in the middle of editing the connection fields.
    if (!identical(oldWidget.config, widget.config)) {
      final wasDirty = _dirty;
      _cfg = widget.config;
      if (!wasDirty) _resetFields();
    }
  }

  @override
  void dispose() {
    for (final c in [_ssidCtrl, _pskCtrl, _hostCtrl, _portCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onEdited() {
    if (_resetting || !mounted) return;
    // A result is about the fields it was run with; a tap or a cursor move
    // in a field changes nothing.
    setState(() {
      if (_testResult != null && _fieldsNow != _testedFields) {
        _testResult = null;
      }
    });
  }

  void _resetFields() {
    _resetting = true;
    _ssidCtrl.text = _cfg.ssid;
    _pskCtrl.text = _cfg.psk;
    _hostCtrl.text = _cfg.host;
    _portCtrl.text = '${_cfg.port}';
    _resetting = false;
  }

  bool get _dirty =>
      _ssidCtrl.text != _cfg.ssid ||
      _pskCtrl.text != _cfg.psk ||
      _hostCtrl.text != _cfg.host ||
      _portCtrl.text != '${_cfg.port}';

  Future<void> _saveToggles(SyncConfig updated) async {
    setState(() => _cfg = updated);
    final saved = await widget.bridge.saveConfig(updated);
    widget.onConfigSaved(saved);
  }

  /// Same rules as the former endpoint sheet: empty fields keep the saved
  /// value, the port is clamped to 1024..65535.
  Future<void> _saveNetworkFields({bool announce = true}) async {
    if (_saving) return;
    setState(() => _saving = true);
    // Same rules as the setup's Wi-Fi step (SyncConfig.withTypedFields).
    final next = _cfg.withTypedFields(
      ssid: _ssidCtrl.text,
      psk: _pskCtrl.text,
      host: _hostCtrl.text,
      port: _portCtrl.text,
    );
    final saved = await widget.bridge.saveConfig(next);
    if (!mounted) return;
    setState(() {
      _cfg = saved;
      _saving = false;
      _resetFields();
    });
    widget.onConfigSaved(saved);
    if (!announce) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.connectionSaved)));
  }

  /// Saves what the fields show when it differs from the saved settings,
  /// quietly: the action that follows (test, join) is the feedback.
  Future<void> _saveIfEdited() async {
    if (_dirty) await _saveNetworkFields(announce: false);
  }

  /// Puts back the camera's own address in one tap (host and port only;
  /// other edits stay as typed), and tests again when the offer came from a
  /// failed test.
  Future<void> _useDefaultAddress({bool retest = false}) async {
    if (_saving || _testing) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.bridge.saveConfig(
        _cfg.copyWith(host: _defaults.host, port: _defaults.port),
      );
      if (!mounted) return;
      setState(() {
        _cfg = saved;
        _testResult = null;
        _resetting = true;
        _hostCtrl.text = saved.host;
        _portCtrl.text = '${saved.port}';
        _resetting = false;
      });
      widget.onConfigSaved(saved);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    final tester = _tester;
    if (retest && tester != null) {
      await _testConnection(tester);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.defaultAddressRestored)),
      );
    }
  }

  /// Saves the fields as "Save" does (when they changed), then asks the
  /// camera for its status and shows the answer under the button.
  Future<void> _testConnection(ConnectionTesting tester) async {
    if (_testing || _saving) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    var result = const ConnectionTestResult.failure(ConnectionProblem.unknown);
    try {
      await _saveIfEdited();
      if (!mounted) return;
      result = await tester
          .testConnection(host: _cfg.host, port: _cfg.port)
          .timeout(
            connectionTestTimeout,
            onTimeout: () =>
                const ConnectionTestResult.failure(ConnectionProblem.noAnswer),
          );
      // The camera that answered is the camera (model, firmware, build).
      if (result.ok && mounted) {
        noteCameraReading(
          context,
          CameraIdentities.fromWifi(
            result.cameraId,
            model: result.cameraModel,
            firmware: result.cameraFirmware,
            build: result.cameraBuild,
            target: result.cameraTarget,
            seenAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      // Found while sync waits between tries: try again now.
      if (result.ok && !result.syncing && widget.snapshot.serviceRunning) {
        widget.bridge.syncNow();
      }
    } catch (_) {
      // A failed save or test still ends the test.
    } finally {
      if (mounted) {
        setState(() {
          _testing = false;
          _saving = false;
          _testResult = result;
          _testedFields = _fieldsNow;
        });
      }
    }
  }

  /// A name or password typed but not saved yet is saved first, so Android
  /// is asked for what the fields show.
  Future<void> _joinCameraWifi(CameraWifiJoining joiner) async {
    await _saveIfEdited();
    if (!mounted) return;
    await joiner.joinCameraWifi();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.xl,
      ),
      children: [
        MaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.settingsTitle, style: LabType.headline),
              const SizedBox(height: Space.xxs),
              Text(l.settingsSubtitle, style: LabType.caption),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupConnection),
              _connection(),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupTransfer),
              RowGroup(
                children: [
                  SettingRow(
                    title: l.instantPreview,
                    subtitle: l.instantPreviewDetail,
                    trailing: Switch(
                      value: _cfg.arwInstantPreview,
                      onChanged: (v) =>
                          _saveToggles(_cfg.copyWith(arwInstantPreview: v)),
                    ),
                    onTap: () => _saveToggles(
                      _cfg.copyWith(arwInstantPreview: !_cfg.arwInstantPreview),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupCamera),
              const CameraIdentityRow(),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupHistory),
              _history(),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.xxs,
                  Space.xs,
                  Space.xxs,
                  0,
                ),
                child: Text(l.historyNote, style: LabType.caption),
              ),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupBackground),
              RowGroup(
                children: [
                  SettingRow(
                    title: l.batteryTitle,
                    subtitle: widget.batteryExempt ? l.batteryOn : l.batteryOff,
                    subtitleColor: widget.batteryExempt
                        ? LabColors.live
                        : LabColors.warning,
                    trailing: OutlinedButton(
                      onPressed: () async {
                        await widget.bridge
                            .requestBatteryOptimizationExemption();
                        widget.onBatteryRefresh();
                      },
                      child: Text(l.configure),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupStorage),
              StorageSection(bridge: widget.storage),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupLanguage),
              _language(),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupSetup),
              const ReplaySetupRow(),
              ..._lab(l),
            ],
          ),
        ),
      ],
    );
  }

  Widget _language() => const _LanguagePicker();

  /// Settings › Lab, with its header only while it has a row (the Mods tab
  /// is to take over the Mods (lab) screen).
  List<Widget> _lab(AppLocalizations l) {
    final rows = <Widget>[
      SettingRow(
        title: l.modsLabEntry,
        subtitle: l.modsLabEntryDetail,
        trailing: const LabIcon(LabGlyph.arrowUpRight, size: 18),
        onTap: _openModsLab,
      ),
    ];
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: Space.lg),
      _GroupLabel(l.groupLab),
      RowGroup(children: rows),
    ];
  }

  void _openModsLab() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ModsLabScreen(
          bridge: widget.usbScan ?? const PlatformUsbScanBridge(),
        ),
      ),
    );
  }

  /// "ILCE-6400 · firmware 2.00 · build 8.2.5.7 · 12 photos · last on
  /// 29 Nov 2026", in the current language: the camera_id names the
  /// WiFiSync package, so the model and version of that camera.
  String _historyDetail(CameraHistory h) {
    final l = context.l10n;
    final date = h.lastSyncedAtMs > 0
        ? LabFormat.date(context, h.lastSyncedAtMs)
        : '-';
    final identity = CameraIdentities.fromWifi(h.cameraId);
    return identity == null || !identity.knowsModel
        ? l.historyDetail(l.photoCount(h.count), date)
        : l.historyDetailIdentified(
            describeIdentity(l, identity),
            l.photoCount(h.count),
            date,
          );
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _forget(CameraHistory h) async {
    final ok = await _confirm(
      title: context.l10n.forgetTitle,
      body: context.l10n.forgetBody(
        context.l10n.photoCount(h.count),
        h.cameraId,
      ),
      action: context.l10n.forget,
    );
    if (!ok || !mounted) return;
    await widget.onForgetCamera(h.cameraId);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.l10n.forgotten(h.cameraId))));
  }

  Future<void> _clearAll() async {
    final total = widget.history.fold<int>(0, (n, h) => n + h.count);
    final ok = await _confirm(
      title: context.l10n.clearTitle,
      body: context.l10n.clearBody(context.l10n.photoCount(total)),
      action: context.l10n.clearAction,
    );
    if (!ok || !mounted) return;
    await widget.onClearHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.historyCleared)));
  }

  Widget _history() {
    final l = context.l10n;
    if (widget.history.isEmpty) {
      return RowGroup(
        children: [
          SettingRow(title: l.historyEmpty, subtitle: l.historyEmptyDetail),
        ],
      );
    }
    return RowGroup(
      children: [
        for (final h in widget.history)
          SettingRow(
            title: h.cameraId == widget.currentCameraId
                ? l.historyThisCamera(h.cameraId)
                : l.historyCamera(h.cameraId),
            subtitle: _historyDetail(h),
            trailing: TextButton(
              onPressed: () => _forget(h),
              child: Text(l.forget),
            ),
          ),
        SettingRow(
          title: l.clearAllHistory,
          subtitle: l.clearAllHistoryDetail,
          trailing: OutlinedButton(
            onPressed: _clearAll,
            style: OutlinedButton.styleFrom(foregroundColor: LabColors.danger),
            child: Text(l.clear),
          ),
        ),
      ],
    );
  }

  Widget _connection() {
    final l = context.l10n;
    final s = widget.snapshot;
    final state = l.cameraState(s);
    final canSave = _dirty && !_saving;

    return Container(
      color: LabColors.surface,
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: LabColors.background,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const LabIcon(LabGlyph.wifi, size: 22),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _cfg.ssid,
                      style: LabType.label.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        CameraStatusDot(phase: s.phase),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            state,
                            style: LabType.caption.copyWith(
                              color: LabColors.inkSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          Text(l.connectionHelp, style: LabType.caption),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _ssidCtrl,
            decoration: InputDecoration(labelText: l.fieldWifiName),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _pskCtrl,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              labelText: l.fieldWifiPassword,
              suffixIcon: IconButton(
                tooltip: _showPassword ? l.hidePassword : l.showPassword,
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: LabIcon(
                  LabGlyph.eye,
                  size: 20,
                  color: _showPassword ? LabColors.ink : LabColors.muted,
                ),
              ),
            ),
          ),
          SettingRow(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            title: l.suggestNetwork,
            subtitle: l.suggestNetworkDetail,
            trailing: Switch(
              value: _cfg.autoSuggestWifi,
              onChanged: (v) => _saveToggles(_cfg.copyWith(autoSuggestWifi: v)),
            ),
            onTap: () => _saveToggles(
              _cfg.copyWith(autoSuggestWifi: !_cfg.autoSuggestWifi),
            ),
          ),
          if (widget.bridge case final CameraWifiJoining joiner) ...[
            CameraWifiJoinPanel(
              state: CameraLinkState.parse(widget.snapshot.cameraLink),
              detail: widget.snapshot.cameraLinkDetail,
              pendingFiles: widget.snapshot.queueLen,
              ssid: _cfg.ssid,
              onJoin: () => _joinCameraWifi(joiner),
            ),
            const SizedBox(height: Space.xs),
          ],
          if (_customAddress && !_addressSuspect) ...[
            const SizedBox(height: Space.sm),
            _AddressNotice(
              onUseDefault: _testing || _saving
                  ? null
                  : () => _useDefaultAddress(),
            ),
          ],
          const SizedBox(height: Space.xs),
          InkWell(
            onTap: () => setState(() => _advanced = !_advanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.sm),
              child: Row(
                children: [
                  Text(l.advanced, style: LabType.label.copyWith(fontSize: 13)),
                  const SizedBox(width: Space.xxs),
                  AnimatedRotation(
                    turns: _advanced ? 0.25 : -0.25,
                    duration: Motion.of(context, Motion.fast),
                    child: const LabIcon(LabGlyph.back, size: 16),
                  ),
                ],
              ),
            ),
          ),
          EasedSize(
            child: !_advanced
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l.advancedHelp, style: LabType.caption),
                      const SizedBox(height: Space.sm),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _hostCtrl,
                              decoration: InputDecoration(
                                labelText: l.fieldCameraAddress,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: TextField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: l.fieldPort,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.xs),
                    ],
                  ),
          ),
          const SizedBox(height: Space.xs),
          Row(
            children: [
              Expanded(
                child: AnimatedOpacity(
                  opacity: _dirty ? 1 : 0,
                  duration: Motion.of(context, Motion.fast),
                  child: TextLink(
                    l.undoChanges,
                    onTap: _dirty ? () => setState(_resetFields) : null,
                  ),
                ),
              ),
              if (_tester case final tester?)
                FilledButton(
                  onPressed: _testing || _saving
                      ? null
                      : () => _testConnection(tester),
                  child: Text(
                    _testing ? l.testingConnection : l.testConnection,
                  ),
                )
              else
                FilledButton(
                  onPressed: canSave ? _saveNetworkFields : null,
                  child: Text(_saving ? l.saving : l.save),
                ),
            ],
          ),
          EasedSize(
            child: _testing || _testResult != null
                ? Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: _ConnectionTestLine(
                      testing: _testing,
                      result: _testResult,
                      syncOff: !widget.snapshot.serviceRunning,
                      onWifiSettings: widget.bridge.openWifiSettings,
                      onJoinCameraWifi: switch (_joiner) {
                        final joiner? => () => _joinCameraWifi(joiner),
                        null => null,
                      },
                      onStartSync: widget.bridge.startService,
                      onUseDefaultAddress: _addressSuspect && !_saving
                          ? () => _useDefaultAddress(retest: true)
                          : null,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// The answer of "Test connection": the camera found, or what to fix.
class _ConnectionTestLine extends StatelessWidget {
  const _ConnectionTestLine({
    required this.testing,
    required this.result,
    required this.syncOff,
    required this.onWifiSettings,
    required this.onStartSync,
    this.onJoinCameraWifi,
    this.onUseDefaultAddress,
  });

  final bool testing;
  final ConnectionTestResult? result;
  final bool syncOff;
  final VoidCallback onWifiSettings;
  final VoidCallback onStartSync;

  /// Set when the app can join the camera Wi-Fi itself: offered instead of
  /// Android's Wi-Fi settings, which cannot keep that network.
  final VoidCallback? onJoinCameraWifi;

  /// Set when the phone is on the camera's Wi-Fi but another address is
  /// set and nothing answered: offers the camera's own address.
  final VoidCallback? onUseDefaultAddress;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = result;
    final String text;
    if (testing || r == null) {
      text = l.testingConnectionLong;
    } else if (r.ok) {
      text = r.syncing
          ? l.testOkSyncing(r.cameraId)
          : r.cameraId.isEmpty
          ? l.testOkPlain
          : r.band == null
          ? l.testOk(r.cameraId)
          : l.testOkBand(r.cameraId, r.band!);
    } else {
      text = _problem(l, r.problem!, canJoin: onJoinCameraWifi != null);
    }
    final ok = r?.ok ?? false;
    final notOnWifi = r?.problem == ConnectionProblem.notOnCameraWifi;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: testing || ok
              ? CameraStatusDot(
                  phase: testing
                      ? CameraPhase.searching
                      : CameraPhase.connected,
                )
              : const StatusDot(color: LabColors.warning),
        ),
        const SizedBox(width: Space.xs),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: LabType.caption.copyWith(
                  color: LabColors.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (!testing && ok && syncOff) ...[
                Text(l.testOkSyncOff, style: LabType.caption),
                TextLink(l.startSyncing, onTap: onStartSync),
              ],
              if (!testing && notOnWifi)
                if (onJoinCameraWifi case final join?)
                  TextLink(l.cameraLinkAction, onTap: join)
                else
                  TextLink(l.wifiSettings, onTap: onWifiSettings),
              if (onUseDefaultAddress case final useDefault?) ...[
                const SizedBox(height: Space.xxs),
                Text(l.testWrongAddressHint, style: LabType.caption),
                TextLink(l.useDefaultAddress, onTap: useDefault),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _problem(
    AppLocalizations l,
    ConnectionProblem p, {
    required bool canJoin,
  }) => switch (p) {
    ConnectionProblem.notOnCameraWifi =>
      canJoin ? l.testNotOnCameraWifiJoin : l.testNotOnCameraWifi,
    ConnectionProblem.passwordInvalid => l.testPasswordInvalid,
    ConnectionProblem.noAnswer => l.testNoAnswer,
    ConnectionProblem.busy => l.testBusy,
    ConnectionProblem.wifiSyncOff => l.testWifiSyncOff,
    ConnectionProblem.cameraError => l.testCameraError,
    ConnectionProblem.unknown => l.testUnknown,
  };
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker();

  @override
  Widget build(BuildContext context) {
    final language = AppLanguage.of(context);
    final options = <(String?, String)>[
      (null, context.l10n.languageSystem),
      for (final locale in AppLocalizations.supportedLocales)
        (locale.languageCode, lookupAppLocalizations(locale).languageName),
    ];
    return Container(
      color: LabColors.surface,
      padding: const EdgeInsets.all(Space.md),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (code, name) in options)
            LabChip(
              label: name,
              selected: language.code == code,
              onTap: () => language.onChanged(code),
            ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.xxs, bottom: Space.xs),
      child: Eyebrow(text),
    );
  }
}

/// Another address than the camera's own is saved (a leftover test
/// address, for example): one tap puts the camera's back.
class _AddressNotice extends StatelessWidget {
  const _AddressNotice({required this.onUseDefault});

  /// Null while a test or a save runs.
  final VoidCallback? onUseDefault;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.sm,
        Space.xs,
        Space.xs,
        Space.xs,
      ),
      decoration: BoxDecoration(border: Border.all(color: LabColors.line)),
      child: Row(
        children: [
          Expanded(child: Text(l.addressCustomNotice, style: LabType.caption)),
          TextButton(onPressed: onUseDefault, child: Text(l.useDefaultAddress)),
        ],
      ),
    );
  }
}
