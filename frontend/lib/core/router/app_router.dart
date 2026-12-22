import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/reset_password_screen.dart';
import '../../features/auth/providers/auth_provider.dart';

import '../../features/courses/presentation/course_list_screen.dart';
import '../../features/courses/presentation/student_dashboard_screen.dart';
import '../../features/courses/presentation/create_course_screen.dart';
import '../../features/courses/presentation/course_detail_screen.dart';
import '../../features/courses/presentation/assignment_creation_wizard.dart';
import '../../features/courses/presentation/assignment_detail_screen.dart';
import '../../features/courses/presentation/exam_screen.dart';
import '../../features/courses/presentation/quiz_attempt_screen.dart';

import '../../features/analytics/presentation/analytics_dashboard_screen.dart';
import '../../features/courses/presentation/ta_dashboard_screen.dart';

import '../../features/profile/presentation/profile_screen.dart';
import '../../features/admin/presentation/admin_dashboard_screen.dart';

import '../../shared/journal_ui/journal_scaffold.dart';

String _homeRouteForRole(String? role) {
  switch ((role ?? '').toLowerCase()) {
    case 'admin':
      return '/admin';
    case 'ta':
      return '/ta-dashboard';
    case 'student':
      return '/dashboard';
    default:
      return '/courses';
  }
}

Widget _invalidRouteScreen(BuildContext context, String message) {
  return Scaffold(
    appBar: AppBar(title: const Text('Page Not Found')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.explore_off_rounded, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/'),
              child: const Text('Back to Home'),
            ),
          ],
        ),
      ),
    ),
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: _RouterNotifier(ref),
    errorBuilder: (context, state) =>
        _invalidRouteScreen(context, 'Route not found: ${state.uri.path}'),
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      if (authState.isLoading) return null;

      final isAuth = authState.valueOrNull != null;
      final isAuthRoute = state.uri.path.startsWith('/auth');
      final role = authState.valueOrNull?['role'] as String? ?? 'student';
      final roleHome = _homeRouteForRole(role);

      if (!isAuth && !isAuthRoute) return '/auth/login';

      if (state.uri.path == '/') {
        if (!isAuth) return '/auth/login';
        return roleHome;
      }

      if (isAuth &&
          isAuthRoute &&
          !state.uri.path.contains('verify-email') &&
          !state.uri.path.contains('reset-password')) {
        return roleHome;
      }

      // Role-based route guards
      if (isAuth) {
        final path = state.uri.path;
        if (path == '/dashboard' && role != 'student' && role != 'ta') {
          return roleHome;
        }
        if (path == '/courses/new' && role != 'admin') {
          return '/courses';
        }
        if (path.startsWith('/admin') && role != 'admin') {
          return '/courses';
        }
        // '/ta-dashboard' is open to everyone: being a TA is set per course, and the
        // server returns only the courses where this user is one.
        if (RegExp(r'^/courses/\d+/(edit|assignments/new)$').hasMatch(path) &&
            role != 'professor' &&
            role != 'admin') {
          return '/courses';
        }
        if (role == 'admin' && path.endsWith('/assignments/new')) {
          return '/courses';
        }
        if (RegExp(r'^/courses/\d+/analytics$').hasMatch(path) &&
            role == 'student') {
          return '/courses';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
      GoRoute(
          path: '/auth/login',
          builder: (context, state) => const LoginScreen()),
      GoRoute(
          path: '/auth/register',
          builder: (context, state) => const RegisterScreen()),
      GoRoute(
        path: '/auth/verify-email',
        builder: (context, state) => VerifyEmailScreen(
          token: state.uri.queryParameters['token'],
          email: state.uri.queryParameters['email'],
        ),
      ),
      GoRoute(
          path: '/auth/forgot-password',
          builder: (context, state) => const ForgotPasswordScreen()),
      GoRoute(
        path: '/auth/reset-password',
        builder: (context, state) => ResetPasswordScreen(
          token: state.uri.queryParameters['token'],
        ),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return JournalScaffold(
            currentPath: state.uri.path,
            workspace: child,
          );
        },
        routes: [
          GoRoute(
              path: '/dashboard',
              builder: (context, state) => const StudentDashboardScreen()),
          GoRoute(
              path: '/ta-dashboard',
              builder: (context, state) => const TADashboardScreen()),
          GoRoute(
            path: '/courses',
            builder: (context, state) => const CourseListScreen(),
            routes: [
              GoRoute(
                  path: 'new',
                  builder: (context, state) => const CreateCourseScreen()),
              GoRoute(
                path: ':id',
                builder: (context, state) {
                  final id = int.tryParse(state.pathParameters['id'] ?? '');
                  if (id == null) {
                    return _invalidRouteScreen(context, 'Invalid course ID.');
                  }
                  return CourseDetailScreen(
                    key: ValueKey('course_$id'),
                    courseId: id,
                  );
                },
                routes: [
                  GoRoute(
                      path: 'edit',
                      builder: (context, state) => CreateCourseScreen(
                          courseId: state.pathParameters['id']!)),
                  GoRoute(
                      path: 'analytics',
                      builder: (context, state) {
                        final id = int.tryParse(state.pathParameters['id'] ?? '');
                        if (id == null) {
                          return _invalidRouteScreen(context, 'Invalid course ID.');
                        }
                        return AnalyticsDashboardScreen(courseId: id);
                      }),
                  GoRoute(
                      path: 'assignments/new',
                      builder: (context, state) {
                        final id = int.tryParse(state.pathParameters['id'] ?? '');
                        if (id == null) {
                          return _invalidRouteScreen(context, 'Invalid course ID.');
                        }
                        return AssignmentCreationWizard(
                          key: ValueKey('assignment_new_$id'),
                          courseId: id,
                        );
                      }),
                  GoRoute(
                    path: 'assignments/:aid',
                    builder: (context, state) {
                      final cid = int.tryParse(state.pathParameters['id'] ?? '');
                      final aid = int.tryParse(state.pathParameters['aid'] ?? '');
                      if (cid == null || aid == null) {
                        return _invalidRouteScreen(
                            context, 'Invalid assignment route.');
                      }
                      return AssignmentDetailScreen(
                        key: ValueKey('assignment_${cid}_$aid'),
                        courseId: cid,
                        assignmentId: aid,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen()),
          GoRoute(
              path: '/admin',
              builder: (context, state) => const AdminDashboardScreen()),
        ],
      ),
      // ── Fullscreen Isolated Exam & Assessment Routes (outside ShellRoute) ─
      GoRoute(
        path: '/courses/:id/assignments/:aid/exam',
        builder: (context, state) {
          final cid = int.tryParse(state.pathParameters['id'] ?? '');
          final aid = int.tryParse(state.pathParameters['aid'] ?? '');
          if (cid == null || aid == null) {
            return _invalidRouteScreen(context, 'Invalid exam route.');
          }
          final extra = state.extra as Map<String, dynamic>?;
          return ExamScreen(
            key: ValueKey('exam_${cid}_$aid'),
            courseId: cid,
            assignmentId: aid,
            assignmentTitle: extra?['title'] ?? 'Exam',
            assignmentType: extra?['type'] ?? 'text',
            description: extra?['description'],
            maxMarks: (extra?['max_marks'] as num?)?.toDouble() ?? 100.0,
            timeLimitMinutes: extra?['time_limit_minutes'] as int?,
            randomizeQuestions: extra?['randomize_questions'] as bool? ?? false,
            showResultsAfter: extra?['show_results_after'] as bool? ?? true,
            fullscreenRequired: extra?['fullscreen_required'] as bool? ?? true,
            blockClipboard: extra?['block_copy_paste'] as bool? ?? true,
            unsupportedBrowserPolicy:
                extra?['unsupported_browser_policy']?.toString() ??
                    'warn_allow',
          );
        },
      ),
      GoRoute(
        path: '/courses/:id/quizzes/:qid/attempt',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return QuizAttemptScreen(
            key: ValueKey(
                'quiz_${state.pathParameters['id']}_${state.pathParameters['qid']}'),
            quizId: state.pathParameters['qid']!,
            quizTitle: extra?['title'] ?? 'AI Assessment Quiz',
            proctorSessionId: extra?['proctor_session_id'],
          );
        },
      ),
    ],
  );
});

class _RouterNotifier extends ChangeNotifier {
  _RouterNotifier(Ref ref) {
    ref.listen(authProvider, (_, __) => notifyListeners());
  }
}
