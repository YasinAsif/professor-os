import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';
import 'package:professor_os/features/courses/presentation/course_detail_screen.dart';
import 'package:professor_os/features/courses/presentation/create_course_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';
import 'package:professor_os/features/profile/presentation/profile_screen.dart';

class _ProfessorAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'email': 'prof@uni.edu',
        'role': 'professor',
        'full_name': 'Dr. Turing',
      };
}

class _AdminAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 1,
        'email': 'admin@uni.edu',
        'role': 'admin',
        'full_name': 'Admin User',
      };
}

class _TaAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 9,
        'email': 'ta@uni.edu',
        'role': 'ta',
        'full_name': 'TA Sara',
      };
}

void main() {
  group('Pure logic helpers', () {
    test('rubricLevelFactor handles standard, failure, and custom labels', () {
      expect(rubricLevelFactor('excellent', 0, 4), 1.0);
      expect(rubricLevelFactor('Satisfactory', 1, 4), 0.75);
      expect(rubricLevelFactor('developing', 2, 4), 0.50);
      expect(rubricLevelFactor('insufficient', 3, 4), 0.25);
      expect(rubricLevelFactor('fail', 3, 4), 0.0);
      expect(rubricLevelFactor('missing', 3, 4), 0.0);
      expect(rubricLevelFactor('none', 3, 4), 0.0);
      // Custom 3-level scale should interpolate instead of defaulting to 1.0
      expect(rubricLevelFactor('tier-top', 0, 3), 1.0);
      expect(rubricLevelFactor('tier-mid', 1, 3), 0.5);
      expect(rubricLevelFactor('tier-low', 2, 3), 0.0);
    });

    test('selectLatestAttemptForStudent picks highest retake attempt', () {
      final attempts = [
        {'id': 11, 'student_id': 7, 'attempt_number': 1, 'strike_count': 4},
        {'id': 15, 'student_id': 7, 'attempt_number': 2, 'strike_count': 0},
        {'id': 12, 'student_id': 8, 'attempt_number': 1, 'strike_count': 1},
      ];
      final latest = selectLatestAttemptForStudent(attempts, 7);
      expect(latest, isNotNull);
      expect(latest!['id'], 15);
      expect(latest['attempt_number'], 2);
      expect(selectLatestAttemptForStudent(attempts, 999), isNull);
    });

    test('partLabelForIndex avoids wraparound collisions past 6 parts', () {
      final labels = List.generate(28, partLabelForIndex);
      expect(labels[0], 'a');
      expect(labels[5], 'f');
      expect(labels[6], 'g');
      expect(labels[25], 'z');
      expect(labels[26], 'p27');
      expect(labels.toSet().length, 28);
    });
  });

  testWidgets(
    'AssignmentCreationWizard: editing rubric name updates Publish state and unchecking CLO stays unchecked',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            courseClosProvider(1).overrideWith(
              (ref) async => <dynamic>[
                {'id': 1, 'code': 'CLO-1', 'description': 'Core logic'},
              ],
            ),
            assignmentListProvider(1).overrideWith(
              (ref) async => {'assignments': <dynamic>[], 'total': 0},
            ),
            courseEnrollmentsProvider(1).overrideWith(
              (ref) async => <dynamic>[],
            ),
          ],
          child: const MaterialApp(
            home: AssignmentCreationWizard(courseId: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Assignment (written + rubric visible)
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();

      // Auto-selected CLO-1 chip can be unchecked and stays unchecked
      final cloChipFinder = find.widgetWithText(FilterChip, 'CLO-1: Core logic');
      expect(tester.widget<FilterChip>(cloChipFinder).selected, isTrue);
      await tester.ensureVisible(cloChipFinder);
      await tester.tap(cloChipFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(cloChipFinder).selected, isFalse);

      // Fill required title, question, and reference answer
      final titleField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Assessment Title *',
      );
      await tester.ensureVisible(titleField);
      await tester.enterText(titleField, 'Lab 1');

      final questionField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Question 1 Prompt *',
      );
      await tester.ensureVisible(questionField);
      await tester.enterText(questionField, 'Write a sorting function.');

      final refField = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText ==
                'Teacher Reference Answer (Authoritative Ground Truth) *',
      );
      await tester.ensureVisible(refField);
      await tester.enterText(refField, 'Use merge sort.');
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Publish Assessment'),
            )
            .onPressed,
        isNotNull,
      );

      // Clear Criterion 1 Name -> Publish disables; restore it -> Publish re-enables
      final crit1Field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Criterion 1 Name',
      );
      await tester.ensureVisible(crit1Field);
      await tester.enterText(crit1Field, '');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Publish Assessment'),
            )
            .onPressed,
        isNull,
      );

      await tester.enterText(crit1Field, 'Correctness');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Publish Assessment'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'AssignmentDetailScreen renders Coding Questions overview card for coding-only assignments',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final codingDesc = jsonEncode({
        'type': 'programming',
        'category': 'assignment',
        'instructions': '',
        'questions': [
          {
            'type': 'coding',
            'question': 'Implement binary search.',
            'marks': 20.0,
            'allowed_languages': ['python', 'cpp'],
            'execution_profile': 'standard',
            'test_cases': [
              {'name': 'Public 1', 'stdin': '1', 'expected_output': '1', 'is_hidden': false},
              {'name': 'Hidden 1', 'stdin': '2', 'expected_output': '2', 'is_hidden': true},
            ],
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            rubricProvider(44).overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            home: AssignmentDetailScreen(
              courseId: 1,
              assignmentId: 44,
              initialAssignment: {
                'id': 44,
                'title': 'Coding Lab',
                'type': 'programming',
                'status': 'published',
                'max_marks': 20.0,
                'weightage': 10.0,
                'has_rubric': false,
                'description': codingDesc,
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Assessment Overview & Questions'), findsOneWidget);
      expect(find.text('Coding Questions (1):'), findsOneWidget);
      expect(find.text('Question 1 (Coding)'), findsOneWidget);
      expect(find.text('Implement binary search.'), findsOneWidget);
      expect(find.text('Tests: 1 sample, 1 hidden'), findsOneWidget);
    },
  );

  testWidgets(
    'CourseDetailScreen shows New Assessment FAB to the professor and hides student grade summary from TA',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            courseDetailProvider(1).overrideWith(
              (ref) async => {'id': 1, 'title': 'Systems', 'code': 'CS301'},
            ),
            assignmentListProvider(1).overrideWith(
              (ref) async => {'assignments': <dynamic>[], 'total': 0},
            ),
          ],
          child: const MaterialApp(home: CourseDetailScreen(courseId: 1)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New Assessment'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_TaAuthNotifier.new),
            courseDetailProvider(1).overrideWith(
              (ref) async => {'id': 1, 'title': 'Systems', 'code': 'CS301'},
            ),
            assignmentListProvider(1).overrideWith(
              (ref) async => {'assignments': <dynamic>[], 'total': 0},
            ),
          ],
          child: const MaterialApp(home: CourseDetailScreen(courseId: 1)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My Grade Performance Summary'), findsNothing);
    },
  );

  testWidgets(
    'CreateCourseScreen hides + New Curriculum Course from non-admin professors',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
          ],
          child: const MaterialApp(home: CreateCourseScreen(courseId: '1')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('New Curriculum Course'), findsNothing);
    },
  );

  testWidgets(
    'ProfileScreen counts only non-archived courses in Active Courses for professors',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfessorAuthNotifier.new),
            courseListProvider.overrideWith(
              (ref) async => {
                'courses': [
                  {
                    'id': 1,
                    'title': 'Active Course',
                    'is_archived': false,
                    'enrollment_count': 30,
                    'assignment_count': 4,
                  },
                  {
                    'id': 2,
                    'title': 'Old Course',
                    'is_archived': true,
                    'enrollment_count': 25,
                    'assignment_count': 6,
                  },
                ],
              },
            ),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 Course'), findsOneWidget);
      expect(find.text('30 Students'), findsOneWidget);
      expect(find.text('4 Created'), findsOneWidget);
    },
  );
}
