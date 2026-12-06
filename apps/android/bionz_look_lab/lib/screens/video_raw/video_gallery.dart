import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/raw_video.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/raw_scopes.dart';
import '../../ui/tokens.dart';
import 'clip_screen.dart';
import 'raw_video_guide.dart';
import 'video_raw_controller.dart';

/// Photo or Video, at the top of the Gallery. Light on the photo side, dark
/// on the bench.
class GalleryMediaSwitch extends StatelessWidget {
  const GalleryMediaSwitch({
    super.key,
    required this.video,
    required this.onChanged,
    this.dark = false,
  });

  final bool video;
  final ValueChanged<bool> onChanged;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget chip(String label, bool value) {
      final on = value == video;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            key: ValueKey(value ? 'mediaVideo' : 'mediaPhotos'),
            borderRadius: Radii.xsAll,
            onTap: () => onChanged(value),
            child: Container(
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on
                    ? (dark ? BenchColors.surface : LabColors.surface)
                    : null,
                borderRadius: Radii.xsAll,
              ),
              child: Text(
                label,
                style: LabType.caption.copyWith(
                  fontWeight: FontWeight.w700,
                  color: on
                      ? (dark ? BenchColors.ink : LabColors.ink)
                      : (dark ? BenchColors.inkSoft : LabColors.inkSoft),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: dark ? BenchColors.sunken : LabColors.sunken,
        borderRadius: Radii.smAll,
      ),
      padding: const EdgeInsets.all(2),
      child: Row(children: [chip(l.vrPhotos, false), chip(l.vrVideo, true)]),
    );
  }
}

/// Gallery › Video: the RAW clips of the phone, the card in a reader, the
/// camera over USB and WiFiSync, as square tiles with a "RAW 24p" badge, the
/// length, the size and a dot for where the clip is. A tap opens its sheet.
class VideoRawGallery extends StatefulWidget {
  const VideoRawGallery({
    super.key,
    required this.controller,
    required this.onShowPhotos,
    this.onOpenMods,
  });

  final VideoRawController controller;
  final VoidCallback onShowPhotos;

  /// Shows the Mods tab, where RawLive is installed (from the guide).
  final VoidCallback? onOpenMods;

  @override
  State<VideoRawGallery> createState() => _VideoRawGalleryState();
}

class _VideoRawGalleryState extends State<VideoRawGallery> {
  VideoRawController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (c.clips.isEmpty && !c.loading) c.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ColoredBox(
      color: BenchColors.background,
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final clips = c.clips;
          return LayoutBuilder(
            builder: (context, box) {
              final columns = ((box.maxWidth - 2 * Space.gutter) / 110)
                  .floor()
                  .clamp(3, 8);
              return RefreshIndicator(
                onRefresh: c.refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.gutter,
                        Space.xs,
                        Space.gutter,
                        0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    l.galleryTitle,
                                    style: LabType.headline.copyWith(
                                      color: BenchColors.ink,
                                    ),
                                  ),
                                ),
                                RawGuideButton(onOpenMods: widget.onOpenMods),
                              ],
                            ),
                            const SizedBox(height: Space.xs),
                            GalleryMediaSwitch(
                              video: true,
                              dark: true,
                              onChanged: (v) {
                                if (!v) widget.onShowPhotos();
                              },
                            ),
                            const SizedBox(height: Space.sm),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.loading
                                        ? l.vrLooking
                                        : l.vrClipCount(clips.length),
                                    key: const ValueKey('vrCount'),
                                    style: LabType.code.copyWith(
                                      color: BenchColors.muted,
                                    ),
                                  ),
                                ),
                                if (clips.length > 1)
                                  _SortToggle(controller: c),
                              ],
                            ),
                            const SizedBox(height: Space.sm),
                            _Sources(controller: c),
                          ],
                        ),
                      ),
                    ),
                    if (clips.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.gutter,
                          Space.md,
                          Space.gutter,
                          0,
                        ),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                crossAxisSpacing: 3,
                                mainAxisSpacing: 3,
                              ),
                          delegate: SliverChildListDelegate([
                            for (final clip in clips)
                              ClipTile(
                                clip: clip,
                                transfer: c.transfers[clip.id],
                                onTap: () => openClip(context, c, clip),
                              ),
                          ]),
                        ),
                      )
                    else if (!c.loading)
                      SliverPadding(
                        padding: const EdgeInsets.all(Space.gutter),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.vrEmpty,
                                key: const ValueKey('vrEmpty'),
                                style: LabType.body.copyWith(
                                  color: BenchColors.inkSoft,
                                ),
                              ),
                              const SizedBox(height: Space.xs),
                              TextButton(
                                key: const ValueKey('vrEmptyGuide'),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: LabColors.accent,
                                ),
                                onPressed: () => openRawVideoGuide(
                                  context,
                                  onOpenMods: widget.onOpenMods,
                                ),
                                child: Text(l.rawGuideTitle),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

void openClip(BuildContext context, VideoRawController c, RawClip clip) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ClipScreen(controller: c, clipId: clip.id),
    ),
  );
}

/// Newest first (the default) or oldest first, one tap to flip.
class _SortToggle extends StatelessWidget {
  const _SortToggle({required this.controller});

  final VideoRawController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final newest = controller.newestFirst;
    return TextButton.icon(
      key: const ValueKey('vrSort'),
      style: TextButton.styleFrom(
        foregroundColor: BenchColors.inkSoft,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: () => controller.setNewestFirst(!newest),
      icon: Icon(newest ? Icons.arrow_downward : Icons.arrow_upward, size: 14),
      label: Text(
        newest ? l.vrSortNewest : l.vrSortOldest,
        style: LabType.caption.copyWith(color: BenchColors.inkSoft),
      ),
    );
  }
}

/// The card not set up yet, or not readable: one line to pick it. A card in
/// a reader and the camera plugged in by USB are the same SD card to
/// Android, so there is one choice, explained before the picker opens.
class _Sources extends StatelessWidget {
  const _Sources({required this.controller});

  final VideoRawController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (!controller.unavailable.contains(TransferRoute.cardReader)) {
      return const SizedBox.shrink();
    }
    final problem = switch (controller.cardError) {
      'source_missing' => l.vrCardMissing,
      'mtp_no_clips' => l.vrCardMtp,
      'no_clip_folder' => l.vrCardNoClipFolder,
      null => null,
      final other => videoErrorText(l, other),
    };
    return BenchCard(
      padding: Space.xs,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BenchLabel(l.vrSourcesTitle),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: BenchStatus(
                problem,
                key: const ValueKey('vrCardProblem'),
                color: BenchColors.warning,
              ),
            ),
          TextButton(
            key: const ValueKey('pick:card'),
            style: TextButton.styleFrom(alignment: Alignment.centerLeft),
            onPressed: () => pickCard(context, controller),
            child: Text(
              problem == null ? l.vrPickCard : l.vrPickCardAgain,
              style: LabType.label.copyWith(color: BenchColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// What to select in Android's folder picker, then the picker itself.
Future<void> pickCard(BuildContext context, VideoRawController c) async {
  final l = context.l10n;
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l.vrPickCardTitle),
      content: SingleChildScrollView(
        child: Text(l.vrPickCardHelp, key: const ValueKey('vrPickHelp')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.vrCancel),
        ),
        FilledButton(
          key: const ValueKey('vrPickOpen'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l.vrPickCardOpen),
        ),
      ],
    ),
  );
  if (go == true) await c.pickSource(TransferRoute.cardReader);
}

/// A square tile: the thumbnail (or a stand-in), the badge, the length, the
/// size, a dot for where it is, a thin bar while it comes.
class ClipTile extends StatelessWidget {
  const ClipTile({
    super.key,
    required this.clip,
    required this.onTap,
    this.transfer,
  });

  final RawClip clip;
  final TransferProgress? transfer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = transfer;
    final moving = t != null && t.state == JobState.running;
    final where = locationText(l, clip.location);
    return Semantics(
      button: true,
      label: l.vrTileLabel(clip.folder, clipDuration(clip.duration), where),
      child: GestureDetector(
        key: ValueKey('clip:${clip.id}'),
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (clip.thumb case final bytes?)
              Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
            else
              const ClipPlaceholder(),
            Positioned(left: 4, top: 4, child: _Badge(clip.badge)),
            Positioned(
              right: 4,
              top: 5,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: locationColor(clip.location),
                  border: Border.all(color: Colors.black54),
                ),
              ),
            ),
            Positioned(left: 4, bottom: 4, child: _Dark(clipSize(clip.bytes))),
            Positioned(
              right: 4,
              bottom: 4,
              child: _Dark(
                clip.kind == ClipKind.still
                    ? l.vrFrames(clip.frameCount)
                    : [
                        clipDuration(clip.duration),
                        if (clip.realPercent case final real?) '$real %',
                      ].join(' · '),
              ),
            ),
            if (moving)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  value: t.fraction,
                  minHeight: 3,
                  color: LabColors.accent,
                  backgroundColor: Colors.black45,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
    decoration: const BoxDecoration(
      color: LabColors.accent,
      borderRadius: Radii.xsAll,
    ),
    child: Text(
      text,
      style: LabType.badge.copyWith(color: LabColors.onAccent, fontSize: 8.5),
    ),
  );
}

class _Dark extends StatelessWidget {
  const _Dark(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    decoration: const BoxDecoration(
      color: Color(0x8C000000),
      borderRadius: Radii.xsAll,
    ),
    child: Text(
      text,
      style: LabType.badge.copyWith(
        color: Colors.white,
        fontSize: 9,
        fontFeatures: LabType.tabular,
      ),
    ),
  );
}

String locationText(AppLocalizations l, ClipLocation where) => switch (where) {
  ClipLocation.camera => l.vrOnCamera,
  ClipLocation.card => l.vrOnCard,
  ClipLocation.usb => l.vrOnUsb,
  ClipLocation.phone => l.vrOnPhone,
};

Color locationColor(ClipLocation where) => switch (where) {
  ClipLocation.phone => BenchColors.live,
  ClipLocation.card || ClipLocation.usb => BenchColors.inkSoft,
  ClipLocation.camera => BenchColors.warning,
};

/// An error code from the phone, in words.
String videoErrorText(AppLocalizations l, String? code) => switch (code) {
  'engine_missing' => l.vrErrEngineMissing,
  'prores_missing' => l.vrErrProResMissing,
  'clip_not_on_phone' => l.vrErrNotOnPhone,
  'no_source' => l.vrErrNoSource,
  'clip_gone' => l.vrErrClipGone,
  'no_whole_frame' => l.vrErrNoWholeFrame,
  'hevc_not_10bit' => l.vrErrHevcNot10Bit,
  null || '' => l.vrErrUnknown,
  _ => l.vrErrOther(code),
};
