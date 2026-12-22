import 'package:material_ui/material_ui.dart';

/// Color tokens from DESIGN.md §2. v1 is dark-only; semantic names leave room
/// for a future light mapping without renaming component-level roles.
@immutable
class PolyRouteColors {
  const PolyRouteColors({
    required this.canvas,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.surface4,
    required this.navSurface,
    required this.navBorder,
    required this.hairline,
    required this.hairlineStrong,
    required this.hairlineTertiary,
    required this.borderControl,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.inkTertiary,
    required this.primary,
    required this.primaryText,
    required this.primaryHover,
    required this.primaryFocus,
    required this.onPrimary,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
    required this.overlay,
  });

  final Color canvas;
  final Color surface1;
  final Color surface2;
  final Color surface3;
  final Color surface4;
  final Color navSurface;
  final Color navBorder;
  final Color hairline;
  final Color hairlineStrong;
  final Color hairlineTertiary;
  final Color borderControl;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color inkTertiary;
  final Color primary;
  final Color primaryText;
  final Color primaryHover;
  final Color primaryFocus;
  final Color onPrimary;
  final Color success;
  final Color warning;
  final Color error;
  final Color info;
  final Color overlay;

  static const dark = PolyRouteColors(
    canvas: Color(0xFF010102),
    surface1: Color(0xFF0F1011),
    surface2: Color(0xFF141516),
    surface3: Color(0xFF18191A),
    surface4: Color(0xFF191A1B),
    navSurface: Color(0xCC141516),
    navBorder: Color(0x2EF7F8F8),
    hairline: Color(0xFF23252A),
    hairlineStrong: Color(0xFF34343A),
    hairlineTertiary: Color(0xFF3E3E44),
    borderControl: Color(0xFF62666D),
    ink: Color(0xFFF7F8F8),
    inkMuted: Color(0xFFD0D6E0),
    inkSubtle: Color(0xFF8A8F98),
    inkTertiary: Color(0xFF62666D),
    primary: Color(0xFF5E6AD2),
    primaryText: Color(0xFF828FFF),
    primaryHover: Color(0xFF828FFF),
    primaryFocus: Color(0xFF5E69D1),
    onPrimary: Color(0xFFFFFFFF),
    success: Color(0xFF27A644),
    warning: Color(0xFFD4A72C),
    error: Color(0xFFE84C51),
    info: Color(0xFF57C1FF),
    overlay: Color(0xA3000000),
  );

  /// Surfaces in elevation order, used by contrast assertions.
  List<Color> get surfaces => [canvas, surface1, surface2, surface3, surface4];

  PolyRouteColors copyWith({
    Color? canvas,
    Color? surface1,
    Color? surface2,
    Color? surface3,
    Color? surface4,
    Color? navSurface,
    Color? navBorder,
    Color? hairline,
    Color? hairlineStrong,
    Color? hairlineTertiary,
    Color? borderControl,
    Color? ink,
    Color? inkMuted,
    Color? inkSubtle,
    Color? inkTertiary,
    Color? primary,
    Color? primaryText,
    Color? primaryHover,
    Color? primaryFocus,
    Color? onPrimary,
    Color? success,
    Color? warning,
    Color? error,
    Color? info,
    Color? overlay,
  }) {
    return PolyRouteColors(
      canvas: canvas ?? this.canvas,
      surface1: surface1 ?? this.surface1,
      surface2: surface2 ?? this.surface2,
      surface3: surface3 ?? this.surface3,
      surface4: surface4 ?? this.surface4,
      navSurface: navSurface ?? this.navSurface,
      navBorder: navBorder ?? this.navBorder,
      hairline: hairline ?? this.hairline,
      hairlineStrong: hairlineStrong ?? this.hairlineStrong,
      hairlineTertiary: hairlineTertiary ?? this.hairlineTertiary,
      borderControl: borderControl ?? this.borderControl,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      inkSubtle: inkSubtle ?? this.inkSubtle,
      inkTertiary: inkTertiary ?? this.inkTertiary,
      primary: primary ?? this.primary,
      primaryText: primaryText ?? this.primaryText,
      primaryHover: primaryHover ?? this.primaryHover,
      primaryFocus: primaryFocus ?? this.primaryFocus,
      onPrimary: onPrimary ?? this.onPrimary,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      info: info ?? this.info,
      overlay: overlay ?? this.overlay,
    );
  }

  static PolyRouteColors lerp(PolyRouteColors a, PolyRouteColors b, double t) {
    return PolyRouteColors(
      canvas: Color.lerp(a.canvas, b.canvas, t)!,
      surface1: Color.lerp(a.surface1, b.surface1, t)!,
      surface2: Color.lerp(a.surface2, b.surface2, t)!,
      surface3: Color.lerp(a.surface3, b.surface3, t)!,
      surface4: Color.lerp(a.surface4, b.surface4, t)!,
      navSurface: Color.lerp(a.navSurface, b.navSurface, t)!,
      navBorder: Color.lerp(a.navBorder, b.navBorder, t)!,
      hairline: Color.lerp(a.hairline, b.hairline, t)!,
      hairlineStrong: Color.lerp(a.hairlineStrong, b.hairlineStrong, t)!,
      hairlineTertiary: Color.lerp(a.hairlineTertiary, b.hairlineTertiary, t)!,
      borderControl: Color.lerp(a.borderControl, b.borderControl, t)!,
      ink: Color.lerp(a.ink, b.ink, t)!,
      inkMuted: Color.lerp(a.inkMuted, b.inkMuted, t)!,
      inkSubtle: Color.lerp(a.inkSubtle, b.inkSubtle, t)!,
      inkTertiary: Color.lerp(a.inkTertiary, b.inkTertiary, t)!,
      primary: Color.lerp(a.primary, b.primary, t)!,
      primaryText: Color.lerp(a.primaryText, b.primaryText, t)!,
      primaryHover: Color.lerp(a.primaryHover, b.primaryHover, t)!,
      primaryFocus: Color.lerp(a.primaryFocus, b.primaryFocus, t)!,
      onPrimary: Color.lerp(a.onPrimary, b.onPrimary, t)!,
      success: Color.lerp(a.success, b.success, t)!,
      warning: Color.lerp(a.warning, b.warning, t)!,
      error: Color.lerp(a.error, b.error, t)!,
      info: Color.lerp(a.info, b.info, t)!,
      overlay: Color.lerp(a.overlay, b.overlay, t)!,
    );
  }
}

/// 4pt spacing scale from DESIGN.md §5.
@immutable
class PolyRouteSpacing {
  const PolyRouteSpacing({
    this.s4 = 4,
    this.s8 = 8,
    this.s12 = 12,
    this.s16 = 16,
    this.s24 = 24,
    this.s32 = 32,
    this.s48 = 48,
    this.touchTarget = 44,
  });

  final double s4;
  final double s8;
  final double s12;
  final double s16;
  final double s24;
  final double s32;
  final double s48;
  final double touchTarget;

  static PolyRouteSpacing lerp(
    PolyRouteSpacing a,
    PolyRouteSpacing b,
    double t,
  ) {
    double mix(double x, double y) => x + (y - x) * t;
    return PolyRouteSpacing(
      s4: mix(a.s4, b.s4),
      s8: mix(a.s8, b.s8),
      s12: mix(a.s12, b.s12),
      s16: mix(a.s16, b.s16),
      s24: mix(a.s24, b.s24),
      s32: mix(a.s32, b.s32),
      s48: mix(a.s48, b.s48),
      touchTarget: mix(a.touchTarget, b.touchTarget),
    );
  }
}

/// Corner radii from DESIGN.md §4–§6.
@immutable
class PolyRouteRadii {
  const PolyRouteRadii({
    this.control = 8,
    this.card = 12,
    this.sheet = 16,
    this.pill = 999,
  });

  final double control;
  final double card;
  final double sheet;
  final double pill;

  static PolyRouteRadii lerp(PolyRouteRadii a, PolyRouteRadii b, double t) {
    double mix(double x, double y) => x + (y - x) * t;
    return PolyRouteRadii(
      control: mix(a.control, b.control),
      card: mix(a.card, b.card),
      sheet: mix(a.sheet, b.sheet),
      pill: mix(a.pill, b.pill),
    );
  }
}

/// Density tokens from DESIGN.md §5. "compact" is the v1 default; "standard"
/// widens spacing and row heights without changing information structure, and
/// is applied automatically when the system text scale reaches 1.5x.
@immutable
class PolyRouteDensityTokens {
  const PolyRouteDensityTokens({
    required this.pagePadding,
    required this.cardPadding,
    required this.cardGap,
    required this.sectionGap,
    required this.listRowMinHeight,
    required this.appBarMinHeight,
    required this.pageBottomPadding,
  });

  final double pagePadding;
  final double cardPadding;
  final double cardGap;
  final double sectionGap;
  final double listRowMinHeight;
  final double appBarMinHeight;
  final double pageBottomPadding;

  static const compact = PolyRouteDensityTokens(
    pagePadding: 16,
    cardPadding: 12,
    cardGap: 12,
    sectionGap: 16,
    listRowMinHeight: 52,
    appBarMinHeight: 52,
    pageBottomPadding: 24,
  );

  static const standard = PolyRouteDensityTokens(
    pagePadding: 16,
    cardPadding: 16,
    cardGap: 16,
    sectionGap: 24,
    listRowMinHeight: 64,
    appBarMinHeight: 56,
    pageBottomPadding: 32,
  );

  static PolyRouteDensityTokens lerp(
    PolyRouteDensityTokens a,
    PolyRouteDensityTokens b,
    double t,
  ) {
    double mix(double x, double y) => x + (y - x) * t;
    return PolyRouteDensityTokens(
      pagePadding: mix(a.pagePadding, b.pagePadding),
      cardPadding: mix(a.cardPadding, b.cardPadding),
      cardGap: mix(a.cardGap, b.cardGap),
      sectionGap: mix(a.sectionGap, b.sectionGap),
      listRowMinHeight: mix(a.listRowMinHeight, b.listRowMinHeight),
      appBarMinHeight: mix(a.appBarMinHeight, b.appBarMinHeight),
      pageBottomPadding: mix(a.pageBottomPadding, b.pageBottomPadding),
    );
  }
}

/// Floating bottom navigation geometry from DESIGN.md §4.
@immutable
class PolyRouteNavigationTokens {
  const PolyRouteNavigationTokens({
    this.horizontalInset = 16,
    this.bottomInset = 12,
    this.maxWidth = 440,
    this.blurSigma = 18,
    this.bubbleSize = 32,
    this.contentClearance = 80,
  });

  final double horizontalInset;
  final double bottomInset;
  final double maxWidth;
  final double blurSigma;
  final double bubbleSize;

  /// Bottom padding pages must reserve for the floating capsule, excluding the
  /// platform safe-area inset.
  final double contentClearance;

  static PolyRouteNavigationTokens lerp(
    PolyRouteNavigationTokens a,
    PolyRouteNavigationTokens b,
    double t,
  ) {
    double mix(double x, double y) => x + (y - x) * t;
    return PolyRouteNavigationTokens(
      horizontalInset: mix(a.horizontalInset, b.horizontalInset),
      bottomInset: mix(a.bottomInset, b.bottomInset),
      maxWidth: mix(a.maxWidth, b.maxWidth),
      blurSigma: mix(a.blurSigma, b.blurSigma),
      bubbleSize: mix(a.bubbleSize, b.bubbleSize),
      contentClearance: mix(a.contentClearance, b.contentClearance),
    );
  }
}

/// Theme extension carrying all PolyRoute design tokens.
@immutable
class PolyRouteTokens extends ThemeExtension<PolyRouteTokens> {
  const PolyRouteTokens({
    this.colors = PolyRouteColors.dark,
    this.spacing = const PolyRouteSpacing(),
    this.radii = const PolyRouteRadii(),
    this.density = PolyRouteDensityTokens.compact,
    this.navigation = const PolyRouteNavigationTokens(),
  });

  final PolyRouteColors colors;
  final PolyRouteSpacing spacing;
  final PolyRouteRadii radii;
  final PolyRouteDensityTokens density;
  final PolyRouteNavigationTokens navigation;

  @override
  PolyRouteTokens copyWith({
    PolyRouteColors? colors,
    PolyRouteSpacing? spacing,
    PolyRouteRadii? radii,
    PolyRouteDensityTokens? density,
    PolyRouteNavigationTokens? navigation,
  }) {
    return PolyRouteTokens(
      colors: colors ?? this.colors,
      spacing: spacing ?? this.spacing,
      radii: radii ?? this.radii,
      density: density ?? this.density,
      navigation: navigation ?? this.navigation,
    );
  }

  @override
  PolyRouteTokens lerp(covariant PolyRouteTokens? other, double t) {
    if (other == null) return this;
    return PolyRouteTokens(
      colors: PolyRouteColors.lerp(colors, other.colors, t),
      spacing: PolyRouteSpacing.lerp(spacing, other.spacing, t),
      radii: PolyRouteRadii.lerp(radii, other.radii, t),
      density: PolyRouteDensityTokens.lerp(density, other.density, t),
      navigation: PolyRouteNavigationTokens.lerp(
        navigation,
        other.navigation,
        t,
      ),
    );
  }
}

/// Motion tokens from DESIGN.md §10.
@immutable
class PolyRouteMotion extends ThemeExtension<PolyRouteMotion> {
  const PolyRouteMotion({
    this.instant = const Duration(milliseconds: 90),
    this.fast = const Duration(milliseconds: 140),
    this.base = const Duration(milliseconds: 200),
    this.slow = const Duration(milliseconds: 280),
    this.hero = const Duration(milliseconds: 320),
    this.data = const Duration(milliseconds: 420),
    this.cursorPulse = const Duration(milliseconds: 1200),
    this.standard = const Cubic(0.2, 0.0, 0.0, 1.0),
    this.enter = const Cubic(0.16, 1.0, 0.3, 1.0),
    this.exit = const Cubic(0.4, 0.0, 1.0, 1.0),
  });

  final Duration instant;
  final Duration fast;
  final Duration base;
  final Duration slow;
  final Duration hero;
  final Duration data;
  final Duration cursorPulse;
  final Curve standard;
  final Curve enter;
  final Curve exit;

  @override
  PolyRouteMotion copyWith({
    Duration? instant,
    Duration? fast,
    Duration? base,
    Duration? slow,
    Duration? hero,
    Duration? data,
    Duration? cursorPulse,
    Curve? standard,
    Curve? enter,
    Curve? exit,
  }) {
    return PolyRouteMotion(
      instant: instant ?? this.instant,
      fast: fast ?? this.fast,
      base: base ?? this.base,
      slow: slow ?? this.slow,
      hero: hero ?? this.hero,
      data: data ?? this.data,
      cursorPulse: cursorPulse ?? this.cursorPulse,
      standard: standard ?? this.standard,
      enter: enter ?? this.enter,
      exit: exit ?? this.exit,
    );
  }

  @override
  PolyRouteMotion lerp(covariant PolyRouteMotion? other, double t) {
    if (other == null) return this;
    Duration mix(Duration a, Duration b) => Duration(
      microseconds:
          (a.inMicroseconds + (b.inMicroseconds - a.inMicroseconds) * t)
              .round(),
    );
    return PolyRouteMotion(
      instant: mix(instant, other.instant),
      fast: mix(fast, other.fast),
      base: mix(base, other.base),
      slow: mix(slow, other.slow),
      hero: mix(hero, other.hero),
      data: mix(data, other.data),
      cursorPulse: mix(cursorPulse, other.cursorPulse),
      standard: t < 0.5 ? standard : other.standard,
      enter: t < 0.5 ? enter : other.enter,
      exit: t < 0.5 ? exit : other.exit,
    );
  }
}
