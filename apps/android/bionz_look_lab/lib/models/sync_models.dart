import 'dart:math' as math;

/// Which file of the card a camera file is: its DCF folder and its name
/// ("102MSDCF/DSC00001.JPG"), or the name alone when the camera does not
/// say the folder (WiFiSync before the "folder" field). Two folders can
/// hold the same name (numbering past DSC09999, File Number: Reset), so a
/// name alone is not a file once folders are known. The native side builds
/// the same key (ManifestEntry.key in SyncModels.kt).
String cameraFileKey(String folder, String name) =>
    folder.isEmpty ? name : '$folder/$name';

class SyncConfig {
  const SyncConfig({
    this.ssid = 'A6400-5G-SYNC',
    this.psk = 'a6400-wifisync',
    this.host = '192.168.122.1',
    this.port = 8765,
    this.autoSuggestWifi = true,
    this.arwInstantPreview = true,
  });

  final String ssid;
  final String psk;
  final String host;
  final int port;
  final bool autoSuggestWifi;
  final bool arwInstantPreview;

  factory SyncConfig.fromMap(Map<dynamic, dynamic> map) {
    return SyncConfig(
      ssid: (map['ssid'] as String?) ?? 'A6400-5G-SYNC',
      psk: (map['psk'] as String?) ?? 'a6400-wifisync',
      host: (map['host'] as String?) ?? '192.168.122.1',
      port: (map['port'] as num?)?.toInt() ?? 8765,
      autoSuggestWifi: (map['autoSuggestWifi'] as bool?) ?? true,
      arwInstantPreview: (map['arwInstantPreview'] as bool?) ?? true,
    );
  }

  SyncConfig copyWith({
    String? ssid,
    String? psk,
    String? host,
    int? port,
    bool? autoSuggestWifi,
    bool? arwInstantPreview,
  }) {
    return SyncConfig(
      ssid: ssid ?? this.ssid,
      psk: psk ?? this.psk,
      host: host ?? this.host,
      port: port ?? this.port,
      autoSuggestWifi: autoSuggestWifi ?? this.autoSuggestWifi,
      arwInstantPreview: arwInstantPreview ?? this.arwInstantPreview,
    );
  }

  Map<String, dynamic> toMap() => {
        'ssid': ssid,
        'psk': psk,
        'host': host,
        'port': port,
        'autoSuggestWifi': autoSuggestWifi,
        'arwInstantPreview': arwInstantPreview,
      };

  /// The camera connection as typed in Settings or in the setup: an empty
  /// field keeps the saved value, the port is clamped to 1024..65535.
  SyncConfig withTypedFields({
    String? ssid,
    String? psk,
    String? host,
    String? port,
  }) {
    String keep(String? typed, String saved) {
      final t = typed?.trim() ?? '';
      return t.isEmpty ? saved : t;
    }

    final typedPort = int.tryParse(port?.trim() ?? '') ?? this.port;
    return copyWith(
      ssid: keep(ssid, this.ssid),
      psk: keep(psk, this.psk),
      host: keep(host, this.host),
      port: typedPort.clamp(1024, 65535),
    );
  }
}

class SyncedFile {
  const SyncedFile({
    required this.cameraId,
    required this.dcfName,
    required this.seqId,
    required this.sizeBytes,
    required this.crc32Hex,
    required this.localPath,
    required this.syncedAtMs,
    this.folder = '',
    String? cardName,
  }) : cardName = cardName ?? dcfName;

  final String cameraId;

  /// The name the photo is listed, opened and graded under on the phone:
  /// the card's name, or "DSC00001 (102).JPG" when another folder's photo
  /// has that name.
  final String dcfName;

  /// The DCF folder it came from; "" when unknown (older cameras, rows saved
  /// before folders).
  final String folder;

  /// Its name on the card.
  final String cardName;

  /// The camera file it is (see [cameraFileKey]).
  String get cardKey => cameraFileKey(folder, cardName);
  final int seqId;
  final int sizeBytes;
  final String crc32Hex;
  final String localPath;
  final int syncedAtMs;

  double get sizeMb => sizeBytes / (1024.0 * 1024.0);

  bool get isRaw => dcfName.toUpperCase().endsWith('.ARW');

  bool get isPreview => crc32Hex == 'preview';

  factory SyncedFile.fromMap(Map<dynamic, dynamic> map) {
    return SyncedFile(
      cameraId: (map['cameraId'] as String?) ?? '',
      dcfName: (map['dcfName'] as String?) ?? '',
      seqId: (map['seqId'] as num?)?.toInt() ?? 0,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      crc32Hex: (map['crc32'] as String?) ?? '',
      localPath: (map['localPath'] as String?) ?? '',
      syncedAtMs: (map['syncedAtMs'] as num?)?.toInt() ?? 0,
      folder: (map['folder'] as String?) ?? '',
      cardName: map['cardName'] as String?,
    );
  }

  /// The camera tile [t] stands for this file: the same folder and card
  /// name, or the same name when either side does not know the folder.
  bool isFileOf(CameraQueueItem t) =>
      t.dcfName == cardName &&
      (t.folder.isEmpty || folder.isEmpty || t.folder == folder);
}

class SyncSnapshot {
  const SyncSnapshot({
    this.serviceRunning = false,
    this.connectionState = 'Stopped',
    this.ssid = 'A6400-5G-SYNC',
    this.host = '192.168.122.1',
    this.port = 8765,
    this.cameraId = '',
    this.wifiSyncModel = '',
    this.wifiSyncFirmware = '',
    this.wifiSyncBuild = '',
    this.wifiSyncTarget = '',
    this.cardFolder = '',
    this.allFolders = false,
    this.suspendProtection = '',
    this.powerState = 'OFF',
    this.chanspec = '-',
    this.queueLen = 0,
    this.activeFile = '',
    this.progress = 0.0,
    this.speedMbps = 0.0,
    this.syncedCount = 0,
    this.gradedCount = 0,
    this.lastError = '',
    this.hookName = 'NoOpPostTransferHook (Transfer-only v1)',
    this.cameraLink = 'idle',
    this.cameraLinkDetail = '',
    this.syncNowAsked = 0,
    this.syncNowAnswered = 0,
    this.syncNowComing = 0,
    this.recentFiles = const [],
    this.cameraQueue = const [],
    this.live = const LiveSession(),
    this.logs = const [],
  });

  final bool serviceRunning;
  final String connectionState;
  final String ssid;
  final String host;
  final int port;
  final String cameraId;

  /// What WiFiSync's /status says of the camera ("model", "firmware",
  /// "build", "target"), when the mod sends it; "" otherwise (the app then
  /// tells them from [cameraId]).
  final String wifiSyncModel;
  final String wifiSyncFirmware;
  final String wifiSyncBuild;
  final String wifiSyncTarget;

  /// The DCF folder WiFiSync watches (/status "dcim_dir"); "" when the
  /// camera does not say.
  final String cardFolder;

  /// WiFiSync follows every DCF folder of the card (/status
  /// "all_folders").
  final bool allFolders;

  /// How WiFiSync survives a camera sleep (/status "suspend_protection",
  /// or "suspend_hook" from an older mod): "hook" when protected, "" when
  /// the mod does not say.
  final String suspendProtection;

  /// WiFiSync says its sleep protection is not in place on this camera:
  /// a camera sleep can cut its Wi-Fi off.
  bool get suspendUnprotected =>
      suspendProtection.isNotEmpty && suspendProtection != 'hook';
  final String powerState;
  final String chanspec;
  final int queueLen;
  final String activeFile;
  final double progress;
  final double speedMbps;
  final int syncedCount;

  /// Grades finished by the running service; the app re-reads the graded
  /// photos when it changes.
  final int gradedCount;
  final String lastError;
  final String hookName;

  /// The app's request for the camera Wi-Fi (CameraLink.kt): idle, joining,
  /// connected, searching, or why it did not work. See CameraLinkState.
  final String cameraLink;
  final String cameraLinkDetail;

  /// "Sync now": the latest request, the latest one answered, and how many
  /// files that answer said are coming (0: nothing new on the camera).
  final int syncNowAsked;
  final int syncNowAnswered;
  final int syncNowComing;
  final List<SyncedFile> recentFiles;

  /// Files still on the camera, newest first (live gallery).
  final List<CameraQueueItem> cameraQueue;

  /// Progress of the current sync session.
  final LiveSession live;
  final List<String> logs;

  /// Camera tiles to show next to [files]: those of the connected camera that
  /// are not already among them (the full file replaces its tile). A file
  /// of another folder with the same name does not replace it.
  List<CameraQueueItem> cameraTilesBeside(List<SyncedFile> files) {
    if (cameraQueue.isEmpty) return const [];
    // A landed tile stays: it shows the synced photo in its place.
    return cameraQueue
        .where(
          (c) =>
              c.state == CameraItemState.landed ||
              !files.any((f) => f.isFileOf(c)),
        )
        .toList(growable: false);
  }

  factory SyncSnapshot.fromMap(Map<dynamic, dynamic> map) {
    final rawFiles = map['recentFiles'] as List<dynamic>? ?? const [];
    final rawQueue = map['cameraQueue'] as List<dynamic>? ?? const [];
    final rawLive = map['liveSession'];
    final rawLogs = map['logs'] as List<dynamic>? ?? const [];
    return SyncSnapshot(
      serviceRunning: (map['serviceRunning'] as bool?) ?? false,
      connectionState: (map['connectionState'] as String?) ?? 'Stopped',
      ssid: (map['ssid'] as String?) ?? 'A6400-5G-SYNC',
      host: (map['host'] as String?) ?? '192.168.122.1',
      port: (map['port'] as num?)?.toInt() ?? 8765,
      cameraId: (map['cameraId'] as String?) ?? '',
      wifiSyncModel: (map['cameraModel'] as String?) ?? '',
      wifiSyncFirmware: (map['cameraFirmware'] as String?) ?? '',
      wifiSyncBuild: (map['cameraBuild'] as String?) ?? '',
      wifiSyncTarget: (map['cameraTarget'] as String?) ?? '',
      cardFolder: (map['cardFolder'] as String?) ?? '',
      suspendProtection: (map['suspendProtection'] as String?) ?? '',
      allFolders: (map['allFolders'] as bool?) ?? false,
      powerState: (map['powerState'] as String?) ?? 'OFF',
      chanspec: (map['chanspec'] as String?) ?? '-',
      queueLen: (map['queueLen'] as num?)?.toInt() ?? 0,
      activeFile: (map['activeFile'] as String?) ?? '',
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      speedMbps: (map['speedMbps'] as num?)?.toDouble() ?? 0.0,
      syncedCount: (map['syncedCount'] as num?)?.toInt() ?? 0,
      gradedCount: (map['gradedCount'] as num?)?.toInt() ?? 0,
      lastError: (map['lastError'] as String?) ?? '',
      hookName:
          (map['hookName'] as String?) ?? 'NoOpPostTransferHook (Transfer-only v1)',
      cameraLink: (map['cameraLink'] as String?) ?? 'idle',
      cameraLinkDetail: (map['cameraLinkDetail'] as String?) ?? '',
      syncNowAsked: (map['syncNowAsked'] as num?)?.toInt() ?? 0,
      syncNowAnswered: (map['syncNowAnswered'] as num?)?.toInt() ?? 0,
      syncNowComing: (map['syncNowComing'] as num?)?.toInt() ?? 0,
      recentFiles: rawFiles
          .whereType<Map<dynamic, dynamic>>()
          .map(SyncedFile.fromMap)
          .toList(growable: false),
      cameraQueue: rawQueue
          .whereType<Map<dynamic, dynamic>>()
          .map(CameraQueueItem.fromMap)
          .where((c) => c.dcfName.isNotEmpty)
          .toList(growable: false),
      live: rawLive is Map ? LiveSession.fromMap(rawLive) : const LiveSession(),
      logs: rawLogs.map((e) => e.toString()).toList(growable: false),
    );
  }
}

enum CameraItemState {
  /// Still on the camera, nothing received yet (maybe its preview).
  onCamera,

  /// The full file is arriving now.
  receiving,

  /// Verified, being saved to the phone's gallery.
  saving,

  /// On the phone and listed, while older photos still wait on the camera:
  /// shown in place as the synced photo (a "Get it now" or a new shot).
  landed,
}

/// A file of the camera's queue, shown as a tile until its full file arrives.
class CameraQueueItem {
  const CameraQueueItem({
    required this.seqId,
    required this.dcfName,
    required this.sizeBytes,
    this.folder = '',
    this.state = CameraItemState.onCamera,
    this.hasPreview = false,
    this.receivedBytes = 0,
    this.priority = false,
    this.canAsk = false,
  });

  final int seqId;

  /// Its name on the card.
  final String dcfName;
  final int sizeBytes;

  /// Its DCF folder; "" when the camera does not say.
  final String folder;
  final CameraItemState state;

  /// The camera file it is (see [cameraFileKey]): what "Get it now", its
  /// preview and the editor ask the phone for.
  String get key => cameraFileKey(folder, dcfName);

  /// Where the app keeps its preview's thumbnail: apart from the saved
  /// photos' (kept by their shown name), so the camera's preview is only
  /// ever shown for a photo the phone does not have yet.
  String get thumbKey => 'camera:$key';

  /// The camera's embedded preview has arrived (thumbnail available).
  final bool hasPreview;
  final int receivedBytes;

  /// Still on the camera, next in the priority lane ("Up next").
  final bool priority;

  /// "Get it now" would bring it sooner.
  final bool canAsk;

  bool get isRaw => dcfName.toUpperCase().endsWith('.ARW');

  /// Share of the full file received, 0..1.
  double get progress {
    if (state == CameraItemState.saving || state == CameraItemState.landed) {
      return 1.0;
    }
    if (sizeBytes <= 0) return 0.0;
    return (receivedBytes / sizeBytes).clamp(0.0, 1.0);
  }

  /// The preview as a file the editor can open; it upgrades itself to the
  /// full file when that arrives (same rule as the instant preview).
  SyncedFile asPreviewFile(String cameraId) => SyncedFile(
    cameraId: cameraId,
    dcfName: key,
    seqId: seqId,
    sizeBytes: sizeBytes,
    crc32Hex: 'preview',
    localPath: '',
    syncedAtMs: 0,
    folder: folder,
    cardName: dcfName,
  );

  factory CameraQueueItem.fromMap(Map<dynamic, dynamic> map) {
    return CameraQueueItem(
      seqId: (map['seqId'] as num?)?.toInt() ?? 0,
      dcfName: (map['dcfName'] as String?) ?? '',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      folder: (map['folder'] as String?) ?? '',
      state: switch (map['state']) {
        'receiving' => CameraItemState.receiving,
        'saving' => CameraItemState.saving,
        'landed' => CameraItemState.landed,
        _ => CameraItemState.onCamera,
      },
      hasPreview: (map['hasPreview'] as bool?) ?? false,
      priority: (map['priority'] as bool?) ?? false,
      canAsk: (map['canAsk'] as bool?) ?? false,
      receivedBytes: (map['receivedBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One sync session: from the first file waiting on the camera until the
/// camera has nothing left. Counts survive a dropped connection.
/// The synced photos shown in place of their camera tile (landed before
/// older photos), by the tile's [CameraQueueItem.key]: the synced list
/// leaves them out.
Map<String, SyncedFile> photosInPlace(
  List<CameraQueueItem> tiles,
  Iterable<SyncedFile> files,
) {
  final out = <String, SyncedFile>{};
  for (final t in tiles) {
    if (t.state != CameraItemState.landed) continue;
    for (final f in files) {
      if (f.isFileOf(t)) {
        out[t.key] = f;
        break;
      }
    }
  }
  return out;
}

class LiveSession {
  const LiveSession({
    this.filesDone = 0,
    this.filesTotal = 0,
    this.bytesDone = 0,
    this.bytesRemaining = 0,
    this.rateBytesPerSec = 0,
    this.previewsDone = 0,
    this.previewsTotal = 0,
    this.previewsSupported,
    this.newArriving = 0,
    this.askedArriving = 0,
    this.olderDone = 0,
    this.olderTotal = 0,
    this.olderBytesRemaining = 0,
    this.unreadable = 0,
  });

  final int filesDone;
  final int filesTotal;

  /// Full files received, including the part of the one in flight.
  final int bytesDone;

  /// Still to receive (manifest sizes, or what the camera reports beyond them).
  final int bytesRemaining;

  /// Measured speed; 0 while unknown.
  final double rateBytesPerSec;
  final int previewsDone;
  final int previewsTotal;

  /// null until the camera answers; false when it has no previews.
  final bool? previewsSupported;

  /// The priority lane: new shots, and photos asked for ("Get it now"),
  /// still to come.
  final int newArriving;
  final int askedArriving;

  /// The background lane: the older photos done, in all, and the bytes left.
  final int olderDone;
  final int olderTotal;
  final int olderBytesRemaining;

  /// Photos the camera keeps refusing (deleted on the card while queued, or
  /// unreadable): set aside while the others come, asked for again later.
  final int unreadable;

  /// The priority lane has something: the bar shows both lanes.
  bool get twoLanes => newArriving + askedArriving > 0;

  /// Files are still waiting.
  bool get active => filesTotal > filesDone;

  /// Files still on the camera, for a label next to [tiles]: the session's
  /// count, since the service sends a capped list of tiles.
  int waitingBeside(List<CameraQueueItem> tiles) => math.max(
    tiles.where((t) => t.state != CameraItemState.landed).length,
    filesTotal - filesDone,
  );

  /// Share of the session done, by bytes (smooth while a RAW arrives); by
  /// files when sizes are unknown.
  double get fraction {
    final all = bytesDone + bytesRemaining;
    if (all > 0) return (bytesDone / all).clamp(0.0, 1.0);
    return filesTotal > 0 ? (filesDone / filesTotal).clamp(0.0, 1.0) : 0.0;
  }

  /// Time left at the measured speed; null while the speed is unknown.
  Duration? get eta {
    if (rateBytesPerSec <= 0 || bytesRemaining <= 0) return null;
    return Duration(seconds: (bytesRemaining / rateBytesPerSec).ceil());
  }

  /// The camera's previews are being fetched.
  bool get loadingPreviews =>
      previewsSupported != false && previewsDone < previewsTotal;

  factory LiveSession.fromMap(Map<dynamic, dynamic> map) {
    int i(String k) => (map[k] as num?)?.toInt() ?? 0;
    return LiveSession(
      filesDone: i('filesDone'),
      filesTotal: i('filesTotal'),
      bytesDone: i('bytesDone'),
      bytesRemaining: i('bytesRemaining'),
      rateBytesPerSec: (map['rateBytesPerSec'] as num?)?.toDouble() ?? 0,
      previewsDone: i('previewsDone'),
      previewsTotal: i('previewsTotal'),
      previewsSupported: map['previewsSupported'] as bool?,
      newArriving: i('newArriving'),
      askedArriving: i('askedArriving'),
      olderDone: i('olderDone'),
      olderTotal: i('olderTotal'),
      unreadable: i('unreadable'),
      olderBytesRemaining: i('olderBytesRemaining'),
    );
  }
}

/// Photos the app keeps for one camera (camera history).
class CameraHistory {
  const CameraHistory({
    required this.cameraId,
    required this.count,
    required this.lastSyncedAtMs,
  });

  final String cameraId;
  final int count;
  final int lastSyncedAtMs;

  factory CameraHistory.fromMap(Map<dynamic, dynamic> map) {
    return CameraHistory(
      cameraId: (map['cameraId'] as String?) ?? '',
      count: (map['count'] as num?)?.toInt() ?? 0,
      lastSyncedAtMs: (map['lastSyncedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  static List<CameraHistory> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(CameraHistory.fromMap)
        .where((h) => h.cameraId.isNotEmpty)
        .toList(growable: false);
  }
}
