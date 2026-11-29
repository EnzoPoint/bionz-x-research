import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import 'motion.dart';
import 'tokens.dart';

typedef ThumbLookup = Uint8List? Function(String dcfName);

/// Hero tag shared by a grid photo and the editor canvas.
String photoHeroTag(String dcfName) => 'photo:$dcfName';

String fileStem(String dcfName) {
  final dot = dcfName.lastIndexOf('.');
  return dot > 0 ? dcfName.substring(0, dot) : dcfName;
}

/// The film speed printed on the box: "400" from "Kodak Portra 400",
/// "800T" from "CineStill 800T", "250D" from "Kodak Vision3 250D".
/// Without a speed, the initials ("ND" for "Neutral Digital").
String filmSpeed(String stockName) {
  final m = RegExp(r'(\d{2,4}[A-Z]?)\b').allMatches(stockName);
  if (m.isNotEmpty) return m.last.group(1)!;
  final initials = stockName
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase())
      .join();
  return initials.length > 3 ? initials.substring(0, 3) : initials;
}

/// A synced photo's thumbnail, or a quiet empty frame while it loads.
/// Square corners by default, like a print.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb({
    super.key,
    required this.bytes,
    this.borderRadius = BorderRadius.zero,
  });

  final Uint8List? bytes;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final content = ColoredBox(
      color: LabColors.sunken,
      child: bytes == null
          ? const SizedBox.expand()
          : Image.memory(
              bytes!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              width: double.infinity,
              height: double.infinity,
              // Fade in once decoded instead of popping in.
              frameBuilder: (ctx, child, frame, sync) => sync
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: Motion.of(ctx, Motion.base),
                      curve: Motion.curve,
                      child: child,
                    ),
            ),
    );
    if (borderRadius == BorderRadius.zero) return ClipRect(child: content);
    return ClipRRect(borderRadius: borderRadius, child: content);
  }
}

/// Small mono tag (RAW, + FILM, AUTO).
class LabBadge extends StatelessWidget {
  const LabBadge(
    this.text, {
    super.key,
    this.background = const Color(0xE6FFFFFF),
    this.color = LabColors.ink,
    this.outlined = false,
    this.fontSize,
  });

  final String text;
  final Color background;
  final Color color;
  final bool outlined;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        border: outlined ? Border.all(color: LabColors.line) : null,
        borderRadius: Radii.xsAll,
      ),
      child: Text(
        text,
        style: LabType.badge.copyWith(color: color, fontSize: fontSize),
      ),
    );
  }
}

/// Format badges: RAW / JPG / PREVIEW, plus "+ FILM" once a graded copy
/// exists (orange, as in the mockup).
class FormatBadges extends StatelessWidget {
  const FormatBadges({super.key, required this.file, required this.graded});

  final SyncedFile file;
  final bool graded;

  @override
  Widget build(BuildContext context) {
    final format = file.isPreview
        ? context.l10n.badgePreview
        : (file.isRaw ? 'RAW' : 'JPG');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LabBadge(
          format,
          color: file.isPreview ? LabColors.warning : LabColors.ink,
        ),
        if (graded && !file.isPreview) ...[
          const SizedBox(width: 3),
          const LabBadge(
            '+ FILM',
            background: LabColors.accent,
            color: LabColors.onAccent,
          ),
        ],
      ],
    );
  }
}

/// Photo with its badges. Tap opens the editor, long press the photo
/// actions (same handlers as before the redesign). The frame number under
/// the photo is optional (contact sheet, recent edits).
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.file,
    required this.bytes,
    required this.graded,
    required this.onTap,
    required this.onLongPress,
    this.aspectRatio,
    this.caption,
    this.borderRadius = BorderRadius.zero,
    this.heroTag,
  });

  final SyncedFile file;
  final Uint8List? bytes;
  final bool graded;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Width / height of the photo area; null fills the parent.
  final double? aspectRatio;

  /// Line under the photo; null hides it.
  final String? caption;
  final BorderRadius borderRadius;

  /// Shared with the editor so the photo flies into it.
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final thumb = PhotoThumb(bytes: bytes, borderRadius: borderRadius);
    final tag = Motion.heroTag(context, heroTag);
    final photo = Stack(
      fit: StackFit.expand,
      children: [
        if (tag == null) thumb else Hero(tag: tag, child: thumb),
        Positioned(
          left: 5,
          bottom: 5,
          child: FormatBadges(file: file, graded: graded),
        ),
      ],
    );
    return AppearIn(
      id: file.dcfName,
      enabled: file.syncedAtMs > sessionStartMs,
      child: Semantics(
        button: true,
        label: fileStem(file.dcfName),
        child: Pressable(
          child: GestureDetector(
            onTap: onTap,
            onLongPress: onLongPress,
            behavior: HitTestBehavior.opaque,
            child: caption == null && aspectRatio == null
                ? photo
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AspectRatio(aspectRatio: aspectRatio ?? 1, child: photo),
                      if (caption != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LabType.code.copyWith(
                            fontSize: 10.5,
                            color: LabColors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shown while no photo has synced yet. The button starts the background
/// service, or asks for a sync when it already runs (unchanged behaviour).
class EmptyPhotosState extends StatelessWidget {
  const EmptyPhotosState({
    super.key,
    required this.hint,
    required this.serviceRunning,
    required this.onStartService,
    required this.onSyncNow,
  });

  final String hint;
  final bool serviceRunning;
  final VoidCallback onStartService;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.xl,
        Space.lg,
        Space.lg,
      ),
      decoration: BoxDecoration(border: Border.all(color: LabColors.line)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.emptyTitle,
            textAlign: TextAlign.center,
            style: LabType.heading,
          ),
          const SizedBox(height: Space.xs),
          Text(hint, textAlign: TextAlign.center, style: LabType.body),
          const SizedBox(height: Space.lg),
          FilledButton(
            onPressed: serviceRunning ? onSyncNow : onStartService,
            child: Text(
              serviceRunning
                  ? context.l10n.syncNow
                  : context.l10n.startBackgroundSync,
            ),
          ),
        ],
      ),
    );
  }
}

/// The mockup's masonry: three columns of unequal width (1.4 / 1 / 0.8),
/// tiles two or three rows tall, tight gaps, square corners. Heights follow
/// a fixed pattern so the layout does not jump while thumbnails load.
class MasonryGallery extends StatelessWidget {
  const MasonryGallery({
    super.key,
    required this.files,
    required this.thumbFor,
    required this.gradedNames,
    required this.onTap,
    required this.onLongPress,
  });

  final List<SyncedFile> files;
  final ThumbLookup thumbFor;
  final Set<String> gradedNames;
  final ValueChanged<SyncedFile> onTap;
  final ValueChanged<SyncedFile> onLongPress;

  static const _flex = [1.4, 1.0, 0.8];

  /// (column, rows) for each tile in turn, from the mockup's grid.
  static const _pattern = [(0, 2), (1, 3), (2, 2), (0, 2), (2, 3), (1, 2)];

  static const double _gap = 5;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, c) {
        // Row unit: 34 / 212 of the width in the mockup.
        final unit = c.maxWidth * 0.16;
        final columns = [<Widget>[], <Widget>[], <Widget>[]];
        for (var i = 0; i < files.length; i++) {
          final (col, rows) = _pattern[i % _pattern.length];
          final f = files[i];
          if (columns[col].isNotEmpty) {
            columns[col].add(const SizedBox(height: _gap));
          }
          columns[col].add(
            SizedBox(
              height: unit * rows + _gap * (rows - 1),
              child: PhotoTile(
                key: ValueKey(f.dcfName),
                heroTag: photoHeroTag(f.dcfName),
                file: f,
                bytes: thumbFor(f.dcfName),
                graded: gradedNames.contains(f.dcfName),
                onTap: () => onTap(f),
                onLongPress: () => onLongPress(f),
              ),
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var col = 0; col < 3; col++) ...[
              if (col > 0) const SizedBox(width: _gap),
              Expanded(
                flex: (_flex[col] * 10).round(),
                child: Column(children: columns[col]),
              ),
            ],
          ],
        );
      },
    );
  }
}
