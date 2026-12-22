import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/router/app_router.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _User extends AuthNotifier {
  _User(this.role);
  final String role;
  @override
  Future<Map<String, dynamic>?> build() async =>
      {'id': 1, 'email': 'u@uni.edu', 'role': role, 'full_name': 'User'};
}

const _course = {
  'id': 1, 'title': 'Data Structures', 'code': 'CS201', 'semester': 'Fall 2026',
  'section': 'Section A', 'sections': ['A'], 'professor_id': 2, 'professor_name': 'Dr. Waseem',
};

/// Follows the assessment link as [role] and returns where the app ends up.
Future<String> _open(WidgetTester tester, String role) async {
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(overrides: [
    authProvider.overrideWith(() => _User(role)),
    courseListProvider.overrideWith((ref) async => {'courses': [_course], 'total': 1}),
    courseDetailProvider(1).overrideWith((ref) async => _course),
    courseClosProvider(1).overrideWith((ref) async => <dynamic>[]),
    courseEnrollmentsProvider(1).overrideWith((ref) async => <dynamic>[]),
    assignmentListProvider(1).overrideWith((ref) async => {'assignments': <dynamic>[], 'total': 0}),
    professorDashboardProvider.overrideWith((ref) async => <String, dynamic>{}),
  ]);
  addTearDown(container.dispose);
  await container.read(authProvider.future);
  final router = container.read(routerProvider);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(routerConfig: router),
  ));
  router.go('/courses/1/assignments/new');
  await tester.pumpAndSettle();
  return router.routerDelegate.currentConfiguration.uri.path;
}

void main() {
  testWidgets('an admin gets no way to create an assessment', (tester) async {
    expect(await _open(tester, 'admin'), '/courses');
    expect(find.text('Create Course'), findsOneWidget);
    expect(find.text('New Assessment'), findsNothing);
    expect(find.text('Pending Grading'), findsNothing);

    await tester.tap(find.text('Data Structures'));
    await tester.pumpAndSettle();
    expect(find.text('The teacher of this course creates its assessments.'), findsOneWidget);
    expect(find.text('New Assessment'), findsNothing);
    expect(find.text('Create First Assessment'), findsNothing);
  });

  testWidgets('a professor still can', (tester) async {
    expect(await _open(tester, 'professor'), '/courses/1/assignments/new');
  });
}
