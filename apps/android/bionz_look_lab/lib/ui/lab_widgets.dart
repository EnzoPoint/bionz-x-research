import 'package:flutter/material.dart';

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

/// Small muted label above a title or a group of rows (sentence case).
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: color == null
          ? LabType.eyebrow
          : LabType.eyebrow.copyWith(color: color),
    );
  }
}

/// Section title with an optional trailing action, aligned on the baseline.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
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
      borderRadius: Radii.smAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.xxs,
          vertical: Space.xxs,
        ),
        child: Text(
          label,
          style: LabType.caption.copyWith(
            color: onTap == null ? LabColors.muted : LabColors.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// White round icon button with a hairline ring. [active] fills it with ink.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = 40,
  });

  final IconData icon;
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
            child: Icon(icon, size: size * 0.48, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Rounded choice pill. Selected pills are flat orange, or ink when
/// [inkWhenSelected] is set (used for focus changes that do not alter output).
class LabPill extends StatelessWidget {
  const LabPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.inkWhenSelected = false,
    this.dense = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool inkWhenSelected;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final selectedBg = inkWhenSelected ? LabColors.ink : LabColors.accent;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? selectedBg : LabColors.surface,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? selectedBg : LabColors.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: dense ? 32 : 38,
            padding: EdgeInsets.symmetric(
              horizontal: dense ? Space.sm : Space.md,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              style: LabType.caption.copyWith(
                fontSize: dense ? 12 : 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? LabColors.surface : LabColors.ink,
                fontFeatures: LabType.tabular,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small round status dot.
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// White block holding rows separated by hairlines.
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
    return Container(
      decoration: const BoxDecoration(
        color: LabColors.surface,
        borderRadius: Radii.lgAll,
      ),
      clipBehavior: Clip.antiAlias,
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
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.md,
          Space.sm + 2,
          Space.sm,
          Space.sm + 2,
        ),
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
                          ? LabType.caption
                          : LabType.caption.copyWith(color: subtitleColor),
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
  const LabNavItem(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Bottom navigation: white bar, hairline on top, ink for the current tab.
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
          height: 60,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(child: _navButton(items[i], i == index, i)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navButton(LabNavItem item, bool selected, int i) {
    final color = selected ? LabColors.ink : LabColors.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: () => onSelect(i),
          containedInkWell: true,
          highlightShape: BoxShape.rectangle,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? item.selectedIcon : item.icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                style: LabType.caption.copyWith(
                  fontSize: 11,
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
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
