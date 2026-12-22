import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:professor_os/core/network/dio_client.dart';
import 'package:professor_os/features/admin/providers/admin_providers.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/data/course_repository.dart';
import 'package:professor_os/features/courses/data/course_labels.dart';
import 'package:professor_os/features/courses/presentation/assignment_creation_wizard.dart';
import 'package:professor_os/features/courses/presentation/create_course_screen.dart';
import 'package:professor_os/features/courses/presentation/widgets/class_picker.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _Admin extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async =>
      {'id': 1, 'email': 'a@uni.edu', 'role': 'admin', 'full_name': 'Admin'};
}

/// Answers every request from [reply] and remembers what was written.
class _Server implements HttpClientAdapter {
  _Server(this.reply);
  final (int, Object) Function(RequestOptions) reply;
  final writes = <(String, Map<String, dynamic>)>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.method != 'GET') {
      writes.add((options.path, Map<String, dynamic>.from(options.data as Map)));
    }
    final (status, body) = reply(options);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }
}

const _open = {
  'id': 7, 'code': 'CS201', 'title': 'Data Structures', 'semester': 'Fall 2026',
  'section': 'Section C + D', 'sections': ['C', 'D'], 'is_archived': false,
  'professor_id': 3, 'professor_name': 'Dr. Rayyan', 'enrollment_count': 1,
};

Future<_Server> _openWizard(WidgetTester tester) async {
  FlutterSecureStorage.setMockInitialValues({});
  final server = _Server((o) => switch (o.path.split('/').last) {
        'master' => (200, [
            {'id': 1, 'code': 'CS201', 'title': 'Data Structures'},
            {'id': 2, 'code': 'CS-201', 'title': 'Old Structures'},
          ]),
        'departments' => (200, [
            {'code': 'BSCS', 'name': 'Computer Science'},
            {'code': 'BSSE', 'name': 'Software Engineering'},
          ]),
        _ => (201, {'id': 9}),
      });
  DioClient.instance.httpClientAdapter = server;
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/new', routes: [
    GoRoute(path: '/new', builder: (_, __) => const CreateCourseScreen()),
    GoRoute(path: '/courses', builder: (_, __) => const Text('course list')),
    GoRoute(path: '/courses/:id', builder: (_, s) => Text('course ${s.pathParameters['id']}')),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authProvider.overrideWith(_Admin.new),
      courseListProvider.overrideWith((ref) async => {'courses': [_open], 'total': 1}),
      professorsListProvider.overrideWith((ref) async => [
            {'id': 2, 'full_name': 'Dr. Waseem', 'email': 'w@uni.edu'},
            {'id': 3, 'full_name': 'Dr. Rayyan', 'email': 'r@uni.edu'},
          ]),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  await _choose(tester, 'Choose a course', 'Data Structures (CS201)');
  return server;
}

Future<void> _choose(WidgetTester tester, String label, String option, {int at = 0}) async {
  await tester.tap(find.widgetWithText(DropdownButtonFormField<int>, label).at(at));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(option).last);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String button) async {
  await tester.tap(find.text('Next: Assessment Weightage →'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ElevatedButton, button));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('combined class sends one course with both classes and a second teacher',
      (tester) async {
    final server = await _openWizard(tester);
    await tester.tap(find.text('Combined class'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 1 *'), 'BSCS-6A');
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 2 *'), 'Section BSSE-6A');
    await _choose(tester, 'Teacher *', 'Dr. Waseem');
    await _choose(tester, 'Second teacher (optional)', 'Dr. Rayyan');
    await _submit(tester, 'Create Course Offering');

    final (path, body) = server.writes.single;
    expect(path, endsWith('/courses'));
    expect(body['section'], 'Section BSCS-6A + BSSE-6A');
    expect((body['professor_id'], body['co_teacher_id']), (2, 3));
    expect(find.text('course 9'), findsOneWidget);
  });

  testWidgets('choosing a department names the class, and typing the name picks the department',
      (tester) async {
    final server = await _openWizard(tester);
    expect(find.textContaining('also used by Old Structures (CS-201)'), findsOneWidget);
    final department = find.byWidgetPredicate((w) => w is DropdownButtonFormField<String> &&
        w.decoration.labelText == 'Department');
    final section = find.widgetWithText(TextFormField, 'Section *');

    Future<void> pick(String name) async {
      await tester.tap(department);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    await tester.enterText(section, '');
    await pick('Software Engineering');
    expect(find.text('Add the class, e.g. BSSE-6A'), findsOneWidget);
    await tester.enterText(section, 'BSCS-6A');
    await tester.pumpAndSettle();
    expect(find.descendant(of: department, matching: find.text('Computer Science')), findsOneWidget);
    await pick('Software Engineering');
    await _choose(tester, 'Teacher *', 'Dr. Waseem');
    await _submit(tester, 'Create Course Offering');
    expect(server.writes.single.$2['section'], 'Section BSSE-6A');
  });

  test('labels name the department and the kind of quiz', () {
    expect(classLabel({'section': 'Section BSSE-6A', 'departments': ['Software Engineering']}),
        'Software Engineering  •  Section BSSE-6A');
    expect(classLabel({'section': 'Section A', 'departments': []}), 'Section A');
    expect([for (final c in ['extra', 'practice', 'normal', null]) countingLabel({'counting': c})],
        ['Extra quiz', 'Practice quiz', null, null]);
  });

  testWidgets('a full quiz share still allows an extra quiz', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = _Server((o) => (201, {'id': 5}));
    DioClient.instance.httpClientAdapter = server;
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: '/new', routes: [
      GoRoute(path: '/new', builder: (_, __) => const AssignmentCreationWizard(courseId: 1)),
      GoRoute(path: '/courses/:id', builder: (_, __) => const Text('course')),
      GoRoute(path: '/courses/:id/assignments/:aid', builder: (_, __) => const Text('quiz')),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authProvider.overrideWith(_Admin.new),
        courseDetailProvider(1).overrideWith((ref) async => {'quiz_weight': 15, 'assignment_weight': 15}),
        courseClosProvider(1).overrideWith((ref) async => [{'id': 1, 'code': 'CLO-1', 'description': 'x'}]),
        assignmentListProvider(1).overrideWith((ref) async => {
              'assignments': [{'id': 2, 'category': 'quiz', 'status': 'published', 'weightage': 15.0}],
              'total': 1,
            }),
        courseEnrollmentsProvider(1).overrideWith((ref) async => <dynamic>[]),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Assessment Title *'),
        'Surprise quiz');
    await tester.pumpAndSettle();
    final save = find.widgetWithText(OutlinedButton, 'Save Draft');
    expect(find.textContaining('All quiz marks are already used'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(save).onPressed, isNull);

    await tester.tap(find.text('Extra'));
    await tester.pumpAndSettle();
    expect(find.text('Weightage (Max 30) *'), findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final sent = server.writes.first.$2;
    expect((sent['counting'], sent['weightage'], sent['category']), ('extra', 0.0, 'quiz'));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('separate sections are sent together, each with its own teacher', (tester) async {
    final server = await _openWizard(tester);
    await tester.tap(find.text('Separate sections'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 2 *'), 'B');
    await _choose(tester, 'Teacher *', 'Dr. Waseem');
    await _choose(tester, 'Teacher *', 'Dr. Rayyan', at: 1);
    await _submit(tester, 'Create 2 Sections');

    final (path, body) = server.writes.single;
    expect(path, endsWith('/courses/bulk'));
    expect([for (final o in body['offerings']) (o['section'], o['professor_id'])],
        [('Section A', 2), ('Section B', 3)]);
    expect(find.text('course list'), findsOneWidget);
  });

  testWidgets('a class already taught by someone is named and blocks the form', (tester) async {
    final server = await _openWizard(tester);
    expect(find.text('Section C + D  •  Dr. Rayyan  •  1 student'), findsOneWidget);
    await _choose(tester, 'Teacher *', 'Dr. Waseem');

    await tester.enterText(find.widgetWithText(TextFormField, 'Section *'), 'd');
    await tester.pumpAndSettle();
    expect(find.text('Already taught by Dr. Rayyan'), findsOneWidget);
    await tester.tap(find.text('Next: Assessment Weightage →'));
    await tester.pumpAndSettle();
    expect(find.text('Create Course Offering'), findsOneWidget); // still only the page title
    expect(server.writes, isEmpty);

    await tester.tap(find.text('Combined class'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 1 *'), 'E');
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 2 *'), 'e');
    await tester.pumpAndSettle();
    expect(find.text('This class is listed twice'), findsNWidgets(2));
  });

  testWidgets('removing a class line keeps the others', (tester) async {
    await _openWizard(tester);
    await tester.tap(find.text('Combined class'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add another class'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Class 3 *'), 'BSAI-6A');
    await tester.tap(find.byTooltip('Remove class 2'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'BSAI-6A'), findsOneWidget);
    expect(find.byTooltip('Remove class 2'), findsNothing); // two is the minimum
    expect(tester.takeException(), isNull);
  });

  testWidgets('student joining a combined class picks their class', (tester) async {
    final dio = Dio(BaseOptions(baseUrl: 'http://test'));
    final server = _Server((o) => (o.data as Map)['section'] == null
        ? (409, {'detail': {'message': 'Choose', 'sections': ['BSCS-6A', 'BSSE-6A']}})
        : (201, {'id': 1}));
    dio.httpClientAdapter = server;
    bool? joined;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => joined = await joinCourseAskingClass(context, 'ABC123',
              repository: CourseRepository(dio: dio)),
          child: const Text('join'),
        ),
      ),
    ));
    await tester.tap(find.text('join'));
    await tester.pumpAndSettle();
    expect(find.text('Which class are you in?'), findsOneWidget);
    await tester.tap(find.text('BSSE-6A'));
    await tester.pumpAndSettle();
    expect(joined, isTrue);
    expect(server.writes.last.$2, {'join_code': 'ABC123', 'section': 'BSSE-6A'});
  });
}
