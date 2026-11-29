import 'package:flutter/painting.dart';

/// Design tokens for BIONZ Look Lab.
///
/// Every screen takes its colours, spacing, radii and type from here, so the
/// app keeps one visual system. Orange is the only accent: primary actions,
/// the active pill and the selected state. Everything else is ink on paper.
abstract final class LabColors {
  static const Color background = Color(0xFFF3F3F5);
  static const Color surface = Color(0xFFFFFFFF);

  /// Empty photo slots, unexposed frames, sunken tracks.
  static const Color sunken = Color(0xFFE8E8EC);

  static const Color ink = Color(0xFF121316);
  static const Color inkSoft = Color(0xFF45474E);
  static const Color muted = Color(0xFF8A8E97);
  static const Color line = Color(0xFFE2E3E7);

  /// Ruler ticks outside the active range of the editor dial.
  static const Color tick = Color(0xFFC3C5CB);

  static const Color accent = Color(0xFFE8661C);
  static const Color onAccent = Color(0xFFFFFFFF);

  /// Status colours, used for small text and dots only.
  static const Color live = Color(0xFF2F9E5B);
  static const Color warning = Color(0xFFA35F00);
  static const Color danger = Color(0xFFB3261E);

  /// Camera illustration greys (flat, no gradients).
  static const Color bodyDark = Color(0xFF1C1D21);
  static const Color bodyDeep = Color(0xFF141518);
  static const Color bodyEdge = Color(0xFF2C2D33);
  static const Color metal = Color(0xFFC9CCD2);
}

/// One spacing scale, in logical pixels.
abstract final class Space {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Side gutter for every page.
  static const double gutter = md;
}

/// One radius scale.
abstract final class Radii {
  /// Badges, small tags, photo corners inside the editor.
  static const double sm = 6;

  /// Photos, tiles, inputs, option rows.
  static const double md = 12;

  /// Cards and sheets.
  static const double lg = 20;

  static const double pill = 999;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}

/// Type scale. Three weights only (500, 700, 800). Big titles use tight
/// negative tracking; counts and measurements use tabular figures.
abstract final class LabType {
  static const String family = 'PlusJakartaSans';
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 34,
    height: 1.06,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.5,
    color: LabColors.ink,
  );

  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 26,
    height: 1.08,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.0,
    color: LabColors.ink,
  );

  static const TextStyle heading = TextStyle(
    fontFamily: family,
    fontSize: 17,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.35,
    color: LabColors.ink,
  );

  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w500,
    color: LabColors.inkSoft,
  );

  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 1.3,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.15,
    color: LabColors.ink,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: LabColors.muted,
  );

  /// Small sentence-case label above a title or a group of rows.
  static const TextStyle eyebrow = TextStyle(
    fontFamily: family,
    fontSize: 13,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
    color: LabColors.muted,
  );

  /// Format badges on photos (RAW, + FILM, PREVIEW).
  static const TextStyle badge = TextStyle(
    fontFamily: family,
    fontSize: 9.5,
    height: 1.0,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.6,
    color: LabColors.ink,
  );

  /// Counts and measurements next to a label (tabular figures).
  static const TextStyle figure = TextStyle(
    fontFamily: family,
    fontSize: 26,
    height: 1.0,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    color: LabColors.ink,
    fontFeatures: tabular,
  );

  /// Frame numbers under photos, like a contact sheet.
  static const TextStyle frame = TextStyle(
    fontFamily: family,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
    color: LabColors.muted,
    fontFeatures: tabular,
  );

  /// Transfer logs keep the platform monospace face.
  static const TextStyle log = TextStyle(
    fontFamily: 'monospace',
    fontSize: 11,
    height: 1.5,
    color: LabColors.inkSoft,
  );
}
