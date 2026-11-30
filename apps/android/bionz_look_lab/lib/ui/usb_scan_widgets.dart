import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../models/usb_scan.dart';
import 'tokens.dart';

/// What to watch for when the camera is plugged into the phone, seen on
/// the owner's Samsung: Android offers to "set up" (format) the camera's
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

/// The scan's raw log, folded, with a copy button.
class UsbRawLog extends StatelessWidget {
  const UsbRawLog({super.key, required this.scan});

  final CameraScan scan;

  String get _text => [
    ...scan.log,
    if (scan.commandsSent.isNotEmpty)
      'Commands sent: ${scan.commandsSent.entries.map((e) => '${e.key} ${e.value}').join(', ')}',
    if (scan.firmwareNote != null) 'Firmware: ${scan.firmwareNote}',
    if (scan.hookStateNote != null) 'Hooks: ${scan.hookStateNote}',
    if (scan.usbStateNote != null) 'usb-state: ${scan.usbStateNote}',
    if (scan.tmpBtMount != null) '/tmp_bt: ${scan.tmpBtMount}',
    'Interface held by the app: ${scan.interfaceHeld ? 'yes' : 'no'}',
    if (scan.modLoaderLogTail != null)
      'mod_loader.log (last lines):\n${scan.modLoaderLogTail}',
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
