/// ProfessorOS – Course providers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/course_repository.dart';

final courseRepositoryProvider = Provider((ref) => CourseRepository());

/// List of all courses for the current user.
final courseListProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final authState = ref.watch(authProvider);
  final user = authState.valueOrNull;
  if (user == null) {
    return {'courses': <dynamic>[], 'total': 0};
  }
  final repo = ref.read(courseRepositoryProvider);
  return await repo.listCourses();
});

/// Roles the user holds across their active courses ('student', 'ta', ...).
/// A student account can be a TA in one course, and a TA account a student in another.
final myCourseRolesProvider = Provider<Set<String>>((ref) {
  final courses =
      ref.watch(courseListProvider).valueOrNull?['courses'] as List<dynamic>? ??
          const <dynamic>[];
  return {
    for (final c in courses.whereType<Map>())
      if (c['is_archived'] != true && c['my_role'] is String)
        c['my_role'] as String,
  };
});

final studentDashboardProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  final authState = ref.watch(authProvider);
  final user = authState.valueOrNull;
  if (user == null) {
    return {
      'courses': <dynamic>[],
      'stats': <String, dynamic>{},
      'upcoming': <dynamic>[],
      'feedback': <dynamic>[],
    };
  }
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getStudentDashboard();
});

final taDashboardProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) {
    return {
      'courses': <dynamic>[],
      'pending_assignments': <dynamic>[],
      'stats': <String, dynamic>{},
    };
  }
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getTaDashboard();
});

final professorDashboardProvider =
    FutureProvider<Map<String, dynamic>?>((ref) async {
  final authState = ref.watch(authProvider);
  final user = authState.valueOrNull;
  if (user == null) return null;
  final role = (user['role'] as String? ?? '').toLowerCase();
  if (role != 'professor' && role != 'admin') return null;
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getProfessorDashboard();
});

/// Single course detail.
final courseDetailProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, courseId) async {
  final authState = ref.watch(authProvider);
  if (authState.valueOrNull == null) {
    return <String, dynamic>{};
  }
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getCourse(courseId);
});

/// Assignments for a course.
final assignmentListProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, courseId) async {
  final authState = ref.watch(authProvider);
  if (authState.valueOrNull == null) {
    return {'assignments': <dynamic>[], 'total': 0};
  }
  final repo = ref.read(courseRepositoryProvider);
  return await repo.listAssignments(courseId);
});

/// Enrolled students for a course.
final courseEnrollmentsProvider =
    FutureProvider.family<List<dynamic>, int>((ref, courseId) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) return <dynamic>[];
  final repo = ref.read(courseRepositoryProvider);
  return await repo.listEnrollments(courseId);
});

/// CLOs for a course.
final courseClosProvider =
    FutureProvider.family<List<dynamic>, int>((ref, courseId) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) return <dynamic>[];
  final repo = ref.read(courseRepositoryProvider);
  return await repo.listClos(courseId);
});

/// Uploaded lecture materials for a course (PDF/PPTX/DOCX for RAG).
final courseMaterialsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, int>(
        (ref, courseId) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) return <Map<String, dynamic>>[];
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getCourseMaterials(courseId);
});


/// Student grade summary (Midterm /20, Final /50, Internal /30, Total /100)
final studentCourseGradesProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, courseId) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) return <String, dynamic>{};
  final repo = ref.read(courseRepositoryProvider);
  return await repo.getMyCourseGrades(courseId);
});
