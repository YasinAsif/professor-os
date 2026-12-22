import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _ProfessorAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'email': 'prof@uni.edu',
        'role': 'professor',
        'full_name': 'Dr. Turing',
      };
}

void main() {
  testWidgets(
    'Creation Studio shows internal budget, existing Midterm lock, live TA chips, and separates Draft vs Publish validation',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            courseDetailProvider(1).overrideWith(
              (ref) async => {'quiz_weight': 30, 'assignment_weight': 0},
            ),
            courseClosProvider(1).overrideWith(
              (ref) async => <dynamic>[
                {'id': 1, 'code': 'CLO-1', 'description': 'Core logic'},
              ],
            ),
            assignmentListProvider(1).overrideWith(
              (ref) async => {
                'assignments': [
                  {
                    'id': 10,
                    'category': 'midterm',
                    'status': 'published',
                    'weightage': 20.0,
                  },
                  {
                    'id': 11,
                    'category': 'quiz',
                    'status': 'published',
                    'weightage': 20.0,
                  },
                ],
                'total': 2,
              },
            ),
            courseEnrollmentsProvider(1).overrideWith(
              (ref) async => <dynamic>[
                {
                  'user_id': 9,
                  'user_name': 'TA Sara',
                  'user_email': 'sara@uni.edu',
                  'role': 'ta',
                },
              ],
            ),
          ],
          child: const MaterialApp(
            home: AssignmentCreationWizard(courseId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Live internal budget and Midterm lock badge visible, no construction icon
      expect(
        find.text(
          'Quizzes: 20 of 30 marks used  •  10 left',
        ),
        findsOneWidget,
      );
      expect(find.text('Already Created'), findsOneWidget);
      expect(find.byIcon(Icons.construction_rounded), findsNothing);
      expect(find.text('TA Sara (sara@uni.edu)'), findsOneWidget);

      // 2. Enter only Title on Quiz (MCQ) -> Save Draft enabled, Publish disabled
      final titleField = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.labelText == 'Assessment Title *',
      );
      await tester.enterText(titleField, 'Quiz 2 Draft');
      await tester.pumpAndSettle();

      final saveDraftBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Save Draft'),
      );
      final publishBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Publish Assessment'),
      );
      expect(saveDraftBtn.onPressed, isNotNull);
      expect(publishBtn.onPressed, isNull);

      // 3. Switch to Assignment (non-MCQ) -> Rubric Builder with 4 performance levels appears
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Performance Levels (4)'), findsNWidgets(3));
    },
  );

  testWidgets(
    'AssignmentDetailScreen renders clo_codes, nested question parts, Answer Key toggle, and MCQ policy summary',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final structuredDesc = jsonEncode({
        'type': 'text',
        'category': 'midterm',
        'instructions': 'Attempt all parts.',
        'questions': [
          {
            'question': 'Database Design',
            'marks': 5.0,
            'parts': [
              {
                'part': 'a',
                'question': 'Define 3NF.',
                'marks': 2.5,
                'reference_answer': 'No transitive dependencies.',
              },
              {
                'part': 'b',
                'question': 'Normalize schema.',
                'marks': 2.5,
                'reference_answer': 'Split R into R1 and R2.',
              },
            ],
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            rubricProvider(25).overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            home: AssignmentDetailScreen(
              courseId: 1,
              assignmentId: 25,
              initialAssignment: {
                'id': 25,
                'title': 'Midterm Exam',
                'type': 'text',
                'status': 'published',
                'max_marks': 20.0,
                'weightage': 20.0,
                'clo_ids': const [1],
                'clo_codes': const ['CLO-1'],
                'has_rubric': false,
                'description': structuredDesc,
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('CLOs: CLO-1'), findsOneWidget);
      expect(find.text('(a) Define 3NF.  [2.5 Marks]'), findsOneWidget);
      expect(find.text('(b) Normalize schema.  [2.5 Marks]'), findsOneWidget);
      expect(find.text('Show Answer Key'), findsOneWidget);
      expect(find.text('Reference Answer: No transitive dependencies.'),
          findsNothing);

      // Toggle Answer Key on
      await tester.tap(find.text('Show Answer Key'));
      await tester.pumpAndSettle();
      expect(find.text('Reference Answer: No transitive dependencies.'),
          findsOneWidget);
    },
  );

  testWidgets(
    'AssignmentDetailScreen renders MCQ policy summary and Manage Assessment menu',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mcqDesc = jsonEncode({
        'type': 'mcq',
        'category': 'quiz',
        'instructions': 'Choose the best option.',
        'questions': [
          {
            'question': 'Which normal form removes partial dependencies?',
            'options': ['1NF', '2NF', '3NF', 'BCNF'],
            'correct': 1,
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
          ],
          child: MaterialApp(
            home: AssignmentDetailScreen(
              courseId: 1,
              assignmentId: 30,
              initialAssignment: {
                'id': 30,
                'title': 'Quiz 2: Normalization',
                'type': 'mcq',
                'status': 'published',
                'max_marks': 10.0,
                'weightage': 5.0,
                'max_attempts': 2,
                'randomize_questions': true,
                'show_results_after': false,
                'has_rubric': false,
                'clo_codes': const ['CLO-2'],
                'description': mcqDesc,
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Assessment Policy & Grading'), findsOneWidget);
      expect(find.text('Deterministic Auto-Graded MCQ'), findsOneWidget);
      expect(find.text('Held Until Released'), findsOneWidget);
      expect(find.byTooltip('Manage Assessment'), findsOneWidget);
    },
  );
}
