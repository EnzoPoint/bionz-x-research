import 'package:flutter/material.dart';

import '../models/sync_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Gallery: every synced photo as a contact sheet, with frame numbers.
class GalleryTab extends StatelessWidget {
  const GalleryTab({
    super.key,
    required this.snapshot,
    required this.gradedNames,
    required this.thumbFor,
    required this.onOpenPhoto,
    required this.onPhotoActions,
    required this.onStartService,
    required this.onSyncNow,
  });

  final SyncSnapshot snapshot;
  final Set<String> gradedNames;
  final ThumbLookup thumbFor;
  final ValueChanged<SyncedFile> onOpenPhoto;
  final ValueChanged<SyncedFile> onPhotoActions;
  final VoidCallback onStartService;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final files = snapshot.recentFiles;
    final totalCount = snapshot.syncedCount > 0
        ? snapshot.syncedCount
        : files.length;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.md,
            Space.gutter,
            Space.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Contact sheet'),
                const SizedBox(height: Space.xs),
                const Text('Gallery', style: LabType.display),
                const SizedBox(height: Space.xs),
                Text(
                  '$totalCount synced · DCIM/BionzLookLab · long press for actions',
                  style: LabType.caption.copyWith(
                    fontFeatures: LabType.tabular,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (files.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverToBoxAdapter(
              child: EmptyPhotosState(
                hint: 'Photos appear here as soon as they arrive from the camera.',
                serviceRunning: snapshot.serviceRunning,
                onStartService: onStartService,
                onSyncNow: onSyncNow,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.xl,
            ),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: Space.xs,
                mainAxisSpacing: Space.md,
                childAspectRatio: 0.82,
              ),
              delegate: SliverChildBuilderDelegate(childCount: files.length, (
                ctx,
                idx,
              ) {
                final f = files[idx];
                return PhotoTile(
                  file: f,
                  bytes: thumbFor(f.dcfName),
                  graded: gradedNames.contains(f.dcfName),
                  aspectRatio: 1,
                  onTap: () => onOpenPhoto(f),
                  onLongPress: () => onPhotoActions(f),
                );
              }),
            ),
          ),
      ],
    );
  }
}
