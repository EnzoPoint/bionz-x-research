import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import '../services/sync_bridge.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';

/// Camera AP endpoint fields (SSID, passphrase, IP, port). Saving keeps the
/// same rules as the old settings sheet and closes the sheet.
class EndpointSheet extends StatefulWidget {
  const EndpointSheet({
    super.key,
    required this.bridge,
    required this.config,
    required this.onConfigSaved,
  });

  final SyncBridge bridge;
  final SyncConfig config;
  final ValueChanged<SyncConfig> onConfigSaved;

  @override
  State<EndpointSheet> createState() => _EndpointSheetState();
}

class _EndpointSheetState extends State<EndpointSheet> {
  late SyncConfig _cfg;
  late TextEditingController _ssidCtrl;
  late TextEditingController _pskCtrl;
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cfg = widget.config;
    _ssidCtrl = TextEditingController(text: _cfg.ssid);
    _pskCtrl = TextEditingController(text: _cfg.psk);
    _hostCtrl = TextEditingController(text: _cfg.host);
    _portCtrl = TextEditingController(text: '${_cfg.port}');
  }

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _pskCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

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
    });
    widget.onConfigSaved(saved);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  const Expanded(
                    child: Text('Camera AP Endpoint', style: LabType.headline),
                  ),
                  RoundIconButton(
                    glyph: LabGlyph.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    size: 36,
                  ),
                ],
              ),
              const SizedBox(height: Space.xxs),
              const Text(
                'The 5 GHz access point the camera opens for WiFiSync.',
                style: LabType.caption,
              ),
              const SizedBox(height: Space.lg),
              TextField(
                controller: _ssidCtrl,
                decoration: const InputDecoration(labelText: 'SSID'),
              ),
              const SizedBox(height: Space.sm),
              TextField(
                controller: _pskCtrl,
                decoration: const InputDecoration(labelText: 'Passphrase'),
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _hostCtrl,
                      decoration: const InputDecoration(labelText: 'Camera IP'),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: TextField(
                      controller: _portCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Port'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              FilledButton(
                onPressed: _saving ? null : _saveNetworkFields,
                child: const Text('Save Endpoint'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
