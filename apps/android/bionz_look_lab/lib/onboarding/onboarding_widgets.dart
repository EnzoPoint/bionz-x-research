import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/tokens.dart';
import 'setup_icons.dart';
import 'setup_store.dart';

/// One setup step, laid out for the window it gets.
///
/// Phone and portrait foldable: picture, then the words, then the controls,
/// in one scrolling column (centred in the height when there are no
/// controls). Wide windows (unfolded in landscape), for a step with a
/// picture: the words and the picture on the left, the controls on the
/// right, or the picture on the right when there are no controls. A wide
/// step without a picture keeps the single centred column.
class StepLayout extends StatelessWidget {
  const StepLayout({
    super.key,
    required this.eyebrow,
    required this.title,
    this.body,
    this.art,
    this.content,
  });

  final String eyebrow;
  final Widget title;
  final String? body;
  final Widget? art;
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow(eyebrow),
        const SizedBox(height: Space.xs),
        DefaultTextStyle.merge(style: LabType.headline, child: title),
        if (body != null) ...[
          const SizedBox(height: Space.sm),
          Text(body!, style: LabType.body),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (ctx, c) {
        if (c.maxWidth < Breakpoints.wide || art == null) {
          const padding = EdgeInsets.fromLTRB(
            Space.gutter,
            Space.md,
            Space.gutter,
            Space.xl,
          );
          return SingleChildScrollView(
            padding: padding,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: content == null
                    ? math.max(0.0, c.maxHeight - padding.vertical)
                    : 0,
              ),
              child: Align(
                alignment: content == null
                    ? Alignment.center
                    : Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: Breakpoints.column,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (art != null) ...[
                        art!,
                        const SizedBox(height: Space.lg),
                      ],
                      words,
                      if (content != null) ...[
                        const SizedBox(height: Space.lg),
                        content!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        final left = SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.xl,
            Space.md,
            Space.lg,
            Space.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              words,
              if (art != null && content != null) ...[
                const SizedBox(height: Space.xl),
                art!,
              ],
            ],
          ),
        );
        final right = content == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: art,
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.lg,
                  Space.md,
                  Space.xl,
                  Space.xl,
                ),
                child: content,
              );
        return MaxWidth(
          maxWidth: 1100,
          child: Row(
            crossAxisAlignment: content == null
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: left),
              Expanded(flex: 6, child: right),
            ],
          ),
        );
      },
    );
  }
}

/// Thin segments, one per step: ink up to the current one.
class SetupProgress extends StatelessWidget {
  const SetupProgress({super.key, required this.step, required this.total});

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.obStepOf(step + 1, total),
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: Space.xxs),
            Expanded(
              child: AnimatedContainer(
                duration: Motion.of(context, Motion.base),
                curve: Motion.curve,
                height: 3,
                color: i <= step ? LabColors.ink : LabColors.line,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Round choice mark: an orange disc with a tick when selected.
class RadioMark extends StatelessWidget {
  const RadioMark({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.of(context, Motion.fast),
      curve: Motion.curve,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: selected ? LabColors.accent : LabColors.surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? LabColors.accent : LabColors.tick,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? const SetupIcon(
              SetupGlyph.check,
              size: 14,
              color: LabColors.onAccent,
              strokeWidth: 2,
            )
          : null,
    );
  }
}

/// A row to pick one option from (language, camera).
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    this.subtitle,
    this.detail,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.md,
            Space.sm + 2,
            Space.md,
            Space.sm + 2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(title, style: LabType.label)),
                        if (subtitle != null) ...[
                          const SizedBox(width: Space.xs),
                          Text(subtitle!, style: LabType.caption),
                        ],
                      ],
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 3),
                      Text(detail!, style: LabType.caption),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              RadioMark(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain bordered note, as in the device page's battery notice.
class NoteBox extends StatelessWidget {
  const NoteBox(this.text, {super.key, this.color = LabColors.inkSoft});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm,
      ),
      decoration: BoxDecoration(border: Border.all(color: LabColors.line)),
      child: Text(text, style: LabType.caption.copyWith(color: color)),
    );
  }
}

/// Icon on a light disc, as in Settings' camera connection.
class IconDisc extends StatelessWidget {
  const IconDisc({super.key, required this.child, this.size = 40});

  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: LabColors.background,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// Settings: opens the first-run setup again.
class ReplaySetupRow extends StatelessWidget {
  const ReplaySetupRow({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final setup = SetupScope.maybeOf(context);
    return RowGroup(
      children: [
        SettingRow(
          title: l.obReplayTitle,
          subtitle: l.obReplayDetail(SetupScope.cameraOf(context).code),
          trailing: OutlinedButton(
            onPressed: setup?.replay,
            child: Text(l.obReplayAction),
          ),
        ),
      ],
    );
  }
}
