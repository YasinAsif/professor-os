import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/features/analytics/presentation/analytics_dashboard_screen.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/course_detail_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

/// A page refresh: the saved login has not been restored yet.
class _RestoringAuth extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() =>
      Completer<Map<String, dynamic>?>().future;
}

class _StudentAuth extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async =>
      {'id': 4, 'role': 'student', 'full_name': 'Sara Ahmed'};
}

Widget _app(Widget screen, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: AppTheme.light, home: screen),
    );

void main() {
  const screens = {
    'course page': CourseDetailScreen(courseId: 1),
    'analytics': AnalyticsDashboardScreen(courseId: 1),
  };
  screens.forEach((name, screen) {
    testWidgets('$name keeps loading while the login is restored',
        (tester) async {
      await tester.pumpWidget(
          _app(screen, [authProvider.overrideWith(_RestoringAuth.new)]));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('Course pulse.'), findsNothing);
      expect(find.textContaining('null'), findsNothing);
      expect(find.textContaining('Not graded'), findsNothing);
    });
  });

  testWidgets('a course that does not exist cannot be left', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const CourseDetailScreen(courseId: 9), [
      authProvider.overrideWith(_StudentAuth.new),
      courseDetailProvider(9).overrideWith((ref) => throw 'Course not found.'),
    ]));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byTooltip('Leave Course'), findsNothing);
  });
}
