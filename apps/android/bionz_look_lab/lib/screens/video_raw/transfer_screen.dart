import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/raw_video.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/tokens.dart';
import 'clip_screen.dart';
import 'develop_screen.dart';
import 'video_gallery.dart';
import 'video_raw_controller.dart';

/// A clip coming to the phone: share, received and total, rate, time left,
/// files complete, and a strip of cells filling as files land. Pause keeps
/// what came (the next start resumes from the last part, never from zero).
class TransferScreen extends StatelessWidget {
  const TransferScreen({
    super.key,
    required this.controller,
    required this.clipId,
    required this.route,
  });

  final VideoRawController controller;
  final String clipId;
  final TransferRoute route;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final clip = controller.clipById(clipId);
        final t = controller.transfers[clipId];
        final state = t?.state ?? JobState.idle;
        final total = t?.totalBytes ?? 0;
        // Whole percent, rounded down: 100 % only once everything came.
        final pct = total <= 0 ? 0 : (t!.doneBytes * 100) ~/ total;
        final rate = t?.bytesPerSecond;
        final left = t?.remaining;
        final totalFiles = t?.totalFiles ?? clip?.files ?? 0;
        return BenchPage(
          title: l.vrTransferTitle,
          child: ListView(
            padding: const EdgeInsets.all(Space.gutter),
            children: [
              Text(
                clip?.folder ?? clipId,
                style: LabType.code.copyWith(
                  color: BenchColors.ink,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: Space.sm),
              BenchCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: BenchLabel(
                            l.vrTransferBy(routeName(l, route)),
                          ),
                        ),
                        Text(
                          '$pct %',
                          key: const ValueKey('vrPct'),
                          style: LabType.code.copyWith(
                            color: LabColors.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    BenchBar(t?.fraction ?? 0),
                    const SizedBox(height: Space.xs),
                    BenchKv(
                      l.vrReceived,
                      '${clipSize(t?.doneBytes ?? 0)} / ${clipSize(total > 0 ? total : clip?.bytes ?? 0)}',
                    ),
                    BenchKv(
                      l.vrRate,
                      rate == null
                          ? '--'
                          : '${(rate / 1e6).toStringAsFixed(1).replaceAll('.', ',')} MB/s',
                    ),
                    BenchKv(
                      l.vrLeft,
                      left == null ? '--' : roughDuration(left),
                    ),
                    BenchKv(
                      l.vrFilesChecked,
                      '${t?.doneFiles ?? 0} / $totalFiles',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.sm),
              _FileStrip(done: t?.doneFiles ?? 0, total: totalFiles),
              const SizedBox(height: Space.sm),
              switch (state) {
                JobState.done => BenchStatus(
                  l.vrTransferDone,
                  color: BenchColors.live,
                ),
                JobState.paused => BenchStatus(
                  l.vrTransferPaused(clipSize(t!.doneBytes), clipSize(total)),
                  color: BenchColors.warning,
                ),
                JobState.failed => BenchStatus(
                  l.vrTransferFailed(videoErrorText(l, t?.error)),
                  color: BenchColors.danger,
                ),
                _ => Text(
                  l.vrTransferKeepsGoing,
                  style: LabType.caption.copyWith(color: BenchColors.muted),
                ),
              },
              const SizedBox(height: Space.md),
              if (state == JobState.done)
                BenchPrimary(
                  key: const ValueKey('vrDevelopAfter'),
                  label: l.vrDevelop,
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          DevelopScreen(controller: controller, clipId: clipId),
                    ),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('vrPause'),
                        onPressed: clip == null
                            ? null
                            : () => state == JobState.running
                                  ? controller.stopTransfer(clip)
                                  : controller.startTransfer(clip, route),
                        child: Text(
                          state == JobState.running ? l.vrPause : l.vrResume,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('vrCancel'),
                        onPressed: () {
                          if (clip != null && state == JobState.running) {
                            controller.stopTransfer(clip);
                          }
                          Navigator.of(context).pop();
                        },
                        child: Text(l.vrCancel),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One cell per file (at most 120 shown, scaled): landed cells in the accent.
class _FileStrip extends StatelessWidget {
  const _FileStrip({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cells = total.clamp(0, 120);
    final lit = total == 0 ? 0 : (done * cells) ~/ total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BenchLabel(l.vrFilesIn),
        const SizedBox(height: Space.xxs),
        Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            for (var i = 0; i < cells; i++)
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: i < lit ? LabColors.accent : BenchColors.sunken,
                  borderRadius: const BorderRadius.all(Radius.circular(1.5)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
