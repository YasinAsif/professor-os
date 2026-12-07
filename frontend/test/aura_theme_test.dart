import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/app_theme.dart';

void main() {
  test('Aura light tokens use semantic academic workspace colors', () {
    expect(AppColorsLight.canvas, const Color(0xFFF4F6F3));
    expect(AppColorsLight.surface, const Color(0xFFFFFFFF));
    expect(AppColorsLight.inkPrimary, const Color(0xFF18251F));
    expect(AppColorsLight.inkSecondary, const Color(0xFF52625A));
    expect(AppColorsLight.primaryAction, const Color(0xFF2648C8));
    expect(AppColorsLight.statusPassInk, const Color(0xFF176B50));
    expect(AppColorsLight.statusPendingInk, const Color(0xFF8A5100));
    expect(AppColorsLight.statusCriticalInk, const Color(0xFFA12E32));
    expect(AppColorsLight.rule, const Color(0xFFD6DED8));
  });

  test('Aura typography uses Plex families and the app remains light', () {
    expect(AppText.fontInter, 'IBM Plex Sans');
    expect(AppText.fontMono, 'IBM Plex Mono');
    expect(AppTheme.light.brightness, Brightness.light);
  });
}
