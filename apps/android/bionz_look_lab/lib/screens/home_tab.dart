import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../onboarding/connect_camera_hint.dart';
import '../onboarding/setup_store.dart';
import '../ui/camera_art.dart';
import '../ui/camera_status.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/sync_widgets.dart';
import '../ui/tokens.dart';

/// Home: connection state, the camera as a product card, the auto-apply
/// look, and the latest synced photos. One column on phones (and a centered
/// column on portrait tablets); two panes on wide screens.
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.snapshot,
    required this.files,
    required this.totalCount,
    required this.otherCameras,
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
    this.cameraItems = const [],
    this.onCameraItemTap,
    this.onConnectCamera,
    this.onCameraItemLongPress,
  });

  final SyncSnapshot snapshot;

  /// Photos of the camera shown (the connected or last one).
  final List<SyncedFile> files;

  /// Files still on the connected camera, shown first (live gallery).
  final List<CameraQueueItem> cameraItems;
  final ValueChanged<CameraQueueItem>? onCameraItemTap;
  final ValueChanged<CameraQueueItem>? onCameraItemLongPress;
  final int totalCount;

  /// How many other cameras have photos in the app (shown in Gallery).
  final int otherCameras;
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

  /// Opens Settings > Camera connection (the "Connect your camera" hint).
  final VoidCallback? onConnectCamera;

  int get _totalCount => totalCount;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, c) =>
          c.maxWidth >= Breakpoints.wide ? _wide(ctx.l10n) : _single(ctx.l10n),
    );
  }

  /// Phone composition; capped at a readable width on tablets.
  Widget _single(AppLocalizations l) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.xl,
      ),
      child: MaxWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StateHeadline(snapshot: snapshot),
            ConnectCameraHint(snapshot: snapshot, onTap: onConnectCamera),
            const SizedBox(height: Space.sm),
            ..._autoApply(l, wrap: false),
            const SizedBox(height: Space.md),
            _card(),
            const SizedBox(height: Space.lg),
            ..._photos(l, 6),
          ],
        ),
      ),
    );
  }

  /// Wide screens: camera and auto-apply on the left, photos on the right.
  Widget _wide(AppLocalizations l) {
    return MaxWidth(
      maxWidth: 1180,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 380,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                0,
                Space.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StateHeadline(snapshot: snapshot),
                  ConnectCameraHint(
                    snapshot: snapshot,
                    onTap: onConnectCamera,
                  ),
                  const SizedBox(height: Space.sm),
                  ..._autoApply(l, wrap: true),
                  const SizedBox(height: Space.md),
                  _card(),
                ],
              ),
            ),
          ),
          const SizedBox(width: Space.lg + Space.xxs),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                0,
                Space.md + 6,
                Space.lg,
                Space.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _photos(l, 9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card() => _CameraCard(
    snapshot: snapshot,
    totalCount: _totalCount,
    onTap: onCameraTap,
    onOpenDetails: onOpenDetails,
  );

  List<Widget> _autoApply(AppLocalizations l, {required bool wrap}) {
    final activeId = catalog.autoApplyPresetId;
    final chips = [
      LabChip(
        label: l.autoApplyOff,
        selected: activeId == null,
        onTap: () => onSelectAutoApply(null),
      ),
      for (final p in catalog.presets)
        LabChip(
          label: p.name,
          selected: activeId == p.id,
          onTap: () => onSelectAutoApply(p.id),
        ),
    ];
    return [
      Eyebrow(l.autoApplyTitle),
      const SizedBox(height: 6),
      if (wrap)
        Wrap(spacing: 6, runSpacing: 6, children: chips)
      else
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: chips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => chips[i],
          ),
        ),
    ];
  }

  List<Widget> _photos(AppLocalizations l, int count) {
    // Files still on the camera first, then the synced photos.
    final cameraShown = cameraItems.take(count).toList(growable: false);
    final filesShown = files
        .take(count - cameraShown.length)
        .toList(growable: false);
    return [
      SectionHeader(
        cameraItems.isEmpty
            ? l.syncedPhotos(_totalCount)
            : l.livePhotosHeader(
                snapshot.live.waitingBeside(cameraItems),
                _totalCount,
              ),
        trailing: files.length + cameraItems.length > count
            ? TextLink(l.seeAll, onTap: onSeeAll)
            : null,
      ),
      if (otherCameras > 0) ...[
        const SizedBox(height: 2),
        Text(l.thisCameraOnly(otherCameras), style: LabType.caption),
      ],
      const SizedBox(height: Space.sm),
      SyncActivity(snapshot: snapshot, onStartService: onStartService),
      const SizedBox(height: Space.sm),
      if (files.isEmpty && cameraItems.isEmpty)
        EmptyPhotosState(
          hint: l.emptyHintHome,
          serviceRunning: snapshot.serviceRunning,
          syncBusy: snapshot.syncNowBusy,
          onStartService: onStartService,
          onSyncNow: onSyncNow,
        )
      else
        MasonryGallery(
          cameraItems: cameraShown,
          onCameraItemTap: onCameraItemTap,
          onCameraItemLongPress: onCameraItemLongPress,
          files: filesShown,
          thumbFor: thumbFor,
          gradedNames: gradedNames,
          onTap: onOpenPhoto,
          onLongPress: onPhotoActions,
        ),
    ];
  }
}

/// "Connected to a6400", "Sync stopped": the old header label as the page
/// headline, last word in bold (where the mockup greets the user).
class _StateHeadline extends StatelessWidget {
  const _StateHeadline({required this.snapshot});

  final SyncSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final isConnected = snapshot.connectionState == 'Connected';
    final camera = SetupScope.cameraOf(context).shortName;
    // "Connected to a6400", "Looking for your a6400", "Sync blocked",
    // "Sync stopped".
    final (lead, strong) = isConnected
        ? (l.headConnectedLead, camera)
        : switch (snapshot.phase) {
            CameraPhase.off => (l.headStoppedLead, l.headStoppedStrong),
            CameraPhase.failing => (l.headStoppedLead, l.headBlockedStrong),
            _ => (l.headWaitingLead, camera),
          };
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: lead,
            style: const TextStyle(
              fontWeight: FontWeight.w400,
              letterSpacing: -0.4,
            ),
          ),
          TextSpan(text: strong),
        ],
      ),
      style: LabType.headline,
    );
  }
}

/// The camera as a product card: camera centered over the orange disc,
/// model and connection under it, synced count on the right.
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

  @override
  Widget build(BuildContext context) {
    final phase = snapshot.phase;
    final camera = SetupScope.cameraOf(context);
    final String line;
    if (phase != CameraPhase.off) {
      line = context.l10n.cameraState(snapshot);
    } else if (camera.supported) {
      line = context.l10n.cardTapToStart;
    } else {
      line = context.l10n.cardNoWifiSync;
    }
    final transferring = snapshot.activeFile.isNotEmpty;
    final progress = snapshot.progress.clamp(0.0, 1.0);

    return Material(
      color: LabColors.surface,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.xs,
                Space.xs,
                Space.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        // Speed only while a photo is coming in.
                        child: Text(
                          transferring
                              ? LabFormat.speed(context, snapshot.speedMbps)
                              : '',
                          maxLines: 1,
                          style: LabType.code.copyWith(
                            fontSize: 11,
                            color: transferring
                                ? LabColors.inkSoft
                                : LabColors.muted,
                          ),
                        ),
                      ),
                      RoundIconButton(
                        glyph: LabGlyph.arrowUpRight,
                        tooltip: context.l10n.tooltipSyncDetails,
                        onPressed: onOpenDetails,
                        size: 34,
                      ),
                    ],
                  ),
                  LayoutBuilder(
                    builder: (ctx, c) => Center(
                      child: CameraArt(
                        width: math.min(c.maxWidth * 0.7, 300),
                        asset: camera.localAsset,
                        prism: camera.prism,
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Padding(
                    padding: const EdgeInsets.only(right: Space.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(camera.code, style: LabType.product),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  CameraStatusDot(phase: phase),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      line,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: LabType.label.copyWith(
                                        fontSize: 13,
                                        color: LabColors.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: Space.sm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            AnimatedValueText(
                              '$totalCount',
                              style: LabType.product,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              context.l10n.syncedLabel,
                              style: LabType.caption,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Transfer progress as a hairline along the card's top edge.
            if (transferring)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: EasedProgress(
                  value: progress,
                  builder: (_, v) =>
                      LinearProgressIndicator(value: v, minHeight: 2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
