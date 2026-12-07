import 'package:flutter/material.dart';

/// Spacing scale (8px base). Nothing else is allowed in layout code.
abstract final class Sp {
  static const double s4 = 4,
      s8 = 8,
      s12 = 12,
      s16 = 16,
      s20 = 20,
      s24 = 24,
      s28 = 28,
      s34 = 34,
      s44 = 44,
      s60 = 60,
      s80 = 80;
}

abstract final class Radii {
  static const double sm = 8,
      md = 12,
      lg = 16,
      xl = 20,
      input = 10,
      full = 999;
}

Color _l(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// Every colour, shadow and surface step in the app. No hex outside this file.
@immutable
class ProfessorTokens extends ThemeExtension<ProfessorTokens> {
  const ProfessorTokens({
    required this.isDark,
    required this.page,
    required this.canvas,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.border,
    required this.border2,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.invertBg,
    required this.invertInk,
    required this.shine,
    required this.accent,
    required this.accentInk,
    required this.accentDeep,
    required this.accentSoft,
    required this.warnBg,
    required this.warnInk,
    required this.warnBd,
    required this.critBg,
    required this.critInk,
    required this.critBd,
    required this.passBg,
    required this.passInk,
    required this.passBd,
    required this.barBg,
    required this.shadowK,
  });

  final bool isDark;
  final Color page, canvas, surface, surface2, surface3, border, border2;
  final Color ink, ink2, ink3, invertBg, invertInk, shine;
  final Color accent, accentInk, accentDeep, accentSoft;
  final Color warnBg,
      warnInk,
      warnBd,
      critBg,
      critInk,
      critBd,
      passBg,
      passInk,
      passBd;
  final Color barBg;
  final double shadowK;

  static const light = ProfessorTokens(
    isDark: false,
    page: Color(0xFFF4F6F3),
    canvas: Color(0xFFF4F6F3),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE9EEEA),
    surface3: Color(0xFFE2E9E3),
    border: Color(0xFFD6DED8),
    border2: Color(0xFFB9C5BD),
    ink: Color(0xFF18251F),
    ink2: Color(0xFF52625A),
    ink3: Color(0xFF697971),
    invertBg: Color(0xFF0A0C11),
    invertInk: Color(0xFFFFFFFF),
    shine: Color(0x4DFFFFFF),
    accent: Color(0xFF2648C8),
    accentInk: Color(0xFF2648C8),
    accentDeep: Color(0xFF1F3BA8),
    accentSoft: Color(0xFFE9EDFC),
    warnBg: Color(0xFFFAEEDB),
    warnInk: Color(0xFF8A5100),
    warnBd: Color(0xFFD9B879),
    critBg: Color(0xFFF8E8E7),
    critInk: Color(0xFFA12E32),
    critBd: Color(0xFFD7A3A3),
    passBg: Color(0xFFE5F3EB),
    passInk: Color(0xFF176B50),
    passBd: Color(0xFF9AC8B0),
    barBg: Color(0xFF0A0C11),
    shadowK: 1,
  );

  /// Dark is its own palette, not an inversion: surfaces step up in lightness,
  /// accent ink moves to mint so it keeps contrast on dark surfaces.
  static const dark = ProfessorTokens(
    isDark: true,
    page: Color(0xFF05060A),
    canvas: Color(0xFF0B0E14),
    surface: Color(0xFF12161E),
    surface2: Color(0xFF171C26),
    surface3: Color(0xFF1E2531),
    border: Color(0xFF232935),
    border2: Color(0xFF2F3746),
    ink: Color(0xFFF1F4F9),
    ink2: Color(0xFF98A2B3),
    ink3: Color(0xFF6B7585),
    invertBg: Color(0xFFF1F4F9),
    invertInk: Color(0xFF0A0C11),
    shine: Color(0x2E000000),
    accent: Color(0xFF4F6FE8),
    accentInk: Color(0xFF8DA2FB),
    accentDeep: Color(0xFF3B5BDB),
    accentSoft: Color(0x294F6FE8),
    warnBg: Color(0x33B45309),
    warnInk: Color(0xFFFCD34D),
    warnBd: Color(0x47FCD34D),
    critBg: Color(0x33B91C1C),
    critInk: Color(0xFFFCA5A5),
    critBd: Color(0x47FCA5A5),
    passBg: Color(0x2910B981),
    passInk: Color(0xFF6EE7B7),
    passBd: Color(0x476EE7B7),
    barBg: Color(0xFF080A0F),
    shadowK: 2.5,
  );

  Color _sh(double a) {
    final base = isDark ? const Color(0xFF000000) : const Color(0xFF0A0C11);
    final v = a * shadowK;
    return base.withValues(alpha: v > 1 ? 1.0 : v);
  }

  List<BoxShadow> get shadowSm => [
        BoxShadow(color: _sh(.06), offset: const Offset(0, 1), blurRadius: 2),
      ];
  List<BoxShadow> get shadowMd => [
        BoxShadow(
          color: _sh(.18),
          offset: const Offset(0, 8),
          blurRadius: 24,
          spreadRadius: -10,
        ),
      ];
  List<BoxShadow> get shadowLg => [
        BoxShadow(
          color: _sh(.30),
          offset: const Offset(0, 26),
          blurRadius: 60,
          spreadRadius: -26,
        ),
      ];
  List<BoxShadow> get shadowXl => [
        BoxShadow(
          color: _sh(.42),
          offset: const Offset(0, 44),
          blurRadius: 100,
          spreadRadius: -44,
        ),
      ];

  @override
  ProfessorTokens copyWith() => this;

  @override
  ProfessorTokens lerp(ThemeExtension<ProfessorTokens>? other, double t) {
    if (other is! ProfessorTokens) return this;
    return ProfessorTokens(
      isDark: t < .5 ? isDark : other.isDark,
      page: _l(page, other.page, t),
      canvas: _l(canvas, other.canvas, t),
      surface: _l(surface, other.surface, t),
      surface2: _l(surface2, other.surface2, t),
      surface3: _l(surface3, other.surface3, t),
      border: _l(border, other.border, t),
      border2: _l(border2, other.border2, t),
      ink: _l(ink, other.ink, t),
      ink2: _l(ink2, other.ink2, t),
      ink3: _l(ink3, other.ink3, t),
      invertBg: _l(invertBg, other.invertBg, t),
      invertInk: _l(invertInk, other.invertInk, t),
      shine: _l(shine, other.shine, t),
      accent: _l(accent, other.accent, t),
      accentInk: _l(accentInk, other.accentInk, t),
      accentDeep: _l(accentDeep, other.accentDeep, t),
      accentSoft: _l(accentSoft, other.accentSoft, t),
      warnBg: _l(warnBg, other.warnBg, t),
      warnInk: _l(warnInk, other.warnInk, t),
      warnBd: _l(warnBd, other.warnBd, t),
      critBg: _l(critBg, other.critBg, t),
      critInk: _l(critInk, other.critInk, t),
      critBd: _l(critBd, other.critBd, t),
      passBg: _l(passBg, other.passBg, t),
      passInk: _l(passInk, other.passInk, t),
      passBd: _l(passBd, other.passBd, t),
      barBg: _l(barBg, other.barBg, t),
      shadowK: shadowK + (other.shadowK - shadowK) * t,
    );
  }
}

extension ProfessorTokenContext on BuildContext {
  ProfessorTokens get t =>
      Theme.of(this).extension<ProfessorTokens>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? ProfessorTokens.dark
          : ProfessorTokens.light);
}

/// Ink for the always-dark exam and quiz bars (same in light and dark themes).
abstract final class BarInk {
  static const ink = Color(0xFFFFFFFF);
  static const muted = Color(0xFFC7CDD8);
  static const chip = Color(0x24FFFFFF);
  static const mint = Color(0xFF6EE7B7);
  static const mintBg = Color(0x3310B981);
  static const warn = Color(0xFFFBBF24);
  static const crit = Color(0xFFF87171);
}

