import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import '../services/sync_bridge.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';

/// Settings: what used to be the settings sheet, as a tab. The camera AP
/// endpoint fields open in their own sheet, which closes on save as before.
class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.bridge,
    required this.config,
    required this.batteryExempt,
    required this.onConfigSaved,
    required this.onBatteryRefresh,
    required this.onEditEndpoint,
  });

  final SyncBridge bridge;
  final SyncConfig config;
  final bool batteryExempt;
  final ValueChanged<SyncConfig> onConfigSaved;
  final VoidCallback onBatteryRefresh;
  final VoidCallback onEditEndpoint;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late SyncConfig _cfg;

  @override
  void initState() {
    super.initState();
    _cfg = widget.config;
  }

  @override
  void didUpdateWidget(covariant SettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A save elsewhere (the endpoint sheet) hands us a new config object.
    if (!identical(oldWidget.config, widget.config)) {
      _cfg = widget.config;
    }
  }

  Future<void> _saveToggles(SyncConfig updated) async {
    setState(() => _cfg = updated);
    final saved = await widget.bridge.saveConfig(updated);
    widget.onConfigSaved(saved);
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
            children: _rows(),
          ),
        ),
      ],
    );
  }

  List<Widget> _rows() {
    return [
      const Text('Settings', style: LabType.headline),
      const SizedBox(height: Space.xxs),
      const Text('Camera & Look Lab Settings', style: LabType.caption),
      const SizedBox(height: Space.lg),
      const _GroupLabel('Transfer'),
      RowGroup(
        children: [
          SettingRow(
            title: 'ARW Instant Preview + Background RAW',
            subtitle: 'Show the embedded JPEG preview immediately while the 14-bit .ARW finishes transferring.',
            trailing: Switch(
              value: _cfg.arwInstantPreview,
              onChanged: (v) =>
                  _saveToggles(_cfg.copyWith(arwInstantPreview: v)),
            ),
            onTap: () => _saveToggles(
              _cfg.copyWith(arwInstantPreview: !_cfg.arwInstantPreview),
            ),
          ),
          SettingRow(
            title: 'Auto-Suggest 5 GHz Camera Wi-Fi',
            subtitle:
                'Register Android Wi-Fi suggestion for the A6400 5 GHz AP.',
            trailing: Switch(
              value: _cfg.autoSuggestWifi,
              onChanged: (v) => _saveToggles(_cfg.copyWith(autoSuggestWifi: v)),
            ),
            onTap: () => _saveToggles(
              _cfg.copyWith(autoSuggestWifi: !_cfg.autoSuggestWifi),
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      const _GroupLabel('Camera AP Endpoint'),
      RowGroup(
        children: [
          SettingRow(
            title: _cfg.ssid,
            subtitle: '${_cfg.host}:${_cfg.port}',
            subtitleIsCode: true,
            trailing: OutlinedButton(
              onPressed: widget.onEditEndpoint,
              child: const Text('Edit'),
            ),
            onTap: widget.onEditEndpoint,
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      const _GroupLabel('Background'),
      RowGroup(
        children: [
          SettingRow(
            title: 'Unrestricted Background Battery',
            subtitle: widget.batteryExempt
                ? 'Enabled for background transfers.'
                : 'Tap Configure to disable battery throttling.',
            subtitleColor: widget.batteryExempt
                ? LabColors.live
                : LabColors.warning,
            trailing: OutlinedButton(
              onPressed: () async {
                await widget.bridge.requestBatteryOptimizationExemption();
                widget.onBatteryRefresh();
              },
              child: const Text('Configure'),
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      const _GroupLabel('Storage'),
      const RowGroup(
        children: [
          SettingRow(
            title: 'Destination Storage',
            subtitle: 'DCIM/BionzLookLab (14-bit RAW + JPEG)',
            subtitleIsCode: true,
          ),
        ],
      ),
    ];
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
