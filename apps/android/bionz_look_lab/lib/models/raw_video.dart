import 'dart:typed_data';

/// Gallery › Video: RAW clips, their transfer, development and export.
/// Plain values only; the channels live in services/video_raw_bridge.dart.

/// Which card folder a clip comes from (WiFiSync's closed list of paths).
enum ClipKind {
  /// RAW1: one RAW frame.
  still,

  /// RAWLOOP: a burst, about 4.7 frames a second.
  burst,

  /// RAWLIVE: a 24p clip.
  live;

  static ClipKind of(String root) => switch (root.toUpperCase()) {
    'RAW1' => ClipKind.still,
    'RAWLOOP' => ClipKind.burst,
    _ => ClipKind.live,
  };
}

/// Where a clip is now.
enum ClipLocation { camera, card, usb, phone }

/// One way to bring a clip to the phone.
enum TransferRoute {
  /// A USB-C card reader: the fastest, nothing changes on the camera.
  cardReader,

  /// The camera itself over USB, mounted by Android as a drive.
  usbCable,

  /// WiFiSync's clip routes: previews and short clips.
  wifi;

  /// Planning rates in bytes a second (PLAN-APP-VIDEO-RAW 2.2: reader 70 to 90
  /// MB/s, cable 20 to 30, Wi-Fi 2 to 4 measured). The lower end, so the
  /// estimate errs long.
  int get bytesPerSecond => switch (this) {
    TransferRoute.cardReader => 70 * 1000 * 1000,
    TransferRoute.usbCable => 20 * 1000 * 1000,
    TransferRoute.wifi => 3 * 1000 * 1000,
  };

  String get kind => switch (this) {
    TransferRoute.cardReader => 'card',
    TransferRoute.usbCable => 'usb',
    TransferRoute.wifi => 'wifi',
  };

  Duration estimate(int bytes) =>
      Duration(milliseconds: (bytes * 1000 / bytesPerSecond).ceil());
}

class RawClip {
  const RawClip({
    required this.root,
    required this.folder,
    required this.bytes,
    required this.files,
    required this.frameFiles,
    required this.location,
    this.frames,
    this.fpsNum = 24000,
    this.fpsDen = 1001,
    this.width = 2016,
    this.height = 1134,
    this.bits = 11,
    this.droppedFrames = 0,
    this.thumb,
    this.modified = 0,
    this.realPercent,
    this.longestHoldMs,
  });

  factory RawClip.fromMap(Map<dynamic, dynamic> m) {
    final location = switch (m['location']) {
      'phone' => ClipLocation.phone,
      'card' => ClipLocation.card,
      'usb' => ClipLocation.usb,
      _ => ClipLocation.camera,
    };
    return RawClip(
      root: '${m['root']}',
      folder: '${m['folder']}',
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      files: (m['files'] as num?)?.toInt() ?? 0,
      frameFiles: (m['frameFiles'] as num?)?.toInt() ?? 0,
      location: location,
      // Read from the clip's headers once it is on the phone (RAWLIVE).
      frames: (m['frames'] as num?)?.toInt(),
      fpsNum: (m['fpsNum'] as num?)?.toInt() ?? 24000,
      fpsDen: (m['fpsDen'] as num?)?.toInt() ?? 1001,
      width: (m['width'] as num?)?.toInt() ?? 2016,
      height: (m['height'] as num?)?.toInt() ?? 1134,
      bits: (m['bits'] as num?)?.toInt() ?? 11,
      droppedFrames: (m['droppedFrames'] as num?)?.toInt() ?? 0,
      modified: (m['modified'] as num?)?.toInt() ?? 0,
      realPercent: (m['realPercent'] as num?)?.toInt(),
      longestHoldMs: (m['longestHoldMs'] as num?)?.toInt(),
    );
  }

  final String root;
  final String folder;
  final int bytes;
  final int files;
  final int frameFiles;
  final ClipLocation location;

  /// Frames in the clip; null until a header was read (RAWLIVE lots hold many).
  final int? frames;
  final int fpsNum;
  final int fpsDen;
  final int width;
  final int height;
  final int bits;
  final int droppedFrames;
  final Uint8List? thumb;

  /// Latest change of its files on the source, ms since 1970 (0: unknown, as
  /// over Wi-Fi). Kept when the clip is copied to the phone.
  final int modified;

  /// RAWLIVE on the phone: share of the 24p output frames that show a new
  /// camera view (the others repeat the previous one), in percent, rounded
  /// down; null until the headers were read.
  final int? realPercent;

  /// The longest time the picture stands still in the 24p output (one view
  /// held), in milliseconds; null with [realPercent].
  final int? longestHoldMs;

  /// The clip folder's number (C0012: 12; S003: 3), -1 when it has none.
  int get number =>
      int.tryParse(folder.replaceAll(RegExp(r'[^0-9]'), '')) ?? -1;

  String get id => '$root/$folder';
  ClipKind get kind => ClipKind.of(root);
  double get fps => fpsNum / fpsDen;

  /// Frames known or, for one frame a file (RAW1, RAWLOOP), the frame files.
  int get frameCount => frames ?? (kind == ClipKind.live ? 0 : frameFiles);

  /// Bursts play at their capture rate, about 4.7 a second.
  Duration? get duration {
    final n = frameCount;
    if (n <= 0) return null;
    final rate = kind == ClipKind.burst ? 4.7 : fps;
    return Duration(milliseconds: (n * 1000 / rate).round());
  }

  /// "RAW 24p", "RAW BURST", "RAW": the tile's badge.
  String get badge => switch (kind) {
    ClipKind.live => 'RAW ${fps.round()}p',
    ClipKind.burst => 'RAW BURST',
    ClipKind.still => 'RAW',
  };

  RawClip copyWith({ClipLocation? location, Uint8List? thumb, int? frames}) =>
      RawClip(
        root: root,
        folder: folder,
        bytes: bytes,
        files: files,
        frameFiles: frameFiles,
        location: location ?? this.location,
        frames: frames ?? this.frames,
        fpsNum: fpsNum,
        fpsDen: fpsDen,
        width: width,
        height: height,
        bits: bits,
        droppedFrames: droppedFrames,
        thumb: thumb ?? this.thumb,
        modified: modified,
        realPercent: realPercent,
        longestHoldMs: longestHoldMs,
      );
}

enum JobState { idle, running, paused, done, failed, cancelled }

JobState jobStateOf(String? s) => switch (s) {
  'running' => JobState.running,
  'paused' => JobState.paused,
  'done' => JobState.done,
  'failed' => JobState.failed,
  'cancelled' => JobState.cancelled,
  _ => JobState.idle,
};

class TransferProgress {
  const TransferProgress({
    required this.clipId,
    required this.state,
    this.doneBytes = 0,
    this.totalBytes = 0,
    this.doneFiles = 0,
    this.totalFiles = 0,
    this.bytesPerSecond,
    this.error,
  });

  factory TransferProgress.fromMap(Map<dynamic, dynamic> m) => TransferProgress(
    clipId: '${m['clipId']}',
    state: jobStateOf(m['state'] as String?),
    doneBytes: (m['doneBytes'] as num?)?.toInt() ?? 0,
    totalBytes: (m['totalBytes'] as num?)?.toInt() ?? 0,
    doneFiles: (m['doneFiles'] as num?)?.toInt() ?? 0,
    totalFiles: (m['totalFiles'] as num?)?.toInt() ?? 0,
    error: m['error'] as String?,
  );

  final String clipId;
  final JobState state;
  final int doneBytes;
  final int totalBytes;
  final int doneFiles;
  final int totalFiles;

  /// Measured on the Dart side between two events.
  final double? bytesPerSecond;
  final String? error;

  double get fraction =>
      totalBytes <= 0 ? 0 : (doneBytes / totalBytes).clamp(0.0, 1.0);

  Duration? get remaining {
    final r = bytesPerSecond;
    if (r == null || r <= 0 || totalBytes <= doneBytes) return null;
    return Duration(milliseconds: ((totalBytes - doneBytes) * 1000 / r).ceil());
  }

  TransferProgress withRate(double? rate) => TransferProgress(
    clipId: clipId,
    state: state,
    doneBytes: doneBytes,
    totalBytes: totalBytes,
    doneFiles: doneFiles,
    totalFiles: totalFiles,
    bytesPerSecond: rate,
    error: error,
  );
}

/// Output curve of the development.
enum RenderCurve { standard, log, hdr }

class DevelopSettings {
  const DevelopSettings({
    this.render = RenderCurve.standard,
    this.exposureEv = 0,
    this.kelvin = 5600,
    this.tint = 0,
    this.curve = const [(0.0, 0.0), (1.0, 1.0)],
    this.lensVignetting = true,
    this.lensDistortion = true,
    this.lensCa = true,
  });

  final RenderCurve render;
  final double exposureEv;
  final int kelvin;
  final int tint;

  /// Tone curve points (x, y) in 0..1, sorted by x.
  final List<(double, double)> curve;

  /// Lens corrections (vignetting, distortion, lateral chromatic aberration),
  /// on by default; the engine applies them only when the clip has lens
  /// parameters.
  final bool lensVignetting;
  final bool lensDistortion;
  final bool lensCa;

  DevelopSettings copyWith({
    RenderCurve? render,
    double? exposureEv,
    int? kelvin,
    int? tint,
    List<(double, double)>? curve,
    bool? lensVignetting,
    bool? lensDistortion,
    bool? lensCa,
  }) => DevelopSettings(
    render: render ?? this.render,
    exposureEv: exposureEv ?? this.exposureEv,
    kelvin: kelvin ?? this.kelvin,
    tint: tint ?? this.tint,
    curve: curve ?? this.curve,
    lensVignetting: lensVignetting ?? this.lensVignetting,
    lensDistortion: lensDistortion ?? this.lensDistortion,
    lensCa: lensCa ?? this.lensCa,
  );

  Map<String, Object> toMap() => {
    'render': render.name,
    'exposureEv': exposureEv,
    'kelvin': kelvin,
    'tint': tint,
    'curve': [
      for (final p in curve) [p.$1, p.$2],
    ],
    'lensVignetting': lensVignetting,
    'lensDistortion': lensDistortion,
    'lensCa': lensCa,
  };
}

enum ExportFormat {
  hevc10('hevc10'),
  prores422hq('prores422hq'),
  prores4444('prores4444'),
  dng('dng');

  const ExportFormat(this.code);
  final String code;

  bool get isProRes =>
      this == ExportFormat.prores422hq || this == ExportFormat.prores4444;

  /// Estimated output size for a 1080p clip (PLAN-APP-VIDEO-RAW 4.2): HEVC at
  /// about 70 Mbit/s, ProRes 422 HQ about 22 MB and 4444 about 33 MB a second
  /// at 23.976, DNG about the RAW size.
  int estimateBytes(RawClip clip) {
    final seconds = (clip.duration?.inMilliseconds ?? 0) / 1000;
    return switch (this) {
      ExportFormat.hevc10 => (seconds * 70e6 / 8).round(),
      ExportFormat.prores422hq => (seconds * 22e6).round(),
      ExportFormat.prores4444 => (seconds * 33e6).round(),
      ExportFormat.dng => clip.bytes,
    };
  }
}

/// How an export fills 24p between real camera views (RAWLIVE gives fewer
/// than 24 a second, unevenly). The code goes to the phone as is.
enum FrameFill {
  /// Each frame shows the newest real view, held as long as needed: every
  /// picture is a real image. The default.
  repeat('repeat'),

  /// Held frames cross-fade toward the next view: smoother, but those frames
  /// are made up, not real images. HEVC and ProRes only.
  blend('blend'),

  /// Real images only, each at its own capture time, in a variable frame
  /// rate MP4. HEVC only: the ProRes writer has a fixed cadence.
  vfr('vfr');

  const FrameFill(this.code);
  final String code;

  /// Whether [format] can be written with this fill. DNG always repeats (its
  /// repeated frames are listed in NAME_frames.csv).
  bool fits(ExportFormat format) => switch (this) {
    FrameFill.repeat => true,
    FrameFill.blend => format != ExportFormat.dng,
    FrameFill.vfr => format == ExportFormat.hevc10,
  };
}

class ExportProgress {
  const ExportProgress({
    required this.clipId,
    required this.state,
    this.done = 0,
    this.total = 0,
    this.path,
    this.bytes = 0,
    this.error,
  });

  factory ExportProgress.fromMap(Map<dynamic, dynamic> m) => ExportProgress(
    clipId: '${m['clipId']}',
    state: jobStateOf(m['state'] as String?),
    done: (m['done'] as num?)?.toInt() ?? 0,
    total: (m['total'] as num?)?.toInt() ?? 0,
    path: m['path'] as String?,
    bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    error: m['error'] as String?,
  );

  final String clipId;
  final JobState state;
  final int done;
  final int total;
  final String? path;
  final int bytes;
  final String? error;

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);
}

/// One developed preview frame and its scopes.
class PreviewFrame {
  const PreviewFrame({
    required this.width,
    required this.height,
    required this.rgba,
    required this.histogram,
    required this.waveform,
    required this.columns,
    this.frames = 0,
  });

  factory PreviewFrame.fromMap(Map<dynamic, dynamic> m) => PreviewFrame(
    width: (m['width'] as num).toInt(),
    height: (m['height'] as num).toInt(),
    rgba: m['rgba'] as Uint8List,
    histogram: List<int>.from(m['histogram'] as List),
    waveform: List<int>.from(m['waveform'] as List),
    columns: (m['columns'] as num).toInt(),
    frames: (m['frames'] as num?)?.toInt() ?? 0,
  );

  final int width;
  final int height;
  final Uint8List rgba;

  /// 3 x 64 bins: R, then G, then B.
  final List<int> histogram;

  /// [columns] x 32 rows of luma counts, row 0 = black.
  final List<int> waveform;
  final int columns;
  final int frames;
}

/// An engine call failed for a reason the screen can say in words.
class VideoRawError implements Exception {
  const VideoRawError(this.code, [this.message]);

  /// engine_missing, prores_missing, clip_not_on_phone, no_source, clip_gone,
  /// or a free text from the phone.
  final String code;
  final String? message;

  @override
  String toString() =>
      'VideoRawError($code${message == null ? '' : ': $message'})';
}

/// "660 MB", "1.2 GB": sizes in decimal units, as phones show them.
String clipSize(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  return '${(bytes / 1e3).round()} KB';
}

/// "0:12", "1:05:00": clip lengths, fixed figures.
String clipDuration(Duration? d) {
  if (d == null) return '--:--';
  final s = d.inSeconds;
  final h = s ~/ 3600, m = (s ~/ 60) % 60, sec = s % 60;
  final ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// "0.8", "12.4": a still stretch in seconds, one decimal, with the
/// language's decimal mark (a comma in French).
String holdSeconds(int ms, String languageCode) {
  final s = (ms / 1000).toStringAsFixed(1);
  return languageCode == 'fr' ? s.replaceAll('.', ',') : s;
}

/// "~ 8 s", "~ 3 min 40": transfer and export estimates, rounded up.
String roughDuration(Duration d) {
  final ms = d.inMilliseconds;
  final s = ms < 1000 ? 1 : (ms / 1000).ceil();
  if (s < 60) return '~ $s s';
  final m = s ~/ 60, r = s % 60;
  if (m < 60) {
    return r == 0 ? '~ $m min' : '~ $m min ${r.toString().padLeft(2, '0')}';
  }
  return '~ ${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}

/// A file date before 2015 means a camera clock never set: no date.
const _firstTrustedMs = 1420070400000;

/// [clips] newest first, or oldest first. Within one clip folder (RAWLIVE,
/// RAWLOOP, RAW1) the folder number decides, since the camera numbers clips
/// in the order it films them, whatever its clock says. Between folders the
/// file date decides; a clip without a date (Wi-Fi) comes after the dated
/// ones of the other folders.
List<RawClip> sortClips(Iterable<RawClip> clips, {bool newestFirst = true}) {
  final byRoot = <String, List<RawClip>>{};
  for (final c in clips) {
    byRoot.putIfAbsent(c.root, () => []).add(c);
  }
  for (final list in byRoot.values) {
    list.sort((a, b) {
      final n = b.number.compareTo(a.number);
      return n != 0 ? n : b.folder.compareTo(a.folder);
    });
  }
  int date(RawClip c) => c.modified >= _firstTrustedMs ? c.modified : -1;
  // Merge the folders' queues, newest first: each step takes the queue head
  // with the latest date (ties: the folder name, RAWLOOP before RAWLIVE).
  final queues = [
    for (final root in byRoot.keys.toList()..sort((a, b) => b.compareTo(a)))
      byRoot[root]!,
  ];
  final out = <RawClip>[];
  while (true) {
    List<RawClip>? next;
    for (final q in queues) {
      if (q.isEmpty) continue;
      if (next == null || date(q.first) > date(next.first)) next = q;
    }
    if (next == null) break;
    out.add(next.removeAt(0));
  }
  return newestFirst ? out : out.reversed.toList();
}
