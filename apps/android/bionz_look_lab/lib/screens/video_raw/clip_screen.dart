import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/raw_video.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/raw_scopes.dart';
import '../../ui/tokens.dart';
import 'develop_screen.dart';
import 'raw_video_guide.dart';
import 'transfer_screen.dart';
import 'video_gallery.dart';
import 'video_raw_controller.dart';

/// The routes a clip at [where] can come by, fastest first. A clip seen on
/// the card or over USB comes that way; one only on the camera can come by
/// any of the three.
List<TransferRoute> routesFor(ClipLocation where) => switch (where) {
  ClipLocation.card => const [TransferRoute.cardReader],
  ClipLocation.usb => const [TransferRoute.usbCable],
  ClipLocation.camera => TransferRoute.values,
  ClipLocation.phone => const [],
};

String routeName(AppLocalizations l, TransferRoute r) => switch (r) {
  TransferRoute.cardReader => l.vrRouteReader,
  TransferRoute.usbCable => l.vrRouteUsb,
  TransferRoute.wifi => l.vrRouteWifi,
};

/// The clip's sheet: its technical card, where it is, and the ways to bring
/// it to the phone with the time each would take. One orange action: "Get
/// it" while it is elsewhere, "Develop" once on the phone.
class ClipScreen extends StatefulWidget {
  const ClipScreen({super.key, required this.controller, required this.clipId});

  final VideoRawController controller;
  final String clipId;

  @override
  State<ClipScreen> createState() => _ClipScreenState();
}

class _ClipScreenState extends State<ClipScreen> {
  TransferRoute? _route;

  VideoRawController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final clip = c.clipById(widget.clipId);
        if (clip == null) {
          return BenchPage(
            title: widget.clipId,
            mono: true,
            child: Center(
              child: Text(
                l.vrErrClipGone,
                style: LabType.body.copyWith(color: BenchColors.inkSoft),
              ),
            ),
          );
        }
        final routes = routesFor(clip.location);
        final TransferRoute? route = routes.isEmpty
            ? null
            : (routes.contains(_route) ? _route : routes.first);
        final moving = c.transfers[clip.id]?.state == JobState.running;
        final fps = clip.fps.toStringAsFixed(3).replaceAll('.', ',');
        return BenchPage(
          title: clip.folder,
          mono: true,
          actions: const [RawGuideButton()],
          child: ListView(
            padding: const EdgeInsets.all(Space.gutter),
            children: [
              ClipRRect(
                borderRadius: Radii.smAll,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (clip.thumb case final b?)
                        Image.memory(b, fit: BoxFit.cover)
                      else
                        const ClipPlaceholder(),
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: const BoxDecoration(
                            color: LabColors.accent,
                            borderRadius: Radii.xsAll,
                          ),
                          child: Text(
                            clip.badge,
                            style: LabType.badge.copyWith(
                              color: LabColors.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              BenchCard(
                child: Column(
                  children: [
                    BenchKv(
                      l.vrFormat,
                      '${clip.width} x ${clip.height} · ${l.vrBits(clip.bits)}',
                    ),
                    BenchKv(
                      l.vrCadence,
                      clip.kind == ClipKind.burst
                          ? l.vrBurstRate
                          : l.vrFps(fps),
                    ),
                    BenchKv(
                      l.vrLength,
                      '${clipDuration(clip.duration)} · ${l.vrFrames(clip.frameCount)}',
                    ),
                    BenchKv(
                      l.vrSize,
                      '${clipSize(clip.bytes)} · ${l.vrFiles(clip.files)}',
                    ),
                    BenchKv(
                      l.vrDropped,
                      '${clip.droppedFrames}',
                      valueColor: clip.droppedFrames > 0
                          ? BenchColors.warning
                          : null,
                    ),
                    if (clip.realPercent case final real?)
                      BenchKv(
                        l.vrRealViews,
                        l.vrRealViewsValue(
                          real,
                          holdSeconds(
                            clip.longestHoldMs ?? 0,
                            Localizations.localeOf(context).languageCode,
                          ),
                        ),
                        valueColor: real < 90 ? BenchColors.warning : null,
                      ),
                    const SizedBox(height: Space.xxs),
                    BenchStatus(
                      locationText(l, clip.location),
                      color: locationColor(clip.location),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.md),
              if (route != null) ...[
                BenchLabel(l.vrGetTitle),
                const SizedBox(height: Space.xs),
                BenchCard(
                  padding: 0,
                  child: Column(
                    children: [
                      for (final r in routes)
                        _RouteRow(
                          route: r,
                          clip: clip,
                          selected: r == route,
                          advised: r == routes.first,
                          onTap: () => setState(() => _route = r),
                        ),
                    ],
                  ),
                ),
                if (route == TransferRoute.wifi &&
                    route.estimate(clip.bytes) > const Duration(minutes: 5))
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: BenchStatus(
                      l.vrWifiSlow(
                        roughDuration(route.estimate(clip.bytes)),
                        roughDuration(
                          TransferRoute.cardReader.estimate(clip.bytes),
                        ),
                      ),
                      color: BenchColors.warning,
                    ),
                  ),
                if (route == TransferRoute.usbCable)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: BenchStatus(l.vrUsbNote, color: BenchColors.warning),
                  ),
                const SizedBox(height: Space.md),
                BenchPrimary(
                  key: const ValueKey('vrGet'),
                  label: moving
                      ? l.vrSeeTransfer
                      : l.vrGetBy(routeName(l, route)),
                  onPressed: () async {
                    if (!moving) await c.startTransfer(clip, route);
                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => TransferScreen(
                          controller: c,
                          clipId: clip.id,
                          route: route,
                        ),
                      ),
                    );
                  },
                ),
              ] else
                BenchPrimary(
                  key: const ValueKey('vrDevelop'),
                  label: l.vrDevelop,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          DevelopScreen(controller: c, clipId: clip.id),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.route,
    required this.clip,
    required this.selected,
    required this.advised,
    required this.onTap,
  });

  final TransferRoute route;
  final RawClip clip;
  final bool selected;
  final bool advised;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('route:${route.kind}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: 10,
          ),
          child: Row(
            children: [
              _Radio(selected: selected),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  routeName(l, route),
                  style: LabType.label.copyWith(color: BenchColors.ink),
                ),
              ),
              if (advised)
                Padding(
                  padding: const EdgeInsets.only(right: Space.xs),
                  child: Text(
                    l.vrAdvised,
                    style: LabType.caption.copyWith(color: LabColors.accent),
                  ),
                ),
              Text(
                roughDuration(route.estimate(clip.bytes)),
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

class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: selected ? LabColors.accent : BenchColors.muted,
        width: selected ? 4 : 1.5,
      ),
    ),
  );
}
