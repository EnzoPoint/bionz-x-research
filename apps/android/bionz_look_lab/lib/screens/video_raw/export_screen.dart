import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/raw_video.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/tokens.dart';
import 'video_gallery.dart';
import 'video_raw_controller.dart';

/// Export (design A): four formats with their estimated size, the technical
/// summary, then the progress frame by frame. A format this build cannot
/// write is shown greyed with the reason; the app refuses to start when the
/// phone lacks the room. ProRes goes through the Kotlin ProResExport.
class ExportScreen extends StatefulWidget {
  const ExportScreen({
    super.key,
    required this.controller,
    required this.clipId,
    required this.settings,
  });

  final VideoRawController controller;
  final String clipId;
  final DevelopSettings settings;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  ExportFormat _format = ExportFormat.hevc10;
  FrameFill _fill = FrameFill.repeat;
  int? _free;

  VideoRawController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.transfer.freeBytes().then((v) {
      if (mounted) setState(() => _free = v);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final clip = c.clipById(widget.clipId);
        if (clip == null) {
          return BenchPage(title: l.vrExport, child: const SizedBox.shrink());
        }
        final job = c.exports[clip.id];
        final running = job?.state == JobState.running;
        final need = _format.estimateBytes(clip);
        final free = _free;
        final noRoom = free != null && need > free;
        final supported = c.engines.supports(_format);
        // A fill the format cannot take falls back to repeat (DNG always).
        final fill = _fill.fits(_format) ? _fill : FrameFill.repeat;
        return BenchPage(
          title: l.vrExport,
          child: ListView(
            padding: const EdgeInsets.all(Space.gutter),
            children: [
              BenchCard(
                padding: 0,
                child: Column(
                  children: [
                    for (final f in ExportFormat.values) ...[
                      if (f != ExportFormat.values.first)
                        const Divider(height: 1, color: BenchColors.line),
                      _FormatRow(
                        format: f,
                        clip: clip,
                        selected: f == _format,
                        available: c.engines.supports(f),
                        onTap: running
                            ? null
                            : () => setState(() => _format = f),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Space.sm),
              BenchCard(
                child: Column(
                  children: [
                    BenchKv(l.vrCurveOut, switch (widget.settings.render) {
                      RenderCurve.standard => 'Rec.709',
                      RenderCurve.log => l.vrRenderLog,
                      RenderCurve.hdr => 'HLG BT.2020',
                    }),
                    BenchKv(l.vrDepth, switch (_format) {
                      ExportFormat.hevc10 => '10 bits 4:2:0',
                      ExportFormat.prores422hq => '10 bits 4:2:2',
                      ExportFormat.prores4444 => '10 bits 4:4:4',
                      ExportFormat.dng => l.vrDngDepth,
                    }),
                    BenchKv(
                      l.vrCadence,
                      l.vrFps(clip.fps.toStringAsFixed(3).replaceAll('.', ',')),
                    ),
                    BenchKv(
                      l.vrFree,
                      free == null ? '--' : clipSize(free),
                      valueColor: noRoom ? BenchColors.danger : null,
                    ),
                  ],
                ),
              ),
              if (!supported)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: BenchStatus(
                    videoErrorText(
                      l,
                      _format.isProRes && c.engines.developer
                          ? 'prores_missing'
                          : 'engine_missing',
                    ),
                    color: BenchColors.warning,
                  ),
                ),
              if (noRoom)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: BenchStatus(
                    l.vrNoRoom(clipSize(need), clipSize(free)),
                    color: BenchColors.danger,
                  ),
                ),
              if (clip.kind == ClipKind.live) ...[
                const SizedBox(height: Space.sm),
                BenchLabel(l.vrFill),
                const SizedBox(height: Space.xs),
                BenchCard(
                  padding: 0,
                  child: Column(
                    children: [
                      for (final f in FrameFill.values) ...[
                        if (f != FrameFill.values.first)
                          const Divider(height: 1, color: BenchColors.line),
                        _FillRow(
                          fill: f,
                          selected: f == fill,
                          available: f.fits(_format),
                          onTap: running || !f.fits(_format)
                              ? null
                              : () => setState(() => _fill = f),
                        ),
                      ],
                    ],
                  ),
                ),
                if (fill == FrameFill.blend)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: BenchStatus(
                      l.vrFillBlendWarn,
                      color: BenchColors.warning,
                    ),
                  ),
                if (_format == ExportFormat.dng)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      l.vrFillDngNote,
                      style: LabType.caption.copyWith(color: BenchColors.muted),
                    ),
                  )
                else if (_format.isProRes)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      l.vrFillVfrNote,
                      style: LabType.caption.copyWith(color: BenchColors.muted),
                    ),
                  ),
              ],
              if (job != null) ...[
                const SizedBox(height: Space.sm),
                _JobCard(job: job),
              ],
              const SizedBox(height: Space.md),
              if (running)
                OutlinedButton(
                  key: const ValueKey('vrStopExport'),
                  onPressed: () => c.stopExport(clip),
                  child: Text(l.vrCancelExport),
                )
              else
                BenchPrimary(
                  key: const ValueKey('vrStartExport'),
                  label: l.vrExportAs(_formatName(l, _format)),
                  onPressed: supported && !noRoom
                      ? () => c.startExport(
                          clip,
                          _format,
                          widget.settings,
                          fill: clip.kind == ClipKind.live
                              ? fill
                              : FrameFill.repeat,
                        )
                      : null,
                ),
            ],
          ),
        );
      },
    );
  }
}

String _formatName(AppLocalizations l, ExportFormat f) => switch (f) {
  ExportFormat.hevc10 => l.vrFmtHevc,
  ExportFormat.prores422hq => 'ProRes 422 HQ',
  ExportFormat.prores4444 => 'ProRes 4444',
  ExportFormat.dng => l.vrFmtDng,
};

class _FormatRow extends StatelessWidget {
  const _FormatRow({
    required this.format,
    required this.clip,
    required this.selected,
    required this.available,
    required this.onTap,
  });

  final ExportFormat format;
  final RawClip clip;
  final bool selected;
  final bool available;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final sub = switch (format) {
      ExportFormat.hevc10 => l.vrFmtHevcSub,
      ExportFormat.prores422hq => l.vrFmtProResSub,
      ExportFormat.prores4444 => l.vrFmtProRes4444Sub,
      ExportFormat.dng => l.vrFmtDngSub(clip.frameCount),
    };
    final ink = available ? BenchColors.ink : BenchColors.muted;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('fmt:${format.code}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: 10,
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? LabColors.accent : BenchColors.muted,
                    width: selected ? 4 : 1.5,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _formatName(l, format),
                            style: LabType.label.copyWith(color: ink),
                          ),
                        ),
                        if (format != ExportFormat.hevc10) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: const BoxDecoration(
                              color: BenchColors.sunken,
                              borderRadius: Radii.pillAll,
                            ),
                            child: Text(
                              l.vrPro,
                              style: LabType.badge.copyWith(
                                color: BenchColors.inkSoft,
                                fontSize: 9,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      sub,
                      style: LabType.caption.copyWith(color: BenchColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.xs),
              Text(
                '~ ${clipSize(format.estimateBytes(clip))}',
                style: LabType.code.copyWith(
                  color: BenchColors.inkSoft,
                  fontFeatures: LabType.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One frame fill choice: radio, name and what it means for the pictures.
class _FillRow extends StatelessWidget {
  const _FillRow({
    required this.fill,
    required this.selected,
    required this.available,
    required this.onTap,
  });

  final FrameFill fill;
  final bool selected;
  final bool available;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final (name, sub) = switch (fill) {
      FrameFill.repeat => (l.vrFillRepeat, l.vrFillRepeatSub),
      FrameFill.blend => (l.vrFillBlend, l.vrFillBlendSub),
      FrameFill.vfr => (l.vrFillVfr, l.vrFillVfrSub),
    };
    final ink = available ? BenchColors.ink : BenchColors.muted;
    return Semantics(
      selected: selected,
      button: true,
      enabled: available,
      child: InkWell(
        key: ValueKey('fill:${fill.code}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: 10,
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? LabColors.accent : BenchColors.muted,
                    width: selected ? 4 : 1.5,
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: LabType.label.copyWith(color: ink)),
                    Text(
                      sub,
                      style: LabType.caption.copyWith(color: BenchColors.muted),
                    ),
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

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job});

  final ExportProgress job;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BenchCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: BenchLabel(l.vrEncoding)),
              Text(
                l.vrFramesOf(job.done, job.total),
                key: const ValueKey('vrExportFrames'),
                style: LabType.code.copyWith(
                  color: BenchColors.ink,
                  fontFeatures: LabType.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          BenchBar(job.fraction),
          const SizedBox(height: Space.xs),
          switch (job.state) {
            JobState.done => BenchStatus(
              l.vrExportDone(clipSize(job.bytes), job.path ?? ''),
              color: BenchColors.live,
            ),
            JobState.failed => BenchStatus(
              l.vrExportFailed(videoErrorText(l, job.error)),
              color: BenchColors.danger,
            ),
            JobState.cancelled => BenchStatus(
              l.vrExportCancelled,
              color: BenchColors.warning,
            ),
            _ => Text(
              l.vrExportKeepsGoing,
              style: LabType.caption.copyWith(color: BenchColors.muted),
            ),
          },
        ],
      ),
    );
  }
}
