import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'polyroute_tokens.dart';

/// Convenience accessors for the PolyRoute theme extensions.
extension PolyRouteThemeContext on BuildContext {
  PolyRouteTokens get tokens => Theme.of(this).extension<PolyRouteTokens>()!;

  PolyRouteMotion get motion => Theme.of(this).extension<PolyRouteMotion>()!;

  /// Effective density: the configured density unless the system text scale
  /// reaches 1.5x (DESIGN.md §5 / §14), which switches to standard spacing.
  PolyRouteDensityTokens get layoutTokens {
    final configured = tokens.density;
    final data = MediaQuery.maybeOf(this);
    final scale = data == null ? 1.0 : data.textScaler.scale(14) / 14;
    return scale >= 1.5 ? PolyRouteDensityTokens.standard : configured;
  }

  /// True when non-essential motion should be suppressed (DESIGN.md §10).
  bool get reduceMotion => MediaQuery.maybeOf(this)?.disableAnimations ?? false;

  /// Monospace style for model IDs, versions, metrics, and other literal data.
  TextStyle monoText({Color? color, double? fontSize}) {
    final theme = Theme.of(this);
    return theme.textTheme.bodySmall!.copyWith(
      fontFamily: 'JetBrainsMono',
      fontSize: fontSize,
      color: color ?? theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}

/// Builds the v1 dark-only theme from DESIGN.md tokens.
abstract final class PolyRouteTheme {
  static ThemeData dark() {
    const tokens = PolyRouteTokens();
    const colors = PolyRouteColors.dark;
    const spacing = PolyRouteSpacing();
    const motion = PolyRouteMotion();

    const bodyStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 13,
      height: 1.5,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
    );

    final textTheme = TextTheme(
      headlineSmall: bodyStyle.copyWith(
        fontSize: 20,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: colors.ink,
      ),
      titleLarge: bodyStyle.copyWith(
        fontSize: 16,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: colors.ink,
      ),
      titleMedium: bodyStyle.copyWith(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w500,
        color: colors.ink,
      ),
      bodyLarge: bodyStyle.copyWith(fontSize: 14, color: colors.ink),
      bodyMedium: bodyStyle.copyWith(color: colors.ink),
      bodySmall: bodyStyle.copyWith(
        fontSize: 12,
        height: 1.45,
        color: colors.inkSubtle,
      ),
      labelLarge: bodyStyle.copyWith(
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: colors.onPrimary,
      ),
      labelMedium: bodyStyle.copyWith(
        fontSize: 10,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: colors.inkSubtle,
      ),
      labelSmall: bodyStyle.copyWith(
        fontSize: 11,
        height: 1.35,
        color: colors.inkSubtle,
      ),
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radii.control),
    );
    final controlBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.radii.control),
      borderSide: BorderSide(color: colors.borderControl),
    );

    final colorScheme = ColorScheme.dark(
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      primaryContainer: colors.surface2,
      onPrimaryContainer: colors.ink,
      secondary: colors.primaryText,
      onSecondary: colors.canvas,
      secondaryContainer: colors.surface2,
      onSecondaryContainer: colors.ink,
      tertiary: colors.info,
      onTertiary: colors.canvas,
      error: colors.error,
      onError: colors.ink,
      surface: colors.surface1,
      onSurface: colors.ink,
      onSurfaceVariant: colors.inkSubtle,
      outline: colors.borderControl,
      outlineVariant: colors.hairline,
      shadow: Colors.black,
      scrim: colors.overlay,
      inverseSurface: colors.ink,
      onInverseSurface: colors.canvas,
      inversePrimary: colors.primary,
    );

    return ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      cardColor: colors.surface1,
      dividerColor: colors.hairline,
      disabledColor: colors.inkTertiary,
      hintColor: colors.inkSubtle,
      focusColor: colors.primaryFocus,
      colorScheme: colorScheme,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: NoSplash.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.canvas,
        foregroundColor: colors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: colors.surface1,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surface1,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.card),
          side: BorderSide(color: colors.hairline),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.hairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface1,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: spacing.s12,
          vertical: spacing.s12,
        ),
        hintStyle: textTheme.bodyMedium!.copyWith(color: colors.inkSubtle),
        labelStyle: textTheme.bodySmall!.copyWith(color: colors.inkSubtle),
        floatingLabelStyle: textTheme.bodySmall!.copyWith(
          color: colors.inkSubtle,
        ),
        helperStyle: textTheme.labelSmall,
        errorStyle: textTheme.labelSmall!.copyWith(color: colors.error),
        border: controlBorder,
        enabledBorder: controlBorder,
        focusedBorder: controlBorder.copyWith(
          borderSide: BorderSide(color: colors.primaryFocus, width: 2),
        ),
        errorBorder: controlBorder.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: controlBorder.copyWith(
          borderSide: BorderSide(color: colors.error, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: colors.surface2,
          disabledForegroundColor: colors.inkTertiary,
          minimumSize: Size(spacing.touchTarget, spacing.touchTarget),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.s16,
            vertical: spacing.s12,
          ),
          textStyle: textTheme.labelLarge,
          elevation: 0,
          shape: controlShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surface1,
          foregroundColor: colors.ink,
          disabledForegroundColor: colors.inkTertiary,
          minimumSize: Size(spacing.touchTarget, spacing.touchTarget),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.s16,
            vertical: spacing.s12,
          ),
          textStyle: textTheme.labelLarge!.copyWith(color: colors.ink),
          side: BorderSide(color: colors.borderControl),
          shape: controlShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.inkMuted,
          disabledForegroundColor: colors.inkTertiary,
          minimumSize: Size(spacing.touchTarget, spacing.touchTarget),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.s12,
            vertical: spacing.s8,
          ),
          textStyle: textTheme.labelLarge!.copyWith(color: colors.inkMuted),
          shape: controlShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.inkMuted,
          disabledForegroundColor: colors.inkTertiary,
          minimumSize: Size(spacing.touchTarget, spacing.touchTarget),
          iconSize: 20,
          shape: controlShape,
        ),
      ),
      iconTheme: IconThemeData(color: colors.inkMuted, size: 20),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface3,
        modalBackgroundColor: colors.surface3,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(tokens.radii.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface3,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.card),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface3,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        textStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.control),
          side: BorderSide(color: colors.hairlineStrong),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surface3,
          borderRadius: BorderRadius.circular(tokens.radii.control),
          border: Border.all(color: colors.hairlineStrong),
        ),
        textStyle: textTheme.bodySmall!.copyWith(color: colors.ink),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surface2,
        contentTextStyle: textTheme.bodySmall!.copyWith(color: colors.ink),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.control),
          side: BorderSide(color: colors.hairlineStrong),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[tokens, motion],
    );
  }

  /// System bar styling for the v1 dark theme (DESIGN.md §9).
  static SystemUiOverlayStyle systemOverlayStyle(PolyRouteColors colors) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: colors.surface1,
      systemNavigationBarDividerColor: colors.hairline,
      systemNavigationBarIconBrightness: Brightness.light,
    );
  }
}
