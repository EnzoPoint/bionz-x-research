import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/camera_log_bridge.dart';
import 'lab_widgets.dart';
import 'tokens.dart';

/// Technical details: the camera's own log as the phone kept it (its last 50
/// lines, newest last) and "Share log" for the whole file. Read again every
/// 10 s while shown, as the sync keeps it about that often.
class CameraLogPanel extends StatefulWidget {
  const CameraLogPanel({super.key, this.source = const PlatformCameraLog()});

  final CameraLogSource source;

  @override
  State<CameraLogPanel> createState() => _CameraLogPanelState();
}

class _CameraLogPanelState extends State<CameraLogPanel> {
  List<String> _lines = const [];
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final lines = await widget.source.lines(count: 50);
    if (mounted) setState(() => _lines = lines);
  }

  Future<void> _share() async {
    final shared = await widget.source.share();
    if (!shared && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.cameraLogEmpty)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: DividerLabel(l.cameraLogTitle)),
            const SizedBox(width: Space.xs),
            TextLink(l.cameraLogShare, onTap: _share),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(l.cameraLogNote, style: LabType.caption),
        const SizedBox(height: Space.xs),
        if (_lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.md),
            child: Text(l.cameraLogEmpty, style: LabType.caption),
          )
        else
          for (final line in _lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Text(line, style: LabType.log),
            ),
      ],
    );
  }
}
