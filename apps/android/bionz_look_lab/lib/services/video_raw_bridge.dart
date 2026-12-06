import 'dart:async';

import 'package:flutter/services.dart';

import '../models/raw_video.dart';

/// Getting clips: list them on a source and copy them to the phone. Read only
/// on every source (a card in a reader, the camera over USB, WiFiSync).
abstract class ClipTransferBridge {
  /// Opens Android's folder picker for the SD card: one folder serves both
  /// [TransferRoute.cardReader] and [TransferRoute.usbCable] (a card in a
  /// reader and the camera in Mass Storage are the same card to Android).
  /// READ permission only, kept across restarts. False when closed without a
  /// choice.
  Future<bool> pickSource(TransferRoute route);

  /// Clips on the phone (null) or on a route's source.
  Future<List<RawClip>> listClips(TransferRoute? route);

  /// Starts copying; progress comes on [transfers]. A stopped copy resumes
  /// from the last complete file part when started again.
  Future<void> startTransfer(RawClip clip, TransferRoute route);
  Future<void> stopTransfer(RawClip clip);
  Stream<TransferProgress> get transfers;

  /// Free space on the phone, in bytes.
  Future<int> freeBytes();
}

/// Which engines this build carries.
class EngineInfo {
  const EngineInfo({
    this.developer = false,
    this.exporter = false,
    this.prores = false,
  });

  /// Develop engine (preview, frames for ProRes).
  final bool developer;

  /// DNG sequence and HEVC Main10 writer.
  final bool exporter;

  /// libbionz_prores.so (FFmpeg prores_ks).
  final bool prores;

  bool supports(ExportFormat f) => switch (f) {
    ExportFormat.hevc10 || ExportFormat.dng => developer && exporter,
    ExportFormat.prores422hq || ExportFormat.prores4444 => developer && prores,
  };
}

/// The develop engine (C++, written apart) and the exports, ProRes through
/// the Kotlin ProResExport. The app only needs these calls; tests use a fake.
abstract class DevelopEngine {
  Future<EngineInfo> engines();

  /// One preview frame with its scopes; throws [VideoRawError]
  /// ('engine_missing' until the engine is plugged in).
  Future<PreviewFrame> preview(RawClip clip, int frame, DevelopSettings s);

  /// Starts an export; progress comes on [exports].
  Future<void> startExport(
    RawClip clip,
    ExportFormat f,
    DevelopSettings s, {
    FrameFill fill = FrameFill.repeat,
  });
  Future<void> stopExport(RawClip clip);
  Stream<ExportProgress> get exports;
}

/// Both, over com.bionz.looklab/rawvideo (VideoRawChannel.kt).
class PlatformVideoRawBridge implements ClipTransferBridge, DevelopEngine {
  PlatformVideoRawBridge();

  static const _method = MethodChannel('com.bionz.looklab/rawvideo');
  static const _events = EventChannel('com.bionz.looklab/rawvideo/events');

  late final Stream<Map<dynamic, dynamic>> _all = _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .cast<Map<dynamic, dynamic>>()
      .asBroadcastStream();

  final Map<String, (int, DateTime)> _last = {};

  Future<T?> _call<T>(String m, [Map<String, Object?>? args]) async {
    try {
      return await _method.invokeMethod<T>(m, args);
    } on MissingPluginException {
      throw const VideoRawError('engine_missing');
    } on PlatformException catch (e) {
      throw VideoRawError(e.message ?? e.code, e.details?.toString());
    }
  }

  @override
  Future<bool> pickSource(TransferRoute route) async =>
      await _call<bool>('pickSource', {'kind': route.kind}) ?? false;

  @override
  Future<List<RawClip>> listClips(TransferRoute? route) async {
    final raw = await _call<List<dynamic>>('listClips', {
      'kind': route?.kind ?? 'phone',
    });
    return [
      for (final m in raw ?? const [])
        if (m is Map) RawClip.fromMap(m),
    ];
  }

  @override
  Future<void> startTransfer(RawClip clip, TransferRoute route) =>
      _call<bool>('transfer', {'clipId': clip.id, 'kind': route.kind});

  @override
  Future<void> stopTransfer(RawClip clip) =>
      _call<bool>('stopTransfer', {'clipId': clip.id});

  @override
  Stream<TransferProgress> get transfers =>
      _all.where((e) => e['type'] == 'transfer').map((e) {
        final p = TransferProgress.fromMap(e);
        // The rate over the last two events.
        final now = DateTime.now();
        final last = _last[p.clipId];
        _last[p.clipId] = (p.doneBytes, now);
        double? rate;
        if (last != null) {
          final ms = now.difference(last.$2).inMilliseconds;
          if (ms > 0 && p.doneBytes >= last.$1) {
            rate = (p.doneBytes - last.$1) * 1000 / ms;
          }
        }
        return p.withRate(rate);
      });

  @override
  Future<int> freeBytes() async => await _call<int>('freeBytes') ?? 0;

  @override
  Future<EngineInfo> engines() async {
    try {
      final m = await _call<Map<dynamic, dynamic>>('engines');
      return EngineInfo(
        developer: m?['developer'] == true,
        exporter: m?['exporter'] == true,
        prores: m?['prores'] == true,
      );
    } on VideoRawError {
      return const EngineInfo();
    }
  }

  @override
  Future<PreviewFrame> preview(
    RawClip clip,
    int frame,
    DevelopSettings s,
  ) async {
    final m = await _call<Map<dynamic, dynamic>>('preview', {
      'clipId': clip.id,
      'frame': frame,
      'settings': s.toMap(),
    });
    if (m == null) throw const VideoRawError('engine_missing');
    return PreviewFrame.fromMap(m);
  }

  @override
  Future<void> startExport(
    RawClip clip,
    ExportFormat f,
    DevelopSettings s, {
    FrameFill fill = FrameFill.repeat,
  }) => _call<bool>('export', {
    'clipId': clip.id,
    'format': f.code,
    'settings': s.toMap(),
    'fill': fill.code,
  });

  @override
  Future<void> stopExport(RawClip clip) =>
      _call<bool>('stopExport', {'clipId': clip.id});

  @override
  Stream<ExportProgress> get exports =>
      _all.where((e) => e['type'] == 'export').map(ExportProgress.fromMap);
}
