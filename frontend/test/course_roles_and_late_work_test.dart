import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

Future<TextEditingController> _pump(
  WidgetTester tester, {
  required Map<String, dynamic> submission,
  String mark = '',
  bool penaltyIncluded = false,
}) async {
  final ctrl = TextEditingController(text: mark);
  addTearDown(ctrl.dispose);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: LateWorkNotice(
        submission: submission,
        scoreCtrl: ctrl,
        penaltyIncluded: penaltyIncluded,
      ),
    ),
  ));
  return ctrl;
}

void main() {
  const late = {'status': 'pending', 'days_late': 2, 'late_penalty_pct': 20.0};

  testWidgets('late work offers the deduction once and leaves the mark alone',
      (tester) async {
    final ctrl = await _pump(tester, submission: late, mark: '80');
    expect(find.textContaining('2 days late'), findsOneWidget);
    expect(ctrl.text, '80');

    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(ctrl.text, '64.0');
    expect(find.byType(TextButton), findsNothing);
    expect(find.text('Deduction included'), findsOneWidget);
  });

  testWidgets('an AI mark or a saved mark is not deducted twice',
      (tester) async {
    await _pump(tester, submission: late, mark: '64', penaltyIncluded: true);
    expect(find.byType(TextButton), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, submission: {...late, 'status': 'graded'}, mark: '64');
    expect(find.byType(TextButton), findsNothing);
    expect(find.text('Mark already saved'), findsOneWidget);
  });

  testWidgets('work handed in on time shows nothing', (tester) async {
    await _pump(tester,
        submission: {'status': 'pending', 'days_late': 0}, mark: '80');
    expect(find.byType(Text), findsNothing);
  });

  test('course roles come from active courses only', () async {
    final container = ProviderContainer(overrides: [
      courseListProvider.overrideWith((ref) async => {
            'courses': [
              {'id': 1, 'my_role': 'ta', 'is_archived': false},
              {'id': 2, 'my_role': 'student', 'is_archived': true},
            ],
          }),
    ]);
    addTearDown(container.dispose);
    await container.read(courseListProvider.future);
    expect(container.read(myCourseRolesProvider), {'ta'});
  });
}
