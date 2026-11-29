import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import 'tokens.dart';

typedef ThumbLookup = Uint8List? Function(String dcfName);

String fileStem(String dcfName) {
  final dot = dcfName.lastIndexOf('.');
  return dot > 0 ? dcfName.substring(0, dot) : dcfName;
}

/// The film speed printed on the box: "400" from "Kodak Portra 400",
/// "800T" from "CineStill 800T". Falls back to the last word, cut to 4.
String filmSpeed(String stockName) {
  final m = RegExp(r'(\d{2,4}T?)\b').allMatches(stockName);
  if (m.isNotEmpty) return m.last.group(1)!;
  final last = stockName.split(' ').last;
  return last.length > 4 ? last.substring(0, 4) : last;
}

/// A synced photo's thumbnail, or a quiet empty frame while it loads.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb({
    super.key,
    required this.bytes,
    this.borderRadius = Radii.mdAll,
  });

  final Uint8List? bytes;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: LabColors.sunken,
        child: bytes == null
            ? const SizedBox.expand()
            : Image.memory(
                bytes!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                width: double.infinity,
                height: double.infinity,
              ),
      ),
    );
  }
}

/// Format badges: RAW / JPG / PREVIEW, plus "+ FILM" once a graded copy exists.
class FormatBadges extends StatelessWidget {
  const FormatBadges({super.key, required this.file, required this.graded});

  final SyncedFile file;
  final bool graded;

  @override
  Widget build(BuildContext context) {
    final format = file.isPreview ? 'PREVIEW' : (file.isRaw ? 'RAW' : 'JPG');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LabBadge(
          format,
          background: const Color(0xEBFFFFFF),
          color: file.isPreview ? LabColors.warning : LabColors.ink,
        ),
        if (graded && !file.isPreview) ...[
          const SizedBox(width: 3),
          const LabBadge(
            '+ FILM',
            background: LabColors.ink,
            color: LabColors.surface,
          ),
        ],
      ],
    );
  }
}

/// Small uppercase chip: formats (RAW, + FILM), AUTO-APPLY, AUTO.
class LabBadge extends StatelessWidget {
  const LabBadge(
    this.text, {
    super.key,
    this.background = LabColors.surface,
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
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
      decoration: BoxDecoration(
        color: background,
        border: outlined ? Border.all(color: LabColors.line) : null,
        borderRadius: const BorderRadius.all(Radius.circular(4)),
      ),
      child: Text(
        text,
        style: LabType.badge.copyWith(color: color, fontSize: fontSize),
      ),
    );
  }
}

/// Photo, badges and frame number. Tap opens the editor, long press the
/// photo actions (same handlers as before the redesign).
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.file,
    required this.bytes,
    required this.graded,
    required this.aspectRatio,
    required this.onTap,
    required this.onLongPress,
  });

  final SyncedFile file;
  final Uint8List? bytes;
  final bool graded;

  /// Width / height of the photo area.
  final double aspectRatio;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: aspectRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhotoThumb(bytes: bytes),
                Positioned(
                  left: Space.xs - 2,
                  bottom: Space.xs - 2,
                  child: FormatBadges(file: file, graded: graded),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            fileStem(file.dcfName),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LabType.frame,
          ),
        ],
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
      decoration: BoxDecoration(
        border: Border.all(color: LabColors.line),
        borderRadius: Radii.lgAll,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'No synced photos yet',
            textAlign: TextAlign.center,
            style: LabType.heading,
          ),
          const SizedBox(height: Space.xs),
          Text(hint, textAlign: TextAlign.center, style: LabType.body),
          const SizedBox(height: Space.lg),
          FilledButton(
            onPressed: serviceRunning ? onSyncNow : onStartService,
            child: Text(serviceRunning ? 'Sync Now' : 'Start Background Sync'),
          ),
        ],
      ),
    );
  }
}

/// Two-column staggered layout for the latest photos on Home.
///
/// Heights follow a fixed rhythm (not the photo's own ratio) so the layout
/// is stable while thumbnails load; photos are cropped to fill.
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

  /// Height / width for each tile in turn.
  static const _rhythm = [1.28, 0.82, 1.0, 1.24, 0.78, 1.06];

  @override
  Widget build(BuildContext context) {
    final columns = [<Widget>[], <Widget>[]];
    final heights = [0.0, 0.0];
    for (var i = 0; i < files.length; i++) {
      final ratio = _rhythm[i % _rhythm.length];
      final col = heights[0] <= heights[1] ? 0 : 1;
      heights[col] += ratio + 0.12; // + caption, relative to tile width
      final f = files[i];
      if (columns[col].isNotEmpty) {
        columns[col].add(const SizedBox(height: Space.sm));
      }
      columns[col].add(
        PhotoTile(
          file: f,
          bytes: thumbFor(f.dcfName),
          graded: gradedNames.contains(f.dcfName),
          aspectRatio: 1 / ratio,
          onTap: () => onTap(f),
          onLongPress: () => onLongPress(f),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(children: columns[0])),
        const SizedBox(width: Space.xs + 2),
        Expanded(child: Column(children: columns[1])),
      ],
    );
  }
}
