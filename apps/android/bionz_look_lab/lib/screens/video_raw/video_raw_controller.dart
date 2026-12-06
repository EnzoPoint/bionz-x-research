import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/raw_video.dart';
import '../../services/video_raw_bridge.dart';

/// State of Gallery › Video, kept by the home screen between visits: the
/// clips of every source (phone first: a clip on the phone is not listed
/// again from the card), the transfers and exports in flight, the engines.
class VideoRawController extends ChangeNotifier {
  VideoRawController({required this.transfer, required this.engine}) {
    _subs.add(transfer.transfers.listen(_onTransfer));
    _subs.add(engine.exports.listen(_onExport));
  }

  final ClipTransferBridge transfer;
  final DevelopEngine engine;
  final List<StreamSubscription<Object?>> _subs = [];

  List<RawClip> _clips = const [];

  /// Every clip, newest first unless [newestFirst] was turned off.
  List<RawClip> get clips => _clips;

  /// The Gallery's order: newest first (the default) or oldest first.
  bool newestFirst = true;
  final Map<String, TransferProgress> transfers = {};
  final Map<String, ExportProgress> exports = {};
  EngineInfo engines = const EngineInfo();
  bool loading = false;

  /// Sources that answered "no source picked yet" (card, usb) or failed (wifi).
  final Set<TransferRoute> unavailable = {};
  String? error;

  /// Why the card cannot be read, when a folder was picked: 'source_missing',
  /// 'mtp_no_clips', 'no_clip_folder' (null: nothing picked yet, or fine).
  String? cardError;

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    final byId = <String, RawClip>{};
    try {
      for (final c in await transfer.listClips(null)) {
        byId[c.id] = c;
      }
    } on VideoRawError catch (e) {
      error = e.code;
    }
    unavailable.clear();
    cardError = null;
    // The card reader and the camera over USB share one picked folder (the
    // same SD card to Android): listed once, as the card.
    for (final r in const [TransferRoute.cardReader, TransferRoute.wifi]) {
      try {
        for (final c in await transfer.listClips(r)) {
          byId.putIfAbsent(c.id, () => c);
        }
      } on VideoRawError catch (e) {
        unavailable.add(r);
        if (r == TransferRoute.cardReader) {
          unavailable.add(TransferRoute.usbCable);
          if (e.code != 'no_source') cardError = e.code;
        }
      }
    }
    engines = await engine.engines();
    _clips = sortClips(byId.values, newestFirst: newestFirst);
    loading = false;
    notifyListeners();
  }

  void setNewestFirst(bool value) {
    if (value == newestFirst) return;
    newestFirst = value;
    _clips = sortClips(_clips, newestFirst: value);
    notifyListeners();
  }

  RawClip? clipById(String id) {
    for (final c in clips) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<bool> pickSource(TransferRoute r) async {
    final ok = await transfer.pickSource(r);
    if (ok) await refresh();
    return ok;
  }

  Future<void> startTransfer(RawClip clip, TransferRoute route) async {
    transfers[clip.id] = TransferProgress(
      clipId: clip.id,
      state: JobState.running,
      totalBytes: clip.bytes,
      totalFiles: clip.files,
    );
    notifyListeners();
    try {
      await transfer.startTransfer(clip, route);
    } on VideoRawError catch (e) {
      transfers[clip.id] = TransferProgress(
        clipId: clip.id,
        state: JobState.failed,
        error: e.code,
      );
      notifyListeners();
    }
  }

  Future<void> stopTransfer(RawClip clip) => transfer.stopTransfer(clip);

  Future<void> startExport(
    RawClip clip,
    ExportFormat f,
    DevelopSettings s, {
    FrameFill fill = FrameFill.repeat,
  }) async {
    exports[clip.id] = ExportProgress(clipId: clip.id, state: JobState.running);
    notifyListeners();
    try {
      await engine.startExport(clip, f, s, fill: fill);
    } on VideoRawError catch (e) {
      exports[clip.id] = ExportProgress(
        clipId: clip.id,
        state: JobState.failed,
        error: e.code,
      );
      notifyListeners();
    }
  }

  Future<void> stopExport(RawClip clip) => engine.stopExport(clip);

  void _onTransfer(TransferProgress p) {
    transfers[p.clipId] = p;
    if (p.state == JobState.done) {
      _clips = [
        for (final c in _clips)
          c.id == p.clipId ? c.copyWith(location: ClipLocation.phone) : c,
      ];
    }
    notifyListeners();
  }

  void _onExport(ExportProgress p) {
    exports[p.clipId] = p;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
