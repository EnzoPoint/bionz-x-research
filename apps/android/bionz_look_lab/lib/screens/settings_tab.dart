import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../services/mods_bridge.dart';
import '../services/sync_bridge.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'mods_lab_screen.dart';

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
    this.modsBridge,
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

  /// Mods (lab) USB scan; the platform channel when null.
  final ModsBridge? modsBridge;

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
    if (!_resetting && mounted) setState(() {});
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
  Future<void> _saveNetworkFields() async {
    if (_saving) return;
    setState(() => _saving = true);
    final port = int.tryParse(_portCtrl.text.trim()) ?? _cfg.port;
    final next = _cfg.copyWith(
      ssid: _ssidCtrl.text.trim().isEmpty ? _cfg.ssid : _ssidCtrl.text.trim(),
      psk: _pskCtrl.text.trim().isEmpty ? _cfg.psk : _pskCtrl.text.trim(),
      host: _hostCtrl.text.trim().isEmpty ? _cfg.host : _hostCtrl.text.trim(),
      port: port.clamp(1024, 65535),
    );
    final saved = await widget.bridge.saveConfig(next);
    if (!mounted) return;
    setState(() {
      _cfg = saved;
      _saving = false;
      _resetFields();
    });
    widget.onConfigSaved(saved);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.connectionSaved)));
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
              RowGroup(
                children: [
                  SettingRow(title: l.storageTitle, subtitle: l.storageDetail),
                ],
              ),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupLanguage),
              _language(),
              const SizedBox(height: Space.lg),
              _GroupLabel(l.groupLab),
              RowGroup(
                children: [
                  SettingRow(
                    title: l.modsLabEntry,
                    subtitle: l.modsLabEntryDetail,
                    trailing: const LabIcon(LabGlyph.arrowUpRight, size: 18),
                    onTap: _openModsLab,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _language() => const _LanguagePicker();

  void _openModsLab() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ModsLabScreen(bridge: widget.modsBridge ?? PlatformModsBridge()),
      ),
    );
  }

  /// "12 photos · last on 29 Nov 2026", in the current language.
  String _historyDetail(CameraHistory h) {
    final l = context.l10n;
    final date = h.lastSyncedAtMs > 0
        ? LabFormat.date(context, h.lastSyncedAtMs)
        : '-';
    return l.historyDetail(l.photoCount(h.count), date);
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
    final connected = s.connectionState == 'Connected';
    final state = !s.serviceRunning
        ? context.l10n.stateSyncOff
        : l.connectionState(s.connectionState);
    final dot = connected
        ? LabColors.live
        : (s.serviceRunning ? LabColors.warning : LabColors.tick);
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
                        StatusDot(color: dot, halo: connected),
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
                  const Spacer(),
                  if (!_advanced)
                    Text(
                      '${_cfg.host}:${_cfg.port}',
                      style: LabType.code.copyWith(
                        fontSize: 11,
                        color: LabColors.muted,
                      ),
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
              FilledButton(
                onPressed: canSave ? _saveNetworkFields : null,
                child: Text(_saving ? l.saving : l.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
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
