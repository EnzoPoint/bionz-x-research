import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'lab_icons.dart';
import 'motion.dart';
import 'tokens.dart';

/// Pads a page section with the side gutter.
class Gutter extends StatelessWidget {
  const Gutter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: child,
    );
  }
}

/// Keeps a column at a readable width and centers it on wide screens.
class MaxWidth extends StatelessWidget {
  const MaxWidth({
    super.key,
    this.maxWidth = Breakpoints.column,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        // Fill the allowed width so start-aligned content stays on the
        // column's edge instead of shrinking and centering.
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Small muted label above a group of rows (sentence case).
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: LabType.caption.copyWith(
        fontWeight: FontWeight.w700,
        color: LabColors.muted,
      ),
    );
  }
}

/// Section title with an optional trailing action on the baseline.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(title, style: LabType.heading)),
        ?trailing,
      ],
    );
  }
}

/// Quiet text link (for example "See all").
class TextLink extends StatelessWidget {
  const TextLink(this.label, {super.key, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: Radii.xsAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.xxs,
          vertical: Space.xxs,
        ),
        child: Text(
          label,
          style: LabType.caption.copyWith(
            color: onTap == null ? LabColors.tick : LabColors.muted,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Spaced mono label between two hairlines, as in the mockup's sheet.
class DividerLabel extends StatelessWidget {
  const DividerLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs),
          child: Text(text.toUpperCase(), style: LabType.divider),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}

/// White round icon button with a hairline ring. [active] fills it with ink.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = 40,
  });

  final LabGlyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fg = active
        ? LabColors.surface
        : (enabled ? LabColors.ink : LabColors.tick);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? LabColors.ink : LabColors.surface,
        shape: CircleBorder(
          side: BorderSide(color: active ? LabColors.ink : LabColors.line),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: size,
            child: Center(
              child: LabIcon(glyph, size: size * 0.5, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small rectangular choice chip, white and borderless like the mockup's
/// filter chips. The selected one is flat orange.
class LabChip extends StatelessWidget {
  const LabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? LabColors.accent : LabColors.surface,
        borderRadius: Radii.xsAll,
        child: InkWell(
          borderRadius: Radii.xsAll,
          onTap: onTap,
          child: SizedBox(
            height: 32,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  style: LabType.caption.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? LabColors.onAccent : LabColors.ink,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text tab: a word, ink and underlined when selected, muted otherwise.
/// Used where the old design had rows of pills.
class TextTab extends StatelessWidget {
  const TextTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.xsAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                style: LabType.caption.copyWith(
                  fontSize: 13,
                  color: selected ? LabColors.ink : LabColors.muted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontFeatures: LabType.tabular,
                ),
              ),
              const SizedBox(height: 5),
              Container(
                height: 2,
                width: 18,
                color: selected ? LabColors.ink : Colors.transparent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small round status dot; [halo] adds the mockup's soft ring (live state).
class StatusDot extends StatelessWidget {
  const StatusDot({
    super.key,
    required this.color,
    this.size = 7,
    this.halo = false,
  });

  final Color color;
  final double size;
  final bool halo;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: halo
            ? [BoxShadow(color: color.withValues(alpha: 0.22), spreadRadius: 3)]
            : null,
      ),
    );
  }
}

/// White block holding rows separated by hairlines (square corners).
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(const Divider(indent: Space.md, endIndent: Space.md));
      }
      rows.add(children[i]);
    }
    return ColoredBox(
      color: LabColors.surface,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }
}

/// One setting row: title, optional subtitle and a trailing control.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.subtitleIsCode = false,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(
      Space.md,
      Space.sm + 2,
      Space.sm,
      Space.sm + 2,
    ),
  });

  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final bool subtitleIsCode;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Inside an already padded block, pass a vertical-only padding.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final subStyle = subtitleIsCode ? LabType.code : LabType.caption;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: LabType.label),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: subtitleColor == null
                          ? subStyle
                          : subStyle.copyWith(color: subtitleColor),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Space.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class LabNavItem {
  const LabNavItem(this.label, this.glyph);

  final String label;
  final LabGlyph glyph;
}

/// Navigation icon with the mockup's active mark: a half ring drawn around
/// the lower-left of the icon. When the tab becomes active the ring spins
/// into place around it; it unwinds quickly from the tab that was left.
class _NavIcon extends StatefulWidget {
  const _NavIcon({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final LabNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavIcon> createState() => _NavIconState();
}

class _NavIconState extends State<_NavIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: Motion.fast,
    value: widget.selected ? 1 : 0,
  );

  @override
  void didUpdateWidget(_NavIcon old) {
    super.didUpdateWidget(old);
    if (widget.selected == old.selected) return;
    if (Motion.still(context)) {
      _ring.value = widget.selected ? 1 : 0;
    } else if (widget.selected) {
      _ring.forward(from: 0);
    } else {
      _ring.reverse();
    }
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: widget.onTap,
          radius: 28,
          child: SizedBox.square(
            dimension: 52,
            child: CustomPaint(
              painter: _HalfRingPainter(_ring),
              child: Center(
                child: LabIcon(
                  item.glyph,
                  size: 22,
                  color: selected ? LabColors.ink : LabColors.muted,
                  strokeWidth: selected ? 2.0 : 1.7,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The active ring at [progress] 1: half a circle from the lower right,
/// round the bottom and up the left side. Below 1 it is shorter, fainter
/// and turned back, so animating 0 to 1 spins it into place.
class _HalfRingPainter extends CustomPainter {
  _HalfRingPainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  // Resting arc, as drawn before the animation (45 degrees, half a turn).
  static const double _rest = 0.785;
  static const double _half = 3.1416;

  @override
  void paint(Canvas canvas, Size size) {
    final v = progress.value;
    if (v <= 0) return;
    final t = Curves.easeOutQuart.transform(v);
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: 19);
    canvas.drawArc(
      r,
      _rest - (1 - t) * math.pi * 0.9,
      _half * (0.25 + 0.75 * t),
      false,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = LabColors.ink.withValues(alpha: (v * 2.5).clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(covariant _HalfRingPainter old) =>
      old.progress != progress;
}

/// Bottom navigation for phones and portrait tablets: icons only, white bar,
/// hairline on top. Items stay grouped in the middle on wide screens.
class LabBottomNav extends StatelessWidget {
  const LabBottomNav({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
  });

  final List<LabNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        border: Border(top: BorderSide(color: LabColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < items.length; i++)
                    _NavIcon(
                      item: items[i],
                      selected: i == index,
                      onTap: () => onSelect(i),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Left rail for wide screens (unfolded phone in landscape).
class LabNavRail extends StatelessWidget {
  const LabNavRail({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
  });

  final List<LabNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        border: Border(right: BorderSide(color: LabColors.line)),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: 76,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: Space.md),
                _NavIcon(
                  item: items[i],
                  selected: i == index,
                  onTap: () => onSelect(i),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Grab handle for bottom sheets.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: Space.xs),
        decoration: const BoxDecoration(
          color: LabColors.line,
          borderRadius: Radii.pillAll,
        ),
      ),
    );
  }
}

/// Option row inside a sheet: icon, title, optional detail, hairline frame.
class SheetOption extends StatelessWidget {
  const SheetOption({
    super.key,
    required this.glyph,
    required this.title,
    this.detail,
    required this.onTap,
  });

  final LabGlyph glyph;
  final String title;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: LabColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: Radii.smAll,
        side: BorderSide(color: LabColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: Space.sm,
          ),
          child: Row(
            children: [
              LabIcon(glyph, size: 22),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: LabType.label),
                    if (detail != null) ...[
                      const SizedBox(height: 2),
                      Text(detail!, style: LabType.caption),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating sheet as in the mockup: an inset white card with a round close
/// button under it. Returns what the content pops with.
Future<T?> showFloatingSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: LabColors.scrim,
    elevation: 0,
    constraints: const BoxConstraints(maxWidth: Breakpoints.column),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Material(
                color: LabColors.surface,
                borderRadius: const BorderRadius.all(Radius.circular(14)),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(child: builder(ctx)),
              ),
            ),
            const SizedBox(height: Space.sm),
            Material(
              color: LabColors.surface,
              shape: const CircleBorder(),
              child: Tooltip(
                message: ctx.l10n.close,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(ctx).pop(),
                  child: const SizedBox.square(
                    dimension: 52,
                    child: Center(child: LabIcon(LabGlyph.close, size: 20)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
