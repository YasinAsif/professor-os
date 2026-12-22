import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../shared/journal_ui/journal_components.dart';
import '../../../shared/widgets/prof_badge.dart';
import '../../../shared/widgets/prof_card.dart';
import '../../../shared/widgets/prof_shimmer.dart';
import '../../../shared/widgets/prof_empty_state.dart';
import '../../../shared/widgets/hec_weightage_widget.dart';
import '../../../shared/widgets/prof_confirm_sheet.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/utils/error_parser.dart';
import '../data/course_repository.dart';
import '../data/course_labels.dart';
import '../providers/course_providers.dart';
import '../../../core/utils/authenticated_download.dart';
import 'widgets/class_picker.dart';
import '../../../core/network/api_constants.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// Settings, archive and delete belong to the main teacher and admins, not a co-teacher.
bool _ownsCourse(Map<String, dynamic>? user, Map<String, dynamic>? course) =>
    user?['role'] == 'admin' ||
    (user != null && course != null && course['professor_id'] == user['id']);

class CourseDetailScreen extends ConsumerStatefulWidget {
  final int courseId;
  const CourseDetailScreen({super.key, required this.courseId});

  @override
  ConsumerState<CourseDetailScreen> createState() => _CourseDetailScreenState();
}

class _CourseDetailScreenState extends ConsumerState<CourseDetailScreen>
    with TickerProviderStateMixin {
  late TabController _tabCtrl;
  late ProviderSubscription<AsyncValue<Map<String, dynamic>?>>
      _authSubscription;
  bool _isProf = false;

  @override
  void initState() {
    super.initState();
    _isProf = _hasProfessorAccess(ref.read(authProvider).valueOrNull);
    _tabCtrl = _createTabController();
    _authSubscription = ref.listenManual(authProvider, (_, next) {
      final isProf = _hasProfessorAccess(next.valueOrNull);
      if (isProf != _isProf && mounted) {
        setState(() {
          _isProf = isProf;
          _tabCtrl.dispose();
          _tabCtrl = _createTabController();
        });
      }
    });
  }

  bool _hasProfessorAccess(Map<String, dynamic>? user) =>
      user?['role'] == 'professor' || user?['role'] == 'admin';

  TabController _createTabController() {
    final controller = TabController(length: _isProf ? 4 : 2, vsync: this);
    controller.addListener(() {
      if (!controller.indexIsChanging && mounted) setState(() {});
    });
    return controller;
  }

  @override
  void dispose() {
    _authSubscription.close();
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportCourseGradebookCsv() async {
    try {
      final ok = await downloadAuthenticatedFile(
        ApiConstants.courseGradebookCsv(widget.courseId),
        fallbackFilename: 'course_${widget.courseId}_gradebook.csv',
      );
      if (!ok && mounted) {
        JournalToastManager.show(
          context,
          'Could not trigger CSV export',
          status: ToastStatus.critical,
        );
      }
    } catch (e) {
      if (mounted) {
        JournalToastManager.show(
          context,
          'CSV export error: ${ErrorParser.parse(e)}',
          status: ToastStatus.critical,
        );
      }
    }
  }

  Future<void> _leaveCourse() async {
    final uid = ref.read(authProvider).valueOrNull?['id'] as int?;
    if (uid == null) return;
    final confirmed = await ProfConfirmSheet.show(
      context,
      title: 'Leave Course?',
      body:
          'You will be removed from this course roster. You can rejoin with the course join code before graded exams are recorded.',
      confirmLabel: 'Leave Course',
      isDangerous: true,
    );
    if (confirmed != true) return;
    try {
      await CourseRepository().removeEnrollment(widget.courseId, uid);
      ref.invalidate(courseListProvider);
      ref.invalidate(studentDashboardProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('You have left the course.'),
          backgroundColor: AppColors.successGreen,
        ));
        context.go('/dashboard');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    }
  }

  Future<void> _showCourseChat([String? courseTitle]) async {
    final isMobile = MediaQuery.sizeOf(context).width < 640;
    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (bottomSheetContext) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(bottomSheetContext).viewInsets.bottom,
          ),
          child: CourseAiChatDialog(
            courseId: widget.courseId,
            courseTitle: courseTitle ?? 'Course',
            isBottomSheet: true,
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => CourseAiChatDialog(
          courseId: widget.courseId,
          courseTitle: courseTitle ?? 'Course',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isNarrow = width < 1100;
    final isMobile = width < 600;
    final isProf = _isProf;
    final currentUser = ref.watch(authProvider).valueOrNull;
    final role = currentUser?['role'] as String?;
    final canCreateAssessment = role == 'professor';
    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;
    final inkSecondary = context.t.ink2;

    final courseAsync = ref.watch(courseDetailProvider(widget.courseId));
    final courseInfo = courseAsync.valueOrNull;
    // The server sends my_role only for a course that exists and is loaded.
    final canEditCourse = _ownsCourse(currentUser, courseInfo);
    final canLeave = courseInfo?['my_role'] == 'student' &&
        courseInfo?['is_archived'] != true;

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: surfaceColor,
        title: courseAsync.when(
          data: (c) => ProfBreadcrumbs(
            items: [
              const BreadcrumbItem(label: 'Courses', path: '/courses'),
              BreadcrumbItem(label: '${c['code']} • ${c['title']}'),
            ],
          ),
          loading: () => const ProfShimmer(width: 140, height: 20),
          error: (_, __) => const Text('Course Details'),
        ),
        actions: isNarrow
            ? (isProf
                ? [
                    PopupMenuButton<String>(
                      tooltip: 'Course actions',
                      onSelected: (action) {
                        final title =
                            courseAsync.valueOrNull?['title'] as String?;
                        switch (action) {
                          case 'ai':
                            _showCourseChat(title);
                          case 'gradebook':
                            _exportCourseGradebookCsv();
                          case 'analytics':
                            context.go('/courses/${widget.courseId}/analytics');
                          case 'settings':
                            context.go('/courses/${widget.courseId}/edit');
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                            value: 'ai', child: Text('Ask Course AI')),
                        const PopupMenuItem(
                            value: 'gradebook', child: Text('Gradebook CSV')),
                        const PopupMenuItem(
                            value: 'analytics',
                            child: Text('Cohort Analytics')),
                        if (canEditCourse) const PopupMenuItem(
                            value: 'settings', child: Text('Course Settings')),
                      ],
                    ),
                  ]
                : [
                    if (canLeave)
                      IconButton(
                        tooltip: 'Leave Course',
                        icon: Icon(Icons.logout_rounded,
                            color: context.t.critInk),
                        onPressed: _leaveCourse,
                      ),
                    IconButton(
                      tooltip: 'Ask Course AI',
                      icon: Icon(Icons.auto_awesome, color: context.t.accentInk),
                      onPressed: () => _showCourseChat(
                          courseAsync.valueOrNull?['title'] as String?),
                    ),
                  ])
            : [
                if (canLeave)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                      icon: Icon(Icons.logout_rounded,
                          size: 16, color: context.t.critInk),
                      label: Text('Leave Course',
                          style: TextStyle(color: context.t.critInk)),
                      onPressed: _leaveCourse,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: context.t.critInk),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.psychology, size: 16),
                    label: const Text('Ask Course AI'),
                    onPressed: () => _showCourseChat(
                        courseAsync.valueOrNull?['title'] as String?),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: context.t.surface2,
                      foregroundColor: context.t.ink,
                      side: BorderSide(color: context.t.border2),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                    ),
                  ),
                ),
                if (isProf) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.file_download_outlined, size: 16),
                      label: const Text('Gradebook CSV'),
                      onPressed: _exportCourseGradebookCsv,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: context.t.surface2,
                        foregroundColor: context.t.ink,
                        side: BorderSide(color: context.t.border2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.insights_rounded, size: 16),
                      label: const Text('Cohort Analytics'),
                      onPressed: () =>
                          context.go('/courses/${widget.courseId}/analytics'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: context.t.surface2,
                        foregroundColor: context.t.ink,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        side: BorderSide(color: context.t.border2),
                      ),
                    ),
                  ),
                  if (canEditCourse) Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: IconButton(
                      icon: Icon(Icons.settings_outlined,
                          color: context.t.ink),
                      tooltip: 'Course Settings',
                      onPressed: () =>
                          context.go('/courses/${widget.courseId}/edit'),
                    ),
                  ),
                ],
              ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: context.t.accentInk,
          unselectedLabelColor: inkSecondary,
          indicatorSize: TabBarIndicatorSize.label,
          indicator: UnderlineTabIndicator(
            borderSide: BorderSide(color: context.t.accent, width: 2.5),
          ),
          labelStyle:
              GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600, fontSize: 13.5),
          unselectedLabelStyle:
              GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w500, fontSize: 13.5),
          tabs: isProf
              ? const [
                  Tab(text: 'Assessments'),
                  Tab(text: 'Materials'),
                  Tab(text: 'Students Roster'),
                  Tab(text: 'Course Settings'),
                ]
              : const [
                  Tab(text: 'Assessments'),
                  Tab(text: 'Materials'),
                ],
        ),
      ),
      body: courseAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
            child: Text(ErrorParser.parse(e),
                style: const TextStyle(color: AppColors.dangerRose))),
        data: (course) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Container(
                  margin: EdgeInsets.fromLTRB(
                      isMobile ? 16 : 24, isMobile ? 12 : 20, isMobile ? 16 : 24, 0),
                  padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 18 : 26,
                      vertical: isMobile ? 16 : 22),
                  decoration: BoxDecoration(
                    color: context.t.invertBg,
                    borderRadius:
                        BorderRadius.circular(isMobile ? 16 : 22),
                  ),
                  child: Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('COURSE ROOM  /  ${course['code'] ?? ''}',
                              style: GoogleFonts.ibmPlexMono(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: .8,
                                  color: context.t.accent)),
                          SizedBox(height: isMobile ? 6 : 9),
                          Text(course['title'] as String? ?? 'Course',
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: isMobile ? 20 : 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: isMobile ? -0.5 : -1,
                                  color: context.t.invertInk)),
                          const SizedBox(height: 5),
                          Text(
                              [
                                classLabel(course),
                                course['semester'],
                                [
                                  course['professor_name'],
                                  course['co_teacher_name'],
                                ].whereType<String>().join(' and '),
                              ]
                                  .whereType<String>()
                                  .where((s) => s.isNotEmpty)
                                  .join('  •  '),
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: isMobile ? 12.5 : 13,
                                  color: context.t.invertInk.withOpacity(.68))),
                        ])),
                    if (!isNarrow)
                      Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                              color: context.t.accent.withOpacity(.14),
                              borderRadius: BorderRadius.circular(14)),
                          child: Icon(Icons.auto_stories_rounded,
                              color: context.t.accent, size: 21)),
                  ]),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: isProf
                    ? [
                        _AssignmentsTab(courseId: widget.courseId, isProf: true),
                        _MaterialsTab(courseId: widget.courseId, isProf: true),
                        _StudentsTab(courseId: widget.courseId, isProf: true),
                        _SettingsTab(course: course),
                      ]
                    : [
                        _AssignmentsTab(courseId: widget.courseId, isProf: false),
                        _MaterialsTab(courseId: widget.courseId, isProf: false),
                      ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: (canCreateAssessment && _tabCtrl.index == 0)
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.go('/courses/${widget.courseId}/assignments/new'),
              backgroundColor: const Color(0xFF2648C8),
              elevation: 0,
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: Text('New Assessment',
                  style: GoogleFonts.ibmPlexSans(
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            )
          : null,
    );
  }
}

class _AssignmentsTab extends ConsumerStatefulWidget {
  final int courseId;
  final bool isProf;
  const _AssignmentsTab({required this.courseId, required this.isProf});

  @override
  ConsumerState<_AssignmentsTab> createState() => _AssignmentsTabState();
}

class _AssignmentsTabState extends ConsumerState<_AssignmentsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  IconData _getAssignmentIcon(String type) {
    switch (type.toLowerCase()) {
      case 'qna':
        return Icons.quiz_rounded;
      case 'file':
        return Icons.cloud_upload_rounded;
      case 'mcq':
        return Icons.check_circle_outline_rounded;
      case 'programming':
        return Icons.terminal_rounded;
      case 'hybrid':
        return Icons.hub_rounded;
      default:
        return Icons.article_rounded;
    }
  }

  Future<void> _showAssignTADialog(
      BuildContext context, int assignmentId, String title) async {
    try {
      final repo = CourseRepository();
      final roster = await repo.listEnrollments(widget.courseId);
      final tas = roster
          .where((e) => (e['role'] ?? '').toString().toLowerCase() == 'ta')
          .toList();
      final assigned =
          (await repo.listAssignmentTAs(widget.courseId, assignmentId))
              .map((e) => e['user_id'] as int)
              .toSet();
      if (!context.mounted) return;
      final selected = Set<int>.from(assigned);
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text('Assign TAs · $title'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: SizedBox(
                width: (MediaQuery.sizeOf(ctx).width - 48).clamp(240.0, 420.0),
                child: tas.isEmpty
                    ? const Text(
                        'Enroll at least one user as a TA in this course first.')
                    : ListView(
                        shrinkWrap: true,
                      children: tas.map((ta) {
                        final id = ta['user_id'] as int;
                        return CheckboxListTile(
                          value: selected.contains(id),
                          title: Text(ta['user_name'] ?? 'User #$id'),
                          subtitle: Text(ta['user_email'] ?? ''),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(id);
                            } else {
                              selected.remove(id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              if (tas.isNotEmpty)
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Save')),
            ],
          ),
        ),
      );
      if (save != true) return;
      final current = assigned;
      for (final id in selected.difference(current)) {
        await repo.assignTA(widget.courseId, assignmentId, id);
      }
      for (final id in current.difference(selected)) {
        await repo.removeTA(widget.courseId, assignmentId, id);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Assignment delegation updated.'),
          backgroundColor: AppColors.successGreen,
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final courseId = widget.courseId;
    final isProf = widget.isProf;
    final currentUser = ref.watch(authProvider).valueOrNull;
    final role = (currentUser?['role'] as String?) ?? 'student';
    final isTeacher = role == 'professor';
    final myRole =
        ref.watch(courseDetailProvider(courseId)).valueOrNull?['my_role'] ?? role;
    final isStudent = !isProf && myRole == 'student';
    final assignmentsAsync = ref.watch(assignmentListProvider(courseId));
    return assignmentsAsync.when(
      loading: () => ListView.separated(
        padding: const EdgeInsets.all(24),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, __) => ProfShimmer.card(height: 100),
      ),
      error: (e, _) => Center(child: Text(ErrorParser.parse(e))),
      data: (data) {
        final assignments = data['assignments'] as List<dynamic>;
        if (assignments.isEmpty) {
          if (isStudent) {
            return ListView(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
              children: [
                _StudentGradeSummaryCard(courseId: courseId),
                ProfEmptyState(
                  icon: Icons.assignment_outlined,
                  title: 'No assessments created yet.',
                  subtitle: 'Check back when your professor posts an assessment.',
                ),
              ],
            );
          }
          return ProfEmptyState(
            icon: Icons.assignment_outlined,
            title: 'No assessments created yet.',
            subtitle: isTeacher
                ? 'Create an assessment with HEC rubric to start collecting submissions.'
                : role == 'admin'
                    ? 'The teacher of this course creates its assessments.'
                    : 'No assessments have been published for this course yet.',
            actionLabel: isTeacher ? 'Create First Assessment' : null,
            onAction: isTeacher
                ? () => context.go('/courses/$courseId/assignments/new')
                : null,
          );
        }
        final isMobile = MediaQuery.sizeOf(context).width < 680;
        int pendingAppealsCountFor(Map<String, dynamic> a) =>
            (a['pending_appeals_count'] as int?) ?? 0;

        Widget buildStatusAndActions(
          Map<String, dynamic> a,
          String status,
          Color statusColor,
        ) {
          final disputes = pendingAppealsCountFor(a);
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ProfBadge(label: status.toUpperCase(), color: statusColor),
              if (isProf && disputes > 0)
                ProfBadge(
                  label: '$disputes Dispute${disputes > 1 ? 's' : ''}',
                  color: context.t.warnInk,
                ),
              if (isProf) ...[
                IconButton(
                  icon: Icon(Icons.group_add_rounded,
                      color: context.t.accentInk, size: 20),
                  tooltip: 'Assign Teaching Assistant',
                  onPressed: () => _showAssignTADialog(
                      context, a['id'] as int, a['title'] as String),
                ),
                if (status == 'draft')
                  _PublishButton(
                    courseId: courseId,
                    assignmentId: a['id'] as int,
                    onPublished: () {
                      ref.invalidate(assignmentListProvider(courseId));
                      ref.invalidate(courseDetailProvider(courseId));
                      ref.invalidate(courseListProvider);
                    },
                  ),
                IconButton(
                  icon: Icon(Icons.delete_outline_rounded,
                      color: context.t.critInk, size: 20),
                  tooltip: 'Delete Assessment',
                  onPressed: () async {
                    final confirm = await ProfConfirmSheet.show(
                      context,
                      title: 'Delete Assessment',
                      body:
                          'Are you sure you want to permanently delete "${a['title']}" and its submissions?',
                    );
                    if (confirm == true) {
                      try {
                        await CourseRepository()
                            .deleteAssignment(courseId, a['id'] as int);
                        ref.invalidate(assignmentListProvider(courseId));
                        ref.invalidate(courseDetailProvider(courseId));
                        ref.invalidate(courseListProvider);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: const Text('Assessment deleted.'),
                              backgroundColor: context.t.passInk,
                            ),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(ErrorParser.parse(e)),
                              backgroundColor: context.t.critInk,
                            ),
                          );
                        }
                      }
                    }
                  },
                ),
              ],
            ],
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                  isMobile ? 16 : 32, 20, isMobile ? 16 : 32, 96),
              itemCount: assignments.length + (isStudent ? 1 : 0),
              itemBuilder: (context, index) {
                if (isStudent && index == 0) {
                  return _StudentGradeSummaryCard(courseId: courseId);
                }
                final aIndex = isStudent ? index - 1 : index;
                final a = assignments[aIndex] as Map<String, dynamic>;
                final status =
                    (a['status'] as String? ?? 'draft').toLowerCase();
                final statusColor = status == 'published'
                    ? context.t.passInk
                    : (status == 'closed'
                        ? context.t.ink2
                        : context.t.warnInk);

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => context
                        .go('/courses/$courseId/assignments/${a['id']}'),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          vertical: isMobile ? 14 : 20,
                          horizontal: isMobile ? 12 : 16),
                      decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(
                                color: context.t.border, width: 1)),
                      ),
                      child: isMobile
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                        _getAssignmentIcon(
                                            a['type'] ?? 'text'),
                                        color: context.t.ink2,
                                        size: 22),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(a['title'],
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.ibmPlexSans(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: context.t.ink)),
                                          const SizedBox(height: 3),
                                          Text(
                                              ['${a['max_marks']} pts', a['type'].toString().toUpperCase(), countingLabel(a)].whereType<String>().join(' • '),
                                              style: GoogleFonts.ibmPlexMono(
                                                  fontSize: 12,
                                                  color: context.t.ink2)),
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded,
                                        color: context.t.ink2),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                buildStatusAndActions(a, status, statusColor),
                              ],
                            )
                          : Row(
                              children: [
                                Icon(_getAssignmentIcon(a['type'] ?? 'text'),
                                    color: context.t.ink2, size: 24),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(a['title'],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.ibmPlexSans(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              color: context.t.ink)),
                                      const SizedBox(height: 4),
                                      Text(
                                          ['${a['max_marks']} pts', a['type'].toString().toUpperCase(), countingLabel(a)].whereType<String>().join(' • '),
                                          style: GoogleFonts.ibmPlexMono(
                                              fontSize: 13,
                                              color: context.t.ink2)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                buildStatusAndActions(a, status, statusColor),
                                const SizedBox(width: 8),
                                Icon(Icons.chevron_right_rounded,
                                    color: context.t.ink2),
                              ],
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _PublishButton extends ConsumerStatefulWidget {
  final int courseId;
  final int assignmentId;
  final VoidCallback onPublished;
  const _PublishButton(
      {required this.courseId,
      required this.assignmentId,
      required this.onPublished});

  @override
  ConsumerState<_PublishButton> createState() => _PublishButtonState();
}

class _PublishButtonState extends ConsumerState<_PublishButton> {
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: ElevatedButton(
        onPressed: _loading
            ? null
            : () async {
                setState(() => _loading = true);
                try {
                  await CourseRepository()
                      .publishAssignment(widget.courseId, widget.assignmentId);
                  widget.onPublished();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Assessment published!'),
                      backgroundColor: AppColors.successGreen,
                    ));
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Failed: ${ErrorParser.parse(e)}'),
                      backgroundColor: AppColors.dangerRose,
                    ));
                  }
                } finally {
                  if (mounted) setState(() => _loading = false);
                }
              },
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.verified,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle:
              GoogleFonts.ibmPlexSans(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        child: _loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2))
            : const Text('Publish'),
      ),
    );
  }
}


class _StudentGradeSummaryCard extends ConsumerWidget {
  final int courseId;
  const _StudentGradeSummaryCard({required this.courseId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gradeAsync = ref.watch(studentCourseGradesProvider(courseId));

    return gradeAsync.when(
      loading: () => ProfShimmer.card(height: 100),
      error: (_, __) => const SizedBox.shrink(),
      data: (grades) {
        final mid = (grades['midterm_score'] as num?)?.toDouble() ?? 0.0;
        final fin = (grades['final_score'] as num?)?.toDouble() ?? 0.0;
        final intScore = (grades['internal_score'] as num?)?.toDouble() ?? 0.0;
        final total = (grades['total_score'] as num?)?.toDouble() ?? 0.0;
        final letter = grades['letter_grade'] as String? ?? 'N/A';
        final point = (grades['grade_point'] as num?)?.toDouble();
        final soFar = (grades['current_percentage'] as num?)?.toDouble();
        final decided = (grades['graded_weight'] as num?)?.toDouble() ?? 0.0;
        final isPassing = grades['is_passing'] as bool? ?? false;

        return Container(
          margin: const EdgeInsets.only(bottom: 24),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.marginRule),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2648C8).withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.school_rounded, color: Color(0xFF2648C8), size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'My Grade Performance Summary',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'HEC 4-Component OBE Evaluation Breakdown',
                        style: GoogleFonts.ibmPlexSans(fontSize: 12, color: AppColors.textMuted),
                      ),
                    ],
                  )),
                  const SizedBox(width: 8),
                  if (soFar != null) Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isPassing
                          ? const Color(0xFF2648C8).withOpacity(0.1)
                          : AppColors.dangerRose.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      point == null
                          ? 'Grade: $letter'
                          : 'Grade: $letter (${point.toStringAsFixed(2)})',
                      style: GoogleFonts.ibmPlexMono(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isPassing ? const Color(0xFF2648C8) : AppColors.dangerRose,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _gradeStatCard(
                    'Grade So Far',
                    soFar == null ? 'Not graded yet' : '${soFar.toStringAsFixed(1)}%',
                    soFar == null
                        ? 'Appears after your first mark'
                        : '${total.toStringAsFixed(1)} of ${decided.toStringAsFixed(decided % 1 == 0 ? 0 : 1)} marks decided',
                    soFar == null
                        ? AppColors.textMuted
                        : isPassing
                            ? const Color(0xFF2648C8)
                            : AppColors.dangerRose,
                  ),
                  _gradeStatCard('Midterm', grades['midterm_graded'] == true ? '${mid.toStringAsFixed(1)} / 20' : 'Not graded', 'Max 20 marks', const Color(0xFF2648C8)),
                  _gradeStatCard('Final Exam', grades['final_graded'] == true ? '${fin.toStringAsFixed(1)} / 50' : 'Not graded', 'Max 50 marks', const Color(0xFF2648C8)),
                  _gradeStatCard('Internal', '${intScore.toStringAsFixed(1)} / 30', 'Quiz, Assign, Proj', const Color(0xFFF59E0B)),
                  _gradeStatCard('Marks Collected', '${total.toStringAsFixed(1)} / 100', decided >= 100 ? 'All marks decided' : '${(100 - decided).toStringAsFixed(decided % 1 == 0 ? 0 : 1)} marks not decided', const Color(0xFF2648C8)),
                ],
              ),
              for (final r in grades['replaced_quizzes'] as List? ?? const [])
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    '${r['extra_title']} counts instead of ${r['quiz_title']}, because you did better in it.',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13, color: context.t.passInk),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _gradeStatCard(String label, String value, String sub, Color color) {
    return Container(
      constraints: const BoxConstraints(minWidth: 145),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: GoogleFonts.ibmPlexSans(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
          const SizedBox(height: 4),
          Text(value, style: GoogleFonts.ibmPlexSans(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          Text(sub, style: GoogleFonts.ibmPlexSans(fontSize: 10.5, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

class _StudentsTab extends ConsumerStatefulWidget {
  final int courseId;
  final bool isProf;
  const _StudentsTab({required this.courseId, required this.isProf});

  @override
  ConsumerState<_StudentsTab> createState() => _StudentsTabState();
}

class _StudentsTabState extends ConsumerState<_StudentsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String? _classFilter;
  int? _removingUserId;

  /// Removes a roster entry. The server refuses (409) when the student has
  /// graded work; an admin may then confirm an audited override.
  /// Returns false if the admin backed out of the override.
  Future<bool> _removeWithAdminOverride(int userId, String name) async {
    final repo = CourseRepository();
    try {
      await repo.removeEnrollment(widget.courseId, userId);
      return true;
    } on DioException catch (e) {
      final isAdmin = ref.read(authProvider).valueOrNull?['role'] == 'admin';
      if (e.response?.statusCode != 409 || !isAdmin || !mounted) rethrow;
      final override = await ProfConfirmSheet.show(
        context,
        title: 'Student Has Graded Work',
        body: '"$name" already has graded work in this course. Removing them '
            'hides those grades from the student. This is recorded in the audit log.',
        confirmLabel: 'Remove Anyway',
        isDangerous: true,
      );
      if (override != true) return false;
      await repo.removeEnrollment(widget.courseId, userId, force: true);
      return true;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// The classes in this course; more than one means a combined class.
  List<String> get _classes => List<String>.from(
      ref.read(courseDetailProvider(widget.courseId)).valueOrNull?['sections']
              as List? ??
          const []);

  Future<void> _changeClass(int userId, String name) async {
    final picked = await pickClass(context,
        title: 'Class for $name', classes: _classes);
    if (picked == null) return;
    try {
      await CourseRepository().setStudentClass(widget.courseId, userId, picked);
      ref.invalidate(courseEnrollmentsProvider(widget.courseId));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    }
  }

  Future<void> _enrollDialog() async {
    final classes = _classes;
    final emailCtrl = TextEditingController();
    String role = 'student';
    String? className;
    bool saving = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Enroll Student or TA',
              style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (_) {
                    if (errorMsg != null) setDlgState(() => errorMsg = null);
                  },
                  decoration: const InputDecoration(
                      labelText: 'Student Email',
                      hintText: 'e.g. student@univ.edu.pk'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('Student')),
                    DropdownMenuItem(
                        value: 'ta', child: Text('Teaching Assistant (TA)')),
                  ],
                  onChanged: saving
                      ? null
                      : (val) => setDlgState(() => role = val ?? 'student'),
                ),
                if (classes.length > 1 && role == 'student') ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: className,
                    decoration: const InputDecoration(labelText: 'Class'),
                    items: [
                      for (final c in classes)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: saving
                        ? null
                        : (val) => setDlgState(() {
                              className = val;
                              errorMsg = null;
                            }),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorMsg!,
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 12, color: AppColors.dangerRose),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final email = emailCtrl.text.trim();
                      if (email.isEmpty) {
                        setDlgState(
                            () => errorMsg = 'Please enter a user email.');
                        return;
                      }
                      if (classes.length > 1 &&
                          role == 'student' &&
                          className == null) {
                        setDlgState(
                            () => errorMsg = "Choose the student's class.");
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      try {
                        await CourseRepository().enrollUserByEmail(
                            widget.courseId, email, role,
                            section: className);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ref.invalidate(
                              courseEnrollmentsProvider(widget.courseId));
                          ref.invalidate(courseDetailProvider(widget.courseId));
                          ref.invalidate(courseListProvider);
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('User enrolled successfully.'),
                                  backgroundColor: AppColors.successGreen));
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlgState(() {
                            saving = false;
                            errorMsg = ErrorParser.parse(e);
                          });
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Enroll'),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
  }

  Future<void> _uploadCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );

    if (result != null && result.files.single.bytes != null) {
      final file = result.files.single;
      final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : '';
      if (ext != 'csv') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Invalid file format. Only .csv files are supported.'),
            backgroundColor: AppColors.dangerRose,
          ));
        }
        return;
      }
      const maxBytes = 5 * 1024 * 1024; // 5MB (matches backend MAX_ROSTER_CSV_BYTES)
      if (file.size > maxBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('File too large. Maximum CSV size is 5 MB.'),
            backgroundColor: AppColors.dangerRose,
          ));
        }
        return;
      }
      try {
        final bytes = file.bytes!;
        final name = result.files.single.name;
        final res = await CourseRepository()
            .importEnrollmentsCsv(widget.courseId, bytes, name);
        ref.invalidate(courseEnrollmentsProvider(widget.courseId));
        ref.invalidate(courseDetailProvider(widget.courseId));
        ref.invalidate(courseListProvider);
        if (mounted) {
          final created = res['created'] ?? 0;
          final errors = (res['errors'] as List? ?? []);
          final msg = errors.isEmpty
              ? '$created ${created == 1 ? 'student' : 'students'} enrolled successfully.'
              : '$created enrolled, ${errors.length} not added. '
                  'Row ${errors.first['row']}: ${errors.first['reason']}';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(msg),
            backgroundColor:
                errors.isEmpty ? AppColors.successGreen : AppColors.accentAmber,
          ));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorParser.parse(e)),
            backgroundColor: AppColors.dangerRose,
          ));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final enrollmentsAsync =
        ref.watch(courseEnrollmentsProvider(widget.courseId));
    final courseAsync = ref.watch(courseDetailProvider(widget.courseId));

    final isMobile = MediaQuery.sizeOf(context).width < 560;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: ProfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.isProf) ...[
                  courseAsync.when(
                    data: (course) {
                      final rawCode = course['join_code']?.toString().trim() ?? '';
                      final hasCode = rawCode.isNotEmpty && rawCode != 'N/A';
                      final code = hasCode ? rawCode : 'N/A';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 24),
                        padding: EdgeInsets.all(isMobile ? 14 : 16),
                        decoration: BoxDecoration(
                          color: context.t.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: context.t.accent.withOpacity(0.25)),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.vpn_key_rounded,
                                    color: context.t.accentInk, size: 20),
                                const SizedBox(width: 12),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Course Join Code',
                                        style: GoogleFonts.ibmPlexSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: context.t.ink2,
                                            letterSpacing: 0.5)),
                                    const SizedBox(height: 2),
                                    Text(code,
                                        style: GoogleFonts.ibmPlexSans(
                                            fontSize: isMobile ? 18 : 20,
                                            fontWeight: FontWeight.w800,
                                            color: context.t.accentInk,
                                            letterSpacing: 1.5)),
                                  ],
                                ),
                              ],
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.copy_rounded, size: 14),
                              label: const Text('Copy'),
                              onPressed: !hasCode
                                  ? null
                                  : () {
                                      Clipboard.setData(
                                          ClipboardData(text: code));
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                        content: Text(
                                            'Course code copied to clipboard!'),
                                        behavior: SnackBarBehavior.floating,
                                      ));
                                    },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.t.accentInk,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                side: BorderSide(color: context.t.accentInk),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, __) => const SizedBox.shrink(),
                  ),
                ],
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text('Enrolled Student Roster',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    if (widget.isProf)
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon:
                                const Icon(Icons.person_add_rounded, size: 16),
                            label: const Text('Enroll Single'),
                            onPressed: _enrollDialog,
                          ),
                          OutlinedButton.icon(
                            icon:
                                const Icon(Icons.upload_file_rounded, size: 16),
                            label: const Text('Import CSV'),
                            onPressed: _uploadCsv,
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _searchCtrl,
                  onChanged: (val) =>
                      setState(() => _query = val.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                    hintText: 'Search by student name, email, or role...',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                if (_classes.length > 1) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in <String?>[null, ..._classes])
                        ChoiceChip(
                          label: Text(c ?? 'All classes'),
                          selected: _classFilter == c,
                          onSelected: (_) => setState(() => _classFilter = c),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                enrollmentsAsync.when(
                  loading: () => ProfShimmer.lines(count: 4),
                  error: (e, _) => Center(
                      child: Text(ErrorParser.parse(e),
                          style: const TextStyle(color: AppColors.dangerRose))),
                  data: (enrollments) {
                    final filtered = enrollments.where((e) {
                      if (_classFilter != null && e['section'] != _classFilter) {
                        return false;
                      }
                      final name =
                          (e['user_name'] ?? '').toString().toLowerCase();
                      final email =
                          (e['user_email'] ?? '').toString().toLowerCase();
                      final role = (e['role'] ?? '').toString().toLowerCase();
                      return name.contains(_query) ||
                          email.contains(_query) ||
                          role.contains(_query);
                    }).toList();

                    if (filtered.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                            child: Text('No enrolled students found.',
                                style: TextStyle(color: AppColors.textMuted))),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final item = filtered[index] as Map<String, dynamic>;
                        final name =
                            item['user_name'] ?? 'User #${item['user_id']}';
                        final email = item['user_email'] ?? '';
                        final role = (item['role'] ?? 'student')
                            .toString()
                            .replaceAll('_', '-')
                            .toUpperCase();
                        final isCoTeacher = role == 'CO-TEACHER';
                        final initials = name.isNotEmpty
                            ? name
                                .split(' ')
                                .map((e) => e.isNotEmpty ? e[0] : '')
                                .take(2)
                                .join()
                                .toUpperCase()
                            : 'U';

                        // Only an admin changes who teaches, on the edit screen.
                        final deleteBtn = widget.isProf && !isCoTeacher
                            ? IconButton(
                                icon: _removingUserId == item['user_id']
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : Icon(Icons.delete_outline_rounded,
                                        color: context.t.critInk, size: 20),
                                onPressed: _removingUserId != null
                                    ? null
                                    : () async {
                                        final userId =
                                            (item['user_id'] as num?)?.toInt();
                                        if (userId == null) return;
                                        final confirm =
                                            await ProfConfirmSheet.show(
                                          context,
                                          title: 'Remove Student',
                                          body:
                                              'Are you sure you want to remove "$name" from this course?',
                                        );
                                        if (confirm == true) {
                                          setState(
                                              () => _removingUserId = userId);
                                          try {
                                            if (!await _removeWithAdminOverride(
                                                userId, name)) {
                                              return;
                                            }
                                            ref.invalidate(
                                                courseEnrollmentsProvider(
                                                    widget.courseId));
                                            ref.invalidate(courseDetailProvider(
                                                widget.courseId));
                                            ref.invalidate(courseListProvider);
                                            if (mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(SnackBar(
                                                content: Text(
                                                    'Removed $name from course.'),
                                                backgroundColor:
                                                    context.t.passInk,
                                              ));
                                            }
                                          } catch (e) {
                                            if (mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(SnackBar(
                                                content: Text(
                                                    ErrorParser.parse(e)),
                                                backgroundColor:
                                                    context.t.critInk,
                                              ));
                                            }
                                          } finally {
                                            if (mounted) {
                                              setState(
                                                  () => _removingUserId = null);
                                            }
                                          }
                                        }
                                      },
                              )
                            : const SizedBox.shrink();

                        final roleBadge = Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_classes.length > 1 && role == 'STUDENT')
                              ActionChip(
                                tooltip: 'Change class',
                                label: Text(item['section'] ?? 'Set class'),
                                onPressed: () => _changeClass(
                                    (item['user_id'] as num).toInt(), name),
                              ),
                            if (item['department'] != null)
                              Text(item['department'] as String,
                                  style: GoogleFonts.ibmPlexSans(
                                      fontSize: 12.5, color: context.t.ink2)),
                            ProfBadge(
                              label: role,
                              color: role == 'TA'
                                  ? context.t.warnInk
                                  : context.t.ink,
                            ),
                          ],
                        );

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: context.t.accentSoft,
                                    child: Text(initials,
                                        style: GoogleFonts.ibmPlexSans(
                                            fontWeight: FontWeight.w700,
                                            color: context.t.accentInk)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.ibmPlexSans(
                                                fontWeight: FontWeight.w600,
                                                color: context.t.ink)),
                                        const SizedBox(height: 2),
                                        Text(
                                            email.isNotEmpty
                                                ? '$email • Role: $role'
                                                : 'Role: $role',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.ibmPlexSans(
                                                fontSize: 12,
                                                color: context.t.ink2)),
                                      ],
                                    ),
                                  ),
                                  if (!isMobile) ...[
                                    const SizedBox(width: 8),
                                    roleBadge,
                                  ],
                                  if (widget.isProf) ...[
                                    const SizedBox(width: 4),
                                    deleteBtn,
                                  ],
                                ],
                              ),
                              if (isMobile) ...[
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.only(left: 52),
                                  child: roleBadge,
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsTab extends ConsumerStatefulWidget {
  final Map<String, dynamic> course;
  const _SettingsTab({required this.course});

  @override
  ConsumerState<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<_SettingsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<String, dynamic> get course => widget.course;

  Future<void> _showAddCloDialog(
      BuildContext context, WidgetRef ref, int courseId) async {
    final codeCtrl = TextEditingController(text: 'CLO-');
    final descCtrl = TextEditingController();
    bool saving = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Add Course Learning Outcome',
              style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: codeCtrl,
                onChanged: (_) {
                  if (errorMsg != null) setDlgState(() => errorMsg = null);
                },
                decoration: const InputDecoration(
                    labelText: 'CLO Code', hintText: 'e.g. CLO-2'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                onChanged: (_) {
                  if (errorMsg != null) setDlgState(() => errorMsg = null);
                },
                decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. Design relational database schemas'),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorMsg!,
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 12, color: AppColors.dangerRose),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim();
                      final desc = descCtrl.text.trim();
                      if (code.isEmpty || desc.isEmpty) {
                        setDlgState(() => errorMsg =
                            'Both CLO code and description are required.');
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      try {
                        await CourseRepository().createClo(courseId, code, desc);
                        ref.invalidate(courseClosProvider(courseId));
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                            content: Text('✓ Learning outcome added.'),
                            backgroundColor: AppColors.successGreen,
                          ));
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlgState(() {
                            saving = false;
                            errorMsg = ErrorParser.parse(e);
                          });
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Add CLO'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _confirmDeleteClo(BuildContext context, WidgetRef ref,
      int courseId, int cloId, String code) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $code',
            style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
        content: Text(
            'Are you sure you want to delete outcome "$code"? Linked assessment metrics may be unlinked.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.statusCritical,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await CourseRepository().deleteClo(courseId, cloId);
        ref.invalidate(courseClosProvider(courseId));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('✓ Outcome $code deleted.'),
            backgroundColor: AppColors.successGreen,
          ));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorParser.parse(e)),
            backgroundColor: AppColors.dangerRose,
          ));
        }
      }
    }
  }

  Future<void> _downloadCourseGradebookStatic(
      BuildContext context, int courseId) async {
    try {
      final ok = await downloadAuthenticatedFile(
        ApiConstants.courseGradebookCsv(courseId),
        fallbackFilename: 'course_${courseId}_gradebook.csv',
      );
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not trigger Gradebook CSV download.'),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final role = ref.watch(authProvider).valueOrNull?['role'] as String?;
    final canManageCourse = role == 'professor' || role == 'admin';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Course Details',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 14),
                    Text('Title: ${course['title']}',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text('Course Code: ${course['code']}',
                        style: GoogleFonts.ibmPlexSans(fontSize: 14)),
                    const SizedBox(height: 4),
                    Text('Semester: ${course['semester']}',
                        style: GoogleFonts.ibmPlexSans(fontSize: 14)),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ProfCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('HEC Assessment Weightage',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
                    HECWeightageWidget(
                      quiz: course['quiz_weight'] ?? 15,
                      assignment: course['assignment_weight'] ?? 15,
                      midterm: course['midterm_weight'] ?? 20,
                      finalExam: course['final_weight'] ?? 50,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // Course Learning Outcomes (CLOs) Card
              ProfCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Text('Course Learning Outcomes (CLOs)',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                        if (canManageCourse)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('Add CLO',
                                style: TextStyle(fontSize: 12)),
                            onPressed: () => _showAddCloDialog(
                                context, ref, course['id'] as int),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Defined learning outcomes mapped to assessments and HEC accreditation rubrics.',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 12, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 14),
                    ref.watch(courseClosProvider(course['id'] as int)).when(
                          loading: () => const LinearProgressIndicator(),
                          error: (err, _) => Text(
                            'Could not load learning outcomes (CLOs). ${ErrorParser.parse(err)}',
                            style: const TextStyle(
                                color: AppColors.dangerRose, fontSize: 12),
                          ),
                          data: (clos) {
                            if (clos.isEmpty) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                child: Text(
                                  'No learning outcomes defined yet. Add outcomes to align with OBE criteria.',
                                  style: GoogleFonts.ibmPlexSans(
                                      color: AppColors.textMuted, fontSize: 13),
                                ),
                              );
                            }
                            return ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: clos.length,
                              separatorBuilder: (_, __) => const Divider(
                                  color: AppColors.rule, height: 1),
                              itemBuilder: (ctx, i) {
                                final clo = clos[i];
                                final cloId = clo['id'] as int;
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryIndigo
                                              .withOpacity(0.12),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          clo['code'] ?? 'CLO',
                                          style: GoogleFonts.ibmPlexSans(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.primaryIndigo,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          clo['description'] ?? '',
                                          style: GoogleFonts.ibmPlexSans(
                                            fontSize: 13,
                                            color: AppColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                      if (canManageCourse)
                                        IconButton(
                                          icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                              color: AppColors.statusCritical),
                                          tooltip: 'Delete Outcome',
                                          onPressed: () => _confirmDeleteClo(
                                            context,
                                            ref,
                                            course['id'] as int,
                                            cloId,
                                            clo['code'] ?? 'CLO',
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // Accreditation & Gradebook Reports Card
              ProfCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Accreditation & Gradebook Exports',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      'Export complete semester CSV gradebook.',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          color: AppColors.textMuted,
                          height: 1.4),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.file_download_outlined,
                          size: 16),
                      label: const Text('Export Gradebook (CSV)'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                      ),
                      onPressed: () => _downloadCourseGradebookStatic(
                          context, course['id'] as int),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (_ownsCourse(ref.watch(authProvider).valueOrNull, course)) ...[
                ProfCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Danger Zone',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dangerRose)),
                      const SizedBox(height: 6),
                      Text(
                        'Archiving hides this course from active dashboards while preserving all historical assignments, rubrics, submissions, and CLO analytics intact for accreditation audits.',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 13,
                            color: AppColors.textMuted,
                            height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      if (course['is_archived'] == true)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.unarchive_outlined,
                              color: AppColors.successGreen),
                          label: const Text('Unarchive Course',
                              style: TextStyle(
                                  color: AppColors.successGreen,
                                  fontWeight: FontWeight.w600)),
                          onPressed: () async {
                            try {
                              final cid = course['id'] as int;
                              await CourseRepository().unarchiveCourse(cid);
                              ref.invalidate(courseListProvider);
                              ref.invalidate(courseDetailProvider(cid));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Course restored to active lists.'),
                                        backgroundColor:
                                            AppColors.successGreen));
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(ErrorParser.parse(e)),
                                        backgroundColor: AppColors.dangerRose));
                              }
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            side:
                                const BorderSide(color: AppColors.successGreen),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                          ),
                        )
                      else
                        OutlinedButton.icon(
                          icon: const Icon(Icons.archive_outlined,
                              color: AppColors.dangerRose),
                          label: const Text('Archive Course (Preserves Data)',
                              style: TextStyle(
                                  color: AppColors.dangerRose,
                                  fontWeight: FontWeight.w600)),
                          onPressed: () async {
                            final confirm = await ProfConfirmSheet.show(
                              context,
                              title: 'Archive Course',
                              body:
                                  'Are you sure you want to archive "${course['title']}"? This will hide it from active lists while keeping all student grades and rubrics preserved.',
                            );
                            if (confirm == true) {
                              try {
                                final cid = course['id'] as int;
                                await CourseRepository().archiveCourse(cid);
                                ref.invalidate(courseListProvider);
                                ref.invalidate(courseDetailProvider(cid));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Course archived successfully.')));
                                  context.go('/courses');
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(ErrorParser.parse(e)),
                                          backgroundColor:
                                              AppColors.dangerRose));
                                }
                              }
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.dangerRose),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                          ),
                        ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.delete_forever_outlined,
                            color: AppColors.dangerRose),
                        label: const Text('Delete Course Permanently',
                            style: TextStyle(
                                color: AppColors.dangerRose,
                                fontWeight: FontWeight.w600)),
                        onPressed: () async {
                          final confirm = await ProfConfirmSheet.show(
                            context,
                            title: 'Delete Course Permanently',
                            body:
                                'This permanently deletes "${course['title']}" and all assignments, submissions, rubrics, CLOs, enrollments, and analytics. This cannot be undone.',
                          );
                          if (confirm == true) {
                            try {
                              final cid = course['id'] as int;
                              await CourseRepository()
                                  .permanentlyDeleteCourse(cid);
                              ref.invalidate(courseDetailProvider(cid));
                              ref.invalidate(courseListProvider);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Course permanently deleted.')));
                                context.go('/courses');
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(ErrorParser.parse(e)),
                                        backgroundColor: AppColors.dangerRose));
                              }
                            }
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.dangerRose),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── M-09 Native Course AI Assistant (Multi-Turn RAG Chat) ───

class CourseChatMessage {
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final List<Map<String, dynamic>> sources;

  CourseChatMessage({
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.sources = const [],
  });
}

class CourseAiChatDialog extends StatefulWidget {
  final int courseId;
  final String courseTitle;
  final bool isBottomSheet;

  const CourseAiChatDialog({
    super.key,
    required this.courseId,
    required this.courseTitle,
    this.isBottomSheet = false,
  });

  @override
  State<CourseAiChatDialog> createState() => _CourseAiChatDialogState();
}

class _CourseAiChatDialogState extends State<CourseAiChatDialog> {
  final List<CourseChatMessage> _messages = [];
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _chatFocusNode = FocusNode();
  bool _loading = false;
  late String _sessionId;
  final Set<int> _expandedSourceIndexes = {};

  final List<String> _quickPrompts = [
    'Summarize key concepts from course lecture materials',
    'What are the core formulas and definitions?',
    'Give me 3 practice quiz questions with solutions',
    'Explain the most challenging topics in simple terms',
  ];

  @override
  void initState() {
    super.initState();
    _sessionId =
        'session_${widget.courseId}_${DateTime.now().millisecondsSinceEpoch}';
    _messages.add(
      CourseChatMessage(
        isUser: false,
        text:
            'Hello! I am your AI Teaching Assistant for ${widget.courseTitle}.\n\nAsk me any question about course concepts, exam prep, or pick a suggested topic below!',
        timestamp: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _chatFocusNode.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? presetText]) async {
    final text = (presetText ?? _inputCtrl.text).trim();
    if (text.isEmpty || _loading) return;

    if (presetText == null) {
      _inputCtrl.clear();
    }

    final history = _messages
        .where((m) => m.text.trim().isNotEmpty)
        .map((m) => {
              'role': m.isUser ? 'user' : 'assistant',
              'content': m.text,
            })
        .toList();

    setState(() {
      _messages.add(CourseChatMessage(
        isUser: true,
        text: text,
        timestamp: DateTime.now(),
      ));
      _loading = true;
    });
    _scrollToBottom();

    try {
      final res = await CourseRepository().chatWithCourse(
        widget.courseId,
        text,
        sessionId: _sessionId,
        history: history,
      );

      final reply = res['response']?.toString() ?? 'No response returned.';
      final rawSources = res['sources'] as List<dynamic>? ?? [];
      final sources = rawSources
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      if (mounted) {
        setState(() {
          _messages.add(CourseChatMessage(
            isUser: false,
            text: reply,
            timestamp: DateTime.now(),
            sources: sources,
          ));
          _loading = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(CourseChatMessage(
            isUser: false,
            text:
                'I encountered an issue processing your query: ${ErrorParser.parse(e)}',
            timestamp: DateTime.now(),
          ));
          _loading = false;
        });
        _scrollToBottom();
      }
    }
  }

  void _clearChat() {
    if (_loading) return;
    setState(() {
      _messages.clear();
      _expandedSourceIndexes.clear();
      _sessionId =
          'session_${widget.courseId}_${DateTime.now().millisecondsSinceEpoch}';
      _messages.add(
        CourseChatMessage(
          isUser: false,
          text: 'Chat cleared! How can I help you with ${widget.courseTitle}?',
          timestamp: DateTime.now(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final isMobile = size.width < 640;
    final isSheet = widget.isBottomSheet;
    final maxHeight = ((size.height - viewInsets.bottom) * (isSheet ? 0.92 : 0.85))
        .clamp(260.0, 680.0);

    final chatContainer = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: isMobile ? size.width : 760,
        maxHeight: maxHeight,
      ),
      child: Container(
        width: isMobile ? double.infinity : 760,
        decoration: BoxDecoration(
          color: context.t.surface,
          borderRadius: isSheet
              ? const BorderRadius.vertical(top: Radius.circular(20))
              : BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            // Sheet drag handle when in bottom sheet mode
            if (isSheet)
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: context.t.border2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            // Dialog Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: context.t.canvas,
                borderRadius: isSheet
                    ? BorderRadius.zero
                    : const BorderRadius.vertical(top: Radius.circular(16)),
                border: Border(bottom: BorderSide(color: context.t.border)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: context.t.surface2,
                      borderRadius: BorderRadius.circular(AppRadius.r4),
                      border: Border.all(color: context.t.border, width: 1),
                    ),
                    child: Icon(Icons.psychology,
                        color: context.t.ink, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI Teaching Assistant',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: context.t.ink)),
                        Text(widget.courseTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 12, color: context.t.ink2)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Clear Conversation',
                    icon: Icon(Icons.refresh_rounded,
                        size: 20, color: context.t.ink2),
                    onPressed: _clearChat,
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.t.ink2),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Quick Prompt Chips
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: context.t.surface,
                border: Border(bottom: BorderSide(color: context.t.border)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _quickPrompts.map((prompt) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(prompt,
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 12, fontWeight: FontWeight.w500)),
                        backgroundColor: AppColors.bgPage,
                        side: const BorderSide(color: AppColors.border),
                        onPressed: _loading ? null : () => _sendMessage(prompt),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),

            // Messages List
            Expanded(
              child: ListView.builder(
                controller: _scrollCtrl,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                itemCount: _messages.length,
                itemBuilder: (context, i) {
                  final msg = _messages[i];
                  return _buildMessageItem(msg, i);
                },
              ),
            ),

            // Thinking Indicator
            if (_loading)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: context.t.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI is retrieving course materials & synthesizing answer...',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 12,
                            color: context.t.ink2,
                            fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                ),
              ),

            // Input Bar with bottom inset support
            Container(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 14,
                bottom: 14 + (isSheet ? MediaQuery.paddingOf(context).bottom : 0),
              ),
              decoration: BoxDecoration(
                color: context.t.canvas,
                borderRadius: isSheet
                    ? BorderRadius.zero
                    : const BorderRadius.vertical(bottom: Radius.circular(16)),
                border: Border(top: BorderSide(color: context.t.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      focusNode: _chatFocusNode,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13.5, color: context.t.ink),
                      decoration: InputDecoration(
                        hintText:
                            'Ask any question about lectures, assignments, or concepts...',
                        hintStyle: GoogleFonts.ibmPlexSans(
                            fontSize: 13, color: context.t.ink3),
                        filled: true,
                        fillColor: context.t.surface,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: context.t.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: context.t.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: context.t.accent),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _loading ? null : () => _sendMessage(),
                    style: FilledButton.styleFrom(
                      backgroundColor: context.t.invertBg,
                      foregroundColor: context.t.invertInk,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.r4)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    child: const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (isSheet) {
      return chatContainer;
    }

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 32,
        vertical: isMobile ? 24 : 32,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: chatContainer,
    );
  }

  Widget _buildMessageItem(CourseChatMessage msg, int msgIndex) {
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14, left: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surfaceMid,
            borderRadius: BorderRadius.circular(AppRadius.r4),
            border: Border.all(color: AppColors.ruleStrong, width: 1),
          ),
          child: SelectableText(
            msg.text,
            style: GoogleFonts.ibmPlexSans(
              fontSize: 14,
              color: AppColors.inkPrimary,
              height: 1.5,
            ),
          ),
        ),
      );
    }

    // Assistant response
    final isExpanded = _expandedSourceIndexes.contains(msgIndex);

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16, right: 40),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.r4),
          border: Border.all(color: AppColors.rule, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.psychology, size: 16, color: AppColors.signal),
                const SizedBox(width: 6),
                Text('AI Assistant',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.signal)),
                const Spacer(),
                Text(
                  '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}',
                  style: GoogleFonts.ibmPlexMono(
                      fontSize: 10, color: AppColors.textMuted),
                ),
              ],
            ),
            MarkdownBody(
              data: msg.text,
              selectable: true,
              styleSheet: MarkdownStyleSheet(
                p: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  color: AppColors.inkPrimary,
                  height: 1.55,
                ),
                h1: GoogleFonts.ibmPlexSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                  height: 1.3,
                ),
                h2: GoogleFonts.ibmPlexSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                  height: 1.3,
                ),
                h3: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary,
                  height: 1.3,
                ),
                strong: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkPrimary,
                ),
                em: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                  color: AppColors.inkPrimary,
                ),
                code: GoogleFonts.ibmPlexMono(
                  fontSize: 12.5,
                  color: AppColors.signal,
                  backgroundColor: AppColors.surfaceMid,
                ),
                codeblockPadding: const EdgeInsets.all(12),
                codeblockDecoration: BoxDecoration(
                  color: AppColors.surfaceMid,
                  borderRadius: BorderRadius.circular(AppRadius.r4),
                  border: Border.all(color: AppColors.rule, width: 1),
                ),
                horizontalRuleDecoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.rule, width: 1),
                  ),
                ),
                listBullet: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  color: AppColors.inkPrimary,
                ),
                blockSpacing: 10,
              ),
            ),
            // RAG Sources Citations
            if (msg.sources.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 8),
              InkWell(
                onTap: () {
                  setState(() {
                    if (isExpanded) {
                      _expandedSourceIndexes.remove(msgIndex);
                    } else {
                      _expandedSourceIndexes.add(msgIndex);
                    }
                  });
                },
                child: Row(
                  children: [
                    const Icon(Icons.menu_book_rounded,
                        size: 14, color: AppColors.signal),
                    const SizedBox(width: 6),
                    Text(
                      '${msg.sources.length} Verified Course Material Reference${msg.sources.length > 1 ? 's' : ''}',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.signal),
                    ),
                    const Spacer(),
                    Icon(
                      isExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 16,
                      color: AppColors.signal,
                    ),
                  ],
                ),
              ),
              if (isExpanded) ...[
                const SizedBox(height: 8),
                ...msg.sources.map((src) {
                  final filename = src['source']?.toString() ?? 'Document';
                  final chunkId = src['chunk_id'];
                  final score = src['score'];
                  final snippet = src['text']?.toString() ?? '';

                  return Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.bgPage,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.insert_drive_file_outlined,
                                size: 14, color: AppColors.textMuted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '$filename ${chunkId != null ? '(Chunk #$chunkId)' : ''}',
                                style: GoogleFonts.ibmPlexSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkPrimary),
                              ),
                            ),
                            if (score != null) ...[
                              () {
                                final parsedScore = score is num
                                    ? score.toDouble()
                                    : double.tryParse(score.toString());
                                if (parsedScore == null) {
                                  return const SizedBox.shrink();
                                }
                                return ProfBadge(
                                  label:
                                      '${(parsedScore * 100).toStringAsFixed(0)}% match',
                                  color: AppColors.primaryIndigo,
                                );
                              }(),
                            ],
                          ],
                        ),
                        if (snippet.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            snippet,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                                fontStyle: FontStyle.italic),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

// ── Materials Tab (Lecture Slides, Notes & RAG Knowledge) ─────────────
class _MaterialsTab extends ConsumerStatefulWidget {
  final int courseId;
  final bool isProf;

  const _MaterialsTab({required this.courseId, required this.isProf});

  @override
  ConsumerState<_MaterialsTab> createState() => _MaterialsTabState();
}

class _MaterialsTabState extends ConsumerState<_MaterialsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final courseId = widget.courseId;
    final isProf = widget.isProf;
    final materialsAsync = ref.watch(courseMaterialsProvider(courseId));
    final isMobile = MediaQuery.sizeOf(context).width < 640;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Course Lecture Materials',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: context.t.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Course lecture materials indexed for AI teaching assistant.',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          color: context.t.ink2,
                        ),
                      ),
                    ],
                  ),
                  if (isProf)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Refresh indexing status',
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                          onPressed: () =>
                              ref.invalidate(courseMaterialsProvider(courseId)),
                        ),
                        SecondaryButton(
                      label: '+ Upload Lecture File',
                      onPressed: () async {
                        const allowedExts = ['pdf', 'pptx', 'docx', 'txt', 'md'];
                        final result = await FilePicker.platform.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: allowedExts,
                          withData: true,
                        );
                        final file = result?.files.single;
                        if (file == null || file.bytes == null) return;
                        final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : '';
                        if (!allowedExts.contains(ext)) {
                          if (context.mounted) {
                            JournalToastManager.show(
                              context,
                              'Invalid file format',
                              secondary: 'Allowed formats: .pdf, .pptx, .docx, .txt, .md',
                              status: ToastStatus.critical,
                            );
                          }
                          return;
                        }
                        const maxBytes = 25 * 1024 * 1024;
                        if (file.size > maxBytes) {
                          if (context.mounted) {
                            JournalToastManager.show(
                              context,
                              'File too large',
                              secondary: 'Maximum size is 25 MB.',
                              status: ToastStatus.critical,
                            );
                          }
                          return;
                        }
                        try {
                          await CourseRepository().ingestCourseMaterial(
                            courseId,
                            file.bytes!.toList(),
                            file.name,
                          );
                          ref.invalidate(courseMaterialsProvider(courseId));
                          if (context.mounted) {
                            JournalToastManager.show(
                              context,
                              'Material uploaded and queued for AI indexing',
                              secondary: file.name,
                              status: ToastStatus.pass,
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            JournalToastManager.show(
                              context,
                              'Upload failed',
                              secondary: ErrorParser.parse(e),
                              status: ToastStatus.critical,
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(color: AppColors.rule, height: 1),
          const SizedBox(height: 16),
          materialsAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Loading course materials…',
                    style: TextStyle(color: AppColors.inkGhost)),
              ),
            ),
            error: (e, _) => Center(
              child: Text(ErrorParser.parse(e),
                  style: const TextStyle(color: AppColors.statusCriticalInk)),
            ),
            data: (materials) {
              if (materials.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(40),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      Text(
                        'No lecture materials uploaded yet.',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 15,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isProf
                            ? 'Upload lecture PDFs or slides so students can review them and Course AI can answer from them.'
                            : 'Your instructor has not uploaded lecture documents yet.',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          color: AppColors.inkGhost,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: materials.length,
                separatorBuilder: (_, __) =>
                    Divider(color: context.t.border, height: 1),
                itemBuilder: (ctx, i) {
                  final mat = materials[i];
                  final matId = mat['material_id']?.toString() ?? '';
                  final filename = mat['filename']?.toString() ?? 'Document';
                  final fileType = mat['file_type']?.toString() ?? 'DOC';
                  final sizeBytes = mat['size_bytes'] as int? ?? 0;
                  final sizeMb = (sizeBytes / (1024 * 1024)).toStringAsFixed(1);
                  final chunksCount = mat['chunks_count'] as int? ?? 0;
                  final status = mat['status']?.toString() ?? 'indexed';

                  final metaWrap = Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '$sizeMb MB',
                        style: GoogleFonts.ibmPlexMono(
                          fontSize: 12,
                          color: context.t.ink3,
                        ),
                      ),
                      if (chunksCount > 0)
                        Text(
                          '·  $chunksCount AI Knowledge Chunks',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12,
                            color: context.t.ink2,
                          ),
                        ),
                    ],
                  );

                  final actionChildren = [
                    StampBadge(
                      label: status == 'indexed' ? 'Indexed' : 'Indexing…',
                      type: status == 'indexed'
                          ? StampType.pass
                          : StampType.pending,
                    ),
                    IconButton(
                      icon: Icon(Icons.download_rounded,
                          size: 20, color: context.t.ink),
                      tooltip: 'Download File',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _downloadMaterial(matId, filename),
                    ),
                    if (isProf)
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 20, color: context.t.critInk),
                        tooltip: 'Delete Material',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _deleteMaterial(matId, filename),
                      ),
                  ];

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: isMobile
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  StampBadge(
                                    label: fileType,
                                    type: StampType.neutral,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          filename,
                                          style: GoogleFonts.ibmPlexSans(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: context.t.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        metaWrap,
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: actionChildren,
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              StampBadge(
                                label: fileType,
                                type: StampType.neutral,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      filename,
                                      style: GoogleFonts.ibmPlexSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: context.t.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    metaWrap,
                                  ],
                                ),
                              ),
                              ...actionChildren,
                            ],
                          ),
                  );
                },
              );
            },
          ),
        ],
      ),
    ),
  ),
);
  }

  Future<void> _downloadMaterial(String matId, String filename) async {
    try {
      final ok = await downloadAuthenticatedFile(
        ApiConstants.downloadCourseMaterial(widget.courseId, matId),
        fallbackFilename: filename,
      );
      if (!ok && mounted) {
        JournalToastManager.show(
          context,
          'Could not trigger download for $filename',
          status: ToastStatus.critical,
        );
      }
    } catch (e) {
      if (mounted) {
        JournalToastManager.show(
          context,
          'Download error: ${ErrorParser.parse(e)}',
          status: ToastStatus.critical,
        );
      }
    }
  }

  Future<void> _deleteMaterial(String matId, String filename) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Material',
            style: GoogleFonts.ibmPlexSans(
                fontSize: 18, fontWeight: FontWeight.bold)),
        content: Text(
          'Are you sure you want to delete "$filename"? It will also be removed from AI search context.',
          style: GoogleFonts.ibmPlexSans(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.statusCritical,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await CourseRepository().deleteCourseMaterial(widget.courseId, matId);
      ref.invalidate(courseMaterialsProvider(widget.courseId));
      if (mounted) {
        JournalToastManager.show(
          context,
          'Material deleted successfully',
          secondary: filename,
          status: ToastStatus.pass,
        );
      }
    } catch (e) {
      if (mounted) {
        JournalToastManager.show(
          context,
          'Delete failed',
          secondary: ErrorParser.parse(e),
          status: ToastStatus.critical,
        );
      }
    }
  }
}

