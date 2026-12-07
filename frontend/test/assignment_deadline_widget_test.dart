import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _ProfessorAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'email': 'professor@example.test',
        'role': 'professor',
        'full_name': 'QA Professor',
      };
}

void main() {
  testWidgets('[DATE-001] assignment due date picker does not allow yesterday',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(() => _ProfessorAuthNotifier()),
          courseClosProvider(1).overrideWith((ref) async => <dynamic>[]),
        ],
        child: const MaterialApp(
          home: AssignmentCreationWizard(courseId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final deadline = find.text('No deadline (untimed / open)');
    await tester.ensureVisible(deadline);
    await tester.tap(deadline);
    await tester.pumpAndSettle();

    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    final today = DateUtils.dateOnly(DateTime.now());

    expect(DateUtils.dateOnly(picker.firstDate), today);
  });

  testWidgets('[DATE-002] assignment due date picker allows today and future',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(() => _ProfessorAuthNotifier()),
          courseClosProvider(1).overrideWith((ref) async => <dynamic>[]),
        ],
        child: const MaterialApp(
          home: AssignmentCreationWizard(courseId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final deadline = find.text('No deadline (untimed / open)');
    await tester.ensureVisible(deadline);
    await tester.tap(deadline);
    await tester.pumpAndSettle();

    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    final today = DateUtils.dateOnly(DateTime.now());

    expect(DateUtils.dateOnly(picker.firstDate), today);
    expect(DateUtils.dateOnly(picker.lastDate).isAfter(today), isTrue);
  });

  testWidgets('[UI-COURSE-01] assignment wizard has no horizontal overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(() => _ProfessorAuthNotifier()),
          courseClosProvider(1).overrideWith((ref) async => <dynamic>[]),
        ],
        child: const MaterialApp(
          home: AssignmentCreationWizard(courseId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
