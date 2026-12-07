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
  testWidgets(
    '[RUBRIC-001] invalid rubric total disables publishing before saving',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _ProfessorAuthNotifier()),
            courseClosProvider(1).overrideWith(
              (ref) async => <dynamic>[
                {'id': 1, 'code': 'CLO-1', 'description': 'Outcome'},
              ],
            ),
          ],
          child: const MaterialApp(
            home: AssignmentCreationWizard(courseId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();

      final title = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Assessment Title *',
      );
      await tester.ensureVisible(title);
      await tester.enterText(title, 'QA Assignment');

      final question = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Question 1 Prompt *',
      );
      await tester.ensureVisible(question);
      await tester.enterText(question, 'Explain the test.');

      final reference = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText ==
                'Teacher Reference Answer (Authoritative Ground Truth) *',
      );
      await tester.ensureVisible(reference);
      await tester.enterText(reference, 'A test verifies expected behavior.');

      final weightFields = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Weight (%)',
      );
      expect(weightFields, findsNWidgets(3));
      await tester.ensureVisible(weightFields.first);
      await tester.enterText(weightFields.first, '45');
      await tester.pumpAndSettle();

      final publish = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Publish Assessment'),
      );
      expect(publish.onPressed, isNull);
    },
  );
}
