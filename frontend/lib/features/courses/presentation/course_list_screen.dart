import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../shared/widgets/prof_empty_state.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/course_repository.dart';
import '../data/course_labels.dart';
import '../providers/course_providers.dart';
import 'widgets/professor_command_center.dart';
import 'widgets/class_picker.dart';

class CourseListScreen extends ConsumerStatefulWidget {
  const CourseListScreen({super.key});

  @override
  ConsumerState<CourseListScreen> createState() => _CourseListScreenState();
}

class _CourseListScreenState extends ConsumerState<CourseListScreen> {
  String _filter = 'active'; // 'active', 'archived', 'all'
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showJoinCourseDialog(BuildContext context, bool isDark) async {
    final codeCtrl = TextEditingController();
    var loading = false;
    var error = '';

    final tokens = context.t;
    final surfaceColor = tokens.surface;
    final ruleColor = tokens.border;
    final inkPrimary = tokens.ink;
    final inkSecondary = tokens.ink2;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: surfaceColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
            side: BorderSide(color: ruleColor),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: tokens.accentSoft,
                          borderRadius: BorderRadius.circular(Radii.input),
                        ),
                        child: Icon(
                          Icons.group_add_rounded,
                          color: tokens.accentInk,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Join Course',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Enter the 6-character invitation code provided by your instructor to enroll:',
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 13,
                      color: inkSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: codeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 6,
                    style: GoogleFonts.ibmPlexMono(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 4,
                      color: inkPrimary,
                    ),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      hintText: 'A1B2C3',
                      hintStyle: GoogleFonts.ibmPlexMono(
                        fontSize: 16,
                        letterSpacing: 2,
                        color: inkSecondary.withOpacity(0.4),
                      ),
                      counterText: '',
                      filled: true,
                      fillColor: tokens.canvas,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Radii.input),
                        borderSide: BorderSide(color: ruleColor),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Radii.input),
                        borderSide: BorderSide(
                          color: tokens.accent,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  if (error.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      error,
                      style: GoogleFonts.ibmPlexSans(
                        color: AppColors.feedbackRed,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => Navigator.pop(dialogCtx),
                        child: Text(
                          'Cancel',
                          style: GoogleFonts.ibmPlexSans(
                            color: inkSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: loading
                            ? null
                            : () async {
                                final code = codeCtrl.text.trim().toUpperCase();
                                if (code.length < 4) {
                                  setDialogState(
                                    () => error =
                                        'Enter the 6-character code from your professor (e.g. A1B2C3).',
                                  );
                                  return;
                                }
                                setDialogState(() {
                                  loading = true;
                                  error = '';
                                });
                                try {
                                  if (!await joinCourseAskingClass(
                                      dialogCtx, code)) {
                                    setDialogState(() => loading = false);
                                    return;
                                  }
                                  if (context.mounted) {
                                    ref.invalidate(courseListProvider);
                                    ref.invalidate(studentDashboardProvider);
                                    Navigator.pop(dialogCtx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Successfully joined course!',
                                        ),
                                        backgroundColor: AppColors.verified,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  setDialogState(() {
                                    error = ErrorParser.parse(e);
                                    loading = false;
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: tokens.accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(Radii.sm),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                        ),
                        child: loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Join Course'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    codeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role =
        ref.watch(authProvider).valueOrNull?['role'] as String? ?? 'student';
    final isAdmin = role == 'admin';
    final isProf = role == 'professor' || role == 'admin';
    final coursesAsync = ref.watch(courseListProvider);
    // Grading queues and new assessments are a teacher's work, not an admin's.
    final profDash = role == 'professor' ? ref.watch(professorDashboardProvider).valueOrNull : null;
    final activeCourses = (coursesAsync.valueOrNull?['courses'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((c) => c['is_archived'] != true)
        .toList();

    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;
    final ruleColor = context.t.border;
    final inkPrimary = context.t.ink;
    final inkSecondary = context.t.ink2;
    final screenW = MediaQuery.sizeOf(context).width;
    final isNarrow = screenW < 640;
    final outerPad = ((screenW - 1380) / 2).clamp(
      isNarrow ? 20.0 : 34.0,
      double.infinity,
    );

    return Scaffold(
      backgroundColor: bgPage,
      body: CustomScrollView(
        slivers: [
          // Header banner
          SliverToBoxAdapter(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 640;
                final homePath = role == 'admin'
                    ? '/admin'
                    : role == 'ta'
                        ? '/ta-dashboard'
                        : role == 'student'
                            ? '/dashboard'
                            : '/courses';
                final loadedCourses = (coursesAsync.valueOrNull?['courses']
                        as List<dynamic>?) ??
                    const [];
                final activeSemesters = loadedCourses
                    .where((c) => c is Map && c['is_archived'] != true)
                    .map((c) => (c as Map)['semester']?.toString().trim() ?? '')
                    .where((s) => s.isNotEmpty)
                    .toSet()
                    .toList();
                final termBadge = activeSemesters.length == 1
                    ? '${activeSemesters.first.toUpperCase()}  ·  CATALOG'
                    : 'ACADEMIC CATALOG';
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProfBreadcrumbs(
                      items: homePath == '/courses'
                          ? const [BreadcrumbItem(label: 'Courses')]
                          : [
                              BreadcrumbItem(label: 'Home', path: homePath),
                              const BreadcrumbItem(label: 'Courses'),
                            ],
                    ),
                    Text(
                      isProf ? 'Your courses' : 'My courses',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: isNarrow ? 34 : 42,
                        fontWeight: FontWeight.w800,
                        color: inkPrimary,
                        letterSpacing: -1.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isProf
                          ? 'Course rooms, cohorts, and assessments in one place.'
                          : 'Pick up where class left off.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 14,
                        color: inkSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: context.t.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          termBadge,
                          style: GoogleFonts.ibmPlexMono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .5,
                            color: inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                );

                final canJoin = role == 'student' || role == 'ta';
                final hasActionBtn = isAdmin || canJoin;
                final actionButton = isAdmin
                    ? ElevatedButton.icon(
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Create Course'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: context.t.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () => context.go('/courses/new'),
                      )
                    : (canJoin
                          ? ElevatedButton.icon(
                              icon: const Icon(
                                Icons.group_add_rounded,
                                size: 18,
                              ),
                              label: const Text('Join Course'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: context.t.accent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                elevation: 0,
                              ),
                              onPressed: () =>
                                  _showJoinCourseDialog(context, isDark),
                            )
                          : const SizedBox.shrink());

                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    outerPad,
                    isNarrow ? 20 : 34,
                    outerPad,
                    18,
                  ),
                  child: isNarrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading,
                            if (hasActionBtn) ...[
                              const SizedBox(height: 16),
                              actionButton,
                            ],
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(child: heading),
                            if (hasActionBtn) actionButton,
                          ],
                        ),
                );
              },
            ),
          ),

          if (profDash != null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(outerPad, 0, outerPad, 16),
              sliver: SliverToBoxAdapter(
                child: ProfessorCommandCenter(
                  dashboardData: profDash,
                  activeCourses: activeCourses,
                  onOpenAssignment: (cid, aid) =>
                      context.go('/courses/$cid/assignments/$aid'),
                  onNewAssessment: (cid) =>
                      context.go('/courses/$cid/assignments/new'),
                  onOpenAnalytics: (cid) =>
                      context.go('/courses/$cid/analytics'),
                ),
              ),
            ),

          // Search and Filter Bar
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: outerPad),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (value) => setState(
                            () => _searchQuery = value.trim().toLowerCase(),
                          ),
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 14,
                            color: inkPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: isProf
                                ? 'Search by course title, code, semester, or professor…'
                                : 'Search your enrolled courses…',
                            hintStyle: GoogleFonts.ibmPlexSans(
                              fontSize: 13,
                              color: inkSecondary.withOpacity(0.5),
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: inkSecondary,
                            ),
                            suffixIcon: _searchQuery.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 16,
                                    ),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            filled: true,
                            fillColor: surfaceColor,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(15),
                              borderSide: BorderSide(color: ruleColor),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(15),
                              borderSide: const BorderSide(
                                color: Color(0xFF2648C8),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterTab(
                          label: 'Active',
                          active: _filter == 'active',
                          isDark: isDark,
                          onTap: () => setState(() => _filter = 'active'),
                        ),
                        const SizedBox(width: 8),
                        _FilterTab(
                          label: isProf ? 'Archived' : 'Past courses',
                          active: _filter == 'archived',
                          isDark: isDark,
                          onTap: () => setState(() => _filter = 'archived'),
                        ),
                        const SizedBox(width: 8),
                        _FilterTab(
                          label: 'All Courses',
                          active: _filter == 'all',
                          isDark: isDark,
                          onTap: () => setState(() => _filter = 'all'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Divider(color: ruleColor, height: 1),
                ],
              ),
            ),
          ),

          // Course Grid / List
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              outerPad,
              12,
              outerPad,
              30,
            ),
            sliver: coursesAsync.when(
              loading: () => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF2648C8),
                      strokeWidth: 2.5,
                    ),
                  ),
                ),
              ),
              error: (err, _) => SliverToBoxAdapter(
                child: _CourseListError(
                  message: ErrorParser.parse(err),
                  onRetry: () => ref.invalidate(courseListProvider),
                  isDark: isDark,
                ),
              ),
              data: (data) {
                final allCourses = (data['courses'] as List<dynamic>)
                    .cast<Map<String, dynamic>>();
                final courses = allCourses.where((c) {
                  final isArchived = (c['is_archived'] as bool? ?? false);
                  final matchesStatus = _filter == 'active'
                      ? !isArchived
                      : _filter == 'archived'
                      ? isArchived
                      : true;
                  if (!matchesStatus) return false;
                  if (_searchQuery.isEmpty) return true;
                  final searchable = [
                    c['title'],
                    c['code'],
                    c['semester'],
                    c['professor_name'],
                    classLabel(c),
                  ].whereType<String>().join(' ').toLowerCase();
                  return searchable.contains(_searchQuery);
                }).toList();

                if (courses.isEmpty) {
                  final hasSearch = _searchQuery.isNotEmpty;
                  final String emptyTitle = isAdmin
                      ? (hasSearch
                            ? 'No matching courses'
                            : 'No courses created')
                      : (isProf
                            ? (hasSearch
                                  ? 'No matching courses'
                                  : 'No courses assigned')
                            : (hasSearch
                                  ? 'No matching courses'
                                  : 'No courses found'));
                  final String emptySub = isAdmin
                      ? (hasSearch
                            ? 'Try a different title, course code, or semester.'
                            : 'Click Create Course to add a course and assign it to a professor.')
                      : (isProf
                            ? (hasSearch
                                  ? 'Try a different title, course code, or semester.'
                                  : 'You have not been assigned to any active courses yet. Contact an administrator.')
                            : (hasSearch
                                  ? 'Try a different title, course code, or semester.'
                                  : _filter == 'archived'
                                      ? 'Courses move here when they end. Your grades stay available.'
                                      : 'You are not enrolled in any courses. Click Join Course above.'));
                  return SliverToBoxAdapter(
                    child: ProfEmptyState(
                      icon: Icons.menu_book_rounded,
                      title: emptyTitle,
                      subtitle: emptySub,
                      actionLabel: hasSearch ? 'Clear search' : null,
                      onAction: hasSearch
                          ? () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            }
                          : null,
                    ),
                  );
                }

                // Group offerings by (master_course_id / code, semester) so
                // sections from different semesters never merge into one card.
                final Map<String, _CourseGroup> grouped = {};
                for (final c in courses) {
                  final baseKey =
                      c['master_course_id']?.toString() ??
                      c['code']?.toString() ??
                      c['id'].toString();
                  final semKey = (c['semester'] ?? '').toString().trim().toLowerCase();
                  final groupKey = '$baseKey::$semKey';
                  if (!grouped.containsKey(groupKey)) {
                    grouped[groupKey] = _CourseGroup(
                      key: groupKey,
                      title: c['title'] ?? 'Untitled Course',
                      code: c['code'] ?? 'CODE',
                      semester: c['semester'] ?? 'Spring 2027',
                      isArchived: c['is_archived'] as bool? ?? false,
                      sections: [c],
                    );
                  } else {
                    grouped[groupKey]!.sections.add(c);
                  }
                }
                final courseGroups = grouped.values.toList();

                return SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.crossAxisExtent;
                    final crossAxisCount = width >= 1180
                        ? 3
                        : (width >= 720 ? 2 : 1);

                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        // Consistent card height accommodating multi-section chips across 360px-1920px.
                        mainAxisExtent: crossAxisCount == 1 ? 288 : 284,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final group = courseGroups[index];
                        return _CourseCard(
                          group: group,
                          isProf: isProf,
                          isDark: isDark,
                          onUnarchive: (isProf && group.isArchived)
                              ? (cids) async {
                                  try {
                                    for (final cid in cids) {
                                      await CourseRepository().unarchiveCourse(cid);
                                      ref.invalidate(courseDetailProvider(cid));
                                    }
                                    ref.invalidate(courseListProvider);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                        content: Text(
                                            'Course restored to active lists.'),
                                        backgroundColor: AppColors.verified,
                                      ));
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(SnackBar(
                                        content: Text(ErrorParser.parse(e)),
                                        backgroundColor:
                                            AppColors.feedbackRed,
                                      ));
                                    }
                                  }
                                }
                              : null,
                        );
                      }, childCount: courseGroups.length),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  final String label;
  final bool active;
  final bool isDark;
  final VoidCallback onTap;

  const _FilterTab({
    required this.label,
    required this.active,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF2648C8).withOpacity(0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active
                ? const Color(0xFF2648C8)
                : (isDark ? const Color(0xFF232935) : const Color(0xFFD5DAE4)),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.ibmPlexSans(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active
                ? const Color(0xFF2648C8)
                : (isDark ? const Color(0xFF98A2B3) : const Color(0xFF5A6271)),
          ),
        ),
      ),
    );
  }
}

class _CourseGroup {
  final String key;
  final String title;
  final String code;
  final String semester;
  final bool isArchived;
  final List<Map<String, dynamic>> sections;

  _CourseGroup({
    required this.key,
    required this.title,
    required this.code,
    required this.semester,
    required this.isArchived,
    required this.sections,
  });

  int get totalEnrollment => sections.fold(
    0,
    (sum, s) => sum + ((s['enrollment_count'] as num?)?.toInt() ?? 0),
  );
}

class _CourseCard extends StatefulWidget {
  final _CourseGroup group;
  final bool isProf;
  final bool isDark;
  final Future<void> Function(List<int> courseIds)? onUnarchive;

  const _CourseCard({
    required this.group,
    required this.isProf,
    required this.isDark,
    this.onUnarchive,
  });

  @override
  State<_CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<_CourseCard> {
  bool _hovered = false;

  void _showSectionPicker(BuildContext context) {
    final group = widget.group;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${group.code} • ${group.title}',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.t.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select a section (${group.semester})',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 13,
                  color: context.t.ink2,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: group.sections.length,
                  separatorBuilder: (_, __) => Divider(color: context.t.border, height: 1),
                  itemBuilder: (ctx, i) {
                    final sec = group.sections[i];
                    final secName = classLabel(sec);
                    final secProf = sec['professor_name'] as String? ?? 'Faculty Instructor';
                    final stuCount = (sec['enrollment_count'] as num?)?.toInt() ?? 0;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      title: Text(
                        '$secName • $secProf',
                        style: GoogleFonts.ibmPlexSans(
                          fontWeight: FontWeight.w600,
                          color: context.t.ink,
                        ),
                      ),
                      subtitle: Text(
                        '$stuCount student${stuCount == 1 ? '' : 's'}',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12.5,
                          color: context.t.ink2,
                        ),
                      ),
                      trailing: Icon(Icons.arrow_forward_rounded, size: 18, color: context.t.accentInk),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        context.go('/courses/${sec['id']}');
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final sections = group.sections;
    final primaryCourse = sections.first;
    final hasMultipleSections = sections.length > 1;
    final visibleSections = sections.take(2).toList();
    final overflowCount = sections.length - visibleSections.length;

    final surface = context.t.surface;
    final surfaceHover = context.t.surface2;
    final border = context.t.border;
    final inkPrimary = context.t.ink;
    final inkSecondary = context.t.ink2;

    final title = group.title;
    final code = group.code;
    final semester = group.semester;
    final isArchived = group.isArchived;

    // Collect distinct instructor names
    final instructors = sections
        .map((s) => s['professor_name'] as String?)
        .where(
          (name) =>
              name != null && name.trim().isNotEmpty && name != 'Instructor',
        )
        .toSet()
        .toList();
    final profDisplay = instructors.isNotEmpty
        ? instructors.join(', ')
        : (primaryCourse['professor_name'] ?? 'Faculty Instructor');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: hasMultipleSections
            ? () => _showSectionPicker(context)
            : () => context.go('/courses/${primaryCourse['id']}'),
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _hovered ? surfaceHover : surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _hovered ? context.t.accent.withOpacity(.7) : border,
              width: _hovered ? 1.4 : 1,
            ),
            boxShadow: _hovered ? context.t.shadowMd : context.t.shadowSm,
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Top meta chips
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: context.t.accentSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            code,
                            style: GoogleFonts.ibmPlexMono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: context.t.accentInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: context.t.accentSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              hasMultipleSections
                                  ? '${sections.length} Sections Active'
                                  : (primaryCourse['section'] ?? 'Section A'),
                              style: GoogleFonts.ibmPlexSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: context.t.accentInk,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isArchived && widget.onUnarchive != null) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () {
                        final archivedIds = sections
                            .where((s) => s['is_archived'] == true)
                            .map((s) => (s['id'] as num?)?.toInt())
                            .whereType<int>()
                            .toList();
                        if (archivedIds.isNotEmpty) {
                          widget.onUnarchive!(archivedIds);
                        } else {
                          final cid = (primaryCourse['id'] as num?)?.toInt();
                          if (cid != null) widget.onUnarchive!([cid]);
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.successGreen.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.successGreen.withOpacity(0.35),
                          ),
                        ),
                        child: Text(
                          'Unarchive',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.successGreen,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isArchived
                          ? const Color(0xFF64748B).withOpacity(0.12)
                          : const Color(0xFF2648C8).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isArchived ? 'Archived' : 'Active',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: isArchived
                            ? const Color(0xFF64748B)
                            : const Color(0xFF2648C8),
                      ),
                    ),
                  ),
                ],
              ),

              // Title & Semester
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: inkPrimary,
                      height: 1.18,
                      letterSpacing: -.55,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasMultipleSections
                        ? '$semester • Curriculum Master'
                        : '${classLabel(primaryCourse)}  •  $semester',
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 12.5,
                      color: inkSecondary,
                    ),
                  ),
                  if (hasMultipleSections) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ...visibleSections.map((sec) {
                          final secName = classLabel(sec);
                          final secProf = sec['professor_name'] as String? ?? '';
                          final chipLabel = secProf.isNotEmpty
                              ? '$secName • $secProf'
                              : secName;
                          return InkWell(
                            onTap: () => context.go('/courses/${sec['id']}'),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2648C8).withOpacity(0.08),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFF2648C8).withOpacity(0.2),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      chipLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.ibmPlexSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF2648C8),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 11,
                                    color: Color(0xFF2648C8),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                        if (overflowCount > 0)
                          InkWell(
                            onTap: () => _showSectionPicker(context),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2648C8).withOpacity(0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '+$overflowCount more',
                                style: GoogleFonts.ibmPlexSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF2648C8),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),

              // Footer: Instructor & Enrollment count
              Column(
                children: [
                  Divider(color: border, height: 1),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(
                              hasMultipleSections
                                  ? Icons.hub_outlined
                                  : Icons.person_outline_rounded,
                              size: 15,
                              color: inkSecondary,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                profDisplay,
                                style: GoogleFonts.ibmPlexSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: inkPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.people_alt_outlined,
                            size: 15,
                            color: const Color(0xFF2648C8),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            hasMultipleSections
                                ? '${group.totalEnrollment} students (${sections.length} sec)'
                                : '${primaryCourse['enrollment_count'] ?? 0} student${primaryCourse['enrollment_count'] == 1 ? '' : 's'}',
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CourseListError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final bool isDark;

  const _CourseListError({
    required this.message,
    required this.onRetry,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: AppColors.feedbackRed,
          ),
          const SizedBox(height: 12),
          Text(
            'Failed to load course list',
            style: GoogleFonts.ibmPlexSans(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: isDark ? AppColors.inkPrimary : AppColorsLight.inkTitle,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.ibmPlexSans(
              fontSize: 13,
              color: AppColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2648C8),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
