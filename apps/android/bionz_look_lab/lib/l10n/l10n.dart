import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../models/look_models.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Where the language choice is kept. null means "follow the phone".
abstract class LanguageStore {
  Future<String?> load();
  Future<void> save(String? code);
}

/// The phone: the app's own Android SharedPreferences, through the method
/// channel the sync settings already use (no extra plugin).
class ChannelLanguageStore implements LanguageStore {
  static const _channel = MethodChannel('com.bionz.looklab/sync');

  @override
  Future<String?> load() async {
    try {
      return await _channel.invokeMethod<String>('getAppLanguage');
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> save(String? code) async {
    try {
      await _channel.invokeMethod<void>('setAppLanguage', {'code': code});
    } on MissingPluginException {
      // No native side (tests, previews): the choice lasts for this run.
    }
  }
}

/// The saved language if an ARB file exists for it, else null (follow the
/// phone). A store that fails must not block the start, so errors also
/// give null.
Future<String?> loadSavedLanguage(LanguageStore store) async {
  try {
    final code = await store.load();
    return AppLocalizations.supportedLocales.any((l) => l.languageCode == code)
        ? code
        : null;
  } catch (_) {
    return null;
  }
}

/// Tests and previews: kept in memory only.
class MemoryLanguageStore implements LanguageStore {
  MemoryLanguageStore([this._code]);

  String? _code;

  @override
  Future<String?> load() async => _code;

  @override
  Future<void> save(String? code) async => _code = code;
}

/// Gives the screens the current language choice and a way to change it.
class AppLanguage extends InheritedWidget {
  const AppLanguage({
    super.key,
    required this.code,
    required this.onChanged,
    required super.child,
  });

  /// Language code chosen in Settings, or null for the phone's language.
  final String? code;
  final ValueChanged<String?> onChanged;

  static AppLanguage of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguage>()!;

  @override
  bool updateShouldNotify(AppLanguage old) => old.code != code;
}

/// Numbers, speeds and dates in the current language.
abstract final class LabFormat {
  static String _locale(BuildContext c) =>
      Localizations.localeOf(c).toLanguageTag();

  static String decimal(BuildContext c, double v, {int digits = 1}) =>
      NumberFormat.decimalPatternDigits(
        locale: _locale(c),
        decimalDigits: digits,
      ).format(v);

  static String speed(BuildContext c, double mbps, {int digits = 1}) =>
      c.l10n.speed(decimal(c, mbps, digits: digits));

  static String date(BuildContext c, int ms) =>
      DateFormat.yMMMd(_locale(c))
          .format(DateTime.fromMillisecondsSinceEpoch(ms));

  /// "820 KB", "512 MB", "1.9 GB" (binary units, like the photo sizes).
  static String bytes(BuildContext c, int n) {
    const kb = 1024, mb = kb * 1024, gb = mb * 1024;
    if (n >= gb) return c.l10n.sizeGb(decimal(c, n / gb));
    if (n >= mb) return c.l10n.sizeMb(decimal(c, n / mb, digits: 0));
    return c.l10n.sizeKb(decimal(c, n / kb, digits: 0));
  }

  /// "less than a minute", "about 12 min", "about 1 h 5 min" (rounded up).
  static String eta(BuildContext c, Duration d) {
    if (d.inSeconds < 60) return c.l10n.etaUnderMinute;
    final minutes = (d.inSeconds / 60).ceil();
    if (minutes < 60) return c.l10n.etaMinutes(minutes);
    if (minutes % 60 == 0) return c.l10n.etaHoursOnly(minutes ~/ 60);
    return c.l10n.etaHours(minutes ~/ 60, minutes % 60);
  }
}

/// The sync service's states, which it sends as English words. Unknown
/// states are shown as they come.
extension NativeStates on AppLocalizations {
  static final _waiting = RegExp(r'^Waiting \((\d+) ms\)$');

  String connectionState(String raw) {
    switch (raw) {
      case 'Connected':
        return stateConnected;
      case 'Connecting':
        return stateConnecting;
      case 'Stopped':
        return stateStopped;
    }
    final waiting = _waiting.firstMatch(raw);
    if (waiting != null) {
      return stateWaiting((int.parse(waiting.group(1)!) / 1000).ceil());
    }
    return raw;
  }

  /// Start of the Home headline while the service looks for the camera.
  String headlineLead(String raw) => switch (raw) {
    'Connecting' => headConnectingLead,
    _ when _waiting.hasMatch(raw) => headWaitingLead,
    _ => '${connectionState(raw)} ',
  };

  String powerState(String raw) => switch (raw) {
    'ACTIVE' => powerActive,
    'STANDBY' => powerStandby,
    'OFF' => powerOff,
    _ => raw,
  };
}

/// Names of the editor's tools and sliders (the models keep English ids).
extension ToolLabels on AppLocalizations {
  String tool(ToolCategory c) => switch (c) {
    ToolCategory.presets => toolPresets,
    ToolCategory.film => toolFilm,
    ToolCategory.light => toolLight,
    ToolCategory.color => toolColor,
    ToolCategory.detail => toolDetail,
  };

  String param(AdjustParam p) => switch (p) {
    AdjustParam.exposure => paramExposure,
    AdjustParam.contrast => paramContrast,
    AdjustParam.highlights => paramHighlights,
    AdjustParam.shadows => paramShadows,
    AdjustParam.whites => paramWhites,
    AdjustParam.blacks => paramBlacks,
    AdjustParam.warmth => paramTemp,
    AdjustParam.tint => paramTint,
    AdjustParam.vibrance => paramVibrance,
    AdjustParam.saturation => paramSaturation,
    AdjustParam.dirCouplers => paramDirCouplers,
    AdjustParam.halation => paramHalation,
    AdjustParam.grain => paramGrain,
    AdjustParam.fade => paramFade,
    AdjustParam.structure => paramStructure,
    AdjustParam.clarity => paramClarity,
    AdjustParam.sharpen => paramSharpen,
    AdjustParam.vignette => paramVignette,
  };
}
