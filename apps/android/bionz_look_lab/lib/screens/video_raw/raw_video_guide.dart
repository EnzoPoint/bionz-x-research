import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/tokens.dart';

/// The parts of "How to film RAW video", in the order of the flow: what
/// RawLive gives, what to check, the memory-only note, the steps, getting
/// the clips, exporting, and the camera's messages.
enum RawGuidePart {
  what,
  before,
  ram,
  steps,
  clips,
  export,
  trouble;

  /// Steps to follow in order are numbered; the others are plain points.
  bool get numbered => this == steps;
}

extension RawGuideText on AppLocalizations {
  String rawGuidePartTitle(RawGuidePart p) => switch (p) {
    RawGuidePart.what => rawGuideWhatTitle,
    RawGuidePart.before => rawGuideBeforeTitle,
    RawGuidePart.ram => rawGuideRamTitle,
    RawGuidePart.steps => rawGuideStepsTitle,
    RawGuidePart.clips => rawGuideClipsTitle,
    RawGuidePart.export => rawGuideExportTitle,
    RawGuidePart.trouble => rawGuideTroubleTitle,
  };

  List<String> rawGuidePartLines(RawGuidePart p) => switch (p) {
    RawGuidePart.what => rawGuideWhatBody,
    RawGuidePart.before => rawGuideBeforeBody,
    RawGuidePart.ram => rawGuideRamBody,
    RawGuidePart.steps => rawGuideStepsBody,
    RawGuidePart.clips => rawGuideClipsBody,
    RawGuidePart.export => rawGuideExportBody,
    RawGuidePart.trouble => rawGuideTroubleBody,
  }.split('\n');
}

/// Opens the guide. With [onOpenMods], the guide ends on a button that
/// closes it and shows the Mods tab, where RawLive is installed.
Future<void> openRawVideoGuide(
  BuildContext context, {
  VoidCallback? onOpenMods,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => RawVideoGuideScreen(onOpenMods: onOpenMods),
  ),
);

/// The "?" of the RAW video screens' bars: opens the guide.
class RawGuideButton extends StatelessWidget {
  const RawGuideButton({super.key, this.onOpenMods});

  final VoidCallback? onOpenMods;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('vrGuide'),
    tooltip: context.l10n.rawGuideTitle,
    icon: const Icon(Icons.help_outline, color: BenchColors.inkSoft),
    onPressed: () => openRawVideoGuide(context, onOpenMods: onOpenMods),
  );
}

/// "How to film RAW video": the user guide of RawLive (mods/rawlive/GUIDE.md)
/// in short, on one dark page like the rest of the RAW video screens.
class RawVideoGuideScreen extends StatelessWidget {
  const RawVideoGuideScreen({super.key, this.onOpenMods});

  final VoidCallback? onOpenMods;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BenchPage(
      title: l.rawGuideTitle,
      child: ListView(
        key: const ValueKey('rawGuide'),
        padding: const EdgeInsets.all(Space.gutter),
        children: [
          Text(
            l.rawGuideSummary,
            style: LabType.body.copyWith(color: BenchColors.inkSoft),
          ),
          for (final p in RawGuidePart.values) ...[
            const SizedBox(height: Space.lg),
            Semantics(header: true, child: BenchLabel(l.rawGuidePartTitle(p))),
            const SizedBox(height: Space.xs),
            _Lines(lines: l.rawGuidePartLines(p), numbered: p.numbered),
          ],
          if (onOpenMods case final open?) ...[
            const SizedBox(height: Space.md),
            BenchPrimary(
              key: const ValueKey('rawGuideOpenMods'),
              label: l.rawGuideOpenMods,
              onPressed: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                open();
              },
            ),
          ],
          const SizedBox(height: Space.lg),
          Text(
            l.rawGuideSource,
            style: LabType.caption.copyWith(color: BenchColors.muted),
          ),
        ],
      ),
    );
  }
}

/// Lines of help on the dark bench: numbered steps, or points with a dot.
class _Lines extends StatelessWidget {
  const _Lines({required this.lines, required this.numbered});

  final List<String> lines;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final text = LabType.body.copyWith(color: BenchColors.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in lines.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    numbered ? '${i + 1}' : '·',
                    style: LabType.code.copyWith(
                      color: BenchColors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(child: Text(line, style: text)),
              ],
            ),
          ),
      ],
    );
  }
}
