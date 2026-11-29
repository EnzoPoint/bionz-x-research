import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/sync_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/sync_widgets.dart';
import '../ui/tokens.dart';

/// Gallery: every synced photo as a contact sheet, square frames with their
/// frame numbers. The number of columns follows the width (about 120 dp a
/// frame, at least three).
class GalleryTab extends StatelessWidget {
  const GalleryTab({
    super.key,
    required this.snapshot,
    required this.files,
    required this.totalCount,
    required this.history,
    required this.currentCameraId,
    required this.cameraFilter,
    required this.onSelectCamera,
    required this.gradedNames,
    required this.thumbFor,
    required this.onOpenPhoto,
    required this.onPhotoActions,
    required this.onStartService,
    required this.onSyncNow,
  });

  final SyncSnapshot snapshot;
  final List<SyncedFile> files;
  final int totalCount;
  final List<CameraHistory> history;
  final String? currentCameraId;

  /// null: the current camera; '*': every camera; otherwise a camera id.
  final String? cameraFilter;
  final ValueChanged<String?> onSelectCamera;
  final Set<String> gradedNames;
  final ThumbLookup thumbFor;
  final ValueChanged<SyncedFile> onOpenPhoto;
  final ValueChanged<SyncedFile> onPhotoActions;
  final VoidCallback onStartService;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final shownId = cameraFilter == '*'
        ? null
        : (cameraFilter ?? currentCameraId);
    return LayoutBuilder(
      builder: (ctx, c) {
        final width = c.maxWidth.clamp(0.0, 1100.0);
        final side = (c.maxWidth - width) / 2 + Space.gutter;
        final columns = ((width - 2 * Space.gutter) / 120).floor().clamp(3, 8);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, Space.md),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.galleryTitle, style: LabType.headline),
                    const SizedBox(height: Space.xxs),
                    Text(
                      '$totalCount synced · DCIM/BionzLookLab · long press a frame for actions',
                      style: LabType.caption.copyWith(
                        fontFeatures: LabType.tabular,
                      ),
                    ),
                    if (history.length > 1) ...[
                      const SizedBox(height: Space.sm),
                      SizedBox(
                        height: 32,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          children: [
                            for (final h in history) ...[
                              LabChip(
                                label: h.cameraId == currentCameraId
                                    ? l.chipThisCamera(h.count)
                                    : l.chipCamera(h.cameraId, h.count),
                                selected:
                                    cameraFilter != '*' &&
                                    shownId == h.cameraId,
                                onTap: () => onSelectCamera(
                                  h.cameraId == currentCameraId
                                      ? null
                                      : h.cameraId,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            LabChip(
                              label:
                                  l.chipAllCameras(
                                    history.fold<int>(0, (n, h) => n + h.count),
                                  ),
                              selected: cameraFilter == '*',
                              onTap: () => onSelectCamera('*'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: Space.sm),
                    SyncActivity(
                      snapshot: snapshot,
                      onStartService: onStartService,
                    ),
                  ],
                ),
              ),
            ),
            if (files.isEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: SliverToBoxAdapter(
                  child: MaxWidth(
                    child: EmptyPhotosState(
                      hint: l.emptyHintGallery,
                      serviceRunning: snapshot.serviceRunning,
                      onStartService: onStartService,
                      onSyncNow: onSyncNow,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, Space.xl),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 5,
                    mainAxisSpacing: Space.sm,
                    childAspectRatio: 0.86,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    childCount: files.length,
                    (ctx, idx) {
                      final f = files[idx];
                      return PhotoTile(
                        key: ValueKey(f.dcfName),
                        heroTag: photoHeroTag(f.dcfName),
                        file: f,
                        bytes: thumbFor(f.dcfName),
                        graded: gradedNames.contains(f.dcfName),
                        aspectRatio: 1,
                        caption: fileStem(f.dcfName),
                        onTap: () => onOpenPhoto(f),
                        onLongPress: () => onPhotoActions(f),
                      );
                    },
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
