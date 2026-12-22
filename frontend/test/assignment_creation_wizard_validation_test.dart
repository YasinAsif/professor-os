import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/network/dio_client.dart';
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

/// Records what the wizard sends when an assessment is saved.
class _RecordingServer implements HttpClientAdapter {
  Map<String, dynamic>? created;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method == 'POST' && options.path.endsWith('/assignments')) {
      created = Map<String, dynamic>.from(options.data as Map);
    }
    return ResponseBody.fromString('{"id": 1}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

Finder _field(bool Function(InputDecoration) test) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration != null && test(w.decoration!));

void main() {
  testWidgets(
    'an MCQ cannot be published until the professor picks the correct option',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      final server = _RecordingServer();
      DioClient.instance.httpClientAdapter = server;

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
          child: const MaterialApp(home: AssignmentCreationWizard(courseId: 1)),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> fill(Finder field, String text) async {
        await tester.ensureVisible(field);
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
      }

      await fill(_field((d) => d.labelText == 'Assessment Title *'), 'Quiz 1');
      await fill(
          _field((d) => d.labelText == 'Question Statement *'), 'Pick C.');
      // Option B is left blank on purpose.
      for (final o in ['A', 'C', 'D']) {
        await fill(_field((d) => d.hintText == 'Option $o *'), 'text $o');
      }
      final clo = find.textContaining('CLO-1');
      if (clo.evaluate().isNotEmpty) {
        await tester.ensureVisible(clo.first);
        await tester.tap(clo.first);
        await tester.pumpAndSettle();
      }

      final publish = find.widgetWithText(ElevatedButton, 'Publish Assessment');
      final radios = find.byType(Radio<int>);
      expect(radios, findsNWidgets(4));
      expect(tester.widget<ElevatedButton>(publish).onPressed, isNull);

      await tester.ensureVisible(radios.at(2));
      await tester.tap(radios.at(2));
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(publish).onPressed, isNotNull);

      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      final paper =
          jsonDecode(server.created!['description'] as String) as Map;
      final q = (paper['questions'] as List).single as Map;
      expect(q['options'], ['text A', 'text C', 'text D']);
      expect(q['correct'], 1);
    },
  );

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
