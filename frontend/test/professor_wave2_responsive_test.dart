import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/features/admin/providers/admin_providers.dart';
import 'package:professor_os/features/analytics/presentation/analytics_dashboard_screen.dart';
import 'package:professor_os/features/analytics/providers/analytics_provider.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';
import 'package:professor_os/features/courses/presentation/course_detail_screen.dart';
import 'package:professor_os/features/courses/presentation/course_list_screen.dart';
import 'package:professor_os/features/courses/presentation/create_course_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';
import 'package:professor_os/shared/journal_ui/journal_scaffold.dart';

class _AdminAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 1,
        'email': 'admin@uni.edu',
        'role': 'admin',
        'full_name': 'Admin User',
      };
}

void _assertNoException(WidgetTester tester) {
  final err = tester.takeException();
  if (err != null) {
    final detail = err is FlutterError ? err.toStringDeep() : err.toString();
    fail('Unexpected widget exception:\n$detail');
  }
}

class _ProfAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'email': 'prof@uni.edu',
        'role': 'professor',
        'full_name': 'Dr. Turing',
      };
}

List<Override> _baseProfessorOverrides() => [
      authProvider.overrideWith(_ProfAuthNotifier.new),
      courseListProvider.overrideWith(
        (ref) async => {
          'courses': [
            {
              'id': 1,
              'code': 'CS301',
              'title': 'Operating Systems & Kernel Architecture',
              'semester': 'Spring 2027',
              'enrollment_count': 48,
              'assignment_count': 6,
              'is_archived': false,
              'join_code': 'OS-2027',
              'section_name': 'BSCS-A',
            },
            {
              'id': 2,
              'code': 'CS402',
              'title': 'Distributed Consensus & Cloud Fault Tolerance',
              'semester': 'Spring 2027',
              'enrollment_count': 34,
              'assignment_count': 4,
              'is_archived': false,
              'join_code': 'DIST-01',
              'section_name': 'BSCS-B',
            },
          ],
          'total': 2,
        },
      ),
      courseDetailProvider(1).overrideWith(
        (ref) async => {
          'id': 1,
          'code': 'CS301',
          'title': 'Operating Systems & Kernel Architecture',
          'semester': 'Spring 2027',
          'join_code': 'OS-2027',
          'section_name': 'BSCS-A',
          'is_archived': false,
        },
      ),
      assignmentListProvider(1).overrideWith(
        (ref) async => {
          'assignments': [
            {
              'id': 10,
              'title': 'Midterm Proctored Systems Exam with Long Title Overflow Check',
              'type': 'text',
              'category': 'midterm',
              'status': 'draft',
              'max_marks': 20.0,
              'weightage': 20.0,
              'pending_appeals_count': 2,
            },
            {
              'id': 11,
              'title': 'Lab 2: Multi-Threaded Producer Consumer Ring Buffer',
              'type': 'programming',
              'category': 'assignment',
              'status': 'published',
              'max_marks': 100.0,
              'weightage': 10.0,
              'pending_appeals_count': 0,
            },
          ],
          'total': 2,
        },
      ),
      courseMaterialsProvider(1).overrideWith(
        (ref) async => [
          {
            'material_id': 'mat-1',
            'filename':
                'Week_04_Virtual_Memory_Paging_And_TLB_Shootdown_Notes.pdf',
            'file_type': 'PDF',
            'size_bytes': 4 * 1024 * 1024,
            'chunks_count': 42,
            'status': 'indexed',
          },
        ],
      ),
      courseEnrollmentsProvider(1).overrideWith(
        (ref) async => [
          {
            'user_id': 101,
            'user_name': 'Ayesha Siddiqui With A Very Long Student Full Name',
            'user_email': 'ayesha.siddiqui.bscs2024@university.edu.pk',
            'role': 'student',
          },
          {
            'user_id': 102,
            'user_name': 'Bilal Ahmed',
            'user_email': 'bilal.ahmed@university.edu.pk',
            'role': 'TA',
          },
        ],
      ),
      courseClosProvider(1).overrideWith(
        (ref) async => [
          {'id': 1, 'code': 'CLO-1', 'description': 'Explain virtual memory'},
          {'id': 2, 'code': 'CLO-2', 'description': 'Implement thread locks'},
        ],
      ),
      rubricProvider(10).overrideWith(
        (ref) async => {
          'criteria': [
            {
              'name': 'Architectural Correctness & Invariants',
              'weight': 50,
              'levels': [
                {'level': 'Excellent', 'description': 'Flawless invariants.'},
                {'level': 'Satisfactory', 'description': 'Minor gaps.'},
                {'level': 'Developing', 'description': 'Partial logic.'},
                {'level': 'Insufficient', 'description': 'Incorrect approach.'},
              ],
            },
            {
              'name': 'Edge-Case Synchronization Handling',
              'weight': 30,
              'levels': [
                {'level': 'Excellent', 'description': 'Deadlock free.'},
                {'level': 'Satisfactory', 'description': 'Mostly safe.'},
                {'level': 'Developing', 'description': 'Race condition.'},
                {'level': 'Insufficient', 'description': 'No locking.'},
              ],
            },
            {
              'name': 'Code Clarity & Diagnostics',
              'weight': 20,
              'levels': [
                {'level': 'Excellent', 'description': 'Clear and clean.'},
                {'level': 'Satisfactory', 'description': 'Readable.'},
                {'level': 'Developing', 'description': 'Verbose.'},
                {'level': 'Insufficient', 'description': 'Unstructured.'},
              ],
            },
          ],
        },
      ),
      analyticsDashboardProvider(1).overrideWith(
        (ref) async => {
          'semester': 'Spring 2027',
          'total_students': 42,
          'mean': 76.4,
          'median': 78.0,
          'midterm_score': 15.2,
          'final_score': 38.5,
          'internal_score': 23.8,
          'total_score': 77.5,
          'quiz_weight': 10.0,
          'assignment_weight': 20.0,
          'midterm_weight': 20.0,
          'final_weight': 50.0,
          'at_risk_threshold': 45.0,
          'distribution': [
            {'label': '0-20', 'count': 1},
            {'label': '21-40', 'count': 3},
            {'label': '41-60', 'count': 8},
            {'label': '61-80', 'count': 18},
            {'label': '81-100', 'count': 12},
          ],
          'criterion_scores': {
            'Correctness': 82.0,
            'Concurrency Safety': 74.0,
            'Memory Hygiene': 79.0,
            'Documentation': 85.0,
          },
          'cohort_trend': [
            {'assignment_title': 'Quiz 1', 'average_score': 71.0},
            {'assignment_title': 'Assignment 1', 'average_score': 75.5},
            {'assignment_title': 'Midterm Exam', 'average_score': 79.2},
          ],
          'at_risk_students': [
            {
              'student_id': 201,
              'student_name': 'Hamza Tariq',
              'reason': 'Low Midterm & Lab Scores',
              'average_score': 38.5,
            },
          ],
        },
      ),
    ];

Future<void> _pumpWithViewport(
  WidgetTester tester, {
  required Size size,
  required Widget child,
  bool isDark = false,
  List<Override>? overrides,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides ?? _baseProfessorOverrides(),
      child: MaterialApp(
        theme: AppTheme.themeFor(isDark),
        home: child,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
  }
  _assertNoException(tester);
}

void main() {
  test('routeProvidesOwnAppBar suppresses mobile outer AppBar on nested routes', () {
    expect(routeProvidesOwnAppBar('/profile'), isTrue);
    expect(routeProvidesOwnAppBar('/ta-dashboard'), isTrue);
    expect(routeProvidesOwnAppBar('/courses/new'), isTrue);
    expect(routeProvidesOwnAppBar('/courses/42'), isTrue);
    expect(routeProvidesOwnAppBar('/courses/42/assignments/5'), isTrue);
    expect(routeProvidesOwnAppBar('/courses/42/analytics'), isTrue);
    expect(routeProvidesOwnAppBar('/courses'), isFalse);
    expect(routeProvidesOwnAppBar('/dashboard'), isFalse);
  });

  testWidgets('JournalScaffold hides outer AppBar on mobile when route provides its own',
      (tester) async {
    await _pumpWithViewport(
      tester,
      size: const Size(375, 812),
      child: const JournalScaffold(
        currentPath: '/courses/42',
        workspace: SizedBox.shrink(),
      ),
    );
    expect(find.byType(AppBar), findsNothing);

    await _pumpWithViewport(
      tester,
      size: const Size(375, 812),
      child: const JournalScaffold(
        currentPath: '/courses',
        workspace: SizedBox.shrink(),
      ),
    );
    expect(find.byType(AppBar), findsOneWidget);
  });

  for (final size in [const Size(375, 812), const Size(1920, 1080)]) {
    final tag = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('CourseListScreen renders without overflow at $tag (light & dark)',
        (tester) async {
      await _pumpWithViewport(tester, size: size, child: const CourseListScreen());
      expect(find.text('Operating Systems & Kernel Architecture'), findsOneWidget);

      await _pumpWithViewport(
        tester,
        size: size,
        isDark: true,
        child: const CourseListScreen(),
      );
      expect(find.text('Distributed Consensus & Cloud Fault Tolerance'),
          findsOneWidget);
    });

    testWidgets('CreateCourseScreen renders without overflow at $tag',
        (tester) async {
      await _pumpWithViewport(
        tester,
        size: size,
        settle: false,
        overrides: [
          authProvider.overrideWith(_AdminAuthNotifier.new),
          professorsListProvider.overrideWith(
            (ref) async => [
              {'id': 2, 'full_name': 'Dr. Turing', 'email': 'prof@uni.edu'},
            ],
          ),
        ],
        child: const CreateCourseScreen(),
      );
      expect(find.text('1. Course Details'), findsOneWidget);
      expect(find.text('Next: Assessment Weightage →'), findsOneWidget);
    });

    testWidgets('CourseDetailScreen all tabs render without overflow at $tag',
        (tester) async {
      await _pumpWithViewport(
        tester,
        size: size,
        child: const CourseDetailScreen(courseId: 1),
      );
      expect(find.text('Assessments'), findsOneWidget);

      await tester.tap(find.text('Materials'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(
        find.text('Week_04_Virtual_Memory_Paging_And_TLB_Shootdown_Notes.pdf'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Students Roster'));
      await tester.tap(find.text('Students Roster'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(find.text('Course Join Code'), findsOneWidget);
      expect(find.text('OS-2027'), findsOneWidget);
    });

    testWidgets(
        'AssignmentCreationWizard coding & rubric views render without overflow at $tag',
        (tester) async {
      await _pumpWithViewport(
        tester,
        size: size,
        child: const AssignmentCreationWizard(courseId: 1),
      );

      // Switch to Assignment + Coding to verify coding test case & split rows
      await tester.ensureVisible(find.text('Assignment'));
      await tester.tap(find.text('Assignment'));
      await tester.pumpAndSettle();
      _assertNoException(tester);

      await tester.ensureVisible(find.text('Coding').first);
      await tester.tap(find.text('Coding').first);
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(find.text('Publish Assessment'), findsOneWidget);
    });

    testWidgets('AnalyticsDashboardScreen renders charts and tables without overflow at $tag',
        (tester) async {
      await _pumpWithViewport(
        tester,
        size: size,
        child: const AnalyticsDashboardScreen(courseId: 1),
      );
      expect(find.text('Grade Distribution'), findsOneWidget);
      expect(find.text('At-Risk Students'), findsOneWidget);
      expect(find.text('ACTION REQUIRED'), findsOneWidget);
    });
  }

  testWidgets(
      'AssignmentDetailScreen stacks Submissions before Rubric on mobile and handles 1920x1080',
      (tester) async {
    final mockAssignment = {
      'id': 10,
      'title': 'Midterm Proctored Systems Exam',
      'type': 'text',
      'status': 'published',
      'max_marks': 20.0,
      'weightage': 20.0,
      'has_rubric': true,
      'time_limit_minutes': 60,
      'description': jsonEncode({
        'instructions': 'Answer clearly and concisely.',
        'questions': [
          {'question': 'Explain page faults.', 'marks': 20.0},
        ],
      }),
    };
    final mockAttempts = [
      {
        'id': 100,
        'student_id': 101,
        'student_name': 'Ayesha Siddiqui Long Student Name',
        'attempt_number': 1,
        'status': 'submitted',
        'strike_count': 4,
        'is_flagged': true,
        'biometric_status': 'passed',
      },
    ];

    await _pumpWithViewport(
      tester,
      size: const Size(375, 812),
      child: AssignmentDetailScreen(
        courseId: 1,
        assignmentId: 10,
        initialAssignment: mockAssignment,
        initialExamAttempts: mockAttempts,
      ),
    );
    expect(find.text('Live Proctoring Console'), findsOneWidget);
    final submissionsY = tester.getTopLeft(find.text('Submissions (0)').last).dy;
    final rubricY = tester.getTopLeft(find.text('Rubric Summary')).dy;
    expect(submissionsY, lessThan(rubricY));

    await _pumpWithViewport(
      tester,
      size: const Size(1920, 1080),
      isDark: true,
      child: AssignmentDetailScreen(
        courseId: 1,
        assignmentId: 10,
        initialAssignment: mockAssignment,
        initialExamAttempts: mockAttempts,
      ),
    );
    expect(find.text('Submissions (0)'), findsAtLeastNWidgets(1));
    expect(find.text('Rubric Summary'), findsOneWidget);
  });

  testWidgets(
      'SpeedGraderScreen eliminates nested vertical scrolls on mobile 375x812 and fits 1920x1080',
      (tester) async {
    final submissions = [
      {
        'id': 501,
        'student_id': 101,
        'roll_number': 'BSCS-24-001',
        'student_name': 'Ayesha Siddiqui With A Very Long Name',
        'student_email': 'ayesha@university.edu.pk',
        'submission_type': 'text',
        'content': 'A page fault occurs when the MMU references an unmapped page.',
        'status': 'pending',
      },
    ];

    await _pumpWithViewport(
      tester,
      size: const Size(375, 812),
      child: SpeedGraderScreen(
        submissions: submissions,
        initialIndex: 0,
        assignmentId: 10,
        maxMarks: 20.0,
        onSave: (_, __) {},
      ),
    );
    expect(find.text('Submitted Work Preview'), findsOneWidget);
    expect(find.text('Grade & Feedback Card'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byType(ListView), findsNothing);

    await _pumpWithViewport(
      tester,
      size: const Size(1920, 1080),
      isDark: true,
      child: SpeedGraderScreen(
        submissions: submissions,
        initialIndex: 0,
        assignmentId: 10,
        maxMarks: 20.0,
        onSave: (_, __) {},
      ),
    );
    expect(find.text('Submitted Work Preview'), findsOneWidget);
    expect(find.text('Grade & Feedback Card'), findsOneWidget);
  });
}
