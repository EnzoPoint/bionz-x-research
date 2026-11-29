import 'package:flutter/material.dart';

import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../ui/camera_art.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Home: connection state, the camera as a product card, the auto-apply
/// look, and the latest synced photos.
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.snapshot,
    required this.catalog,
    required this.gradedNames,
    required this.thumbFor,
    required this.onCameraTap,
    required this.onOpenDetails,
    required this.onSelectAutoApply,
    required this.onOpenPhoto,
    required this.onPhotoActions,
    required this.onSeeAll,
    required this.onStartService,
    required this.onSyncNow,
  });

  final SyncSnapshot snapshot;
  final LookCatalog catalog;
  final Set<String> gradedNames;
  final ThumbLookup thumbFor;
  final VoidCallback onCameraTap;
  final VoidCallback onOpenDetails;
  final ValueChanged<String?> onSelectAutoApply;
  final ValueChanged<SyncedFile> onOpenPhoto;
  final ValueChanged<SyncedFile> onPhotoActions;
  final VoidCallback onSeeAll;
  final VoidCallback onStartService;
  final VoidCallback onSyncNow;

  static const _latestCount = 6;

  @override
  Widget build(BuildContext context) {
    final files = snapshot.recentFiles;
    final totalCount = snapshot.syncedCount > 0
        ? snapshot.syncedCount
        : files.length;

    // Short, bounded page (at most six photos): build it all at once.
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: Space.md, bottom: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Gutter(child: _StateHeader(snapshot: snapshot)),
          const SizedBox(height: Space.lg),
          Gutter(
            child: _CameraCard(
              snapshot: snapshot,
              totalCount: totalCount,
              onTap: onCameraTap,
              onOpenDetails: onOpenDetails,
            ),
          ),
          const SizedBox(height: Space.lg),
          Gutter(child: const SectionHeader('Auto-Apply Film Preset')),
          const SizedBox(height: Space.sm),
          _AutoApplyPills(catalog: catalog, onSelect: onSelectAutoApply),
          const SizedBox(height: Space.lg),
          Gutter(
            child: SectionHeader(
              'Synced Photos ($totalCount)',
              trailing: files.length > _latestCount
                  ? TextLink('See all', onTap: onSeeAll)
                  : null,
            ),
          ),
          const SizedBox(height: Space.sm),
          Gutter(
            child: files.isEmpty
                ? EmptyPhotosState(
                    hint: 'Tap the camera card above to connect to the a6400 5 GHz hotspot.',
                    serviceRunning: snapshot.serviceRunning,
                    onStartService: onStartService,
                    onSyncNow: onSyncNow,
                  )
                : MasonryGallery(
                    files: files.take(_latestCount).toList(growable: false),
                    thumbFor: thumbFor,
                    gradedNames: gradedNames,
                    onTap: onOpenPhoto,
                    onLongPress: onPhotoActions,
                  ),
          ),
        ],
      ),
    );
  }
}

/// "Connected to a6400", "Sync stopped": the old header label, set big with
/// the last word in bold.
class _StateHeader extends StatelessWidget {
  const _StateHeader({required this.snapshot});

  final SyncSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final isConnected = snapshot.connectionState == 'Connected';
    final (lead, strong) = isConnected
        ? ('Connected to ', 'a6400')
        : (snapshot.serviceRunning
              ? ('${snapshot.connectionState} ', 'a6400')
              : ('Sync ', 'stopped'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Eyebrow('Live Sync'),
        const SizedBox(height: Space.xs),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: lead,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              TextSpan(text: strong),
            ],
          ),
          style: LabType.display,
        ),
      ],
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({
    required this.snapshot,
    required this.totalCount,
    required this.onTap,
    required this.onOpenDetails,
  });

  final SyncSnapshot snapshot;
  final int totalCount;
  final VoidCallback onTap;
  final VoidCallback onOpenDetails;

  String get _networkLine {
    if (!snapshot.serviceRunning) return 'Tap to start background sync';
    if (snapshot.connectionState == 'Connected' && snapshot.chanspec != '-') {
      return '5 GHz · ${snapshot.chanspec}';
    }
    return snapshot.ssid;
  }

  @override
  Widget build(BuildContext context) {
    final transferring = snapshot.activeFile.isNotEmpty;
    return Material(
      color: LabColors.surface,
      borderRadius: Radii.lgAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: LayoutBuilder(
                      builder: (ctx, c) => CameraArt(
                        width: (c.maxWidth * 0.68).clamp(0.0, 240.0),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: RoundIconButton(
                      icon: Icons.north_east_rounded,
                      tooltip: 'Sync Details & Logs',
                      onPressed: onOpenDetails,
                      size: 36,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ILCE-6400', style: LabType.title),
                        const SizedBox(height: Space.xxs),
                        Text(
                          _networkLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LabType.label.copyWith(
                            fontSize: 13,
                            color: LabColors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$totalCount', style: LabType.figure),
                      const SizedBox(height: 2),
                      const Text('synced', style: LabType.caption),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              const Divider(),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Text(
                    '${snapshot.speedMbps.toStringAsFixed(1)} MB/s',
                    style: LabType.caption.copyWith(
                      color: LabColors.ink,
                      fontWeight: FontWeight.w700,
                      fontFeatures: LabType.tabular,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: transferring
                        ? ClipRRect(
                            borderRadius: Radii.pillAll,
                            child: LinearProgressIndicator(
                              value: snapshot.progress.clamp(0.0, 1.0),
                              minHeight: 3,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (transferring) ...[
                    const SizedBox(width: Space.sm),
                    Text(
                      '${(snapshot.progress.clamp(0.0, 1.0) * 100).round()}%',
                      style: LabType.caption.copyWith(
                        fontFeatures: LabType.tabular,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AutoApplyPills extends StatelessWidget {
  const _AutoApplyPills({required this.catalog, required this.onSelect});

  final LookCatalog catalog;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final activeId = catalog.autoApplyPresetId;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        itemCount: 1 + catalog.presets.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.xs),
        itemBuilder: (ctx, idx) {
          if (idx == 0) {
            return LabPill(
              label: 'OFF (Raw only)',
              selected: activeId == null,
              onTap: () => onSelect(null),
            );
          }
          final p = catalog.presets[idx - 1];
          return LabPill(
            label: p.name,
            selected: activeId == p.id,
            onTap: () => onSelect(p.id),
          );
        },
      ),
    );
  }
}
