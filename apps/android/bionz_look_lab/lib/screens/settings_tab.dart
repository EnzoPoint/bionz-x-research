import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import '../services/sync_bridge.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';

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
  });

  final SyncBridge bridge;
  final SyncConfig config;
  final bool batteryExempt;
  final SyncSnapshot snapshot;
  final ValueChanged<SyncConfig> onConfigSaved;
  final VoidCallback onBatteryRefresh;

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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Camera connection saved.')));
  }

  @override
  Widget build(BuildContext context) {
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
              const Text('Settings', style: LabType.headline),
              const SizedBox(height: Space.xxs),
              const Text('Camera & Look Lab Settings', style: LabType.caption),
              const SizedBox(height: Space.lg),
              const _GroupLabel('Camera connection'),
              _connection(),
              const SizedBox(height: Space.lg),
              const _GroupLabel('Transfer'),
              RowGroup(
                children: [
                  SettingRow(
                    title: 'Instant preview for RAW files',
                    subtitle: 'Shows the photo as soon as you take it, using the camera\'s quick preview, while the full 14-bit RAW finishes downloading.',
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
              const _GroupLabel('Background'),
              RowGroup(
                children: [
                  SettingRow(
                    title: 'Keep syncing with the screen off',
                    subtitle: widget.batteryExempt
                        ? 'On: Android lets transfers continue in the background.'
                        : 'Android may pause transfers to save battery. Tap Configure and allow unrestricted battery use.',
                    subtitleColor: widget.batteryExempt
                        ? LabColors.live
                        : LabColors.warning,
                    trailing: OutlinedButton(
                      onPressed: () async {
                        await widget.bridge
                            .requestBatteryOptimizationExemption();
                        widget.onBatteryRefresh();
                      },
                      child: const Text('Configure'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              const _GroupLabel('Where your photos are saved'),
              const RowGroup(
                children: [
                  SettingRow(
                    title: 'In your phone\'s gallery, BionzLookLab album',
                    subtitle: 'Folder DCIM/BionzLookLab. RAW files are kept exactly as the camera made them; photos you give a look are saved as extra JPEGs next to them.',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _connection() {
    final s = widget.snapshot;
    final connected = s.connectionState == 'Connected';
    final state = !s.serviceRunning
        ? 'Background sync is off'
        : (connected ? 'Connected' : s.connectionState);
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
          const Text(
            'The camera creates its own Wi-Fi network. Enter the name and password it shows.',
            style: LabType.caption,
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _ssidCtrl,
            decoration: const InputDecoration(labelText: 'Camera Wi-Fi name'),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _pskCtrl,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              labelText: 'Wi-Fi password',
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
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
            title: 'Suggest this network to Android',
            subtitle: 'Your phone joins the camera Wi-Fi by itself when it is nearby.',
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
                  Text('Advanced', style: LabType.label.copyWith(fontSize: 13)),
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
                      const Text(
                        'Only change this if your camera uses another address. The default is 192.168.122.1, port 8765.',
                        style: LabType.caption,
                      ),
                      const SizedBox(height: Space.sm),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _hostCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Camera address',
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: TextField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Port',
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
                    'Undo changes',
                    onTap: _dirty ? () => setState(_resetFields) : null,
                  ),
                ),
              ),
              FilledButton(
                onPressed: canSave ? _saveNetworkFields : null,
                child: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ],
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
