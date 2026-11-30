import 'package:flutter/services.dart';

/// Which storage a chosen folder is on.
enum SaveVolume {
  /// The phone's own storage.
  phone,

  /// An SD card or a USB drive.
  removable,

  /// Another app's storage (a cloud drive...).
  other,
}

/// Where received photos are saved: the phone's gallery (the default) or a
/// folder chosen in Settings.
class SaveLocation {
  const SaveLocation({
    this.custom = false,
    this.volume = SaveVolume.phone,
    this.volumeName,
    this.path = galleryPath,
    this.available = true,
  });

  /// The gallery's folder: the default, and where photos go when a chosen
  /// folder cannot be used.
  static const galleryPath = ['DCIM', 'BionzLookLab'];

  static const gallery = SaveLocation();

  /// A folder was chosen in Settings.
  final bool custom;
  final SaveVolume volume;

  /// The system's name of the SD card, or the app behind another storage.
  final String? volumeName;

  /// Folders from the top of [volume], as Files shows them.
  final List<String> path;

  /// The chosen folder takes photos now; when false they go to the gallery.
  final bool available;

  factory SaveLocation.fromMap(Map<dynamic, dynamic> map) {
    final path = map['path'];
    return SaveLocation(
      custom: (map['custom'] as bool?) ?? false,
      volume: switch (map['volume']) {
        'removable' => SaveVolume.removable,
        'other' => SaveVolume.other,
        _ => SaveVolume.phone,
      },
      volumeName: map['volumeName'] as String?,
      path: path is List ? path.map((e) => '$e').toList() : galleryPath,
      available: (map['available'] as bool?) ?? true,
    );
  }
}

/// The phone would not let the app write to the picked folder.
class FolderRefused implements Exception {
  const FolderRefused();
}

/// Settings › Storage. Kept apart from SyncBridge so its fakes stay as they are.
abstract class StorageBridge {
  Future<SaveLocation> getSaveLocation();

  /// Opens Android's folder picker. Null when it was closed without a
  /// choice; throws [FolderRefused] for a folder the app cannot write to.
  Future<SaveLocation?> chooseSaveFolder();

  /// Back to the gallery (the default).
  Future<SaveLocation> useGallery();

  /// Shows where photos are saved in the phone's files app; false when no
  /// app can.
  Future<bool> openSaveFolder();
}

class PlatformStorageBridge implements StorageBridge {
  const PlatformStorageBridge();

  static const MethodChannel _method = MethodChannel('com.bionz.looklab/sync');

  Future<SaveLocation> _location(String method) async {
    try {
      final raw = await _method.invokeMethod<dynamic>(method);
      if (raw is Map) return SaveLocation.fromMap(raw);
    } on MissingPluginException {
      // Host widget tests: no Android side, the gallery as before.
    }
    return SaveLocation.gallery;
  }

  @override
  Future<SaveLocation> getSaveLocation() => _location('getSaveLocation');

  @override
  Future<SaveLocation?> chooseSaveFolder() async {
    try {
      final raw = await _method.invokeMethod<dynamic>('chooseSaveFolder');
      return raw is Map ? SaveLocation.fromMap(raw) : null;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'FOLDER_REFUSED') throw const FolderRefused();
      rethrow;
    }
  }

  @override
  Future<SaveLocation> useGallery() => _location('useGalleryForPhotos');

  @override
  Future<bool> openSaveFolder() async {
    try {
      return await _method.invokeMethod<bool>('openSaveFolder') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
