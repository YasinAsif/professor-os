import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../courses/data/course_repository.dart';
import '../../courses/data/course_labels.dart';
import '../../courses/providers/course_providers.dart';
import 'pending_approvals_tab.dart';
import 'user_management_screen.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;
    final inkSecondary = context.t.ink2;

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        elevation: 0,
        title: const ProfBreadcrumbs(
          items: [
            BreadcrumbItem(label: 'Home', path: '/admin'),
            BreadcrumbItem(label: 'Administrator Console'),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: MediaQuery.sizeOf(context).width < 680,
          tabAlignment: MediaQuery.sizeOf(context).width < 680
              ? TabAlignment.start
              : TabAlignment.fill,
          indicatorColor: context.t.accent,
          labelColor: context.t.accentInk,
          unselectedLabelColor: inkSecondary,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600, fontSize: 13.5),
          tabs: const [
            Tab(text: 'User Management'),
            Tab(text: 'Pending Approvals'),
            Tab(text: 'Semesters'),
            Tab(text: 'HEC Guidelines'),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('SYSTEM / CONTROL ROOM', style: GoogleFonts.ibmPlexMono(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1, color: context.t.accentInk)),
                  const SizedBox(height: 4),
                  Text('Keep the campus in rhythm.', style: GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: context.t.ink)),
                ])),
                Icon(Icons.tune_rounded, color: context.t.accentInk, size: 20),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [
                UserManagementTab(),
                PendingApprovalsTab(),
                AdminSemestersTab(),
                AdminHECTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AdminSemestersTab extends ConsumerWidget {
  const AdminSemestersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coursesAsync = ref.watch(courseListProvider);
    final tokens = context.t;

    return coursesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Failed to load semester summary: ${ErrorParser.parse(err)}',
                style: GoogleFonts.ibmPlexSans(color: AppColors.feedbackRed),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(courseListProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (data) {
        final courses = (data['courses'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();

        final Map<String, List<Map<String, dynamic>>> bySemester = {};
        for (final c in courses) {
          final sem = (c['semester'] as String?)?.trim().isNotEmpty == true
              ? (c['semester'] as String).trim()
              : 'Unassigned';
          bySemester.putIfAbsent(sem, () => []).add(c);
        }
        final semesters = bySemester.entries.toList();

        return ListView(
          padding: const EdgeInsets.all(24),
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
                      'Academic Semesters',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Live section and enrollment totals aggregated across all offerings.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 13,
                        color: tokens.ink2,
                      ),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: () => context.go('/courses'),
                  icon: const Icon(Icons.menu_book_rounded, size: 18),
                  label: const Text('View Courses'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tokens.accent,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (semesters.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.border),
                ),
                child: Text(
                  'No course offerings found yet. Create a course to initialize a semester.',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 14,
                    color: tokens.ink2,
                  ),
                ),
              )
            else
              ...semesters.map((entry) {
                final semName = entry.key;
                final list = entry.value;
                final activeCount =
                    list.where((c) => c['is_archived'] != true).length;
                final archivedCount = list.length - activeCount;
                final totalStudents = list.fold<int>(
                  0,
                  (sum, c) =>
                      sum + ((c['enrollment_count'] as num?)?.toInt() ?? 0),
                );
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              semName,
                              style: GoogleFonts.ibmPlexSans(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: tokens.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$activeCount active sections • $archivedCount archived • $totalStudents enrolled students',
                              style: GoogleFonts.ibmPlexSans(
                                fontSize: 13,
                                color: tokens.ink2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => context.go('/courses'),
                        child: const Text('View Courses'),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}

class AdminHECTab extends ConsumerStatefulWidget {
  const AdminHECTab({super.key});
  @override
  ConsumerState<AdminHECTab> createState() => _AdminHECTabState();
}

class _AdminHECTabState extends ConsumerState<AdminHECTab> {
  final _repo = CourseRepository();
  bool _loadingParity = false;
  String? _parityError;
  List<Map<String, dynamic>> _parityReports = [];
  bool _fetchedOnce = false;

  Future<void> _loadParityReports(List<Map<String, dynamic>> courses) async {
    if (_loadingParity) return;
    final masterIds = <int>{};
    final countByMaster = <int, int>{};
    for (final c in courses) {
      if (c['is_archived'] == true) continue;
      final mid = (c['master_course_id'] as num?)?.toInt();
      if (mid != null) {
        countByMaster[mid] = (countByMaster[mid] ?? 0) + 1;
        if ((countByMaster[mid] ?? 0) >= 2) {
          masterIds.add(mid);
        }
      }
    }
    if (masterIds.isEmpty) {
      if (mounted) {
        setState(() {
          _parityReports = [];
          _parityError = null;
          _fetchedOnce = true;
        });
      }
      return;
    }

    setState(() {
      _loadingParity = true;
      _parityError = null;
    });
    try {
      final results = await Future.wait(
        masterIds.map((id) => _repo.getMasterCourseParity(id)),
      );
      if (mounted) {
        setState(() {
          _parityReports = results;
          _loadingParity = false;
          _fetchedOnce = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _parityError =
              'Unable to load cross-section parity: ${ErrorParser.parse(e)}';
          _loadingParity = false;
          _fetchedOnce = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.t;
    final coursesAsync = ref.watch(courseListProvider);

    coursesAsync.whenData((data) {
      if (!_fetchedOnce && !_loadingParity) {
        final courses = (data['courses'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_fetchedOnce) {
            _loadParityReports(courses);
          }
        });
      }
    });

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          'HEC Assessment Policy & Cross-Section Parity',
          style: GoogleFonts.ibmPlexSans(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Enforced university weightage rules, HEC quality tiers, and live multi-section grading parity.',
          style: GoogleFonts.ibmPlexSans(fontSize: 13, color: tokens.ink2),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enforced Weightage Split (100 Marks)',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: const [
                  _PolicyPill(label: 'Internal (Quizzes + Assignments + Project)', value: 'Max 30%'),
                  _PolicyPill(label: 'Midterm Exam (Short/Long, max 4 Qs)', value: '20% Fixed'),
                  _PolicyPill(label: 'Final Exam (Short/Long, max 5 Qs)', value: '50% Fixed'),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'HEC Quality Compliance Scale',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'W: 80–100% (World Class)  •  X: 60–79% (Acceptable)  •  Y: 40–59% (Needs Improvement)  •  Z: <40% (Below Standard)',
                style: GoogleFonts.ibmPlexMono(
                  fontSize: 12,
                  color: tokens.ink2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Multi-Section Parity Monitor',
              style: GoogleFonts.ibmPlexSans(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            TextButton.icon(
              onPressed: () {
                final data = coursesAsync.valueOrNull;
                final courses = (data?['courses'] as List<dynamic>? ?? [])
                    .whereType<Map<String, dynamic>>()
                    .toList();
                _fetchedOnce = false;
                _loadParityReports(courses);
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Refresh Parity'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_loadingParity)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_parityError != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.feedbackRed),
            ),
            child: Text(
              _parityError!,
              style: GoogleFonts.ibmPlexSans(color: AppColors.feedbackRed),
            ),
          )
        else if (_parityReports.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.border),
            ),
            child: Text(
              'No multi-section master courses active right now. Parity alerts appear automatically when 2+ sections share a Master Course.',
              style: GoogleFonts.ibmPlexSans(fontSize: 13, color: tokens.ink2),
            ),
          )
        else
          ..._parityReports.map((report) {
            final warn = report['parity_warning'] == true;
            final spread = (report['max_mean_spread'] as num?)?.toDouble() ?? 0.0;
            final sections = (report['sections'] as List<dynamic>? ?? [])
                .whereType<Map<String, dynamic>>()
                .toList();
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: warn ? AppColors.feedbackRed : tokens.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${report['code']} – ${report['title']}',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: warn
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          warn
                              ? 'Parity Alert: ${spread.toStringAsFixed(1)}% spread'
                              : 'Spread: ${spread.toStringAsFixed(1)}%',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: warn
                                ? const Color(0xFF991B1B)
                                : const Color(0xFF166534),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...sections.map((s) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${classLabel(s)} (${s['semester']}) • ${s['professor_name']}',
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                            ),
                          ),
                          Text(
                            'Mean ${s['mean']}%  •  HEC ${s['hec_grade']}  •  ${s['at_risk_count']} at-risk',
                            style: GoogleFonts.ibmPlexMono(
                              fontSize: 12,
                              color: tokens.ink2,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _PolicyPill extends StatelessWidget {
  final String label;
  final String value;

  const _PolicyPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final tokens = context.t;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.ibmPlexSans(fontSize: 12.5, color: tokens.ink2),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: GoogleFonts.ibmPlexMono(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.accentInk,
            ),
          ),
        ],
      ),
    );
  }
}

