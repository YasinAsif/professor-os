import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/network/dio_client.dart';
import 'package:professor_os/core/theme/app_theme.dart';
import 'package:professor_os/features/courses/presentation/assignment_detail_screen.dart';

/// Answers the grade request the way the server does and records what was sent.
class _GradeServer implements HttpClientAdapter {
  final sent = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = Map<String, dynamic>.from(options.data as Map);
    sent.add(body);
    return ResponseBody.fromString(
      jsonEncode({
        'graded_at': '2026-12-22T10:00:00Z',
        'evaluation_metadata':
            jsonEncode({'rubric_levels': body['rubric_levels']}),
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _levels = ['excellent', 'satisfactory', 'developing', 'insufficient'];

Map<String, dynamic> _criterion(String name, num weight) => {
      'name': name,
      'weight': weight,
      'levels': [
        for (final l in _levels) {'level': l, 'description': l}
      ],
    };

Finder _chip(String criterion, String level) => find.descendant(
      of: find.ancestor(
          of: find.textContaining('$criterion ('), matching: find.byType(Card)),
      matching: find.widgetWithText(ChoiceChip, level),
    );

bool _selected(WidgetTester tester, String criterion, String level) =>
    tester.widget<ChoiceChip>(_chip(criterion, level)).selected;

Future<_GradeServer> _open(
    WidgetTester tester, List<Map<String, dynamic>> submissions,
    {bool isMcq = false}) async {
  FlutterSecureStorage.setMockInitialValues({});
  final server = _GradeServer();
  DioClient.instance.httpClientAdapter = server;
  tester.view.physicalSize = const Size(1600, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      rubricProvider.overrideWith((ref, id) async => {
            'criteria': [_criterion('Method', 60), _criterion('Clarity', 40)]
          }),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: SpeedGraderScreen(
        submissions: submissions,
        initialIndex: 0,
        assignmentId: 1,
        isMcq: isMcq,
        maxMarks: 10,
        onSave: (_, __) {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return server;
}

Map<String, dynamic> _submission(int id, {Object? metadata}) => {
      'id': id,
      'student_id': id,
      'student_name': 'Student $id',
      'status': metadata == null ? 'pending' : 'graded',
      'submission_type': 'text',
      'content': 'Answer',
      if (metadata != null) 'score': 9.0,
      if (metadata != null) 'evaluation_metadata': metadata,
    };

void main() {
  testWidgets('AI grading is offered for written work but never for MCQs',
      (tester) async {
    await _open(tester, [_submission(1)]);
    expect(find.text('Auto-Grade with AI'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, [_submission(1)], isMcq: true);
    expect(find.text('Auto-Grade with AI'), findsNothing);
    expect(find.text('Save Grade & Comments'), findsOneWidget);
  });

  testWidgets('reopening a graded submission shows the saved rubric levels',
      (tester) async {
    await _open(tester, [
      _submission(1,
          metadata: jsonEncode({
            'rubric_levels': {'Method': 'excellent', 'Clarity': 'satisfactory'}
          })),
    ]);
    expect(_selected(tester, 'Method', 'EXCELLENT'), isTrue);
    expect(_selected(tester, 'Clarity', 'SATISFACTORY'), isTrue);
    expect(_selected(tester, 'Clarity', 'EXCELLENT'), isFalse);
  });

  testWidgets('a half-finished rubric asks first, then the levels are sent',
      (tester) async {
    final server = await _open(tester, [_submission(1)]);
    final save = find.text('Save Grade & Comments');

    await tester.tap(_chip('Method', 'EXCELLENT'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('You rated 1 of 2 criteria'), findsOneWidget);
    await tester.tap(find.text('Keep grading'));
    await tester.pumpAndSettle();
    expect(server.sent, isEmpty);

    await tester.tap(_chip('Clarity', 'DEVELOPING'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Rubric not finished'), findsNothing);
    expect(server.sent.single['rubric_levels'],
        {'Method': 'excellent', 'Clarity': 'developing'});
    expect(server.sent.single['score'], 8.0);
    expect(_selected(tester, 'Clarity', 'DEVELOPING'), isTrue);
  });
}
