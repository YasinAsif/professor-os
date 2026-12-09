import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/features/courses/presentation/course_list_screen.dart';
import 'package:professor_os/features/courses/providers/course_providers.dart';

class _AdminAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {'role': 'admin'};
}

void main() {
  testWidgets(
      'CourseListScreen groups by semester and opens Section Picker for multi-section offerings',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final courses = [
      {
        'id': 1,
        'master_course_id': 10,
        'title': 'Programming Fundamentals',
        'code': 'CS101',
        'section': 'Section A',
        'semester': 'Fall 2026',
        'professor_name': 'Dr. Turing',
        'enrollment_count': 30,
        'is_archived': false,
      },
      {
        'id': 2,
        'master_course_id': 10,
        'title': 'Programming Fundamentals',
        'code': 'CS101',
        'section': 'Section B',
        'semester': 'Fall 2026',
        'professor_name': 'Dr. Lovelace',
        'enrollment_count': 28,
        'is_archived': false,
      },
      {
        'id': 3,
        'master_course_id': 10,
        'title': 'Programming Fundamentals',
        'code': 'CS101',
        'section': 'Section C',
        'semester': 'Fall 2026',
        'professor_name': 'Dr. Hopper',
        'enrollment_count': 25,
        'is_archived': false,
      },
      {
        'id': 4,
        'master_course_id': 10,
        'title': 'Programming Fundamentals',
        'code': 'CS101',
        'section': 'Section A',
        'semester': 'Spring 2027',
        'professor_name': 'Dr. Turing',
        'enrollment_count': 20,
        'is_archived': false,
      },
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_AdminAuthNotifier.new),
          courseListProvider.overrideWith((ref) async => {'courses': courses}),
        ],
        child: const MaterialApp(home: CourseListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Separate cards for Fall 2026 (3 sections) and Spring 2027 (1 section)
    expect(find.text('Programming Fundamentals'), findsNWidgets(2));
    expect(find.text('3 Sections Active'), findsOneWidget);
    expect(find.text('+1 more'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping +1 more opens the Section Picker sheet listing all 3 Fall 2026 sections
    await tester.tap(find.text('+1 more'));
    await tester.pumpAndSettle();
    expect(find.text('Select a section (Fall 2026)'), findsOneWidget);
    expect(find.text('Section C • Dr. Hopper'), findsOneWidget);
  });

  testWidgets('AdminSemestersTab shows live course counts without static mockup banner',
      (tester) async {
    final courses = [
      {
        'id': 1,
        'title': 'CS101',
        'code': 'CS101',
        'semester': 'Fall 2026',
        'enrollment_count': 42,
        'is_archived': false,
      },
      {
        'id': 2,
        'title': 'CS102',
        'code': 'CS102',
        'semester': 'Fall 2026',
        'enrollment_count': 18,
        'is_archived': true,
      },
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_AdminAuthNotifier.new),
          courseListProvider.overrideWith((ref) async => {'courses': courses}),
        ],
        child: const MaterialApp(home: Scaffold(body: AdminSemestersTab())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Static configuration mockup'), findsNothing);
    expect(find.text('Fall 2026'), findsOneWidget);
    expect(
      find.text('1 active sections • 1 archived • 60 enrolled students'),
      findsOneWidget,
    );
  });
}
