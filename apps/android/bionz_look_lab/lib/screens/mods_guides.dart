import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';
import 'mods_tab.dart';

/// Read-only help pages, short and in plain words, behind the Mods tab's
/// "Help" link. Their content comes from the Mod Manager's Guided Setup
/// (tools/mod_manager_ui/index.html: the connect checklist, "Camera not
/// found?", "All done!", "What changed & undo") and from
/// docs/MOD_MANAGER_GUI.md (Reversibility).
enum ModsGuide {
  how,
  connect,
  notFound,
  switching,
  undo;

  /// Steps to follow in order are numbered; the others are plain points.
  bool get numbered => this == connect || this == switching;
}

extension ModsGuideText on AppLocalizations {
  String guideTitle(ModsGuide g) => switch (g) {
    ModsGuide.how => guideHowTitle,
    ModsGuide.connect => guideConnectTitle,
    ModsGuide.notFound => guideNotFoundTitle,
    ModsGuide.switching => guideSwitchTitle,
    ModsGuide.undo => guideUndoTitle,
  };

  String guideSummary(ModsGuide g) => switch (g) {
    ModsGuide.how => guideHowSummary,
    ModsGuide.connect => guideConnectSummary,
    ModsGuide.notFound => guideNotFoundSummary,
    ModsGuide.switching => guideSwitchSummary,
    ModsGuide.undo => guideUndoSummary,
  };

  List<String> guideLines(ModsGuide g) => [
    ...switch (g) {
      ModsGuide.how => guideHowBody,
      // The same checklist as the camera card's when no camera is plugged in.
      ModsGuide.connect => modsNextOffline,
      ModsGuide.notFound => guideNotFoundBody,
      ModsGuide.switching => guideSwitchBody,
      ModsGuide.undo => guideUndoBody,
    }.split('\n'),
    // The cable notes the card's warning no longer carries.
    if (g == ModsGuide.notFound) ...[
      usbSafetyAdapter,
      usbSafetyThisDevice,
      usbSafetyUnplug,
    ],
  ];
}

Future<void> openModsGuide(BuildContext context, ModsGuide guide) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ModsGuideScreen(guide: guide)),
    );

/// "Help": the guides, the "Safe by default" note first.
Future<void> openModsHelp(BuildContext context) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const ModsHelpScreen()));

/// The guides as a list of titles under the "Safe by default" note; each
/// opens its own page.
class ModsGuidesSection extends StatelessWidget {
  const ModsGuidesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ModsSafeNote(),
        const SizedBox(height: Space.md),
        RowGroup(
          children: [
            for (final g in ModsGuide.values)
              SettingRow(
                key: ValueKey('guide-${g.name}'),
                title: l.guideTitle(g),
                subtitle: l.guideSummary(g),
                trailing: const RotatedBox(
                  quarterTurns: 2,
                  child: LabIcon(
                    LabGlyph.back,
                    size: 16,
                    color: LabColors.muted,
                  ),
                ),
                onTap: () => openModsGuide(context, g),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Help" on its own page: the note and the guides.
class ModsHelpScreen extends StatelessWidget {
  const ModsHelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _Page(
      children: [
        const SizedBox(height: Space.sm),
        Text(l.modsSectionGuides, style: LabType.headline),
        const SizedBox(height: Space.lg),
        const ModsGuidesSection(),
      ],
    );
  }
}

/// One guide on its own page: title, what it is about, the points.
class ModsGuideScreen extends StatelessWidget {
  const ModsGuideScreen({super.key, required this.guide});

  final ModsGuide guide;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _Page(
      children: [
        const SizedBox(height: Space.sm),
        Eyebrow(l.modsGuideEyebrow),
        const SizedBox(height: Space.xxs),
        Text(l.guideTitle(guide), style: LabType.headline),
        const SizedBox(height: Space.xs),
        Text(l.guideSummary(guide), style: LabType.body),
        const SizedBox(height: Space.lg),
        const Divider(height: 1),
        const SizedBox(height: Space.md),
        ModsSteps(lines: l.guideLines(guide), numbered: guide.numbered),
        const SizedBox(height: Space.xl),
        Text(l.modsGuideSource, style: LabType.caption),
      ],
    );
  }
}

/// A help page: a back button, then [children] in the reading column.
class _Page extends StatelessWidget {
  const _Page({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: Space.xl),
          children: [
            MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.xs,
                        Space.xxs,
                        0,
                        0,
                      ),
                      child: Tooltip(
                        message: l.close,
                        child: InkResponse(
                          onTap: () => Navigator.of(context).pop(),
                          radius: 24,
                          child: const SizedBox.square(
                            dimension: 48,
                            child: Center(
                              child: LabIcon(LabGlyph.back, size: 22),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Gutter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lines of help: numbered steps, or points with a small dot.
class ModsSteps extends StatelessWidget {
  const ModsSteps({super.key, required this.lines, this.numbered = false});

  final List<String> lines;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in lines.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: numbered
                      ? Text(
                          '${i + 1}',
                          style: LabType.code.copyWith(
                            fontSize: 13,
                            height: 1.55,
                            color: LabColors.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: StatusDot(color: LabColors.muted, size: 4),
                          ),
                        ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: LabType.body.copyWith(color: LabColors.ink),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
