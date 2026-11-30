import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/usb_scan.dart';
import 'tokens.dart';

/// What to watch for when the camera is plugged into the phone, seen on
/// an Android phone: Android offers to "set up" (format) the camera's
/// card; a plain USB-C to micro-USB cable leaves the phone in device mode.
class UsbSafetyNotice extends StatelessWidget {
  const UsbSafetyNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lines = [
      l.usbSafetyAdapter,
      l.usbSafetyThisDevice,
      l.usbSafetyUnplug,
    ];
    return Container(
      key: const ValueKey('usbSafetyNotice'),
      padding: const EdgeInsets.all(Space.md),
      decoration: const BoxDecoration(
        color: LabColors.surface,
        border: Border(left: BorderSide(color: LabColors.danger, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.usbSafetyTitle, style: LabType.label),
          const SizedBox(height: Space.xs),
          Text(
            l.usbSafetyFormat,
            style: LabType.body.copyWith(
              color: LabColors.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final line in lines) ...[
            const SizedBox(height: Space.xs),
            Text(
              line,
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ],
        ],
      ),
    );
  }
}

/// The scan's raw log, folded, with a copy button; the last install's
/// after it, when there was one.
class UsbRawLog extends StatelessWidget {
  const UsbRawLog({super.key, required this.scan, this.installLog});

  final CameraScan scan;
  final String? installLog;

  String get _text => [
    ...scan.log,
    if (scan.commandsSent.isNotEmpty)
      'Commands sent: ${scan.commandsSent.entries.map((e) => '${e.key} ${e.value}').join(', ')}',
    'Interface held by the app: ${scan.interfaceHeld ? 'yes' : 'no'}',
    if (scan.detail != null) 'detect_camera: ${scan.detail}',
    if (scan.hookState != null) 'mlv2_hook_state: ${scan.hookState}',
    if (scan.installBlockers.isNotEmpty)
      'Install blocked: ${scan.installBlockers.join('; ')}',
    if (scan.logTail != null) 'mod_loader.log (last lines):\n${scan.logTail}',
    if (scan.camera case final c?)
      'Camera: ${c.model} ${c.firmware}, target ${c.target ?? '-'}, '
          'build ${c.build ?? c.buildStatus.name}'
          '${c.fingerprint == null ? '' : ' (fingerprint ${c.fingerprint})'}',
    if (installLog case final log?) '\nLast install:\n$log',
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // A Material (not a ColoredBox) so the tile's ink stays visible.
    return Material(
      color: LabColors.surface,
      child: ExpansionTile(
        key: const ValueKey('modsRawLog'),
        title: Text(l.modsRawLog, style: LabType.label),
        childrenPadding: const EdgeInsets.fromLTRB(
          Space.md,
          0,
          Space.md,
          Space.md,
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(_text, style: LabType.code.copyWith(fontSize: 11)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _text));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(l.modsLogCopied)));
              },
              child: Text(l.modsCopyLog),
            ),
          ),
        ],
      ),
    );
  }
}
