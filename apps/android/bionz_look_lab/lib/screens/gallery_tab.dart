import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/card_models.dart';
import '../models/library.dart';
import '../models/sync_models.dart';
import '../onboarding/setup_store.dart';
import '../ui/camera_status.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/photo_widgets.dart';
import '../ui/sync_mode_widgets.dart';
import '../ui/tokens.dart';

/// Gallery: one library of the camera's card and the phone's photos, by
/// day, each photo with one mark (a camera for a preview, a green check
/// once its full file is on the phone, a clock while it waits, its share
/// while it arrives). On top: the count, the connection in one line, and a
/// card with what is not on the phone yet and "Download all", which turns
/// into the progress while files come. The Downloads button right of the
/// title opens the list of files. A tap on a photo opens the editor, a
/// long press its sheet (download its JPEG, RAW or both). The number of
/// columns follows the width (about 120 dp a photo, at least three).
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
    this.cameraItems = const [],
    this.onCameraItemTap,
    this.onCameraItemLongPress,
    this.cardCameraId,
    this.cardPhotos = const [],
    this.cardFilter = const CardFilter(),
    this.onCardFilter,
    this.cardThumbFor,
    this.onCardPhotoTap,
    this.onCardPhotoLongPress,
    this.onDownloadCardPhotos,
    this.downloads,
    this.onOpenDownloads,
    this.onRefresh,
    this.mediaSwitch,
  });

  /// Photo or Video, under the title (null: photos only).
  final Widget? mediaSwitch;

  /// A pull at the top: the camera is looked at again (photos deleted on
  /// it leave "on the camera"); the spinner stays until the future ends.
  final Future<void> Function()? onRefresh;

  /// The camera whose card [cardPhotos] are.
  final String? cardCameraId;

  /// The card's photos, newest first (empty: no card known).
  final List<CardPhoto> cardPhotos;
  final CardFilter cardFilter;
  final ValueChanged<CardFilter>? onCardFilter;
  final Uint8List? Function(CardPhoto)? cardThumbFor;

  /// Opens the editor on the photo.
  final ValueChanged<CardPhoto>? onCardPhotoTap;

  /// The photo's sheet: edit, or download its JPEG, RAW or both.
  final ValueChanged<CardPhoto>? onCardPhotoLongPress;

  /// "Download all": the card's photos that are not on the phone.
  final ValueChanged<List<CardPhoto>>? onDownloadCardPhotos;

  /// Pause / Resume and Cancel of the files asked for.
  final DownloadControls? downloads;

  /// The Downloads sheet, over the gallery.
  final VoidCallback? onOpenDownloads;

  final SyncSnapshot snapshot;
  final List<SyncedFile> files;
  final List<CameraQueueItem> cameraItems;
  final ValueChanged<CameraQueueItem>? onCameraItemTap;
  final ValueChanged<CameraQueueItem>? onCameraItemLongPress;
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
    final s = snapshot;
    final shownId = cameraFilter == '*'
        ? null
        : (cameraFilter ?? currentCameraId);
    final downloadState = DownloadState.of(s);
    final library = Library.build(
      card: cardPhotos,
      cameraId: cardCameraId,
      files: files,
      queue: cameraItems,
      downloads: downloadState,
      filter: cardFilter,
    );
    final everything = Library.build(
      card: cardPhotos,
      cameraId: cardCameraId,
      files: files,
      queue: cameraItems,
      downloads: downloadState,
    );
    final progress = BatchProgress.of(s);
    // "Download all": every photo of the card not on the phone, whatever
    // the filters show; with a camera without a catalog, what its queue
    // lists.
    final queueOnly = s.queueOnly;
    final toDownload = cardPhotos
        .map((p) => p.sendable(queueOnly: queueOnly))
        .where((p) => p.filesFor(CardPick.both).isNotEmpty && !p.requested)
        .toList(growable: false);
    final failed = DownloadLists.of(s, cardPhotos).failed.length;
    final camera = SetupScope.cameraOf(context).shortName;
    // The count says what the gallery shows: the card's photos and the
    // phone's photos the card does not list; nothing at all, no count.
    final String? countText;
    if (everything.isEmpty && totalCount == 0) {
      countText = null;
    } else if (cardPhotos.isEmpty) {
      countText = l.galleryCountPhone(totalCount);
    } else {
      final onPhone = cardPhotos.where((p) => p.onPhone).length;
      countText = l.galleryCount(
        everything.cardPhotos + everything.phoneOnly,
        onPhone + everything.phoneOnly,
      );
    }
    // A photo waits its turn: the legend says the clock too.
    final someWait =
        progress != null ||
        library.queue.isNotEmpty ||
        everything.items.any(
          (i) =>
              i is CardItem &&
              (i.mark == TileMark.waiting || i.mark == TileMark.upNext),
        );
    return LayoutBuilder(
      builder: (ctx, c) {
        final width = c.maxWidth.clamp(0.0, 1100.0);
        final side = (c.maxWidth - width) / 2 + Space.gutter;
        final columns = ((width - 2 * Space.gutter) / 120).floor().clamp(3, 8);
        const grid = 4.0;
        final delegate = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: grid,
          mainAxisSpacing: grid,
        );
        Widget header(String text) => SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 14, side, Space.xs),
          sliver: SliverToBoxAdapter(child: DayHeader(text)),
        );
        Widget gridOf(List<Widget> tiles) => SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverGrid(
            gridDelegate: delegate,
            delegate: SliverChildListDelegate(tiles),
          ),
        );
        final slivers = <Widget>[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, Space.xs, side, 0),
            sliver: SliverToBoxAdapter(
              child: _Header(
                snapshot: s,
                camera: camera,
                countText: countText,
                history: history,
                currentCameraId: currentCameraId,
                cameraFilter: cameraFilter,
                shownId: shownId,
                onSelectCamera: onSelectCamera,
                // Photos of a card list kept from a WiFiSync with a
                // catalog, which this one cannot send.
                needsCatalog: queueOnly && cardPhotos.any((p) => p.outOfQueue),
                progress: progress,
                onOpenDownloads: onOpenDownloads,
                onStartService: onStartService,
              ),
            ),
          ),
          if (mediaSwitch case final media?)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, 0),
              sliver: SliverToBoxAdapter(child: media),
            ),
          if (progress != null || toDownload.isNotEmpty || failed > 0)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (progress != null || toDownload.isNotEmpty)
                      GallerySummaryCard(
                        progress: progress,
                        toDownload: toDownload,
                        bytesPerSec: s.measuredRate,
                        onDownloadAll: onDownloadCardPhotos == null
                            ? null
                            : () => onDownloadCardPhotos!(toDownload),
                        onSeeList: onOpenDownloads ?? () {},
                        onPauseResume: downloads?.onPauseResume,
                      ),
                    if (failed > 0)
                      FailedLine(
                        count: failed,
                        onTap: onOpenDownloads ?? () {},
                      ),
                  ],
                ),
              ),
            ),
          if (cardPhotos.isNotEmpty && onCardFilter != null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, 0),
              sliver: SliverToBoxAdapter(
                child: CardFilterBar(
                  filter: cardFilter,
                  protectionKnown: CardFilter.protectionKnown(cardPhotos),
                  onChanged: onCardFilter!,
                ),
              ),
            ),
          if (!everything.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, 0),
              sliver: SliverToBoxAdapter(
                child: MarkLegend(downloading: someWait),
              ),
            ),
          if (library.queue.isNotEmpty) ...[
            header(l.liveOnCamera(library.queue.length)),
            gridOf([
              for (final q in library.queue) _queueTile(context, q.item),
            ]),
          ],
          for (final day in library.byDay()) ...[
            header(l.dayHeader(dayLabel(context, day.day), day.items.length)),
            gridOf([for (final item in day.items) _tile(context, item)]),
          ],
          if (everything.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.md, side, 0),
              sliver: SliverToBoxAdapter(
                child: MaxWidth(
                  child: EmptyPhotosState(
                    hint: l.emptyHintGallery,
                    serviceRunning: s.serviceRunning,
                    syncBusy: s.syncNowBusy,
                    onStartService: onStartService,
                    onSyncNow: onSyncNow,
                  ),
                ),
              ),
            )
          else if (library.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, Space.md, side, 0),
              sliver: SliverToBoxAdapter(
                child: Text(l.cardNoMatch, style: LabType.caption),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
        ];
        final view = CustomScrollView(
          // A pull works even when the photos fill less than the screen.
          physics: onRefresh == null
              ? null
              : const AlwaysScrollableScrollPhysics(),
          slivers: slivers,
        );
        final refresh = onRefresh;
        if (refresh == null) return view;
        return RefreshIndicator(
          key: const ValueKey('galleryRefresh'),
          onRefresh: refresh,
          child: view,
        );
      },
    );
  }

  Widget _tile(BuildContext context, LibraryItem item) {
    final l = context.l10n;
    switch (item) {
      case CardItem(:final photo, :final mark, :final progress):
        final stem = photo.stem;
        return LibraryTile(
          key: ValueKey('card:${photo.key}'),
          bytes: cardThumbFor?.call(photo),
          mark: mark,
          progress: progress,
          small: photo.smallPreview,
          label: switch (mark) {
            TileMark.preview => l.liveTileOnCamera(stem),
            TileMark.onPhone => l.cardTileOnPhone(stem),
            TileMark.waiting => l.tileWaiting(stem),
            TileMark.upNext => l.tileUpNext(stem),
            TileMark.downloading => l.tileDownloading(
              stem,
              (progress * 100).round(),
            ),
            TileMark.failed => l.tileFailed(stem),
          },
          onTap: () => onCardPhotoTap?.call(photo),
          onLongPress: () => onCardPhotoLongPress?.call(photo),
        );
      case PhoneItem(:final file):
        return LibraryTile(
          key: ValueKey(file.dcfName),
          heroTag: photoHeroTag(file.dcfName),
          bytes: thumbFor(file.dcfName),
          mark: TileMark.onPhone,
          label: l.cardTileOnPhone(fileStem(file.dcfName)),
          onTap: () => onOpenPhoto(file),
          onLongPress: () => onPhotoActions(file),
        );
      case QueueItem(:final item):
        return _queueTile(context, item);
    }
  }

  /// A file of the camera's queue the card does not list: its preview
  /// once it has come, its share while it arrives, "Up next" when asked.
  Widget _queueTile(BuildContext context, CameraQueueItem item) {
    final l = context.l10n;
    final stem = fileStem(item.dcfName);
    final (mark, label) = switch (item.state) {
      CameraItemState.receiving => (
        TileMark.downloading,
        l.tileDownloading(stem, (item.progress * 100).round()),
      ),
      CameraItemState.saving ||
      CameraItemState.landed => (TileMark.onPhone, l.cardTileOnPhone(stem)),
      CameraItemState.onCamera when item.priority => (
        TileMark.upNext,
        l.tileUpNext(stem),
      ),
      // The queue lists only files whose full file is coming.
      CameraItemState.onCamera => (TileMark.waiting, l.tileWaiting(stem)),
    };
    return LibraryTile(
      key: ValueKey('camera:${item.key}'),
      heroTag: photoHeroTag(item.dcfName),
      bytes: item.hasPreview ? thumbFor(item.thumbKey) : null,
      mark: mark,
      progress: item.progress,
      label: label,
      onTap: () => onCameraItemTap?.call(item),
      onLongPress: () => onCameraItemLongPress?.call(item),
    );
  }
}

/// The top of the gallery: the title and the Downloads button, the count of
/// photos, the cameras (when several), and the connection in one line,
/// with the hints that matter now in plain words.
class _Header extends StatelessWidget {
  const _Header({
    required this.snapshot,
    required this.camera,
    required this.countText,
    required this.history,
    required this.currentCameraId,
    required this.cameraFilter,
    required this.shownId,
    required this.onSelectCamera,
    required this.needsCatalog,
    required this.progress,
    required this.onOpenDownloads,
    required this.onStartService,
  });

  final SyncSnapshot snapshot;
  final String camera;

  /// "9 photos · 3 on the phone"; null with no photo at all.
  final String? countText;
  final List<CameraHistory> history;
  final String? currentCameraId;
  final String? cameraFilter;
  final String? shownId;
  final ValueChanged<String?> onSelectCamera;
  final bool needsCatalog;
  final BatchProgress? progress;
  final VoidCallback? onOpenDownloads;
  final VoidCallback onStartService;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = snapshot;
    final p = progress;
    Widget note(String text, {String? key, bool warn = false}) => Padding(
      padding: const EdgeInsets.only(top: Space.xxs),
      child: Text(
        text,
        key: key == null ? null : ValueKey(key),
        style: LabType.caption.copyWith(color: warn ? LabColors.warning : null),
      ),
    );
    final connected = s.serviceRunning && s.connectionState == 'Connected';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(l.galleryTitle, style: LabType.headline)),
            DownloadsButton(
              left: p?.left ?? 0,
              fraction: p?.fraction ?? 0,
              onTap: onOpenDownloads ?? () {},
            ),
          ],
        ),
        if (countText case final count?)
          Text(
            count,
            key: const ValueKey('galleryCount'),
            style: LabType.caption.copyWith(fontFeatures: LabType.tabular),
          ),
        if (history.length > 1) ...[
          const SizedBox(height: Space.xs),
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
                    selected: cameraFilter != '*' && shownId == h.cameraId,
                    onTap: () => onSelectCamera(
                      h.cameraId == currentCameraId ? null : h.cameraId,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                LabChip(
                  label: l.chipAllCameras(
                    history.fold<int>(0, (n, h) => n + h.count),
                  ),
                  selected: cameraFilter == '*',
                  onTap: () => onSelectCamera('*'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.xxs),
        GalleryStatusLine(
          snapshot: s,
          camera: camera,
          vowel: vowelOf(camera),
          onStartService: onStartService,
        ),
        if (s.phoneWifiOff)
          note(l.cameraLinkWifiOff)
        else if (s.cameraMayBeAsleep)
          note(l.cameraLinkAsleepHint),
        if (connected && s.suspendUnprotected)
          note(
            l.syncSuspendUnprotected,
            key: 'syncSuspendUnprotected',
            warn: true,
          ),
        if (s.serviceRunning && s.live.unreadable > 0)
          note(l.liveUnreadable(s.live.unreadable), warn: true),
        if (s.queueOnly) ...[
          note(l.cardNoCatalog, key: 'cardNoCatalog'),
          if (needsCatalog) note(l.cardNeedsCatalog, key: 'cardNeedsCatalog'),
        ] else if (s.serviceRunning &&
            s.catalog != true &&
            s.queueLen > 0 &&
            p == null)
          // The queue sends the RAW of a pair (not so with a catalog).
          note(l.syncRawJpegNote),
      ],
    );
  }
}
