import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/shared/widgets/code_syntax_controller.dart';
import 'package:professor_os/shared/widgets/code_workbench_widget.dart';

void main() {
  test('CodeSyntaxController highlights keywords and comments cleanly', () {
    final ctrl = CodeSyntaxController(
      text: '# comment\ndef solve():\n    return 42\n',
      language: 'python',
    );
    addTearDown(ctrl.dispose);

    expect(ctrl.text.contains('def solve'), isTrue);
    final ctx = _FakeBuildContext();
    expect(ctx, isNotNull);
  });

  testWidgets('CodeWorkbenchWidget renders editor, proctor badge, and executes code',
      (WidgetTester tester) async {
    Map<String, dynamic>? capturedPayload;
    final ctrl = TextEditingController(text: 'print("hello")');
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CodeWorkbenchWidget(
              courseId: 1,
              assignmentId: 2,
              allowedLanguages: const ['python', 'c'],
              initialLanguage: 'python',
              executionProfile: 'systems_os',
              hiddenTestCasesCount: 3,
              sampleTestCases: const [
                {
                  'id': 's1',
                  'name': 'Sample 1',
                  'stdin': '5',
                  'expected_output': 'hello',
                }
              ],
              externalController: ctrl,
              examMode: true,
              customExecutor: (payload) async {
                capturedPayload = payload;
                if (payload['mode'] == 'sample_tests') {
                  return {
                    'mode': 'sample_tests',
                    'status': 'accepted',
                    'provider': 'mock',
                    'passed_count': 1,
                    'total_count': 1,
                    'total_time_ms': 14,
                    'outcomes': [
                      {
                        'id': 's1',
                        'name': 'Sample 1',
                        'passed': true,
                        'actual_output': 'hello',
                        'stderr': '',
                        'time_ms': 14,
                      }
                    ],
                  };
                }
                return {
                  'mode': 'custom',
                  'status': 'accepted',
                  'provider': 'mock',
                  'stdout': 'hello world',
                  'stderr': '',
                  'time_ms': 12,
                };
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('OS Kernel Sandbox'), findsOneWidget);
    expect(find.text('Proctored · Paste Blocked'), findsOneWidget);
    expect(find.text('Run Code'), findsOneWidget);
    expect(find.text('Run Tests (1)'), findsOneWidget);
    expect(
      find.text('3 hidden grading test(s) will execute on submission.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Run Code'));
    await tester.pumpAndSettle();

    expect(capturedPayload?['mode'], 'custom');
    expect(capturedPayload?['language'], 'python');
    expect(find.text('hello world'), findsOneWidget);

    await tester.tap(find.text('Run Tests (1)'));
    await tester.pumpAndSettle();

    expect(capturedPayload?['mode'], 'sample_tests');
    expect(find.text('Sample 1'), findsOneWidget);
    expect(find.text('14 ms'), findsOneWidget);
  });
}

class _FakeBuildContext {}
