import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/theme/theme_provider.dart';
import 'package:professor_os/features/auth/providers/auth_provider.dart';
import 'package:professor_os/shared/journal_ui/journal_scaffold.dart';

class _ProfessorAuthNotifier extends AuthNotifier {
  @override
  Future<Map<String, dynamic>?> build() async => {'role': 'professor'};
}

void main() {
  group('ProfessorOS navigation rail Tests', () {
    testWidgets('desktop starts compact and can expand and collapse the rail', (
      WidgetTester tester,
    ) async {
      // Set desktop window size
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      late WidgetRef capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith(_ProfessorAuthNotifier.new)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, child) {
                capturedRef = ref;
                return const JournalScaffold(
                  currentPath: '/courses',
                  workspace: Center(child: Text('Workspace Area')),
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // ProfessorOS starts with the compact icon rail.
      expect(capturedRef.read(sidebarCollapsedProvider), isTrue);
      expect(find.byTooltip('Expand Sidebar (Ctrl+B)'), findsOneWidget);

      await tester.tap(find.byTooltip('Expand Sidebar (Ctrl+B)'));
      await tester.pumpAndSettle();

      expect(capturedRef.read(sidebarCollapsedProvider), isFalse);
      expect(find.byTooltip('Collapse Sidebar (Ctrl+B)'), findsOneWidget);

      await tester.tap(find.byTooltip('Collapse Sidebar (Ctrl+B)'));
      await tester.pumpAndSettle();

      expect(capturedRef.read(sidebarCollapsedProvider), isTrue);
      expect(find.byTooltip('Expand Sidebar (Ctrl+B)'), findsOneWidget);
    });
  });
}
