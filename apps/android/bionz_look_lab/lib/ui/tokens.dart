import 'package:flutter/painting.dart';

/// Design tokens for BIONZ Look Lab.
///
/// Every screen takes its colours, spacing, radii and type from here, so the
/// app keeps one visual system. Orange is the only accent: the main action,
/// the active choice and film badges. Everything else is ink on paper.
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

  /// Modal barrier, a warm grey like the mockup's shade.
  static const Color scrim = Color(0x8C77787D);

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

/// The dark "bench" of Gallery › Video (design A "Banc pro", chosen on
/// 2026-12-06): RAW clips are judged on a dark surround, like a grading
/// suite. Same accent, type, spacing and radii as the rest of the app; only
/// the paper turns dark. Status colours stay small dots and small text.
abstract final class BenchColors {
  static const Color background = Color(0xFF0D0E10);
  static const Color surface = Color(0xFF16171B);
  static const Color sunken = Color(0xFF24252B);
  static const Color ink = Color(0xFFECEDEF);
  static const Color inkSoft = Color(0xFFB9BCC4);
  static const Color muted = Color(0xFF7D818B);
  static const Color line = Color(0xFF25262C);

  /// Behind scopes (histogram, waveform, curve).
  static const Color scope = Color(0xFF0A0A0C);
  static const Color scopeRed = Color(0xFFE2524A);
  static const Color scopeGreen = Color(0xFF4FB36B);
  static const Color scopeBlue = Color(0xFF4C8DE0);
  static const Color scopeLuma = Color(0xFF9FD29F);

  /// Status on the dark bench (lighter than on paper, same meaning).
  static const Color live = Color(0xFF4CC27A);
  static const Color warning = Color(0xFFE0A33A);
  static const Color danger = Color(0xFFFF6B5E);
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

/// One radius scale. Cards, tiles and gallery photos are square, like
/// prints; only small parts and sheets are rounded.
abstract final class Radii {
  /// Badges, chips, rectangular buttons.
  static const double xs = 3;

  /// Thumbnails in lists, option rows.
  static const double sm = 6;

  /// Editor canvas, album cards, floating sheets.
  static const double md = 10;

  /// Top corners of full-width sheets.
  static const double lg = 16;

  static const double pill = 999;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgTop = BorderRadius.vertical(
    top: Radius.circular(lg),
  );
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}

/// Layout breakpoints, measured on the width a screen actually gets.
abstract final class Breakpoints {
  /// Below this, the phone composition.
  static const double medium = 600;

  /// From this content width, deliberate two-pane layouts.
  static const double wide = 760;

  /// From this window width, the navigation moves to a left rail.
  static const double rail = 840;

  /// Single-column pages never grow wider than this.
  static const double column = 560;
}

/// Type scale. Plus Jakarta Sans for words, JetBrains Mono for technical
/// labels (file names, badges, addresses, logs). Counts use tabular figures.
abstract final class LabType {
  static const String family = 'PlusJakartaSans';
  static const String mono = 'JetBrainsMono';
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  /// Page headline: state or page name. Kept moderate on purpose.
  static const TextStyle headline = TextStyle(
    fontFamily: family,
    fontSize: 28,
    height: 1.1,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
    color: LabColors.ink,
  );

  /// Product name (camera model) and big numbers next to it.
  static const TextStyle product = TextStyle(
    fontFamily: family,
    fontSize: 28,
    height: 1.0,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.9,
    color: LabColors.ink,
    fontFeatures: tabular,
  );

  static const TextStyle heading = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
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
    letterSpacing: -0.1,
    color: LabColors.ink,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: LabColors.muted,
  );

  /// Big light figures in the device tiles.
  static const TextStyle tileFigure = TextStyle(
    fontFamily: family,
    fontSize: 28,
    height: 1.0,
    fontWeight: FontWeight.w300,
    letterSpacing: -0.6,
    color: LabColors.ink,
    fontFeatures: tabular,
  );

  /// Technical text: file names, addresses, channel.
  static const TextStyle code = TextStyle(
    fontFamily: mono,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: LabColors.inkSoft,
  );

  /// Format badges and small tags (RAW, + FILM, AUTO).
  static const TextStyle badge = TextStyle(
    fontFamily: mono,
    fontSize: 10,
    height: 1.0,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
    color: LabColors.ink,
  );

  /// Spaced uppercase divider label, as in the mockup's "SUGGESTIONS".
  static const TextStyle divider = TextStyle(
    fontFamily: mono,
    fontSize: 10,
    height: 1.0,
    fontWeight: FontWeight.w500,
    letterSpacing: 2.0,
    color: LabColors.muted,
  );

  /// Transfer logs.
  static const TextStyle log = TextStyle(
    fontFamily: mono,
    fontSize: 10.5,
    height: 1.55,
    fontWeight: FontWeight.w400,
    color: LabColors.inkSoft,
  );
}
