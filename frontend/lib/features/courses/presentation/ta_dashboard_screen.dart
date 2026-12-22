/// ProfessorOS – TA Dashboard Screen (Marginalia Design System).
/// Shows enrolled courses that the TA is assigned to grade, pending workload, and quick launch to SpeedGrader.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../shared/widgets/prof_shimmer.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../../shared/widgets/prof_empty_state.dart';
import '../providers/course_providers.dart';

class TADashboardScreen extends ConsumerStatefulWidget {
  const TADashboardScreen({super.key});

  @override
  ConsumerState<TADashboardScreen> createState() => _TADashboardScreenState();
}

class _TADashboardScreenState extends ConsumerState<TADashboardScreen> {
  String _queueFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;

    final taAsync = ref.watch(taDashboardProvider);

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        elevation: 0,
        title: const ProfBreadcrumbs(
          items: [
            BreadcrumbItem(label: 'Home', path: '/ta-dashboard'),
            BreadcrumbItem(label: 'Grading Queue'),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(
            height: 1,
            color: isDark ? AppColorsDark.rule : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      body: taAsync.when(
        loading: () => ListView(
          padding: const EdgeInsets.all(24),
          children: List.generate(
              3,
              (_) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: ProfShimmer.card(height: 120),
                  )),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline_rounded,
                    size: 48, color: AppColors.feedbackRed),
                const SizedBox(height: 12),
                Text('Failed to load workload',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary)),
                const SizedBox(height: 6),
                Text(ErrorParser.parse(err),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13, color: AppColors.feedbackRed)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => ref.invalidate(taDashboardProvider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try Again'),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          final tasks = (data['pending_assignments'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .toList();
          final stats = (data['stats'] as Map<String, dynamic>?) ?? const {};
          final totalPending = (stats['pending_submissions'] as num?)?.toInt() ?? 0;
          final totalCourses = (stats['total_courses'] as num?)?.toInt() ?? 0;
          final filteredTasks = _filterTasks(tasks);

          return ListView(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('GRADING DESK',
                            style: GoogleFonts.ibmPlexMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                                color: context.t.accentInk)),
                        const SizedBox(height: 10),
                        Text('The queue.',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.6,
                                color: context.t.ink)),
                        const SizedBox(height: 6),
                        Text('Open work across your assigned courses.',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 14, color: context.t.ink2)),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Refresh workload',
                    onPressed: () => ref.invalidate(taDashboardProvider),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final filter in const [
                    ('all', 'All'),
                    ('needs_review', 'Needs Review'),
                    ('prompt_injection', 'Prompt Injection'),
                    ('unreadable', 'Unreadable / Scanned'),
                    ('ungraded', 'Ungraded'),
                  ])
                    ChoiceChip(
                      label: Text(filter.$2),
                      selected: _queueFilter == filter.$1,
                      onSelected: (_) =>
                          setState(() => _queueFilter = filter.$1),
                    ),
                  OutlinedButton.icon(
                    onPressed: filteredTasks.isEmpty
                        ? null
                        : () {
                            final task = filteredTasks.first;
                            context.go(
                                '/courses/${task['course_id']}/assignments/${task['assignment_id']}');
                          },
                    icon: const Icon(Icons.skip_next_rounded),
                    label: const Text('Next Matching'),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$totalPending',
                          style: GoogleFonts.ibmPlexMono(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: context.t.accentInk)),
                      const SizedBox(width: 8),
                      Text('to review',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 13, color: context.t.ink2)),
                    ],
                  ),
                  Container(width: 1, height: 22, color: context.t.border),
                  Text('$totalCourses assigned course${totalCourses == 1 ? '' : 's'}',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.t.ink)),
                  Text('across ${tasks.length} assignment${tasks.length == 1 ? '' : 's'}',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13, color: context.t.ink2)),
                ],
              ),
              const SizedBox(height: 26),

              Text('Needs Grading',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary)),
              const SizedBox(height: 8),

              if (tasks.isEmpty)
                const ProfEmptyState(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'All caught up!',
                  subtitle: 'No pending submissions to grade right now.',
                  actionLabel: null,
                )
              else if (filteredTasks.isEmpty)
                const ProfEmptyState(
                  icon: Icons.filter_alt_off_rounded,
                  title: 'No matching queue items',
                  subtitle: 'Try another triage filter.',
                  actionLabel: null,
                )
              else
                ...filteredTasks.map((task) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _buildGradingTask(
                        context: context,
                        courseId: task['course_id'] as int,
                        assignmentId: task['assignment_id'] as int,
                        courseName:
                            '${task['course_code'] ?? ''} – ${task['course_title'] ?? 'Course'}',
                        assignmentName:
                            task['assignment_title']?.toString() ?? 'Assignment',
                        pendingCount:
                            (task['pending_count'] as num?)?.toInt() ?? 0,
                      ),
                    )),
            ],
          );
        },
      ),
    );
  }

  List<Map<String, dynamic>> _filterTasks(List<Map<String, dynamic>> tasks) {
    return tasks.where((task) {
      switch (_queueFilter) {
        case 'needs_review':
          return (task['review_count'] as int? ?? 0) > 0;
        case 'prompt_injection':
          return (task['prompt_count'] as int? ?? 0) > 0;
        case 'unreadable':
          return (task['unreadable_count'] as int? ?? 0) > 0;
        case 'ungraded':
          return (task['pending_count'] as num? ?? 0) > 0;
        default:
          return true;
      }
    }).toList();
  }

  Widget _buildGradingTask({
    required BuildContext context,
    required int courseId,
    required int assignmentId,
    required String courseName,
    required String assignmentName,
    required int pendingCount,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.go('/courses/$courseId/assignments/$assignmentId'),
          borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: context.t.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.t.border),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: context.t.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    pendingCount.toString(),
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: context.t.accentInk),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(assignmentName,
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: context.t.ink)),
                    const SizedBox(height: 4),
                    Text(courseName,
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 13, color: context.t.ink2)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('SpeedGrader →',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: context.t.accentInk)),
                  const SizedBox(height: 4),
                  Text('$pendingCount pending',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 11, color: context.t.accentInk)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

