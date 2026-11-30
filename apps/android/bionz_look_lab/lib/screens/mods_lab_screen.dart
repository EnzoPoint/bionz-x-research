import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../services/usb_scan_bridge.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';

/// Temporary debug screen (Settings > Mods (lab)): one read-only USB scan
/// of the camera, the result in plain words, and the raw log. The real
/// Mods tab replaces it later.
class ModsLabScreen extends StatefulWidget {
  const ModsLabScreen({super.key, required this.bridge});

  final UsbScanBridge bridge;

  @override
  State<ModsLabScreen> createState() => _ModsLabScreenState();
}

class _ModsLabScreenState extends State<ModsLabScreen> {
  CameraScan? _scan;
  bool _busy = false;

  Future<void> _detect() async {
    setState(() => _busy = true);
    final scan = await widget.bridge.scanCamera();
    if (!mounted) return;
    setState(() {
      _scan = scan;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scan = _scan;
    return Scaffold(
      appBar: AppBar(title: Text(l.modsLabTitle)),
      body: ListView(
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
                Text(l.modsLabIntro, style: LabType.body),
                const SizedBox(height: Space.md),
                FilledButton(
                  key: const ValueKey('modsDetect'),
                  onPressed: _busy ? null : _detect,
                  child: Text(_busy ? l.modsDetecting : l.modsDetect),
                ),
                if (_busy) ...[
                  const SizedBox(height: Space.sm),
                  const LinearProgressIndicator(),
                ],
                if (scan != null) ...[
                  const SizedBox(height: Space.lg),
                  _ScanResult(scan: scan),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanResult extends StatelessWidget {
  const _ScanResult({required this.scan});

  final CameraScan scan;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final rows = <Widget>[
      SettingRow(
        title: l.modsCamera,
        subtitle: scan.model ?? scan.inquiry ?? l.modsUnknown,
      ),
      if (scan.usbId != null)
        SettingRow(
          title: l.modsUsb,
          // Each line starts with vid:pid, then the interface classes.
          subtitle: scan.usbDevices.isEmpty
              ? scan.usbId!
              : scan.usbDevices.join('\n'),
          subtitleIsCode: true,
        ),
      if (scan.done) ..._debuggerRows(context),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.modsStage(scan.stage),
          style: LabType.heading.copyWith(
            color: scan.done ? LabColors.live : LabColors.warning,
          ),
        ),
        if (!scan.done && scan.message != null) ...[
          const SizedBox(height: Space.xxs),
          Text(scan.message!, style: LabType.caption),
        ],
        const SizedBox(height: Space.sm),
        RowGroup(children: rows),
        const SizedBox(height: Space.sm),
        Text(l.modsNothingWritten, style: LabType.caption),
        const SizedBox(height: Space.md),
        _RawLog(scan: scan),
      ],
    );
  }

  List<Widget> _debuggerRows(BuildContext context) {
    final l = context.l10n;
    if (!scan.debuggerReachable) {
      return [
        SettingRow(
          title: l.modsDebugger,
          subtitle: [l.modsNotReachable, ?scan.debuggerError].join('\n'),
          subtitleColor: LabColors.warning,
        ),
      ];
    }
    String presence(bool? value) => switch (value) {
      true => l.modsPresent,
      false => l.modsAbsent,
      null => l.modsUnknown,
    };
    final pocStatus = switch ((scan.pocModStaged, scan.pocModMatchesRelease)) {
      (true, true) => l.modsPocMatches,
      (true, _) => l.modsPocDiffers,
      (false, _) => l.modsAbsent,
      _ => l.modsUnknown,
    };
    return [
      SettingRow(
        title: l.modsDebugger,
        subtitle: [
          l.modsReachable(scan.debuggerVersion ?? ''),
          ...scan.debuggerProblems,
        ].join('\n'),
        subtitleColor: scan.debuggerProblems.isEmpty
            ? LabColors.live
            : LabColors.warning,
      ),
      SettingRow(
        title: l.modsCameraProgram,
        subtitle: scan.imElfPid != null
            ? l.modsRunning(scan.imElfPid!)
            : scan.imElfNote ?? l.modsUnknown,
        subtitleColor: scan.imElfPid != null ? null : LabColors.warning,
      ),
      if (scan.viewBias != null || scan.testcmdBias != null)
        SettingRow(
          title: l.modsOffsets,
          subtitle:
              'viewUnified2.so ${scan.viewBias ?? '?'}\n'
              'libtestcmd.so ${scan.testcmdBias ?? '?'}',
          subtitleIsCode: true,
        ),
      SettingRow(
        title: l.modsRamFolder,
        subtitle: switch (scan.tmpBtIsRam) {
          true => l.modsRamYes,
          false => l.modsRamNo,
          null => l.modsUnknown,
        },
        subtitleColor: scan.tmpBtIsRam == true
            ? LabColors.live
            : LabColors.warning,
      ),
      SettingRow(title: l.modsLoader, subtitle: presence(scan.modLoaderStaged)),
      SettingRow(
        title: scan.pocModName ?? 'MenuTouchFull.mod',
        subtitle: pocStatus,
      ),
      SettingRow(title: l.modsHooks, subtitle: l.modsNotRead),
      SettingRow(title: l.modsFirmware, subtitle: l.modsNotRead),
    ];
  }
}

class _RawLog extends StatelessWidget {
  const _RawLog({required this.scan});

  final CameraScan scan;

  String get _text => [
    ...scan.log,
    if (scan.commandsSent.isNotEmpty)
      'Commands sent: ${scan.commandsSent.entries.map((e) => '${e.key} ${e.value}').join(', ')}',
    if (scan.firmwareNote != null) 'Firmware: ${scan.firmwareNote}',
    if (scan.hookStateNote != null) 'Hooks: ${scan.hookStateNote}',
    if (scan.usbStateNote != null) 'usb-state: ${scan.usbStateNote}',
    if (scan.tmpBtMount != null) '/tmp_bt: ${scan.tmpBtMount}',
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
