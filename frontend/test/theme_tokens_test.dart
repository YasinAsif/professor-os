import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/shared/widgets/submission_triage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Aura light theme and semantic UI tokens', () {
    test('active light theme uses the approved Aura palette and typography',
        () {
      final theme = AppTheme.light;
      expect(theme.brightness, Brightness.light);
      expect(AppColorsLight.canvas, const Color(0xFFF4F6F3));
      expect(AppColorsLight.surface, const Color(0xFFFFFFFF));
      expect(AppColorsLight.inkPrimary, const Color(0xFF18251F));
      expect(AppColorsLight.inkSecondary, const Color(0xFF52625A));
      expect(AppColorsLight.primaryAction, const Color(0xFF2648C8));
      expect(AppColorsLight.statusPassInk, const Color(0xFF176B50));
      expect(AppColorsLight.statusPendingInk, const Color(0xFF8A5100));
      expect(AppColorsLight.statusCriticalInk, const Color(0xFFA12E32));
      expect(AppColorsLight.rule, const Color(0xFFD6DED8));
      expect(AppText.fontInter, 'IBM Plex Sans');
      expect(AppText.fontMono, 'IBM Plex Mono');
      expect(AppText.fontFallbacks, contains('Noto Sans Arabic'));
      expect(theme.textTheme.bodyMedium?.fontFamily, contains('IBM Plex Sans'));
    });

    test('submission triage badges use semantic status tokens', () {
      final danger = SubmissionTriageBadges.badgeThemeFor('injection_detected');
      expect(danger, (
        AppColorsLight.statusCriticalInk,
        AppColorsLight.statusCriticalBg,
        AppColorsLight.statusCriticalBorder
      ));
      final warn = SubmissionTriageBadges.badgeThemeFor('blank_or_unreadable');
      expect(warn, (
        AppColorsLight.statusPendingInk,
        AppColorsLight.statusPendingBg,
        AppColorsLight.statusPendingBorder
      ));
      final neutral = SubmissionTriageBadges.badgeThemeFor('unknown_reason');
      expect(neutral, (
        AppColorsLight.statusNeutralInk,
        AppColorsLight.statusNeutralBg,
        AppColorsLight.statusNeutralBorder
      ));
    });
  });
}
