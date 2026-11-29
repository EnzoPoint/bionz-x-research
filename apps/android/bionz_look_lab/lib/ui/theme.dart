import 'package:flutter/material.dart';

import 'motion.dart';
import 'tokens.dart';

/// The app theme, built only from [LabColors], [LabType], [Space] and [Radii].
ThemeData buildLabTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: LabColors.accent,
    onPrimary: LabColors.onAccent,
    secondary: LabColors.ink,
    onSecondary: LabColors.surface,
    error: LabColors.danger,
    onError: LabColors.surface,
    surface: LabColors.surface,
    onSurface: LabColors.ink,
    onSurfaceVariant: LabColors.muted,
    outline: LabColors.line,
    outlineVariant: LabColors.line,
    surfaceContainerHighest: LabColors.sunken,
  );

  const buttonText = TextStyle(
    fontFamily: LabType.family,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
  );
  // Rectangular buttons with a small radius, like the mockup's sync button.
  const buttonShape = RoundedRectangleBorder(borderRadius: Radii.xsAll);
  const buttonSize = Size(48, 48);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: LabType.family,
    scaffoldBackgroundColor: LabColors.background,
    // Calm page changes: a short fade with a slight move, on every platform,
    // and none at all when the system asks for no animations.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CalmPageTransitionsBuilder(),
        TargetPlatform.iOS: CalmPageTransitionsBuilder(),
        TargetPlatform.macOS: CalmPageTransitionsBuilder(),
      },
    ),
    canvasColor: LabColors.background,
    splashFactory: InkRipple.splashFactory,
    dividerColor: LabColors.line,
    textTheme: const TextTheme(
      displaySmall: LabType.headline,
      headlineSmall: LabType.product,
      titleLarge: LabType.heading,
      titleMedium: LabType.label,
      titleSmall: LabType.label,
      bodyLarge: LabType.body,
      bodyMedium: LabType.body,
      bodySmall: LabType.caption,
      labelLarge: buttonText,
      labelMedium: LabType.caption,
      labelSmall: LabType.caption,
    ),
    iconTheme: const IconThemeData(color: LabColors.ink, size: 22),
    dividerTheme: const DividerThemeData(
      color: LabColors.line,
      thickness: 1,
      space: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: LabColors.accent,
        foregroundColor: LabColors.onAccent,
        disabledBackgroundColor: LabColors.sunken,
        disabledForegroundColor: LabColors.muted,
        textStyle: buttonText,
        shape: buttonShape,
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: LabColors.ink,
        textStyle: buttonText,
        shape: buttonShape,
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(horizontal: Space.md + Space.xxs),
        side: const BorderSide(color: LabColors.line),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: LabColors.ink,
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? LabColors.onAccent
            : LabColors.surface,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? LabColors.accent
            : LabColors.sunken,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? LabColors.accent
            : Colors.transparent,
      ),
      side: const BorderSide(color: LabColors.muted, width: 1.5),
      shape: const RoundedRectangleBorder(borderRadius: Radii.xsAll),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: LabColors.ink,
      linearTrackColor: LabColors.sunken,
      circularTrackColor: Colors.transparent,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: LabColors.background,
      isDense: true,
      labelStyle: LabType.caption,
      floatingLabelStyle: TextStyle(
        fontFamily: LabType.family,
        color: LabColors.ink,
        fontWeight: FontWeight.w700,
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm + 2,
      ),
      border: OutlineInputBorder(
        borderRadius: Radii.xsAll,
        borderSide: BorderSide(color: LabColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: Radii.xsAll,
        borderSide: BorderSide(color: LabColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: Radii.xsAll,
        borderSide: BorderSide(color: LabColors.ink, width: 1.4),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: LabColors.ink,
      selectionColor: Color(0x33E8661C),
      selectionHandleColor: LabColors.accent,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: LabColors.ink,
      contentTextStyle: TextStyle(
        fontFamily: LabType.family,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: LabColors.surface,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: Radii.xsAll),
      elevation: 0,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: LabColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: Radii.mdAll),
      titleTextStyle: LabType.heading,
      contentTextStyle: LabType.body,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: LabColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: Radii.lgTop),
      showDragHandle: false,
      constraints: BoxConstraints(maxWidth: Breakpoints.column),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: LabColors.ink,
        borderRadius: Radii.smAll,
      ),
      textStyle: TextStyle(
        fontFamily: LabType.family,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: LabColors.surface,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: LabColors.ink,
      titleTextStyle: LabType.label,
      subtitleTextStyle: LabType.caption,
    ),
  );
}

/// [FadeForwardsPageTransitionsBuilder], except that pages appear and leave
/// at once when MediaQuery.disableAnimations is set.
class CalmPageTransitionsBuilder extends PageTransitionsBuilder {
  const CalmPageTransitionsBuilder();

  static const _animated = FadeForwardsPageTransitionsBuilder();

  @override
  Duration get transitionDuration => _animated.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _animated.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      (context, animation, secondaryAnimation, allowSnapshotting, child) =>
          Motion.still(context)
          ? child
          : _animated.delegatedTransition!(
              context,
              animation,
              secondaryAnimation,
              allowSnapshotting,
              child,
            );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => Motion.still(context)
      ? child
      : _animated.buildTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}
