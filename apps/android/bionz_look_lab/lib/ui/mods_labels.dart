import 'package:flutter/painting.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import 'tokens.dart';

/// Where the camera stands for mods, as the Setup section says it.
enum ModsPhase {
  checking,
  unavailable,
  offline,

  /// A camera on USB, not read (yet, or the read stopped).
  attached,
  found,
  blocked,
  unsupported,

  /// Debugger in place, Mod Loader not running.
  helper,
  ready;

  /// null: the first scan has not answered yet.
  static ModsPhase of(ModsCameraStatus? s) {
    if (s == null) return checking;
    return switch (s.state) {
      ModsCameraState.unavailable => unavailable,
      ModsCameraState.offline => offline,
      ModsCameraState.attached => attached,
      ModsCameraState.found => found,
      ModsCameraState.blocked => blocked,
      ModsCameraState.unsupported => unsupported,
      ModsCameraState.ready => s.loaderRunning ? ready : helper,
    };
  }

  Color get color => switch (this) {
    checking || unavailable || offline => LabColors.tick,
    attached || found || helper => LabColors.warning,
    blocked || unsupported => LabColors.danger,
    ready => LabColors.live,
  };
}

/// Mods tab words that depend on catalog or camera values.
extension ModsText on AppLocalizations {
  String modsHeadline(ModsPhase phase, String? model) {
    final m = model ?? modsUnknownModel;
    return switch (phase) {
      ModsPhase.checking => modsChecking,
      ModsPhase.unavailable => modsStateUnavailable,
      ModsPhase.offline => modsStateOffline,
      ModsPhase.attached => modsStateAttached,
      ModsPhase.found => modsStateFound(m),
      ModsPhase.blocked => modsStateBlocked(m),
      ModsPhase.unsupported => modsStateUnsupported(m),
      ModsPhase.helper => modsStateHelper(m),
      ModsPhase.ready => modsStateReady(m),
    };
  }

  String? modsHint(ModsPhase phase) => switch (phase) {
    ModsPhase.checking => null,
    ModsPhase.unavailable => modsStateUnavailableHint,
    ModsPhase.offline => modsStateOfflineHint,
    ModsPhase.attached => modsStateAttachedHint,
    ModsPhase.found => modsStateFoundHint,
    ModsPhase.blocked => modsStateBlockedHint,
    ModsPhase.unsupported => modsStateUnsupportedHint,
    ModsPhase.helper => modsStateHelperHint,
    ModsPhase.ready => modsStateReadyHint,
  };

  /// The next steps, one per line (none while the first scan runs).
  List<String> modsNext(ModsPhase phase) {
    final text = switch (phase) {
      ModsPhase.checking => '',
      ModsPhase.unavailable => modsNextUnavailable,
      ModsPhase.offline => modsNextOffline,
      ModsPhase.attached => modsUsbNextAttached,
      ModsPhase.found => modsNextFound,
      ModsPhase.blocked => modsNextBlocked,
      ModsPhase.unsupported => modsNextUnsupported,
      ModsPhase.helper => modsNextHelper,
      ModsPhase.ready => modsNextReady,
    };
    return text.isEmpty ? const [] : text.split('\n');
  }

  /// [modsHint], said for the phone's own USB read when there is one: why
  /// a plugged-in camera was not read.
  String? modsHintFor(ModsCameraStatus? s) {
    final phase = ModsPhase.of(s);
    final stage = s?.usb?.stage;
    if (phase == ModsPhase.attached && stage != null && stage != 'not_read') {
      return modsStage(stage);
    }
    return modsHint(phase);
  }

  /// [modsNext], with the phone's cable steps when the phone reads the
  /// camera over USB.
  List<String> modsNextFor(ModsCameraStatus? s) {
    final phase = ModsPhase.of(s);
    final usb = s?.usb;
    if (usb == null) return modsNext(phase);
    return switch (phase) {
      ModsPhase.offline => modsUsbNextOffline.split('\n'),
      ModsPhase.found when !usb.debuggerReachable => [
        ...modsNext(phase),
        modsUsbNoAnswerNext,
      ],
      _ => modsNext(phase),
    };
  }

  String loaderValue(ModLoaderState s) => switch (s) {
    ModLoaderState.running => modsValueRunning,
    ModLoaderState.staged => modsValueStaged,
    ModLoaderState.unknown => modsValueUnknown,
    ModLoaderState.none => modsValueStopped,
  };

  String statusBadge(ModStatus s) => switch (s) {
    ModStatus.verified => modsBadgeVerified,
    ModStatus.usable => modsBadgeUsable,
    ModStatus.experimental || ModStatus.other => modsBadgeExperimental,
  };

  String persistenceBadge(ModPersistence p) => switch (p) {
    ModPersistence.ramOnly => modsBadgeMemory,
    ModPersistence.permanent => modsBadgePermanent,
  };

  /// What a mod does, in plain words, for the ILCE-6400 catalog; null for
  /// mods without one (the catalog's own summary is shown instead).
  String? modPlain(String id) => switch (id) {
    'menu_touch_full' => modPlainMenuTouchFull,
    'arrivederci' => modPlainArrivederci,
    'rear_lcd_60fps' => modPlainRearLcd60fps,
    'mods_tab_look' => modPlainModsTabLook,
    'open_gate_sensor' => modPlainOpenGateSensor,
    'open_gate_32' => modPlainOpenGate32,
    _ => null,
  };

  /// The catalog's warning in plain words, when there is one.
  String? modWarning(String id) => switch (id) {
    'arrivederci' => modWarnArrivederci,
    'open_gate_sensor' => modWarnOpenGateSensor,
    'open_gate_32' => modWarnOpenGate32,
    _ => null,
  };

  String? tweakPlain(String id) => switch (id) {
    'recLimit' => tweakPlainRecLimit,
    'recLimit4k' => tweakPlainRecLimit4k,
    'language' => tweakPlainLanguage,
    'palNtscSelector' => tweakPlainPalNtsc,
    _ => null,
  };
}

Color modStatusColor(ModStatus s) => switch (s) {
  ModStatus.verified => LabColors.live,
  ModStatus.usable => LabColors.ink,
  ModStatus.experimental || ModStatus.other => LabColors.warning,
};

/// "open_gate" -> "Open Gate".
String exclusiveGroupName(String group) => group
    .split('_')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');
