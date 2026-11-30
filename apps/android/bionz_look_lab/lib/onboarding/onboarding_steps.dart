import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../ui/camera_art.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/local_assets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';
import 'camera_catalog.dart';
import 'camera_detection.dart';
import 'camera_identity.dart';
import 'onboarding_widgets.dart';
import 'permission_bridge.dart';
import 'setup_art.dart';
import 'setup_icons.dart';
import 'setup_store.dart';

export 'setup_store.dart' show SetupStep;

/// Language choices: the phone's, then every language with an ARB file
/// (same list as the Settings picker).
List<(String?, String)> languageChoices(BuildContext context) => [
  (null, context.l10n.languageSystem),
  for (final locale in AppLocalizations.supportedLocales)
    (locale.languageCode, lookupAppLocalizations(locale).languageName),
];

/// The language the app shows when it follows the phone.
String phoneLanguageName() {
  final phone = WidgetsBinding.instance.platformDispatcher.locale;
  final match = AppLocalizations.supportedLocales.firstWhere(
    (l) => l.languageCode == phone.languageCode,
    orElse: () => const Locale('en'),
  );
  return lookupAppLocalizations(match).languageName;
}

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({super.key, required this.camera, required this.photos});

  final CameraModel camera;
  final List<Uint8List> photos;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StepLayout(
      eyebrow: 'BIONZ Look Lab',
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: l.obWelcomeLead,
              style: const TextStyle(
                fontWeight: FontWeight.w400,
                letterSpacing: -0.4,
              ),
            ),
            TextSpan(text: l.obWelcomeStrong),
          ],
        ),
      ),
      body: l.obWelcomeBody,
      art: WelcomeArt(camera: camera, photos: photos),
    );
  }
}

class LanguageStep extends StatelessWidget {
  const LanguageStep({super.key, required this.eyebrow});

  final String eyebrow;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final language = AppLanguage.of(context);
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obLanguageTitle),
      body: l.obLanguageBody,
      content: RowGroup(
        children: [
          for (final (code, name) in languageChoices(context))
            ChoiceRow(
              title: name,
              detail: code == null
                  ? l.obLanguageSystemDetail(phoneLanguageName())
                  : null,
              selected: language.code == code,
              onTap: () => language.onChanged(code),
            ),
        ],
      ),
    );
  }
}

class CameraStep extends StatelessWidget {
  const CameraStep({
    super.key,
    required this.eyebrow,
    required this.selected,
    required this.onSelect,
    this.detected,
  });

  final String eyebrow;
  final CameraModel selected;

  /// A camera tapped, or "Use the …" under a detected camera.
  final ValueChanged<CameraModel> onSelect;

  /// The camera the app last read, if any: shown above the list.
  final CameraIdentity? detected;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final supported = CameraCatalog.models.where((m) => m.supported);
    final modsOnly = CameraCatalog.models.where(
      (m) => !m.supported && m.hasMods,
    );
    final notYet = CameraCatalog.models.where(
      (m) => !m.supported && !m.hasMods,
    );
    final read = detected;
    final readModel = read?.model;
    String? detail(CameraModel m) {
      if (m.supported) {
        return l.obCameraFirmware(
          CameraCatalog.supportedBuilds[0],
          CameraCatalog.supportedBuilds[1],
        );
      }
      if (m.hasMods) return l.obCameraModsFirmware(m.modsFirmware!);
      return null;
    }

    ChoiceRow row(CameraModel m) => ChoiceRow(
      title: m.code,
      subtitle: m.nickname,
      detail: detail(m),
      selected: m.id == selected.id,
      onTap: () => onSelect(m),
    );
    Widget caption(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.xxs, Space.xs, Space.xxs, 0),
      child: Text(text, style: LabType.caption),
    );
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obCameraTitle),
      body: l.obCameraBody,
      art: _CameraPreview(camera: selected),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (read != null) ...[
            NoteBox(detectedLine(l, read), color: LabColors.ink),
            if (readModel != null && readModel.id != selected.id) ...[
              const SizedBox(height: Space.xs),
              NoteBox(
                l.obDetectedDiffers(readModel.code),
                color: LabColors.warning,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => onSelect(readModel),
                  child: Text(l.obUseDetected(readModel.code)),
                ),
              ),
            ],
            const SizedBox(height: Space.md),
          ],
          _GroupTitle(l.obGroupSupported),
          RowGroup(children: [for (final m in supported) row(m)]),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.xxs,
              Space.xs,
              Space.xxs,
              0,
            ),
            child: Text(l.obCameraEarly, style: LabType.caption),
          ),
          const SizedBox(height: Space.lg),
          _GroupTitle(l.obGroupModsOnly),
          RowGroup(children: [for (final m in modsOnly) row(m)]),
          caption(l.obModsOnlyDetail),
          const SizedBox(height: Space.lg),
          _GroupTitle(l.obGroupNotYet),
          RowGroup(children: [for (final m in notYet) row(m)]),
          caption(l.obNotYetDetail),
          if (!selected.supported) ...[
            const SizedBox(height: Space.md),
            NoteBox(
              l.obCameraUnsupportedNote(selected.code),
              color: LabColors.warning,
            ),
          ],
        ],
      ),
    );
  }
}

/// The chosen camera: picture, model code and what WiFiSync says about it.
class _CameraPreview extends StatelessWidget {
  const _CameraPreview({required this.camera});

  final CameraModel camera;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return LayoutBuilder(
      builder: (ctx, c) => Column(
        children: [
          // Room for the orange disc, which rises above the camera's box.
          const SizedBox(height: Space.md),
          AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            child: CameraArt(
              key: ValueKey(camera.id),
              width: math.min(c.maxWidth * 0.62, 250),
              asset: camera.localAsset,
              prism: camera.prism,
            ),
          ),
          const SizedBox(height: Space.md),
          Text(camera.code, style: LabType.product),
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StatusDot(
                color: camera.supported ? LabColors.live : LabColors.warning,
              ),
              const SizedBox(width: 6),
              Text(
                camera.supported ? l.obGroupSupported : l.obGroupNotYet,
                style: LabType.label.copyWith(
                  fontSize: 13,
                  color: camera.supported
                      ? LabColors.inkSoft
                      : LabColors.warning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Putting WiFiSync on a camera it is built for. The package depends on
/// the firmware build: named when the app has read it.
class InstallStep extends StatelessWidget {
  const InstallStep({
    super.key,
    required this.eyebrow,
    required this.camera,
    required this.onOpenGuide,
    this.detected,
    this.mismatch,
  });

  final String eyebrow;
  final CameraModel camera;
  final VoidCallback onOpenGuide;

  /// The camera the app last read; its build names the package.
  final CameraIdentity? detected;

  /// The camera's WiFiSync was made for another build than it reads now.
  final BuildMismatch? mismatch;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final steps = [
      (l.obInstall1Title, l.obInstall1Detail),
      (l.obInstall2Title, l.obInstall2Detail),
      (l.obInstall3Title, l.obInstall3Detail),
    ];
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obInstallTitle),
      body: l.obInstallBody,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mismatchWarning(l, mismatch) case final warning?) ...[
            NoteBox(warning, color: LabColors.warning),
            const SizedBox(height: Space.xs),
          ],
          NoteBox(_packageNote(l), color: LabColors.ink),
          const SizedBox(height: Space.md),
          RowGroup(
            children: [
              for (final (i, (title, detail)) in steps.indexed)
                _NumberedRow(number: i + 1, title: title, detail: detail),
            ],
          ),
          const SizedBox(height: Space.md),
          NoteBox(l.obInstallNote),
          const SizedBox(height: Space.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: onOpenGuide,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(l.obInstallGuide)),
                  const SizedBox(width: Space.xs),
                  const LabIcon(LabGlyph.arrowUpRight, size: 16),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          SelectableText(
            CameraCatalog.installGuideUrl.replaceFirst('https://', ''),
            style: LabType.code.copyWith(fontSize: 11, color: LabColors.muted),
          ),
        ],
      ),
    );
  }

  /// Which WiFiSync package: the one made for the build the app read, or
  /// how to tell the two builds of firmware 2.00 apart.
  String _packageNote(AppLocalizations l) {
    final read = detected;
    final package = read == null || read.model?.id != camera.id
        ? null
        : CameraIdentities.packageForBuild(read.modelCode, read.build);
    return package != null
        ? l.obInstallPackage(package.build, package.target)
        : l.obInstallPackageAny(
            CameraCatalog.supportedBuilds[0],
            CameraCatalog.supportedBuilds[1],
          );
  }
}

/// In place of the install, for a camera WiFiSync is not built for: what
/// works with it and what does not, so nothing in the setup is a dead end.
class CompatibilityStep extends StatelessWidget {
  const CompatibilityStep({
    super.key,
    required this.eyebrow,
    required this.camera,
  });

  final String eyebrow;
  final CameraModel camera;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obCompatTitle(camera.code)),
      body: l.obCompatBody,
      content: RowGroup(
        children: [
          _CompatRow(
            works: false,
            title: l.obCompatPhotosTitle,
            detail: l.obCompatPhotosNo(camera.code),
          ),
          _CompatRow(
            works: camera.hasMods,
            title: l.obCompatModsTitle,
            detail: camera.hasMods
                ? l.obCompatModsYes(camera.code, camera.modsFirmware!)
                : l.obCompatModsNo(camera.code),
          ),
          _CompatRow(
            works: true,
            title: l.obCompatLooksTitle,
            detail: l.obCompatLooksYes,
          ),
          _CompatRow(
            works: true,
            title: l.obCompatOtherTitle,
            detail: l.obCompatOtherYes,
          ),
        ],
      ),
    );
  }
}

/// One line of [CompatibilityStep]: a check or a cross, then the words.
class _CompatRow extends StatelessWidget {
  const _CompatRow({
    required this.works,
    required this.title,
    required this.detail,
  });

  final bool works;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: works
                ? const SetupIcon(
                    SetupGlyph.check,
                    size: 18,
                    color: LabColors.live,
                    strokeWidth: 2,
                  )
                : const LabIcon(
                    LabGlyph.close,
                    size: 18,
                    color: LabColors.warning,
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: LabType.label),
                const SizedBox(height: 3),
                Text(detail, style: LabType.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NumberedRow extends StatelessWidget {
  const _NumberedRow({
    required this.number,
    required this.title,
    required this.detail,
  });

  final int number;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.md,
        Space.sm + 2,
        Space.md,
        Space.sm + 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              number.toString().padLeft(2, '0'),
              style: LabType.code.copyWith(
                fontSize: 13,
                height: 1.3,
                color: LabColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: LabType.label),
                const SizedBox(height: 3),
                Text(detail, style: LabType.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WifiStep extends StatelessWidget {
  const WifiStep({
    super.key,
    required this.eyebrow,
    required this.camera,
    required this.ssid,
    required this.psk,
    required this.showPassword,
    required this.onTogglePassword,
    required this.autoSuggest,
    required this.onAutoSuggest,
    required this.onUseDefaults,
    required this.usingDefaults,
    this.join,
  });

  final String eyebrow;
  final CameraModel camera;
  final TextEditingController ssid;
  final TextEditingController psk;
  final bool showPassword;
  final VoidCallback onTogglePassword;
  final bool autoSuggest;
  final ValueChanged<bool> onAutoSuggest;
  final VoidCallback onUseDefaults;
  final bool usingDefaults;

  /// "Connect to the camera's Wi-Fi", when the bridge can ask Android.
  final Widget? join;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final typed = psk.text.trim();
    final badLength =
        typed.isNotEmpty && (typed.length < 8 || typed.length > 63);
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obWifiTitle),
      body: l.obWifiBody,
      art: WifiDiagram(
        camera: camera,
        ssid: ssid.text.trim().isEmpty ? '…' : ssid.text.trim(),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: LabColors.surface,
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.md,
              Space.md,
              Space.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ssid,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l.fieldWifiName),
                ),
                const SizedBox(height: Space.sm),
                TextField(
                  controller: psk,
                  obscureText: !showPassword,
                  decoration: InputDecoration(
                    labelText: l.fieldWifiPassword,
                    suffixIcon: IconButton(
                      tooltip: showPassword ? l.hidePassword : l.showPassword,
                      onPressed: onTogglePassword,
                      icon: LabIcon(
                        LabGlyph.eye,
                        size: 20,
                        color: showPassword ? LabColors.ink : LabColors.muted,
                      ),
                    ),
                  ),
                ),
                if (badLength) ...[
                  const SizedBox(height: Space.xs),
                  Text(
                    l.obWifiPasswordLength,
                    style: LabType.caption.copyWith(color: LabColors.warning),
                  ),
                ],
                SettingRow(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  title: l.suggestNetwork,
                  subtitle: l.suggestNetworkDetail,
                  trailing: Switch(
                    value: autoSuggest,
                    onChanged: onAutoSuggest,
                  ),
                  onTap: () => onAutoSuggest(!autoSuggest),
                ),
                if (join != null) ...[join!, const SizedBox(height: Space.sm)],
              ],
            ),
          ),
          const SizedBox(height: Space.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: Space.xxs,
                    top: Space.xxs,
                  ),
                  child: Text(l.obWifiCfgHint, style: LabType.caption),
                ),
              ),
              // Only when the fields differ from the defaults.
              if (!usingDefaults) ...[
                const SizedBox(width: Space.sm),
                TextLink(l.obUseDefaults, onTap: onUseDefaults),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class PermissionsStep extends StatelessWidget {
  const PermissionsStep({
    super.key,
    required this.eyebrow,
    required this.perms,
    required this.batteryExempt,
    required this.onRequest,
    required this.onOpenSettings,
    required this.onAllowBattery,
  });

  final String eyebrow;

  /// Null while the first check runs.
  final PermissionSnapshot? perms;
  final bool? batteryExempt;
  final ValueChanged<AppPermission> onRequest;
  final ValueChanged<AppPermission> onOpenSettings;
  final VoidCallback onAllowBattery;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = perms;
    final location = p?.wifiIsLocation ?? false;
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obPermsTitle),
      body: l.obPermsBody,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              PermissionRow(
                icon: const SetupIcon(SetupGlyph.bell, size: 20),
                title: l.obPermNotifTitle,
                reason: l.obPermNotifReason,
                without: l.obPermNotifSkip,
                state: p?.notifications,
                onAllow: () => onRequest(AppPermission.notifications),
                onOpenSettings: () =>
                    onOpenSettings(AppPermission.notifications),
              ),
              PermissionRow(
                icon: location
                    ? const SetupIcon(SetupGlyph.pin, size: 20)
                    : const LabIcon(LabGlyph.wifi, size: 20),
                title: location ? l.obPermLocationTitle : l.obPermNearbyTitle,
                reason: location
                    ? l.obPermLocationReason
                    : l.obPermNearbyReason,
                without: l.obPermWifiSkip,
                state: p?.nearbyWifi,
                onAllow: () => onRequest(AppPermission.nearbyWifi),
                onOpenSettings: () => onOpenSettings(AppPermission.nearbyWifi),
              ),
              PermissionRow(
                icon: const SetupIcon(SetupGlyph.battery, size: 20),
                title: l.obPermBatteryTitle,
                reason: l.obPermBatteryReason,
                without: l.obPermBatterySkip,
                state: switch (batteryExempt) {
                  null => null,
                  true => PermissionState.granted,
                  false => PermissionState.denied,
                },
                onAllow: onAllowBattery,
                onOpenSettings: onAllowBattery,
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Padding(
            padding: const EdgeInsets.only(left: Space.xxs),
            child: Text(l.obPermLater, style: LabType.caption),
          ),
        ],
      ),
    );
  }
}

/// One permission: why the app asks, its current state, and the button
/// that asks (or opens the settings when Android no longer asks).
class PermissionRow extends StatelessWidget {
  const PermissionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.reason,
    required this.without,
    required this.state,
    required this.onAllow,
    required this.onOpenSettings,
  });

  final Widget icon;
  final String title;
  final String reason;

  /// What does not work without it, shown while it is not granted.
  final String without;

  /// Null while unknown.
  final PermissionState? state;
  final VoidCallback onAllow;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = state;
    final ok = s?.ok ?? false;
    final blocked = s == PermissionState.blocked;
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconDisc(child: icon),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(title, style: LabType.label)),
                      if (ok) ...[
                        const SizedBox(width: Space.xs),
                        const SetupIcon(
                          SetupGlyph.check,
                          size: 16,
                          color: LabColors.live,
                          strokeWidth: 2,
                        ),
                        const SizedBox(width: Space.xxs),
                        Text(
                          l.obPermAllowed,
                          style: LabType.caption.copyWith(
                            color: LabColors.live,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(reason, style: LabType.caption),
                  if (blocked) ...[
                    const SizedBox(height: Space.xxs),
                    Text(
                      l.obPermBlocked,
                      style: LabType.caption.copyWith(
                        color: LabColors.inkSoft,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (s != null && !ok) ...[
                    const SizedBox(height: Space.xxs),
                    Text(
                      without,
                      style: LabType.caption.copyWith(color: LabColors.warning),
                    ),
                    const SizedBox(height: Space.sm),
                    OutlinedButton(
                      onPressed: blocked ? onOpenSettings : onAllow,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 40),
                      ),
                      child: Text(
                        blocked ? l.obPermOpenSettings : l.obPermAllow,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LookStep extends StatelessWidget {
  const LookStep({
    super.key,
    required this.eyebrow,
    required this.catalog,
    required this.onSelect,
  });

  final String eyebrow;

  /// Null while it loads.
  final LookCatalog? catalog;
  final ValueChanged<String?> onSelect;

  String _stockName(String id) {
    for (final s in catalog?.stocks ?? const <FilmStockInfo>[]) {
      if (s.id == id) return s.name;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final activeId = catalog?.autoApplyPresetId;
    final active = catalog?.findPreset(activeId);
    final tiles = [
      _LookTile(
        title: l.autoApplyOff,
        cover: const FilmCover(label: 'RAW'),
        selected: activeId == null,
        badge: false,
        onTap: () => onSelect(null),
      ),
      for (final p in catalog?.presets ?? const <LookPreset>[])
        _LookTile(
          title: p.name,
          cover: LocalAssetImage(
            lookReferenceAsset(p.stockId),
            fallback: FilmCover(label: filmSpeed(_stockName(p.stockId))),
          ),
          selected: activeId == p.id,
          onTap: () => onSelect(p.id),
        ),
    ];
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obLookTitle),
      body: l.obLookBody,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (ctx, c) {
              const gap = Space.sm;
              final columns = (c.maxWidth / 118).floor().clamp(2, 5);
              final width = (c.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: Space.md,
                children: [
                  for (final t in tiles) SizedBox(width: width, child: t),
                ],
              );
            },
          ),
          const SizedBox(height: Space.md),
          Text(
            active == null
                ? l.autoApplyOffCaption
                : l.autoApplyOnArrival(active.name),
            style: LabType.caption,
          ),
        ],
      ),
    );
  }
}

class _LookTile extends StatelessWidget {
  const _LookTile({
    required this.title,
    required this.cover,
    required this.selected,
    required this.onTap,
    this.badge = true,
  });

  final String title;
  final Widget cover;
  final bool selected;
  final VoidCallback onTap;

  /// The AUTO tag when selected (not on "OFF").
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: Motion.of(context, Motion.fast),
              curve: Motion.curve,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: selected ? LabColors.accent : LabColors.surface,
                borderRadius: Radii.smAll,
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(3)),
                child: AspectRatio(
                  aspectRatio: 4 / 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      cover,
                      if (selected && badge)
                        Positioned(
                          left: Space.xxs + 2,
                          top: Space.xxs + 2,
                          child: LabBadge(
                            context.l10n.tagAuto,
                            background: LabColors.accent,
                            color: LabColors.onAccent,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: LabType.label.copyWith(fontSize: 13, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of the closing summary, with a way back to its step.
class SummaryItem {
  const SummaryItem(
    this.label,
    this.value,
    this.step, {
    this.warn = false,
    this.link,
  });

  final String label;
  final String value;
  final SetupStep step;
  final bool warn;

  /// The link's word; "Change" when null.
  final String? link;
}

class DoneStep extends StatelessWidget {
  const DoneStep({
    super.key,
    required this.eyebrow,
    required this.camera,
    required this.items,
    required this.onChange,
    this.wifiLater = false,
  });

  final String eyebrow;
  final CameraModel camera;
  final List<SummaryItem> items;

  /// The camera Wi-Fi was left for later.
  final bool wifiLater;
  final ValueChanged<SetupStep> onChange;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StepLayout(
      eyebrow: eyebrow,
      title: Text(l.obDoneTitle),
      body: !camera.supported
          ? l.obDoneBodyUnsupported(camera.code)
          : (wifiLater ? l.obDoneBodyWifiLater : l.obDoneBody),
      content: RowGroup(
        children: [
          for (final item in items)
            SettingRow(
              title: item.label,
              subtitle: item.value,
              subtitleColor: item.warn ? LabColors.warning : null,
              trailing: TextLink(
                item.link ?? l.obChange,
                onTap: () => onChange(item.step),
              ),
              onTap: () => onChange(item.step),
            ),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.xxs, bottom: Space.xs),
      child: Eyebrow(text),
    );
  }
}
