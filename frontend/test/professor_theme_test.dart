import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/professor_tokens.dart';
import 'package:professor_os/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Aura theme tokens', () {
    test('light mode uses the work-state palette', () {
      const tokens = ProfessorTokens.light;
      expect(tokens.page, const Color(0xFFF4F6F3));
      expect(tokens.canvas, const Color(0xFFF4F6F3));
      expect(tokens.surface, Colors.white);
      expect(tokens.accent, const Color(0xFF2648C8));
      expect(tokens.accentInk, const Color(0xFF2648C8));
    });

    test('legacy dark tokens remain isolated from the active app theme', () {
      expect(ProfessorTokens.dark.isDark, isTrue);
      expect(AppTheme.light.brightness, Brightness.light);
    });

    test('theme extension interpolation remains well-defined', () {
      final halfway = ProfessorTokens.light.lerp(ProfessorTokens.dark, 0.5);
      expect(halfway, isNot(same(ProfessorTokens.light)));
      expect(halfway.page, isNot(ProfessorTokens.light.page));
      expect(halfway.page, isNot(ProfessorTokens.dark.page));
    });

    test('application theme exposes Aura palette and typography', () {
      final light = AppTheme.light;
      expect(light.scaffoldBackgroundColor, ProfessorTokens.light.canvas);
      expect(light.colorScheme.primary, ProfessorTokens.light.accent);
      expect(light.extensions[ProfessorTokens], same(ProfessorTokens.light));
      expect(light.textTheme.bodyMedium?.fontFamily, contains('IBM Plex Sans'));
      expect(light.brightness, Brightness.light);
    });
  });
}
