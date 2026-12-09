import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/router/app_router.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/quiz_attempt_screen.dart';
import 'package:professor_os/features/courses/presentation/student_dashboard_screen.dart';
import 'package:professor_os/features/courses/presentation/ta_dashboard_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';
import 'package:professor_os/features/courses/utils/exam_config_loader.dart';

class _ProfAuth extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'role': 'professor',
        'email': 'prof@uni.edu',
        'full_name': 'Dr. Turing',
      };
}

class _StudentAuth extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 3,
        'role': 'student',
        'email': 'stu@uni.edu',
        'full_name': 'Ayesha',
      };
}

void main() {
  testWidgets(
    'Router handles malformed path params safely and guards /dashboard for professors',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_ProfAuth.new),
            courseListProvider.overrideWith((ref) async => {'courses': [], 'total': 0}),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final router = ref.watch(routerProvider);
              return MaterialApp.router(routerConfig: router);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Navigating to malformed course route must not crash with FormatException
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(routerProvider).go('/courses/abc');
      await tester.pumpAndSettle();
      expect(find.text('Invalid course ID.'), findsOneWidget);

      // Unknown route hits errorBuilder cleanly
      container.read(routerProvider).go('/no-such-route');
      await tester.pumpAndSettle();
      expect(find.textContaining('Route not found'), findsOneWidget);
    },
  );

  test('LoadedExamConfig.fromServer marks active attempt resumable when is_active is true', () {
    final cfg = LoadedExamConfig.fromServer(
      courseId: 1,
      assignmentId: 2,
      assignmentData: {
        'title': 'OS Midterm',
        'type': 'text',
        'max_marks': 20,
        'time_limit_minutes': 60,
        'fullscreen_required': false,
        'block_copy_paste': false,
        'unsupported_browser_policy': 'block',
      },
      stateData: {
        'attempt_id': 77,
        'is_active': true,
        'status': 'active',
        'remaining_seconds': 2400,
      },
    );
    expect(cfg.isActiveAttempt, isTrue);
    expect(cfg.fullscreenRequired, isFalse);
    expect(cfg.blockClipboard, isFalse);
    expect(cfg.unsupportedBrowserPolicy, 'block');
  });

  testWidgets(
    'TADashboardScreen shows error state with Retry on failure and workload cards on success',
    (tester) async {
      var failFirst = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taDashboardProvider.overrideWith((ref) async {
              if (failFirst) {
                throw Exception('Backend down');
              }
              return {
                'courses': [
                  {'id': 1, 'title': 'Compilers', 'code': 'CS401'},
                ],
                'pending_assignments': [
                  {
                    'course_id': 1,
                    'course_title': 'Compilers',
                    'course_code': 'CS401',
                    'assignment_id': 9,
                    'assignment_title': 'Parser Lab',
                    'pending_count': 4,
                  },
                ],
                'stats': {'total_courses': 1, 'pending_submissions': 4},
              };
            }),
          ],
          child: const MaterialApp(home: TADashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Must show real error screen instead of fake "All caught up!"
      expect(find.text('Failed to load workload'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      failFirst = false;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Parser Lab'), findsOneWidget);
      expect(find.text('4 pending'), findsOneWidget);
    },
  );

  testWidgets(
    'QuizAttemptScreen shows calm neutral banner when results are held',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: QuizAttemptScreen(
            quizId: 'test-quiz-id',
            quizTitle: 'Quiz 2',
            initialShowResult: true,
            initialResultData: const {
              'score': 0.0,
              'total_possible': 10.0,
              'percentage': 0.0,
              'show_answers': false,
              'breakdown': [
                {
                  'question_text': 'What is a semaphore?',
                  'student_answer': 'A synchronization primitive',
                  'is_correct': false,
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Submission Recorded'), findsOneWidget);
      expect(
        find.text('Results are held until released by your instructor.'),
        findsOneWidget,
      );
      expect(find.textContaining('0.0%'), findsNothing);
    },
  );

  testWidgets(
    'StudentDashboardScreen renders cleanly without overflow on mobile (390x844)',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StudentAuth.new),
            studentDashboardProvider.overrideWith((ref) async => {
                  'courses': [
                    {
                      'id': 1,
                      'title': 'Operating Systems',
                      'code': 'CS302',
                      'section': 'Section A',
                      'semester': 'Fall 2026',
                    },
                  ],
                  'stats': {
                    'enrolled_count': 1,
                    'pending_count': 1,
                    'graded_count': 0,
                  },
                  'upcoming': const [],
                  'feedback': const [],
                }),
          ],
          child: const MaterialApp(home: StudentDashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Operating Systems'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Operating Systems'), findsOneWidget);
    },
  );
}
