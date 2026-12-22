import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/features/analytics/presentation/analytics_dashboard_screen.dart';
import 'package:professor_os/features/analytics/providers/analytics_provider.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';
import 'package:professor_os/features/courses/presentation/course_list_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _ProfAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {
        'id': 2,
        'email': 'prof@uni.edu',
        'role': 'professor',
        'full_name': 'Dr. Turing',
      };
}

void _assertNoException(WidgetTester tester) {
  final err = tester.takeException();
  if (err != null) {
    final extra = err is FlutterError
        ? err.diagnostics.map((d) => d.toStringDeep()).join('\n')
        : err.toString();
    fail('Unexpected widget exception:\n$err\n$extra');
  }
}

List<Override> _baseWave3Overrides() => [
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
      professorDashboardProvider.overrideWith(
        (ref) async => {
          'stats': {
            'active_courses': 2,
            'pending_submissions': 14,
            'pending_appeals': 3,
            'flagged_attempts': 2,
            'live_exams': 1,
          },
          'grading_queue': [
            {
              'course_id': 1,
              'course_code': 'CS301',
              'assignment_id': 10,
              'assignment_title': 'Midterm Kernel Synchronization Exam',
              'pending_count': 9,
              'total_submissions': 42,
              'due_date': '2027-04-12T23:59:00Z',
            },
          ],
          'pending_appeals_queue': [
            {
              'appeal_id': 501,
              'course_id': 1,
              'course_code': 'CS301',
              'assignment_id': 10,
              'assignment_title': 'Midterm Kernel Synchronization Exam',
              'student_name': 'Ayesha Siddiqui',
              'reason': 'Question 2 partial credit review',
            },
          ],
          'flagged_exams_queue': [
            {
              'attempt_id': 901,
              'course_id': 2,
              'course_code': 'CS402',
              'assignment_id': 11,
              'assignment_title': 'Raft Consensus Timed Quiz',
              'student_name': 'Bilal Ahmed',
              'integrity_score': 62,
              'violation_count': 4,
              'status': 'submitted',
            },
          ],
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
      courseClosProvider(1).overrideWith(
        (ref) async => [
          {'id': 1, 'code': 'CLO-1', 'description': 'Explain virtual memory'},
          {'id': 2, 'code': 'CLO-2', 'description': 'Implement thread locks'},
        ],
      ),
      courseEnrollmentsProvider(1).overrideWith(
        (ref) async => [
          {
            'user_id': 101,
            'user_name': 'Ayesha Siddiqui',
            'user_email': 'ayesha@uni.edu',
            'role': 'student',
          },
          {
            'user_id': 102,
            'user_name': 'Bilal Ahmed',
            'user_email': 'bilal@uni.edu',
            'role': 'TA',
          },
        ],
      ),
      rubricProvider(10).overrideWith(
        (ref) async => {
          'criteria': [
            {
              'name': 'Correctness',
              'weight': 60,
              'levels': [
                {'level': 'Excellent', 'description': 'Complete and accurate.'},
                {'level': 'Satisfactory', 'description': 'Minor gaps.'},
              ],
            },
          ],
        },
      ),
      analyticsDashboardProvider(1).overrideWith(
        (ref) async => {
          'semester': 'Spring 2027',
          'total_students': 42,
          'mean': 74.2,
          'median': 76.0,
          'midterm_score': 15.0,
          'final_score': 37.0,
          'internal_score': 22.5,
          'total_score': 74.5,
          'quiz_weight': 10.0,
          'assignment_weight': 20.0,
          'midterm_weight': 20.0,
          'final_weight': 50.0,
          'at_risk_threshold': 45.0,
          'distribution': [
            {'label': '0-20', 'count': 1},
            {'label': '21-40', 'count': 4},
            {'label': '41-60', 'count': 9},
            {'label': '61-80', 'count': 16},
            {'label': '81-100', 'count': 12},
          ],
          'criterion_scores': {'Correctness': 80.0, 'Safety': 72.0},
          'cohort_trend': [
            {'assignment_title': 'Quiz 1', 'average_score': 70.0},
            {'assignment_title': 'Midterm', 'average_score': 76.5},
          ],
          'clo_attainment': [
            {
              'clo_id': 1,
              'clo_code': 'CLO-1',
              'clo_description': 'Design lock-free and preemptive schedulers',
              'assignment_count': 3,
              'graded_submissions': 40,
              'average_pct': 82.5,
              'passing_pct': 90.0,
            },
            {
              'clo_id': 2,
              'clo_code': 'CLO-2',
              'clo_description': 'Analyze page replacement algorithms',
              'assignment_count': 2,
              'graded_submissions': 38,
              'average_pct': 58.0,
              'passing_pct': 65.0,
            },
          ],
          'at_risk_students': [
            {
              'student_id': 201,
              'student_name': 'Hamza Tariq',
              'student_email': 'hamza@uni.edu',
              'reason': 'Low Midterm & Lab Scores',
              'average_score': 38.5,
              'midterm_score': 8.0,
              'final_score': 18.0,
              'internal_score': 12.5,
              'total_score': 38.5,
              'graded_assignments': 3,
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
      overrides: overrides ?? _baseWave3Overrides(),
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
  testWidgets(
      'CourseListScreen renders ProfessorCommandCenter KPIs, queues, and collapse toggle on desktop and mobile',
      (tester) async {
    for (final size in const [Size(1920, 1080), Size(375, 812)]) {
      await _pumpWithViewport(
        tester,
        size: size,
        child: const CourseListScreen(),
      );

      expect(find.text('Cross-Course Action Queue'), findsOneWidget);
      expect(find.text('Pending Grading'), findsOneWidget);
      expect(find.text('Open Appeals'), findsOneWidget);
      expect(find.text('Flagged Exams'), findsOneWidget);
      expect(find.text('Grading Queue'), findsOneWidget);
      expect(find.text('Open Grade Appeals'), findsOneWidget);
      expect(find.text('Proctored Exams'), findsOneWidget);

      await tester.tap(find.byTooltip('Collapse Command Center'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(find.text('Grading Queue'), findsNothing);

      await tester.tap(find.byTooltip('Expand Command Center'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(find.text('Grading Queue'), findsOneWidget);
    }
  });

  testWidgets(
      'AssignmentDetailScreen workbench tabs switch between Submissions, Appeals, and Overview cleanly',
      (tester) async {
    final assignment = <String, dynamic>{
      'id': 10,
      'course_id': 1,
      'title': 'Midterm Kernel Exam',
      'description': 'Analyze deadlock recovery and synchronization.',
      'type': 'text',
      'category': 'midterm',
      'status': 'published',
      'max_marks': 20.0,
      'weightage': 20.0,
      'time_limit_minutes': 60,
      'has_rubric': true,
      'submissions': <Map<String, dynamic>>[],
    };
    final attempts = <Map<String, dynamic>>[
      {
        'id': 91,
        'student_id': 101,
        'student_name': 'Ayesha Siddiqui',
        'student_email': 'ayesha@uni.edu',
        'attempt_number': 1,
        'status': 'submitted',
        'integrity_score': 64,
        'violation_count': 3,
      },
    ];

    for (final size in const [Size(1920, 1080), Size(375, 812)]) {
      await _pumpWithViewport(
        tester,
        size: size,
        settle: false,
        child: AssignmentDetailScreen(
          courseId: 1,
          assignmentId: 10,
          initialAssignment: assignment,
          initialExamAttempts: attempts,
        ),
      );

      expect(find.text('All Sections'), findsOneWidget);
      expect(find.text('Appeals (0)'), findsWidgets);
      expect(find.text('Submissions (0)'), findsWidgets);
      expect(find.text('Overview & Rubric'), findsOneWidget);

      final appealsTab = find.text('Appeals (0)').first;
      await tester.ensureVisible(appealsTab);
      await tester.tap(appealsTab);
      await tester.pump(const Duration(milliseconds: 100));
      _assertNoException(tester);
      expect(find.text('No Grade Appeals'), findsOneWidget);

      final subTab = find.text('Submissions (0)').first;
      await tester.ensureVisible(subTab);
      await tester.tap(subTab);
      await tester.pump(const Duration(milliseconds: 100));
      _assertNoException(tester);
      expect(find.text('No submissions yet for this assignment.'), findsOneWidget);

      final overviewTab = find.text('Overview & Rubric');
      await tester.ensureVisible(overviewTab);
      await tester.tap(overviewTab);
      await tester.pump(const Duration(milliseconds: 100));
      _assertNoException(tester);
      expect(find.text('Rubric Summary'), findsOneWidget);
    }
  });

  testWidgets(
      'SpeedGraderScreen supports queue filters, progress badge, and mobile Work/Grade/Both pane switching',
      (tester) async {
    final submissions = <Map<String, dynamic>>[
      {
        'id': 1,
        'student_id': 101,
        'student_name': 'Alice Graded',
        'student_email': 'alice@uni.edu',
        'status': 'graded',
        'marks_awarded': 18.0,
        'content_text': 'Mutex prevents race condition.',
      },
      {
        'id': 2,
        'student_id': 102,
        'student_name': 'Bob Pending',
        'student_email': 'bob@uni.edu',
        'status': 'pending',
        'needs_review': true,
        'ai_grade': 14.0,
        'ai_feedback': 'Partial answer',
        'content_text': 'Semaphore counter solution.',
      },
    ];

    await _pumpWithViewport(
      tester,
      size: const Size(375, 812),
      child: SpeedGraderScreen(
        submissions: submissions,
        initialIndex: 0,
        assignmentId: 10,
        assignmentDescription: 'Explain mutual exclusion.',
        maxMarks: 20.0,
        onSave: (_, __) {},
      ),
    );

    expect(find.text('Graded 1 / 2'), findsOneWidget);
    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Ungraded (1)'), findsOneWidget);
    expect(find.text('Needs Review (1)'), findsOneWidget);
    expect(find.textContaining('Alice Graded'), findsOneWidget);

    await tester.tap(find.text('Ungraded (1)'));
    await tester.pumpAndSettle();
    _assertNoException(tester);
    expect(find.textContaining('Bob Pending'), findsOneWidget);

    expect(find.text('Both'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Grade'), findsOneWidget);

    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    _assertNoException(tester);

    await tester.tap(find.text('Grade'));
    await tester.pumpAndSettle();
    _assertNoException(tester);

    await tester.tap(find.text('Both'));
    await tester.pumpAndSettle();
    _assertNoException(tester);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('exam results are held back by default, internal work is not',
      (tester) async {
    await _pumpWithViewport(
      tester,
      size: const Size(1400, 6000),
      child: const AssignmentCreationWizard(courseId: 1),
    );
    bool released() => tester
        .widget<SwitchListTile>(find.widgetWithText(
            SwitchListTile, 'Release Results Immediately'))
        .value;
    expect(released(), isTrue);
    await tester.tap(find.textContaining('Midterm').first);
    await tester.pumpAndSettle();
    expect(released(), isFalse);
  });

  testWidgets(
      'AssignmentCreationWizard supports Guided step bar and Preview as Student strips teacher answers',
      (tester) async {
    for (final size in const [Size(1920, 1080), Size(375, 812)]) {
      await _pumpWithViewport(
        tester,
        size: size,
        child: const AssignmentCreationWizard(courseId: 1),
      );

      expect(find.text('1. Format'), findsOneWidget);
      expect(find.text('2. Details & CLOs'), findsOneWidget);
      expect(find.text('Guided'), findsOneWidget);

      await tester.tap(find.text('Guided'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
      expect(find.text('All Sections'), findsOneWidget);
      expect(find.text('Next Step'), findsOneWidget);

      await tester.tap(find.text('All Sections'));
      await tester.pumpAndSettle();
      _assertNoException(tester);

      final titleField =
          find.widgetWithText(TextFormField, 'Assessment Title *');
      await tester.ensureVisible(titleField);
      await tester.enterText(titleField, 'Studio Exam');
      await tester.pump();

      final assignmentChip = find.text('Assignment');
      await tester.ensureVisible(assignmentChip);
      await tester.tap(assignmentChip);
      await tester.pumpAndSettle();
      _assertNoException(tester);

      final previewBtn = size.width >= 600
          ? find.text('Preview as Student')
          : find.byTooltip('Preview as Student');
      await tester.tap(previewBtn);
      await tester.pumpAndSettle();
      _assertNoException(tester);

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('Student View Preview')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Studio Exam')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('Teacher Reference Answer'),
        ),
        findsNothing,
      );

      await tester.tap(find.text('Close Preview'));
      await tester.pumpAndSettle();
      _assertNoException(tester);
    }
  });

  testWidgets(
      'AnalyticsDashboardScreen renders CLO Attainment and opens clickable At-Risk student breakdown sheet',
      (tester) async {
    for (final spec in const [
      (size: Size(1920, 1080), dark: false),
      (size: Size(375, 812), dark: true),
    ]) {
      await _pumpWithViewport(
        tester,
        size: spec.size,
        isDark: spec.dark,
        child: const AnalyticsDashboardScreen(courseId: 1),
      );

      expect(find.text('CLO Attainment & OBE Mastery'), findsOneWidget);
      expect(find.text('CLO-1'), findsOneWidget);
      expect(find.text('82.5% avg'), findsOneWidget);
      expect(find.text('CLO-2'), findsOneWidget);
      expect(find.text('58.0% avg'), findsOneWidget);

      final studentRow = find.text('Hamza Tariq');
      await tester.ensureVisible(studentRow);
      await tester.tap(studentRow);
      await tester.pumpAndSettle();
      _assertNoException(tester);

      expect(find.text('Trigger: Low Midterm & Lab Scores'), findsOneWidget);
      expect(find.text('OBE TOTAL'), findsOneWidget);
      expect(find.text('MIDTERM'), findsOneWidget);
      expect(find.text('FINAL'), findsOneWidget);
      expect(find.text('INTERNAL'), findsOneWidget);
      expect(find.text('GRADED ITEMS'), findsOneWidget);

      // Dismiss bottom sheet cleanly before next iteration
      Navigator.of(tester.element(find.text('OBE TOTAL'))).pop();
      await tester.pumpAndSettle();
    }
  });
}
