/// ProfessorOS – Analytics provider.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/analytics_repository.dart';

final analyticsRepositoryProvider = Provider((ref) => AnalyticsRepository());

final analyticsDashboardProvider =
    FutureProvider.family<Map<String, dynamic>, int>((ref, courseId) async {
  final uid = ref.watch(authProvider.select((s) => s.valueOrNull?['id']));
  if (uid == null) return <String, dynamic>{};
  final repo = ref.read(analyticsRepositoryProvider);
  return await repo.getDashboard(courseId);
});
