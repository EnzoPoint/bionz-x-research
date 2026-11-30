import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/mods_models.dart';
import '../models/sync_models.dart';
import '../onboarding/camera_detection.dart';
import '../onboarding/camera_identity.dart';
import '../onboarding/setup_store.dart';
import '../services/mods_bridge.dart';
import '../services/phone_mods_bridge.dart';
import '../services/usb_mods_bridge.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_status.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'device_screen.dart';
import 'gallery_tab.dart';
import 'home_tab.dart';
import 'looks_tab.dart';
import 'mods_tab.dart';
import 'phone_mods_controller.dart';
import 'settings_tab.dart';
import 'snapseed_editor_screen.dart';

/// App shell: owns the sync state and hands it to five tabs
/// (Home, Looks, Gallery, Mods, Settings). The data flow is the one the
/// single screen had before; the tabs only re-arrange it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.bridge,
    this.modsBridge,
    this.phoneModsBridge,
  });

  final SyncBridge bridge;

  /// The camera for the Mods tab. When null: the read-only USB scan on
  /// Android, a [FakeModsBridge] ("cannot read the camera") elsewhere.
  final ModsBridge? modsBridge;

  /// The phone's mod files and install (the native channels when null).
  final PhoneModsBridge? phoneModsBridge;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<LabNavItem> _tabs(AppLocalizations l) => [
    LabNavItem(l.navHome, LabGlyph.home),
    LabNavItem(l.navLooks, LabGlyph.canister),
    LabNavItem(l.navGallery, LabGlyph.gallery),
    LabNavItem(l.navMods, LabGlyph.mods),
    LabNavItem(l.navSettings, LabGlyph.settings),
  ];

  /// Kept here so the Mods tab keeps its catalog and section between visits.
  late final ModsController _mods = ModsController(
    widget.modsBridge ??
        (Platform.isAndroid ? UsbModsBridge() : FakeModsBridge()),
    phoneMods: switch (widget.phoneModsBridge) {
      final b? => PhoneModsController(b),
      null => null,
    },
  );

  SyncSnapshot _snapshot = const SyncSnapshot();
  SyncConfig _config = const SyncConfig();
  LookCatalog _catalog = LookCatalog.fallbackDefaults();
  Set<String> _gradedNames = const {};
  bool _batteryExempt = true;
  bool _busyPreset = false;
  int _tab = 0;
  List<CameraHistory> _history = const [];

  /// Which camera's photos to show: null for the connected (or last)
  /// camera, '*' for every camera, otherwise a camera id.
  String? _cameraFilter;

  /// The shown camera's own newest photos, read per camera so they do not
  /// depend on the 50 newest photos of all cameras.
  List<SyncedFile>? _cameraFiles;
  String? _cameraFilesId;

  final Map<String, Uint8List> _thumbCache = {};
  final Map<String, String> _thumbSig = {};
  final Set<String> _thumbLoading = {};

  StreamSubscription<SyncSnapshot>? _sub;

  /// The last USB read noted as the camera (see [_noteUsbRead]).
  ModsCameraStatus? _usbNoted;

  @override
  void initState() {
    super.initState();
    _mods.addListener(_noteUsbRead);
    _loadInitial();
    _sub = widget.bridge.events.listen((snap) {
      if (!mounted) return;
      final prev = _snapshot;
      setState(() => _snapshot = snap);
      _maybeAnswerSyncNow(snap, prev);
      _prefetchThumbnails(snap.recentFiles);
      _prefetchCameraPreviews(snap.cameraTilesBeside(snap.recentFiles));
      if (snap.syncedCount != prev.syncedCount ||
          snap.gradedCount != prev.gradedCount) {
        _refreshGradedPhotos();
        _refreshHistory();
      } else if (_newestKey(snap) != _newestKey(prev)) {
        _refreshCameraFiles();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _mods.removeListener(_noteUsbRead);
    _mods.dispose();
    super.dispose();
  }

  /// The Mods tab read the camera over USB (read only): its model, from
  /// GetModelInfo, its firmware, from the updater's QUERY_VERSION, and its
  /// build, from the libInfraFsys.so fingerprint, are the camera's: the
  /// scan's CameraFacts (ScanReport "camera"), the one contract both the
  /// Mods tab and the camera page read (see CameraIdentities.fromUsb). Only
  /// an identity read positively (model and product code) counts, as for
  /// the phone's install (identityConfirmed); a build counts only when the
  /// fingerprint table names it.
  void _noteUsbRead() {
    final s = _mods.status;
    if (s == null || identical(s, _usbNoted) || !s.readOverUsb) return;
    _usbNoted = s;
    final facts = s.usb?.camera;
    if (facts == null || !facts.identityRead) return;
    noteCameraReading(
      context,
      CameraIdentities.fromUsb(
        model: facts.model,
        firmware: facts.firmware,
        fingerprint: facts.fingerprint,
        build: facts.buildStatus == BuildStatus.known ? facts.build : null,
        seenAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> _loadInitial() async {
    final results = await Future.wait([
      widget.bridge.getSnapshot(),
      widget.bridge.getConfig(),
      widget.bridge.isIgnoringBatteryOptimizations(),
      widget.bridge.getLookCatalog(),
      widget.bridge.getGradedPhotos(),
    ]);
    if (!mounted) return;
    final snap = results[0] as SyncSnapshot;
    setState(() {
      _snapshot = snap;
      _config = results[1] as SyncConfig;
      _batteryExempt = results[2] as bool;
      _catalog = results[3] as LookCatalog;
      _gradedNames = results[4] as Set<String>;
    });
    _prefetchThumbnails(snap.recentFiles);
    _prefetchCameraPreviews(snap.cameraTilesBeside(snap.recentFiles));
    _refreshHistory();
  }

  Future<void> _refreshHistory() async {
    final history = await widget.bridge.getCameraHistory();
    if (!mounted) return;
    setState(() => _history = history);
    _refreshCameraFiles();
  }

  /// Changes when a photo arrives or the newest one is replaced (instant
  /// preview, then the RAW), or when another camera connects.
  static String _newestKey(SyncSnapshot s) {
    final f = s.recentFiles.isEmpty ? null : s.recentFiles.first;
    return '${s.cameraId}|${f?.dcfName}|${f?.crc32Hex}|${f?.sizeBytes}';
  }

  /// Camera whose own photo list is needed, or null when every photo shows.
  String? get _filteredCameraId => _history.length > 1 ? _shownCameraId : null;

  Future<void> _refreshCameraFiles() async {
    final id = _filteredCameraId;
    final files = id == null
        ? null
        : await widget.bridge.getRecentFiles(cameraId: id);
    if (!mounted || id != _filteredCameraId) return;
    setState(() {
      _cameraFiles = files;
      _cameraFilesId = id;
    });
    if (files != null) _prefetchThumbnails(files);
  }

  void _selectCamera(String? filter) {
    setState(() => _cameraFilter = filter);
    _refreshCameraFiles();
  }

  /// The camera shown by default: the one connected now, else the one that
  /// synced last.
  String? get _currentCameraId {
    if (_snapshot.cameraId.isNotEmpty) return _snapshot.cameraId;
    if (_history.isNotEmpty) return _history.first.cameraId;
    final files = _snapshot.recentFiles;
    return files.isEmpty ? null : files.first.cameraId;
  }

  String? get _shownCameraId =>
      _cameraFilter == '*' ? null : (_cameraFilter ?? _currentCameraId);

  List<SyncedFile> get _shownFiles {
    final id = _filteredCameraId;
    final files = _snapshot.recentFiles;
    if (id == null) return files;
    final own = _cameraFiles;
    if (own != null && _cameraFilesId == id) return own;
    // Until the camera's own list arrives (or without one).
    return files.where((f) => f.cameraId == id).toList(growable: false);
  }

  /// Files still on the connected camera, beside the photos shown: only
  /// while the sync runs and that camera's photos are shown (or every
  /// camera's).
  List<CameraQueueItem> get _shownCameraItems {
    if (!_snapshot.serviceRunning) return const [];
    final filter = _cameraFilter;
    if (filter != null && filter != '*' && filter != _snapshot.cameraId) {
      return const [];
    }
    return _snapshot.cameraTilesBeside(_shownFiles);
  }

  int get _shownCount {
    final id = _shownCameraId;
    if (id != null && _history.length > 1) {
      for (final h in _history) {
        if (h.cameraId == id) return h.count;
      }
      return _shownFiles.length;
    }
    return _snapshot.syncedCount > 0
        ? _snapshot.syncedCount
        : _snapshot.recentFiles.length;
  }

  Future<void> _forgetCamera(String cameraId) async {
    final history = await widget.bridge.forgetCamera(cameraId);
    if (!mounted) return;
    setState(() {
      _history = history;
      if (_cameraFilter == cameraId) _cameraFilter = null;
    });
    _refreshCameraFiles();
  }

  Future<void> _clearHistory() async {
    final history = await widget.bridge.clearSyncHistory();
    if (!mounted) return;
    setState(() {
      _history = history;
      _cameraFilter = null;
    });
    _refreshCameraFiles();
  }

  Future<void> _refreshGradedPhotos() async {
    final graded = await widget.bridge.getGradedPhotos();
    if (!mounted) return;
    setState(() => _gradedNames = graded);
  }

  Future<void> _refreshBattery() async {
    final exempt = await widget.bridge.isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() => _batteryExempt = exempt);
  }

  /// Loads missing thumbnails, and reloads one when its file changed (the
  /// instant preview replaced by the full RAW). The current thumbnail stays
  /// on screen until the new one arrives, so the tile never goes blank.
  /// In-flight loads are tracked per file version, not per name. Every
  /// photo listed (the phone lists at most 50, SyncStore.recentFiles) gets
  /// one: a saved photo's thumbnail is read from the phone, whatever the
  /// camera is doing.
  void _prefetchThumbnails(List<SyncedFile> files) {
    for (final f in files) {
      _loadThumb(f.dcfName, '${f.crc32Hex}:${f.sizeBytes}');
    }
  }

  /// Thumbnails of the camera's previews (live gallery), as they arrive, in
  /// a slot of their own ([CameraQueueItem.thumbKey]): a photo still on the
  /// camera never takes, nor keeps reloading, the thumbnail of a saved
  /// photo of the same name.
  void _prefetchCameraPreviews(List<CameraQueueItem> items) {
    for (final c in items.where((c) => c.hasPreview).take(60)) {
      _loadThumb(c.thumbKey, 'preview:${c.sizeBytes}', request: c.key);
    }
  }

  /// [slot]: where the thumbnail is kept; [request]: what the phone is asked
  /// for (the slot itself when null).
  void _loadThumb(String slot, String sig, {String? request}) {
    final stale = _thumbSig[slot] != sig;
    if (stale) _thumbSig[slot] = sig;
    final loadKey = '$slot|$sig';
    if ((!stale && _thumbCache.containsKey(slot)) ||
        _thumbLoading.contains(loadKey)) {
      return;
    }
    _thumbLoading.add(loadKey);
    widget.bridge.loadPhotoThumbnail(request ?? slot).then((bytes) {
      _thumbLoading.remove(loadKey);
      if (!mounted || bytes == null) return;
      // Ignore a late answer for a version that has since been replaced.
      if (_thumbSig[slot] != sig) return;
      setState(() => _thumbCache[slot] = bytes);
    });
  }

  Uint8List? _thumbFor(String dcfName) => _thumbCache[dcfName];

  /// A "Sync now" is waiting for the camera's answer.
  bool _awaitingSyncNow = false;

  /// "Sync now" with feedback: the camera's answer shows as a short message;
  /// while it looks for the camera, say so at once.
  void _syncNow() {
    final phase = _snapshot.phase;
    if (phase != CameraPhase.connected && phase != CameraPhase.receiving) {
      _showMessage(context.l10n.syncNowNotConnected);
    } else {
      _awaitingSyncNow = true;
    }
    widget.bridge.syncNow();
  }

  void _maybeAnswerSyncNow(SyncSnapshot snap, SyncSnapshot prev) {
    if (!_awaitingSyncNow) return;
    if (snap.syncNowAnswered <= prev.syncNowAnswered) return;
    if (snap.syncNowAnswered < snap.syncNowAsked) return;
    _awaitingSyncNow = false;
    final l = context.l10n;
    _showMessage(
      snap.syncNowComing == 0
          ? l.syncNowNothing
          : l.syncNowComing(snap.syncNowComing),
    );
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// A camera tile: its preview opens in the editor (which moves to the full
  /// file when that arrives); without a preview there is nothing to open yet.
  void _openCameraItem(CameraQueueItem item) {
    if (item.hasPreview && _thumbFor(item.thumbKey) != null) {
      _openEditor(item.asPreviewFile(_snapshot.cameraId));
      return;
    }
    final l = context.l10n;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.liveStillOnCamera(fileStem(item.dcfName))),
          action: item.canAsk
              ? SnackBarAction(
                  label: l.liveGetItNow,
                  onPressed: () => _getItNow(item),
                )
              : null,
        ),
      );
  }

  /// "Get it now" (a long press on a camera tile): that photo goes first.
  /// When the camera sends its photos strictly in order and the preview is
  /// already here, nothing can come sooner: say so instead.
  void _getItNow(CameraQueueItem item) {
    if (item.state != CameraItemState.onCamera) return;
    final l = context.l10n;
    final stem = fileStem(item.dcfName);
    if (item.canAsk) widget.bridge.getItNow(item.key);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            item.canAsk || item.priority
                ? l.liveGetItNowQueued(stem)
                : l.liveInOrder(stem),
          ),
        ),
      );
  }

  Future<void> _selectAutoApply(String? presetId) async {
    if (_busyPreset) return;
    setState(() => _busyPreset = true);
    try {
      final updated = await widget.bridge.setAutoApplyPreset(presetId);
      if (!mounted) return;
      setState(() => _catalog = updated);
    } finally {
      if (mounted) setState(() => _busyPreset = false);
    }
  }

  Future<void> _openEditor(SyncedFile file) async {
    final activePreset = _catalog.findPreset(_catalog.autoApplyPresetId);
    final exported = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SnapseedEditorScreen(
          bridge: widget.bridge,
          file: file,
          initialCatalog: _catalog,
          initialPreset: activePreset,
          onCatalogChanged: (cat) => setState(() => _catalog = cat),
          // A preview opened from a camera tile keeps its thumbnail in the
          // camera's slot (CameraQueueItem.thumbKey).
          placeholder:
              _thumbFor(file.dcfName) ?? _thumbFor('camera:${file.dcfName}'),
          heroTag: photoHeroTag(file.dcfName),
        ),
      ),
    );
    if (!mounted) return;
    final cat = await widget.bridge.getLookCatalog();
    final graded = await widget.bridge.getGradedPhotos();
    if (!mounted) return;
    setState(() {
      _catalog = cat;
      _gradedNames = graded;
    });
    if (exported == true) {
      _prefetchThumbnails(_snapshot.recentFiles);
    }
  }

  Future<void> _exportWithActive(SyncedFile file, LookPreset active) async {
    final res = await widget.bridge.exportGradedPhoto(file.dcfName, active);
    await _refreshGradedPhotos();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.localPath.isNotEmpty
              ? context.l10n.exportedTo(res.localPath, res.elapsedMs)
              : context.l10n.exportComplete,
        ),
      ),
    );
  }

  Future<void> _showPhotoActions(SyncedFile file) async {
    final active = _catalog.findPreset(_catalog.autoApplyPresetId);
    final l = context.l10n;
    await showFloatingSheet<void>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 56,
                  child: PhotoThumb(bytes: _thumbFor(file.dcfName)),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.dcfName,
                        style: LabType.code.copyWith(
                          fontSize: 14,
                          color: LabColors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l.photoInfo(
                          LabFormat.decimal(context, file.sizeMb),
                          file.isRaw ? l.kindRaw : l.kindJpeg,
                        ),
                        style: LabType.caption.copyWith(
                          fontFeatures: LabType.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            DividerLabel(l.actionsLabel),
            const SizedBox(height: Space.sm),
            SheetOption(
              glyph: LabGlyph.sliders,
              title: l.editInLookLab,
              onTap: () {
                Navigator.of(ctx).pop();
                _openEditor(file);
              },
            ),
            if (active != null) ...[
              const SizedBox(height: Space.xs),
              SheetOption(
                glyph: LabGlyph.download,
                title: l.exportWith(active.name),
                detail: l.exportWithDetail,
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _exportWithActive(file, active);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _openSyncDetails() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StreamBuilder<SyncSnapshot>(
          stream: widget.bridge.events,
          initialData: _snapshot,
          builder: (ctx, snap) => DeviceScreen(
            bridge: widget.bridge,
            snapshot: snap.data ?? _snapshot,
            batteryExempt: _batteryExempt,
            onBatteryRefresh: _refreshBattery,
            thumbFor: _thumbFor,
          ),
        ),
      ),
    );
  }

  /// Same rule as the old Live Sync header: open details while the service
  /// runs, start it otherwise.
  void _onCameraCardTap() {
    if (_snapshot.serviceRunning) {
      _openSyncDetails();
    } else {
      _startSync();
    }
  }

  /// Starts the sync. For a camera WiFiSync is not built for, the camera
  /// page opens instead: it says why no photo can come, and offers to
  /// change the camera or to sync anyway.
  void _startSync() {
    final camera = SetupScope.read(context)?.camera;
    if (camera != null && !camera.supported) {
      _openSyncDetails();
      return;
    }
    widget.bridge.startService();
  }

  @override
  Widget build(BuildContext context) {
    // Unfolded phone in landscape and other wide windows: a left rail keeps
    // the height for content. Otherwise the bottom bar of the mockup.
    final rail = MediaQuery.sizeOf(context).width >= Breakpoints.rail;
    void select(int i) => setState(() => _tab = i);
    if (rail) {
      return Scaffold(
        body: Row(
          children: [
            LabNavRail(
              items: _tabs(context.l10n),
              index: _tab,
              onSelect: select,
            ),
            Expanded(
              child: SafeArea(left: false, bottom: false, child: _buildTab()),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: _buildTab()),
      bottomNavigationBar: LabBottomNav(
        items: _tabs(context.l10n),
        index: _tab,
        onSelect: select,
      ),
    );
  }

  /// The current tab, cross-faded with a slight rise when it changes.
  Widget _buildTab() {
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.015),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_tab), child: _tabContent()),
    );
  }

  Widget _tabContent() {
    switch (_tab) {
      case 1:
        return LooksTab(
          catalog: _catalog,
          files: _shownFiles,
          gradedNames: _gradedNames,
          thumbFor: _thumbFor,
          onSelectAutoApply: _selectAutoApply,
          onOpenPhoto: _openEditor,
          onPhotoActions: _showPhotoActions,
        );
      case 2:
        return GalleryTab(
          snapshot: _snapshot,
          files: _shownFiles,
          totalCount: _shownCount,
          history: _history,
          currentCameraId: _currentCameraId,
          cameraFilter: _cameraFilter,
          onSelectCamera: _selectCamera,
          cameraItems: _shownCameraItems,
          onCameraItemTap: _openCameraItem,
          onCameraItemLongPress: _getItNow,
          gradedNames: _gradedNames,
          thumbFor: _thumbFor,
          onOpenPhoto: _openEditor,
          onPhotoActions: _showPhotoActions,
          onStartService: _startSync,
          onSyncNow: _syncNow,
        );
      case 3:
        return ModsTab(controller: _mods);
      case 4:
        return SettingsTab(
          bridge: widget.bridge,
          config: _config,
          batteryExempt: _batteryExempt,
          snapshot: _snapshot,
          onConfigSaved: (cfg) => setState(() => _config = cfg),
          onBatteryRefresh: _refreshBattery,
          history: _history,
          currentCameraId: _currentCameraId,
          onForgetCamera: _forgetCamera,
          onClearHistory: _clearHistory,
        );
      default:
        return HomeTab(
          snapshot: _snapshot,
          files: _shownFiles,
          totalCount: _shownCount,
          otherCameras: _history.length > 1 ? _history.length - 1 : 0,
          catalog: _catalog,
          gradedNames: _gradedNames,
          thumbFor: _thumbFor,
          onCameraTap: _onCameraCardTap,
          cameraItems: _shownCameraItems,
          onCameraItemTap: _openCameraItem,
          onCameraItemLongPress: _getItNow,
          onOpenDetails: _openSyncDetails,
          onSelectAutoApply: _selectAutoApply,
          onOpenPhoto: _openEditor,
          onPhotoActions: _showPhotoActions,
          onSeeAll: () => setState(() => _tab = 2),
          // Settings (the fifth tab, after Mods) opens on Camera connection.
          onConnectCamera: () => setState(() => _tab = 4),
          onStartService: _startSync,
          onSyncNow: _syncNow,
        );
    }
  }
}
