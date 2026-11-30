import 'package:flutter/material.dart';

import 'lab_icons.dart';
import 'motion.dart';
import 'photo_widgets.dart';
import 'tokens.dart';

/// A fold: a title the owner taps to show what is behind it (the computer's
/// exact texts, technical details, logs). Closed unless [open].
class ModsFold extends StatelessWidget {
  const ModsFold({
    super.key,
    required this.title,
    required this.children,
    this.open = false,
    this.dense = false,
  });

  final String title;
  final List<Widget> children;
  final bool open;

  /// A fold inside a fold: smaller title.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    // Its own (transparent) Material, so the tile's ink shows on the white
    // blocks it sits in.
    return Theme(
      // No hairlines above and below the open fold.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          initiallyExpanded: open,
          tilePadding: EdgeInsets.zero,
          minTileHeight: dense ? 40 : 48,
          dense: dense,
          visualDensity: VisualDensity.compact,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          expandedAlignment: Alignment.topLeft,
          childrenPadding: const EdgeInsets.only(bottom: Space.sm),
          title: Text(
            title,
            style: dense
                ? LabType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: LabColors.inkSoft,
                  )
                : LabType.label,
          ),
          children: children,
        ),
      ),
    );
  }
}

/// Label left, value right, as on the camera page; a long value wraps.
class ModsFactRow extends StatelessWidget {
  const ModsFactRow(this.label, this.value, {super.key, this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxs + 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: LabType.caption.copyWith(color: LabColors.inkSoft),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            flex: 6,
            child: Text(
              value,
              style: mono
                  ? LabType.code.copyWith(fontSize: 11.5)
                  : LabType.caption.copyWith(
                      color: LabColors.ink,
                      fontWeight: FontWeight.w700,
                      fontFeatures: LabType.tabular,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small heading inside a sheet ("What it does", "Good to know").
class ModsHeading extends StatelessWidget {
  const ModsHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.md, bottom: Space.xxs),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: LabType.caption.copyWith(
          fontWeight: FontWeight.w700,
          color: LabColors.muted,
        ),
      ),
    ),
  );
}

/// The arrow of a row that opens a sheet.
class ModsChevron extends StatelessWidget {
  const ModsChevron({super.key, this.open = false});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? 0.25 : 0.5,
    duration: Motion.of(context, Motion.fast),
    curve: Motion.curve,
    child: const LabIcon(LabGlyph.back, size: 16, color: LabColors.muted),
  );
}

/// Small outlined tag (a test level, "Until power-off").
class ModsTag extends StatelessWidget {
  const ModsTag(this.text, {super.key, this.color = LabColors.ink});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => LabBadge(
    text,
    background: LabColors.surface,
    color: color,
    outlined: true,
  );
}

/// A block with a coloured rule on its left: red for what is removed or for
/// the card warning, amber for warnings to read.
class ModsRuleBlock extends StatelessWidget {
  const ModsRuleBlock({
    super.key,
    required this.color,
    required this.child,
    this.background = LabColors.surface,
  });

  final Color color;
  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(Space.sm),
    decoration: BoxDecoration(
      color: background,
      border: Border(left: BorderSide(color: color, width: 3)),
    ),
    child: child,
  );
}
