/// FYP presentation aliases mapped to the ProfessorOS design system.

import 'package:flutter/material.dart';

import 'professor_tokens.dart';

// ── ProfessorOS light palette aliases ─────────────────────────────────
class AppColors {
  AppColors._();

  static const Color canvas = Color(0xFFF4F6F3);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMid = Color(0xFFE9EEEA);
  static const Color surfaceHigh = Color(0xFFE2E9E3);
  static const Color rule = Color(0xFFD6DED8);
  static const Color ruleStrong = Color(0xFFB9C5BD);

  static const Color inkTitle = Color(0xFF18251F);
  static const Color inkPrimary = Color(0xFF18251F);
  static const Color inkSecondary = Color(0xFF52625A);
  static const Color inkGhost = Color(0xFF697971);
  static const Color inkLabel = Color(0xFF34463C);
  static const Color inkAccent = Color(0xFF2648C8);

  static const Color statusPassBg = Color(0xFFE5F3EB);
  static const Color statusPassInk = Color(0xFF176B50);
  static const Color statusPassBorder = Color(0xFF9AC8B0);
  static const Color statusInfoBg = Color(0xFFE9EDFC);
  static const Color statusInfoInk = Color(0xFF2648C8);
  static const Color statusInfoBorder = Color(0xFFACB9EB);
  static const Color statusPendingBg = Color(0xFFFAEEDB);
  static const Color statusPendingInk = Color(0xFF8A5100);
  static const Color statusPendingBorder = Color(0xFFD9B879);
  static const Color statusCriticalBg = Color(0xFFF8E8E7);
  static const Color statusCriticalInk = Color(0xFFA12E32);
  static const Color statusCriticalBorder = Color(0xFFD7A3A3);
  static const Color statusNeutralBg = Color(0xFFE9EEEA);
  static const Color statusNeutralInk = Color(0xFF52625A);
  static const Color statusNeutralBorder = Color(0xFFD6DED8);

  static const Color bgPage = canvas;
  static const Color bgCard = surface;
  static const Color bgSurface = surface;
  static const Color bgMargin = canvas;
  static const Color bgHover = surfaceMid;
  static const Color bgActive = surfaceMid;
  static const Color bgElevated = surfaceHigh;
  static const Color bgInput = surface;

  static const Color textPrimary = inkPrimary;
  static const Color textSecondary = inkSecondary;
  static const Color textMuted = inkGhost;
  static const Color inkFaint = inkGhost;
  static const Color marginRule = rule;
  static const Color borderStrong = ruleStrong;
  static const Color border = rule;
  static const Color borderFocus = inkAccent;

  static const Color feedbackRed = statusCriticalInk;
  static const Color verified = statusPassInk;
  static const Color pending = statusPendingInk;
  static const Color signal = inkAccent;
  static const Color primary = inkAccent;
  static const Color emerald = statusPassInk;
  static const Color primaryIndigo = inkAccent;
  static const Color primaryCyan = inkAccent;
  static const Color primaryViolet = inkAccent;
  static const Color primaryMid = inkAccent;
  static const Color primarySoft = Color(0xFFE9EDFC);
  static const Color successGreen = statusPassInk;
  static const Color dangerRose = statusCriticalInk;
  static const Color accentAmber = statusPendingInk;
  static const Color statusCritical = statusCriticalInk;
  static const Color statusPass = statusPassInk;
  static const Color statusPending = statusPendingInk;
  static const Color accentCyan = inkAccent;
  static const Color accentPink = inkAccent;
  static const Color cta = inkAccent;
  static const Color ctaHover = Color(0xFF1F3BA8);
  static const Color academicTeal = inkAccent;
  static const Color heroBg = canvas;
  static const Color heroBg2 = surface;

  static Color badgeColor(String role) {
    switch (role.toLowerCase()) {
      case 'professor':
      case 'admin':
        return inkAccent;
      case 'student':
        return statusPassInk;
      case 'ta':
        return statusPendingInk;
      default:
        return inkSecondary;
    }
  }

  static Color hecGradeColor(String grade) {
    switch (grade.toUpperCase()) {
      case 'W':
        return statusPassInk;
      case 'X':
        return inkAccent;
      case 'Y':
        return statusPendingInk;
      case 'Z':
        return statusCriticalInk;
      default:
        return inkSecondary;
    }
  }
}

// ── ProfessorOS dark palette aliases ──────────────────────────────────
class AppColorsDark {
  AppColorsDark._();

  static const Color canvas = Color(0xFF0B0E14); // Slate 900 background
  static const Color surface = Color(0xFF12161E); // Slate 800 cards, containers
  static const Color surfaceMid = Color(
    0xFF171C26,
  ); // Slate 700 hover, active rows
  static const Color surfaceHigh = Color(
    0xFF1E2531,
  ); // Slate 600 popovers, drawers

  static const Color rule = Color(0xFF171C26); // Slate 700 dividers
  static const Color ruleStrong = Color(
    0xFF1E2531,
  ); // Slate 600 section dividers

  static const Color inkTitle = Color(0xFFF8FAFC);
  static const Color inkPrimary = Color(0xFFF8FAFC); // Slate 50 primary text
  static const Color inkSecondary = Color(
    0xFF98A2B3,
  ); // Slate 400 metadata on dark (> 4.5:1 WCAG AA)
  static const Color inkGhost = Color(
    0xFF6B7585,
  ); // Slate 500 placeholders, muted hints
  static const Color inkLabel = Color(0xFFCBD5E1);
  static const Color inkAccent = Color(
    0xFF34D399,
  ); // Indigo 400 links, active nav item

  static const Color statusPassBg = Color(0xFF14532D);
  static const Color statusPassInk = Color(0xFF86EFAC);
  static const Color statusPassBorder = Color(0xFF166534);

  static const Color statusInfoBg = Color(0xFF1E3A8A);
  static const Color statusInfoInk = Color(0xFF93C5FD);
  static const Color statusInfoBorder = Color(0xFF1D4ED8);

  static const Color statusPendingBg = Color(0xFF78350F);
  static const Color statusPendingInk = Color(0xFFFCD34D);
  static const Color statusPendingBorder = Color(0xFF92400E);

  static const Color statusCriticalBg = Color(0xFF7F1D1D);
  static const Color statusCriticalInk = Color(0xFFFCA5A5);
  static const Color statusCriticalBorder = Color(0xFF991B1B);

  static const Color statusNeutralBg = Color(0xFF12161E);
  static const Color statusNeutralInk = Color(0xFF98A2B3);
  static const Color statusNeutralBorder = Color(0xFF171C26);

  static const Color bgPage = canvas;
  static const Color bgCard = surface;
  static const Color bgSurface = surface;
  static const Color bgMargin = surface;
  static const Color bgHover = surfaceMid;
  static const Color bgActive = surfaceMid;
  static const Color bgElevated = surfaceHigh;
  static const Color bgInput = surface;

  static const Color textPrimary = inkPrimary;
  static const Color textSecondary = inkSecondary;
  static const Color textMuted = inkGhost;
  static const Color inkFaint = inkGhost;

  static const Color marginRule = rule;
  static const Color borderStrong = ruleStrong;
  static const Color border = rule;
  static const Color borderFocus = Color(0xFF34D399);

  static const Color feedbackRed = statusCriticalInk;
  static const Color verified = statusPassInk;
  static const Color pending = statusPendingInk;
  static const Color signal = Color(0xFF34D399);

  static const Color primary = Color(0xFF34D399);
  static const Color emerald = statusPassInk;
  static const Color primaryIndigo = Color(0xFF34D399);
  static const Color primaryCyan = Color(0xFF38BDF8);
  static const Color primaryViolet = Color(0xFF34D399);
  static const Color primaryMid = Color(0xFF34D399);
  static const Color primarySoft = Color(0xFF047857);
  static const Color successGreen = statusPassInk;
  static const Color dangerRose = statusCriticalInk;
  static const Color accentAmber = statusPendingInk;
  static const Color statusCritical = statusCriticalInk;
  static const Color statusPass = statusPassInk;
  static const Color statusPending = statusPendingInk;
  static const Color accentCyan = Color(0xFF38BDF8);
  static const Color accentPink = Color(0xFF34D399);

  static const Color cta = Color(0xFF34D399);
  static const Color ctaHover = Color(0xFF10B981);
  static const Color academicTeal = Color(0xFF10B981);

  static const Color heroBg = canvas;
  static const Color heroBg2 = canvas;

  static Color badgeColor(String role) {
    switch (role.toLowerCase()) {
      case 'professor':
        return primary;
      case 'student':
        return statusPassInk;
      case 'ta':
        return statusPendingInk;
      case 'admin':
        return primary;
      default:
        return inkSecondary;
    }
  }

  static Color hecGradeColor(String grade) {
    switch (grade.toUpperCase()) {
      case 'W':
        return statusPassInk;
      case 'X':
        return primary;
      case 'Y':
        return statusPendingInk;
      case 'Z':
        return statusCriticalInk;
      default:
        return inkSecondary;
    }
  }
}

// ── Legacy light references kept as ProfessorOS aliases ───────────────
class AppColorsLight {
  AppColorsLight._();

  static const Color canvas = Color(0xFFF4F6F3);
  static const Color bgPage = canvas;
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMid = Color(0xFFE9EEEA);
  static const Color surfaceHigh = Color(0xFFE2E9E3);
  static const Color rule = Color(0xFFD6DED8);
  static const Color ruleStrong = Color(0xFFB9C5BD);

  static const Color inkTitle = Color(0xFF18251F);
  static const Color inkPrimary = Color(0xFF18251F);
  static const Color inkSecondary = Color(0xFF52625A);
  static const Color inkGhost = Color(0xFF697971);
  static const Color inkLabel = Color(0xFF34463C);

  static const Color inkAccent = Color(0xFF2648C8);
  static const Color primaryAction = Color(0xFF2648C8);
  static const Color primaryHover = Color(0xFF1F3BA8);
  static const Color chipFill = Color(0xFFE9EDFC);
  static const Color chipText = Color(0xFF2648C8);
  static const Color cta = Color(0xFF2648C8);
  static const Color ctaHover = Color(0xFF1F3BA8);
  static const Color academicTeal = Color(0xFF2648C8);

  static const Color statusPassBg = Color(0xFFE5F3EB);
  static const Color statusPassInk = Color(0xFF176B50);
  static const Color statusPassBorder = Color(0xFF9AC8B0);
  static const Color statusInfoBg = Color(0xFFE9EDFC);
  static const Color statusInfoInk = Color(0xFF2648C8);
  static const Color statusInfoBorder = Color(0xFFACB9EB);
  static const Color statusPendingBg = Color(0xFFFAEEDB);
  static const Color statusPendingInk = Color(0xFF8A5100);
  static const Color statusPendingBorder = Color(0xFFD9B879);
  static const Color statusCriticalBg = Color(0xFFF8E8E7);
  static const Color statusCriticalInk = Color(0xFFA12E32);
  static const Color statusCriticalBorder = Color(0xFFD7A3A3);
  static const Color statusNeutralBg = Color(0xFFE9EEEA);
  static const Color statusNeutralInk = Color(0xFF52625A);
  static const Color statusNeutralBorder = Color(0xFFD6DED8);
}

// ── Spacing Tokens ────────────────────────────────────────────────────
class AppSpacing {
  AppSpacing._();
  static const s2 = 2.0; // icon-to-label gap
  static const s4 = 4.0; // between metadata items in same row
  static const s8 = 8.0; // compact component internal padding
  static const s12 = 12.0; // label to content gap
  static const s16 = 16.0; // standard card padding (all sides)
  static const s24 = 24.0; // between distinct sections
  static const s32 = 32.0; // between major layout zones
  static const s48 = 48.0; // page-level horizontal margin
}

// ── Border Radius Tokens ──────────────────────────────────────────────
class AppRadius {
  AppRadius._();
  static const r2 = 2.0; // stamp badges, toasts, code blocks
  static const r4 = 4.0; // buttons (more press-like, less pill)
  static const r6 = 6.0; // cards, surface containers
  static const r8 = 8.0; // input fields, drawers
}

// ── Typography Tokens ─────────────────────────────────────────────────
class AppText {
  AppText._();

  static const String fontInter = 'IBM Plex Sans';
  static const String fontMono = 'IBM Plex Mono';

  static const List<String> fontFallbacks = [
    'Noto Sans Arabic',
    'Noto Nastaliq Urdu',
    'Segoe UI',
    'Roboto',
    'sans-serif',
  ];

  // Course name header, HEC sections, wordmark
  static TextStyle get display => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: -0.4,
    color: AppColors.inkPrimary,
  );

  // Section / Card Title (H3): 18px, FontWeight.w600, letter-spacing -0.2
  static TextStyle get title => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: -0.2,
    color: AppColors.inkPrimary,
  );

  // Body & Submission Text: 15px–16px, FontWeight.w400, line-height 1.5
  static TextStyle get body => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.5,
    color: AppColors.inkPrimary,
  );

  static TextStyle get bodyLong => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
    color: AppColors.inkPrimary,
  );

  static TextStyle get bodyDense => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: AppColors.inkPrimary,
  );

  // Table Headers & Form Labels: 12px–13px, FontWeight.w600
  static TextStyle get sectionHeader => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.5,
    color: AppColors.inkSecondary,
  );

  static TextStyle get label => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.1,
    color: AppColors.inkSecondary,
  );

  // Muted / Timestamps / Hints: 12px, FontWeight.w400, color Slate 500
  static TextStyle get caption => const TextStyle(
    fontFamily: fontInter,
    fontFamilyFallback: fontFallbacks,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.4,
    letterSpacing: 0.1,
    color: AppColors.inkGhost,
  );

  // JetBrains Mono — course codes, numbers, code, IDs, score badges
  static TextStyle get mono => const TextStyle(
    fontFamily: fontMono,
    fontFamilyFallback: ['Courier New', 'monospace'],
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.5,
    color: AppColors.inkPrimary,
  );
  static TextStyle get monoLarge => const TextStyle(
    fontFamily: fontMono,
    fontFamilyFallback: ['Courier New', 'monospace'],
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: AppColors.inkPrimary,
  );
  static TextStyle get monoStat => const TextStyle(
    fontFamily: fontMono,
    fontFamilyFallback: ['Courier New', 'monospace'],
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 1.1,
    color: AppColors.inkPrimary,
  );
}

// ── Gradients & Shadows ───────────────────────────────────────────────
class AppGradients {
  AppGradients._();
  // Zero gradients in v2
  static const LinearGradient primaryButton = LinearGradient(
    colors: [AppColors.inkPrimary, AppColors.inkPrimary],
  );
  static const LinearGradient aurora = LinearGradient(
    colors: [AppColors.canvas, AppColors.canvas],
  );
  static const LinearGradient heroPanel = LinearGradient(
    colors: [AppColors.surface, AppColors.surface],
  );
  static const LinearGradient cardSheen = LinearGradient(
    colors: [Colors.transparent, Colors.transparent],
  );
}

class AppShadows {
  AppShadows._();
  // Zero shadows in v2
  static List<BoxShadow> get card => const [];
  static List<BoxShadow> get elevated => const [];
  static List<BoxShadow> get buttonGlow => const [];
  static List<BoxShadow> get sidebar => const [];
}

// ── AppTheme Factory ──────────────────────────────────────────────────
class AppTheme {
  AppTheme._();

  static ThemeData get light => professorTheme(Brightness.light);

  static ThemeData themeFor(bool dark) =>
      professorTheme(dark ? Brightness.dark : Brightness.light);

  static ThemeData professorTheme(Brightness brightness) {
    final tokens = brightness == Brightness.dark
        ? ProfessorTokens.dark
        : ProfessorTokens.light;
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: AppText.fontInter,
      fontFamilyFallback: AppText.fontFallbacks,
      scaffoldBackgroundColor: tokens.canvas,
      canvasColor: tokens.surface,
      colorScheme: ColorScheme.fromSeed(
        seedColor: tokens.accent,
        brightness: brightness,
        primary: tokens.accent,
        onPrimary: Colors.white,
        secondary: tokens.accentInk,
        surface: tokens.surface,
        onSurface: tokens.ink,
        error: tokens.critInk,
      ),
      extensions: <ThemeExtension<dynamic>>[tokens],
      textTheme: brightness == Brightness.dark
          ? ThemeData.dark().textTheme.apply(
              fontFamily: AppText.fontInter,
              bodyColor: tokens.ink,
              displayColor: tokens.ink,
            )
          : ThemeData.light().textTheme.apply(
              fontFamily: AppText.fontInter,
              bodyColor: tokens.ink,
              displayColor: tokens.ink,
            ),
      dividerColor: tokens.border,
      cardTheme: CardThemeData(
        color: tokens.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: BorderSide(color: tokens.border),
        ),
      ),
      appBarTheme: const AppBarTheme(surfaceTintColor: Colors.transparent),
      dialogTheme: const DialogThemeData(surfaceTintColor: Colors.transparent),
      bottomSheetTheme: const BottomSheetThemeData(
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surface,
        hintStyle: TextStyle(color: tokens.ink3),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.input),
          borderSide: BorderSide(color: tokens.border2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.input),
          borderSide: BorderSide(color: tokens.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.input),
          borderSide: BorderSide(color: tokens.accent, width: 1.5),
        ),
      ),
    );
    return base;
  }
}
