import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/card_models.dart';
import '../models/library.dart';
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
import '../services/video_raw_bridge.dart';
import '../ui/camera_status.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/sync_mode_widgets.dart';
import '../ui/tokens.dart';
import 'device_screen.dart';
import 'gallery_tab.dart';
import 'home_tab.dart';
import 'looks_tab.dart';
import 'mods_tab.dart';
import 'phone_mods_controller.dart';
import 'settings_tab.dart';
import 'snapseed_editor_screen.dart';
import 'video_raw/video_gallery.dart';
import 'video_raw/video_raw_controller.dart';

/// App shell: owns the sync state and hands it to five tabs
/// (Home, Looks, Gallery, Mods, Settings). The data flow is the one the
/// single screen had before; the tabs only re-arrange it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.bridge,
    this.modsBridge,
    this.phoneModsBridge,
    this.clipTransfer,
    this.developEngine,
  });

  final SyncBridge bridge;

  /// Gallery › Video: clip sources and the develop engine (the native
  /// channel when null; fakes in tests).
  final ClipTransferBridge? clipTransfer;
  final DevelopEngine? developEngine;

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
  /// Gallery › Video, made the first time it is opened (its channels are
  /// not listened to before).
  bool _galleryVideo = false;
  VideoRawController? _videoRaw;
  VideoRawController get _video => _videoRaw ??= () {
    final platform = PlatformVideoRawBridge();
    return VideoRawController(
      transfer: widget.clipTransfer ?? platform,
      engine: widget.developEngine ?? platform,
    );
  }();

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

  /// The card of the camera shown, through its catalog (sync modes): its
  /// photos newest first, and the gallery's filters for them.
  List<CardPhoto> _cardPhotos = const [];
  String? _cardCameraId;
  CardFilter _cardFilter = const CardFilter();
  Timer? _cardRefresh;
  bool _cardLoading = false;

  CardSyncing? get _card => switch (widget.bridge) {
    final CardSyncing card => card,
    _ => null,
  };

  /// Moves whenever what the Downloads sheet shows may have changed (a
  /// snapshot, the card read again, a thumbnail): the open sheet follows.
  final ValueNotifier<int> _liveTick = ValueNotifier(0);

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
      _liveTick.value++;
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
      if (snap.cardVersion != prev.cardVersion ||
          snap.cameraId != prev.cameraId) {
        _scheduleCardRefresh();
      }
    });
  }

  @override
  void dispose() {
    _cardRefresh?.cancel();
    _sub?.cancel();
    _liveTick.dispose();
    _mods.removeListener(_noteUsbRead);
    _mods.dispose();
    _videoRaw?.dispose();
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
    _refreshCard();
  }

  /// The card changes often while previews arrive: read it again at most
  /// about once a second.
  void _scheduleCardRefresh() {
    if (_cardRefresh?.isActive ?? false) return;
    _cardRefresh = Timer(const Duration(milliseconds: 900), _refreshCard);
  }

  /// Reads the shown camera's card from the phone's ledger (works with the
  /// camera off: the kept previews stay).
  Future<void> _refreshCard() async {
    final card = _card;
    final id = _currentCameraId;
    if (card == null || id == null || _cardLoading) return;
    _cardLoading = true;
    try {
      final files = await card.getCardFiles(id);
      if (!mounted || files == null) return;
      setState(() {
        _cardCameraId = id;
        _cardPhotos = CardPhoto.group(files.where((f) => f.onCard));
      });
      _liveTick.value++;
    } finally {
      _cardLoading = false;
    }
  }

  /// The card's photos to show beside [_shownFiles]: those of the camera
  /// shown (or of every camera, which shows the current one's card).
  List<CardPhoto> get _shownCardPhotos {
    final id = _cameraFilter == '*' ? _currentCameraId : _shownCameraId;
    return id != null && id == _cardCameraId ? _cardPhotos : const [];
  }

  /// The phone's copy of a card photo: among the photos listed, else by
  /// the name it was saved under (a photo older than the ones listed, or
  /// saved before folders, found on the phone when the camera listed it).
  SyncedFile? _syncedOf(CardPhoto p) {
    for (final f in _shownFiles) {
      if (f.cameraId != _cardCameraId) continue;
      for (final c in p.files) {
        if (c.downloaded && c.name == f.cardName && c.folder == f.folder) {
          return f;
        }
      }
    }
    final copy = p.phoneCopy;
    final id = _cardCameraId;
    if (copy == null || id == null) return null;
    return SyncedFile(
      cameraId: id,
      dcfName: copy.phoneName!,
      seqId: 0,
      sizeBytes: copy.sizeBytes,
      crc32Hex: '',
      localPath: '',
      syncedAtMs: 0,
      folder: copy.folder,
      cardName: copy.name,
    );
  }

  /// A card photo's thumbnail: its kept preview, else the phone's copy.
  Uint8List? _cardThumbFor(CardPhoto p) {
    final preview = p.previewFile;
    final card = _card;
    final id = _cardCameraId;
    if (preview != null && card != null && id != null) {
      final slot = 'card:$id:${preview.key}';
      _loadThumb(
        slot,
        'card:${preview.sizeBytes}',
        load: () => card.loadCardPreview(id, preview),
      );
      return _thumbCache[slot];
    }
    final synced = _syncedOf(p);
    if (synced == null) return null;
    _loadThumb(synced.dcfName, '${synced.crc32Hex}:${synced.sizeBytes}');
    return _thumbCache[synced.dcfName];
  }

  bool get _cameraReachable =>
      _snapshot.serviceRunning && _snapshot.connectionState == 'Connected';

  /// What the editor opens for a card photo: the phone's copy when it is
  /// there, else the kept preview (the full file then comes for the
  /// export); null when there is nothing to open yet.
  SyncedFile? _editableOf(CardPhoto photo) {
    final synced = _syncedOf(photo);
    if (synced != null) return synced;
    final preview = photo.previewFile;
    final id = _cardCameraId;
    if (preview == null || id == null) return null;
    return SyncedFile(
      cameraId: id,
      dcfName: preview.key,
      seqId: 0,
      sizeBytes: preview.sizeBytes,
      crc32Hex: 'preview',
      localPath: '',
      syncedAtMs: 0,
      folder: preview.folder,
      cardName: preview.name,
    );
  }

  /// A card photo, tapped: the editor opens at once (on its preview when
  /// the photo is still on the camera). A JPEG-only photo has only a tiny
  /// preview on the camera: its JPEG is asked for at once, and the editor
  /// moves to it when it lands. Without anything to show yet, its sheet.
  void _openCardPhoto(CardPhoto photo) {
    final jpegOnly = photo.raw == null && !photo.onPhone;
    // A camera without a catalog sends only what its queue lists.
    final asked = jpegOnly
        ? _sendable(photo).filesFor(CardPick.jpeg)
        : const <CardFile>[];
    _needFullFiles(asked);
    final file = _editableOf(photo);
    if (file == null) {
      if (asked.isEmpty) _cardPhotoActions(photo);
      return;
    }
    _openEditor(file, placeholder: _cardThumbFor(photo));
  }

  CardPhoto _sendable(CardPhoto photo) =>
      photo.sendable(queueOnly: _snapshot.queueOnly);

  /// The editor's full file for [file] can be asked for: always with a
  /// catalog; without one, when the camera's queue lists it.
  bool _canFetchFull(SyncedFile file) {
    if (!_snapshot.queueOnly) return true;
    for (final p in _cardPhotos) {
      for (final f in p.files) {
        if (f.key == file.cardKey) return f.queued;
      }
    }
    return false;
  }

  void _needFullFiles(List<CardFile> files) {
    final card = _card;
    final id = _cardCameraId;
    if (card == null || id == null || files.isEmpty) return;
    card.requestCardFiles(id, [for (final f in files) f.key]);
  }

  /// A card photo, held: its preview, Edit, and what to download.
  Future<void> _cardPhotoActions(CardPhoto photo) async {
    final card = _card;
    final id = _cardCameraId;
    if (card == null || id == null) return;
    final editable = _editableOf(photo);
    final preview = photo.previewFile;
    // Wide windows: preview and details side by side.
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.wide;
    final pick = await showFloatingSheet<CardPick>(
      context,
      maxWidth: wide ? CardPhotoSheet.wideWidth : Breakpoints.column,
      builder: (ctx) => CardPhotoSheet(
        photo: photo,
        preview: preview == null
            ? Future.value(_cardThumbFor(photo))
            : card.loadCardPreview(id, preview, maxDim: 1080),
        cameraReachable: _cameraReachable,
        bytesPerSec: _snapshot.measuredRate,
        queueOnly: _snapshot.queueOnly,
        onDownload: (p) => Navigator.of(ctx).pop(p),
        onEdit: editable == null
            ? null
            : () {
                Navigator.of(ctx).pop();
                _openEditor(editable, placeholder: _cardThumbFor(photo));
              },
      ),
    );
    if (pick == null || !mounted) return;
    await _askForFiles(_sendable(photo).filesFor(pick), urgent: true);
  }

  /// "Download all files": size and time first, then the files asked for
  /// (Pause holds them, Cancel drops what is left).
  Future<void> _downloadCardPhotos(List<CardPhoto> photos) async {
    final pick = await showFloatingSheet<CardPick>(
      context,
      builder: (ctx) => BatchDownloadSheet(
        photos: photos,
        bytesPerSec: _snapshot.measuredRate,
      ),
    );
    if (pick == null || !mounted) return;
    await _askForFiles([
      for (final p in photos) ...p.filesFor(pick),
    ], urgent: false);
  }

  /// [urgent]: one photo (first, never paused); else "Download all files".
  Future<void> _askForFiles(
    List<CardFile> files, {
    required bool urgent,
  }) async {
    final card = _card;
    final id = _cardCameraId;
    if (card == null || id == null || files.isEmpty) return;
    final reachable = _cameraReachable;
    final n = await card.requestCardFiles(id, [
      for (final f in files) f.key,
    ], urgent: urgent);
    if (!mounted) return;
    final l = context.l10n;
    _showMessage(reachable ? l.cardQueued(n) : l.cardQueuedCameraOff);
    _refreshCard();
  }

  /// Pause / Resume and Cancel of "Download all files" (null without a card).
  DownloadControls? get _downloads {
    final card = _card;
    if (card == null) return null;
    return DownloadControls(
      onPauseResume: () => card.setSyncPaused(!_snapshot.downloadsPaused),
      onCancel: () async {
        final id = _cardCameraId;
        if (id == null) return;
        await card.cancelCardRequests(id);
        if (!mounted) return;
        _showMessage(context.l10n.dlCancelled);
        _refreshCard();
      },
    );
  }

  /// Try again on a file that did not arrive: asked for once more, with
  /// the files waiting.
  Future<void> _retryFile(DownloadRow row) async {
    final card = _card;
    final id = _cardCameraId;
    if (card == null || id == null) return;
    await card.requestCardFiles(id, [row.key], urgent: false);
    if (!mounted) return;
    _refreshCard();
  }

  /// The Downloads sheet, over the gallery: it follows the downloads while
  /// it is open. On a wide window (an unfolded phone, a tablet) it is a
  /// side sheet along the right edge, under its button; otherwise the
  /// app's floating sheet.
  Future<void> _openDownloads() async {
    final controls = _downloads;
    Widget sheet(BuildContext ctx, {VoidCallback? onClose}) =>
        ListenableBuilder(
          listenable: _liveTick,
          builder: (ctx, _) => DownloadsSheet(
            progress: BatchProgress.of(_snapshot),
            lists: DownloadLists.of(_snapshot, _shownCardPhotos),
            thumbFor: _cardThumbFor,
            onClose: onClose,
            actions: DownloadsActions(
              onPauseResume: controls?.onPauseResume ?? () {},
              onCancelAll: controls?.onCancel ?? () {},
              onRetry: _retryFile,
            ),
          ),
        );
    if (MediaQuery.sizeOf(context).width >= Breakpoints.wide) {
      await showSideSheet<void>(
        context,
        builder: (ctx) => SingleChildScrollView(
          child: sheet(ctx, onClose: () => Navigator.of(ctx).pop()),
        ),
      );
      return;
    }
    await showFloatingSheet<void>(context, builder: (ctx) => sheet(ctx));
  }

  /// The editor, on a camera photo's preview, wants its full file for the
  /// export: asked for on its own (first, never paused).
  void _needFullFile(SyncedFile file) {
    final card = _card;
    if (card == null || file.cameraId.isEmpty) return;
    card.requestCardFiles(file.cameraId, [file.cardKey]);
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
  void _loadThumb(
    String slot,
    String sig, {
    String? request,
    Future<Uint8List?> Function()? load,
  }) {
    final stale = _thumbSig[slot] != sig;
    if (stale) _thumbSig[slot] = sig;
    final loadKey = '$slot|$sig';
    if ((!stale && _thumbCache.containsKey(slot)) ||
        _thumbLoading.contains(loadKey)) {
      return;
    }
    _thumbLoading.add(loadKey);
    final loading =
        load?.call() ?? widget.bridge.loadPhotoThumbnail(request ?? slot);
    loading.then((bytes) {
      _thumbLoading.remove(loadKey);
      if (!mounted || bytes == null) return;
      // Ignore a late answer for a version that has since been replaced.
      if (_thumbSig[slot] != sig) return;
      setState(() => _thumbCache[slot] = bytes);
      _liveTick.value++;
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

  /// A pull on the gallery: the camera is looked at again whole (its
  /// catalog read again, or each file of its queue), and photos deleted on
  /// it leave "on the camera"; nothing on the phone is touched. The spinner
  /// stays until that look ends, 30 s at most.
  Future<void> _refreshCamera() async {
    final l = context.l10n;
    if (!_cameraReachable) {
      _showMessage(l.syncNowNotConnected);
      return;
    }
    final since = _snapshot.cardCheckedAtMs;
    final looked = widget.bridge.events
        .firstWhere(
          (s) =>
              s.cardCheckedAtMs > since ||
              !s.serviceRunning ||
              s.connectionState != 'Connected',
        )
        .timeout(const Duration(seconds: 30), onTimeout: () => _snapshot);
    await widget.bridge.syncNow();
    final s = await looked;
    if (!mounted) return;
    if (s.cardCheckedAtMs > since && s.cardGone > 0) {
      _showMessage(l.cardGoneFromCamera(s.cardGone));
    }
    _refreshCard();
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

  Future<void> _openEditor(SyncedFile file, {Uint8List? placeholder}) async {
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
              placeholder ??
              _thumbFor(file.dcfName) ??
              _thumbFor('camera:${file.dcfName}'),
          heroTag: photoHeroTag(file.dcfName),
          // A camera photo's preview: its full file comes for the export
          // (not from a camera without a catalog whose queue lacks it).
          onNeedFullFile: _card == null || !_canFetchFull(file)
              ? null
              : _needFullFile,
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
            onSyncNow: _syncNow,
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
              // No bottom bar here: the page keeps clear of the
              // gesture bar itself.
              child: SafeArea(left: false, child: _buildTab()),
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
          snapshot: _snapshot,
        );
      case 2:
        if (_galleryVideo) {
          return VideoRawGallery(
            controller: _video,
            onShowPhotos: () => setState(() => _galleryVideo = false),
            onOpenMods: () => setState(() => _tab = 3),
          );
        }
        return GalleryTab(
          mediaSwitch: GalleryMediaSwitch(
            video: false,
            onChanged: (v) => setState(() => _galleryVideo = v),
          ),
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
          cardCameraId: _cardCameraId,
          cardPhotos: _shownCardPhotos,
          cardFilter: _cardFilter,
          onCardFilter: (f) => setState(() => _cardFilter = f),
          cardThumbFor: _cardThumbFor,
          onCardPhotoTap: _openCardPhoto,
          onCardPhotoLongPress: _cardPhotoActions,
          onDownloadCardPhotos: _downloadCardPhotos,
          downloads: _downloads,
          onOpenDownloads: _openDownloads,
          onRefresh: _refreshCamera,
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
          downloads: _downloads,
        );
    }
  }
}
