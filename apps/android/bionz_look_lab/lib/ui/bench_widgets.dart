import 'package:flutter/material.dart';

import 'tokens.dart';

/// Building blocks of the dark bench (Gallery › Video, design A): the same
/// shapes as the rest of the app, on [BenchColors].

/// A page of the bench: dark background, light ink, the accent unchanged.
class BenchPage extends StatelessWidget {
  const BenchPage({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.mono = false,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;

  /// Clip names are technical labels: mono.
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: benchTheme(Theme.of(context)),
      child: Scaffold(
        backgroundColor: BenchColors.background,
        appBar: AppBar(
          backgroundColor: BenchColors.background,
          foregroundColor: BenchColors.ink,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          title: Text(
            title,
            style: (mono ? LabType.code : LabType.heading).copyWith(
              color: BenchColors.ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          actions: actions,
        ),
        body: SafeArea(top: false, child: child),
      ),
    );
  }
}

ThemeData benchTheme(ThemeData base) => base.copyWith(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: BenchColors.background,
  canvasColor: BenchColors.background,
  dividerColor: BenchColors.line,
  colorScheme: base.colorScheme.copyWith(
    brightness: Brightness.dark,
    surface: BenchColors.surface,
    onSurface: BenchColors.ink,
    onSurfaceVariant: BenchColors.muted,
    outline: BenchColors.line,
    surfaceContainerHighest: BenchColors.sunken,
  ),
  iconTheme: const IconThemeData(color: BenchColors.ink, size: 22),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: BenchColors.ink,
      side: const BorderSide(color: BenchColors.line),
      shape: const RoundedRectangleBorder(borderRadius: Radii.xsAll),
      minimumSize: const Size(48, 44),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(foregroundColor: BenchColors.ink),
  ),
  sliderTheme: base.sliderTheme.copyWith(
    activeTrackColor: LabColors.accent,
    inactiveTrackColor: BenchColors.sunken,
    thumbColor: Colors.white,
    overlayColor: LabColors.accent.withValues(alpha: 0.15),
    trackHeight: 3,
  ),
);

/// Spaced upper-case label ("TRANSFER · WI-FI").
class BenchLabel extends StatelessWidget {
  const BenchLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: LabType.divider.copyWith(
      color: BenchColors.muted,
      letterSpacing: 1.4,
    ),
  );
}

class BenchCard extends StatelessWidget {
  const BenchCard({super.key, required this.child, this.padding = Space.sm});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: BenchColors.surface,
      border: Border.all(color: BenchColors.line),
      borderRadius: Radii.mdAll,
    ),
    padding: EdgeInsets.all(padding),
    child: child,
  );
}

/// Key and value on one line, mono, value right-aligned.
class BenchKv extends StatelessWidget {
  const BenchKv(this.k, this.v, {super.key, this.valueColor});

  final String k;
  final String v;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            k,
            style: LabType.code.copyWith(color: BenchColors.muted),
          ),
        ),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: LabType.code.copyWith(
              color: valueColor ?? BenchColors.ink,
              fontFeatures: LabType.tabular,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Segmented choice, the selected one raised.
class BenchSegments<T> extends StatelessWidget {
  const BenchSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: BenchColors.sunken,
        borderRadius: Radii.smAll,
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == selected,
                child: InkWell(
                  borderRadius: Radii.xsAll,
                  onTap: () => onChanged(v),
                  child: Container(
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == selected ? BenchColors.surface : null,
                      borderRadius: Radii.xsAll,
                    ),
                    child: Text(
                      labelOf(v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LabType.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: v == selected
                            ? BenchColors.ink
                            : BenchColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The thin progress bar, accent on sunken.
class BenchBar extends StatelessWidget {
  const BenchBar(this.fraction, {super.key});

  final double fraction;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: Radii.pillAll,
    child: LinearProgressIndicator(
      value: fraction,
      minHeight: 6,
      color: LabColors.accent,
      backgroundColor: BenchColors.sunken,
    ),
  );
}

/// The one orange action of a screen.
class BenchPrimary extends StatelessWidget {
  const BenchPrimary({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: FilledButton(
      style: FilledButton.styleFrom(
        disabledBackgroundColor: BenchColors.sunken,
        disabledForegroundColor: BenchColors.muted,
      ),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}

/// A small status line: a dot and words, in a status colour.
class BenchStatus extends StatelessWidget {
  const BenchStatus(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: LabType.caption.copyWith(color: color)),
      ),
    ],
  );
}
