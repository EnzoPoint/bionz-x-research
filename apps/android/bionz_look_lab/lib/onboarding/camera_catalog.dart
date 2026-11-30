import 'package:flutter/foundation.dart';

/// Camera bodies the setup lists, and whether WiFiSync runs on them.
///
/// Only repository facts, nothing guessed:
/// - The bodies and their order come from `src/a6400/targets/catalog.py`
///   (DEFAULT_REGISTRY, then the ILCE-6000 of CXD90014_REGISTRY); the short
///   names come from each profile's `model_name` in
///   `src/a6400/targets/bodies/`.
/// - WiFiSync is "a RAM-only SMOD v2 mod for the Sony ILCE-6400 (CXD90045,
///   firmware 2.00; one package per internal build)" (`mods/wifisync/
///   README.md`): the default package pins build 8.2.6.0 and
///   `--target ilce_6400_8257` pins 8.2.5.7, the public updater's build
///   (receipt: `docs/evidence/external-wifisync-retail-200/README.md`).
///   No other body is mentioned, so every other one is "not supported yet".
/// - The same README still says WiFiSync has not run on a camera yet
///   (verified offline). Since 2026-11-29 it has run on a real ILCE-6400 on
///   firmware 2.00, build 8.2.5.7; build 8.2.6.0 is still checked offline
///   only. The setup says exactly that (obCameraEarly).
enum WifiSyncSupport { supported, notYet }

@immutable
class CameraModel {
  const CameraModel({
    required this.id,
    required this.code,
    this.nickname,
    this.support = WifiSyncSupport.notYet,
    this.prism = false,
  });

  /// Target id in `src/a6400/targets/` (ilce_6400, zv_e10, ...).
  final String id;

  /// Sony's model code, as printed under the camera (ILCE-6400).
  final String code;

  /// Short name from the profile's `model_name` (a6400), when it has one.
  final String? nickname;

  final WifiSyncSupport support;

  /// Viewfinder hump over the mount (a7-style bodies), for the painted
  /// camera's proportions.
  final bool prism;

  bool get supported => support == WifiSyncSupport.supported;

  /// Name used in sentences and headlines: "Connected to a6400".
  String get shortName => nickname ?? code;

  /// Optional local-only photo of this body, never committed (see
  /// assets/local/README.md): the code in lower case with "ILCE-" written
  /// "a", so ILCE-6400 keeps the existing `a6400.png` slot.
  String get localAsset =>
      'assets/local/${code.toLowerCase().replaceFirst('ilce-', 'a')}.png';
}

abstract final class CameraCatalog {
  static const defaultModel = CameraModel(
    id: 'ilce_6400',
    code: 'ILCE-6400',
    nickname: 'a6400',
    support: WifiSyncSupport.supported,
  );

  /// Firmware builds with a WiFiSync package. Both show 2.00 in the menu.
  static const supportedBuilds = ['8.2.6.0', '8.2.5.7'];

  /// The repository's link for WiFiSync: what it is and how to install it.
  static const installGuideUrl =
      'https://github.com/ivica00/bionz-x-research/blob/main/mods/wifisync/README.md';

  static const models = <CameraModel>[
    defaultModel,
    CameraModel(id: 'ilce_6400a', code: 'ILCE-6400A', nickname: 'a6400A'),
    CameraModel(id: 'zv_e10', code: 'ZV-E10'),
    CameraModel(id: 'ilce_6100', code: 'ILCE-6100', nickname: 'a6100'),
    CameraModel(id: 'ilce_6600', code: 'ILCE-6600', nickname: 'a6600'),
    CameraModel(id: 'ilce_7c', code: 'ILCE-7C'),
    CameraModel(
      id: 'ilce_7m3',
      code: 'ILCE-7M3',
      nickname: 'a7 III',
      prism: true,
    ),
    CameraModel(
      id: 'ilce_7rm4a',
      code: 'ILCE-7RM4A',
      nickname: 'a7R IVA',
      prism: true,
    ),
    CameraModel(id: 'ilce_6000', code: 'ILCE-6000', nickname: 'a6000'),
  ];

  static CameraModel? byId(String? id) {
    if (id == null) return null;
    for (final m in models) {
      if (m.id == id) return m;
    }
    return null;
  }
}
