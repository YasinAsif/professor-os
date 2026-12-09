/// ProfessorOS – Analytics Dashboard (M-07).

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/api_constants.dart';
import '../../../core/utils/error_parser.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/avatar_helper.dart';
import '../../../shared/widgets/prof_shimmer.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../../shared/widgets/assessment_weightage_donut.dart';
import '../providers/analytics_provider.dart';

class AnalyticsDashboardScreen extends ConsumerWidget {
  final int courseId;
  const AnalyticsDashboardScreen({super.key, required this.courseId});

  Future<void> _exportReport(BuildContext context) async {
    final token = await DioClient.getAccessToken();
    if (token == null) return;
    final url = Uri.parse(
        '${ApiConstants.baseUrl}/courses/$courseId/analytics/pdf?token=$token');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not trigger report download.'),
            backgroundColor: AppColors.dangerRose,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;

    final asyncData = ref.watch(analyticsDashboardProvider(courseId));
    final compact = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        elevation: 0,
        title: ProfBreadcrumbs(
          items: [
            const BreadcrumbItem(label: 'Courses', path: '/courses'),
            BreadcrumbItem(label: 'Course', path: '/courses/$courseId'),
            const BreadcrumbItem(label: 'Cohort Intelligence'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Analytics',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () async {
              try {
                await ref
                    .read(analyticsRepositoryProvider)
                    .refreshAnalytics(courseId);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ErrorParser.parse(e)),
                    backgroundColor: AppColors.dangerRose,
                  ));
                }
              }
              ref.invalidate(analyticsDashboardProvider(courseId));
            },
          ),
          Builder(
            builder: (context) {
              return Padding(
                padding: EdgeInsets.only(right: compact ? 8 : 24),
                child: compact
                    ? IconButton(
                        tooltip: 'Export Report',
                        icon: const Icon(Icons.picture_as_pdf),
                        onPressed: () => _exportReport(context),
                      )
                    : ElevatedButton.icon(
                        icon: const Icon(Icons.picture_as_pdf, size: 18),
                        label: Text('Export Report',
                            style:
                                GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600)),
                        onPressed: () => _exportReport(context),
                      ),
              );
            },
          ),
        ],
      ),
      body: asyncData.when(
        loading: () => ListView(
          padding: const EdgeInsets.all(24),
          children: [
            ProfShimmer.card(height: 120),
            const SizedBox(height: 24),
            ProfShimmer.card(height: 300),
            const SizedBox(height: 24),
            ProfShimmer.card(height: 300),
          ],
        ),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Unable to load analytics. ${ErrorParser.parse(e)}',
                  style: const TextStyle(color: AppColors.dangerRose)),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () =>
                    ref.invalidate(analyticsDashboardProvider(courseId)),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try Again'),
              ),
            ],
          ),
        ),
        data: (data) {
          if (data['total_students'] == 0 &&
              (data['distribution'] as List).isEmpty) {
            return Center(
              child: Text(
                'No approved grades yet. Analytics will appear after the first submission is graded.',
                style: GoogleFonts.ibmPlexSans(color: AppColors.textSecondary),
              ),
            );
          }

          return SingleChildScrollView(
            padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth > 900;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 26),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('COHORT / LIVE READOUT', style: GoogleFonts.ibmPlexMono(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1, color: context.t.accentInk)),
                                const SizedBox(height: 10),
                                Text('Course pulse.', style: GoogleFonts.ibmPlexSans(fontSize: compact ? 34 : 42, fontWeight: FontWeight.w800, letterSpacing: -1.7, color: context.t.ink)),
                                const SizedBox(height: 6),
                                Text('A clear read on progress, spread, and students who may need support.', style: GoogleFonts.ibmPlexSans(fontSize: 14, color: context.t.ink2)),
                              ],
                            ),
                          ),
                          if (!compact)
                            Text(
                              data['semester']?.toString().trim().isNotEmpty == true
                                  ? data['semester'].toString().toUpperCase()
                                  : 'ACTIVE TERM',
                              style: GoogleFonts.ibmPlexMono(fontSize: 10, color: context.t.ink2),
                            ),
                        ],
                      ),
                    ),
                    // Top Metric Cards Row
                    _KPIMetricRow(data: data, isDesktop: isDesktop),
                    const SizedBox(height: 24),

                    // HEC OBE Grade Component Breakdown (Midterm /20, Final /50, Internal /30, Total /100)
                    _AssessmentComponentBreakdownRow(data: data, isDesktop: isDesktop),
                    const SizedBox(height: 24),

                    // Middle Row: Distribution & Radar
                    if (isDesktop)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              flex: 3,
                              child:
                                  _HistogramPanel(data: data['distribution'])),
                          const SizedBox(width: 24),
                          Expanded(
                              flex: 2,
                              child:
                                  _RadarPanel(data: data['criterion_scores'])),
                        ],
                      )
                    else ...[
                      _HistogramPanel(data: data['distribution']),
                      const SizedBox(height: 24),
                      _RadarPanel(data: data['criterion_scores']),
                    ],
                    const SizedBox(height: 24),

                    // Bottom Row: Cohort Trend & Weightage / At-Risk
                    if (isDesktop)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              flex: 3,
                              child: _TrendPanel(data: data['cohort_trend'])),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 2,
                            child: Column(
                              children: [
                                _WeightagePanel(data: data),
                                const SizedBox(height: 24),
                                _AtRiskPanel(
                                    courseId: courseId,
                                    students: data['at_risk_students'],
                                    initialThreshold:
                                        (data['at_risk_threshold'] as num?)
                                                ?.toDouble() ??
                                            40.0),
                              ],
                            ),
                          ),
                        ],
                      )
                    else ...[
                      _TrendPanel(data: data['cohort_trend']),
                      const SizedBox(height: 24),
                      _WeightagePanel(data: data),
                      const SizedBox(height: 24),
                      _AtRiskPanel(
                          courseId: courseId,
                          students: data['at_risk_students'],
                          initialThreshold:
                              (data['at_risk_threshold'] as num?)?.toDouble() ??
                                  40.0),
                    ],
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _KPIMetricRow extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool isDesktop;
  const _KPIMetricRow({required this.data, required this.isDesktop});

  @override
  Widget build(BuildContext context) {
    final mean = (data['mean'] as num?)?.toStringAsFixed(1) ?? '0.0';
    final median = (data['median'] as num?)?.toStringAsFixed(1) ?? '0.0';
    final total = data['total_students']?.toString() ?? '0';

    final studentsList = (data['at_risk_students'] as List? ?? []);
    final seen = <dynamic>{};
    final uniqueAtRiskCount = studentsList
        .where((s) => seen.add(s['student_id'] ?? s['student_name']))
        .length;

    final cards = [
      _KPICard(
        title: 'Class Average',
        value: '$mean%',
        subtitle: 'Overall Mean Score',
      ),
      _KPICard(
        title: 'Median Score',
        value: '$median%',
        subtitle: '50th Percentile Benchmark',
      ),
      _KPICard(
        title: 'Total Enrolled',
        value: total,
        subtitle: 'Active Cohort Students',
      ),
      _KPICard(
        title: 'At-Risk Students',
        value: uniqueAtRiskCount.toString(),
        subtitle:
            uniqueAtRiskCount == 0 ? 'Optimal Status' : 'Requires Intervention',
      ),
    ];

    if (isDesktop) {
      return Container(
        decoration: const BoxDecoration(
            border: Border(
          top: BorderSide(color: AppColors.marginRule),
          bottom: BorderSide(color: AppColors.marginRule),
        )),
        child: Row(
          children: cards
              .asMap()
              .entries
              .map((e) => Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          right: e.key == cards.length - 1
                              ? BorderSide.none
                              : const BorderSide(color: AppColors.marginRule),
                        ),
                      ),
                      child: e.value,
                    ),
                  ))
              .toList(),
        ),
      );
    } else {
      return Column(
        children: cards
            .map((c) => Container(
                  decoration: const BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: AppColors.marginRule))),
                  child: c,
                ))
            .toList(),
      );
    }
  }
}

class _KPICard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  const _KPICard({
    required this.title,
    required this.value,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title.toUpperCase(),
                  style: GoogleFonts.ibmPlexMono(
                      fontSize: 12,
                      color: AppColors.inkSecondary,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 16),
          Text(value,
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 32,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 13, color: AppColors.inkSecondary)),
        ],
      ),
    );
  }
}

class _HistogramPanel extends StatelessWidget {
  final List<dynamic> data;
  const _HistogramPanel({required this.data});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const SizedBox.shrink();

    final barGroups = data.asMap().entries.map((e) {
      final idx = e.key;
      final bucket = e.value;
      final count = (bucket['count'] as num).toDouble();
      return BarChartGroupData(
        x: idx,
        barRods: [
          BarChartRodData(
            toY: count,
            color: AppColors.inkPrimary,
            width: 36,
            borderRadius: BorderRadius.zero,
          ),
        ],
        showingTooltipIndicators: count > 0 ? [0] : [],
      );
    }).toList();

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.marginRule),
          right: BorderSide(color: AppColors.marginRule),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Grade Distribution',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary)),
          Text('Normal curve & student frequency analysis',
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: AppColors.inkSecondary)),
          const SizedBox(height: 32),
          SizedBox(
            height: 250,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                barGroups: barGroups,
                titlesData: FlTitlesData(
                  show: true,
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (val, meta) {
                        final idx = val.toInt();
                        if (idx >= 0 && idx < data.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Text(data[idx]['label'],
                                style: GoogleFonts.ibmPlexSans(
                                    fontSize: 12, fontWeight: FontWeight.w500)),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (val, meta) => Text('${val.toInt()}',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 11, color: AppColors.textSecondary)),
                    ),
                  ),
                  topTitles:
                      AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles:
                      AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (v) =>
                        FlLine(color: AppColors.border, strokeWidth: 0.5)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarPanel extends StatelessWidget {
  final Map<String, dynamic> data;
  const _RadarPanel({required this.data});

  @override
  Widget build(BuildContext context) {
    // Shorten long key titles for radar display to prevent clipping
    String shortenLabel(String name) {
      if (name.length > 12) {
        final words = name.split(' ');
        if (words.length > 1) {
          return '${words[0]}\n${words.skip(1).join(' ')}'; // Split into 2 lines
        }
        return '${name.substring(0, 10)}..';
      }
      return name;
    }

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.marginRule),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Rubric Competency',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary)),
          Text('Learning Outcome Mastery',
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: AppColors.inkSecondary)),
          const SizedBox(height: 24),
          if (data.keys.length < 3)
            const SizedBox(
              height: 250,
              child: Center(
                  child: Text('Add more criteria to render radar chart.',
                      style: TextStyle(color: AppColors.textSecondary))),
            )
          else
            SizedBox(
              height: 250,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: RadarChart(
                  RadarChartData(
                    radarShape: RadarShape.polygon,
                    tickCount: 4,
                    ticksTextStyle: const TextStyle(color: Colors.transparent),
                    titlePositionPercentageOffset: 0.15,
                    getTitle: (index, angle) => RadarChartTitle(
                      text: shortenLabel(data.keys.elementAt(index)),
                      angle: 0,
                    ),
                    dataSets: [
                      RadarDataSet(
                        fillColor: AppColors.primaryIndigo.withOpacity(0.20),
                        borderColor: AppColors.primaryIndigo,
                        borderWidth: 2,
                        entryRadius: 4,
                        dataEntries: data.values
                            .map(
                                (v) => RadarEntry(value: (v as num).toDouble()))
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WeightagePanel extends StatelessWidget {
  final Map<String, dynamic> data;
  const _WeightagePanel({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.marginRule),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Assessment Weightage',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary)),
          Text('Grading breakdown policy',
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: AppColors.inkSecondary)),
          const SizedBox(height: 16),
          AssessmentWeightageDonut(
            quiz: data['quiz_weight'],
            assignment: data['assignment_weight'],
            midterm: data['midterm_weight'],
            finalExam: data['final_weight'],
          ),
        ],
      ),
    );
  }
}

class _AtRiskPanel extends ConsumerStatefulWidget {
  final int courseId;
  final List<dynamic> students;
  final double initialThreshold;
  const _AtRiskPanel({
    required this.courseId,
    required this.students,
    this.initialThreshold = 40.0,
  });

  @override
  ConsumerState<_AtRiskPanel> createState() => _AtRiskPanelState();
}

class _AtRiskPanelState extends ConsumerState<_AtRiskPanel> {
  late double _threshold;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _threshold = widget.initialThreshold;
  }

  @override
  void didUpdateWidget(covariant _AtRiskPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialThreshold != widget.initialThreshold && !_isRefreshing) {
      _threshold = widget.initialThreshold;
    }
  }

  Future<void> _applyThreshold() async {
    setState(() => _isRefreshing = true);
    try {
      final repo = ref.read(analyticsRepositoryProvider);
      await repo.refreshAnalytics(widget.courseId, threshold: _threshold);
      ref.invalidate(analyticsDashboardProvider(widget.courseId));
    } finally {
      setState(() => _isRefreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seen = <dynamic>{};
    final uniqueStudents = widget.students.where((s) {
      final key = s['student_id'] ?? s['student_name'];
      return seen.add(key);
    }).toList();

    return Container(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('At-Risk Students',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary)),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: AppColors.feedbackRed.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(4)),
                child: Text('ACTION REQUIRED',
                    style: GoogleFonts.ibmPlexMono(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.feedbackRed)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Configure Threshold: ${_threshold.toInt()}%',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 12, color: AppColors.inkSecondary)),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: _threshold,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  activeColor: AppColors.primaryIndigo,
                  label: '${_threshold.toInt()}%',
                  onChanged: (val) => setState(() => _threshold = val),
                  onChangeEnd: (val) => _applyThreshold(),
                ),
              ),
              if (_isRefreshing)
                const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 16),
          if (uniqueStudents.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No students currently at risk ✅',
                    style: TextStyle(
                        color: AppColors.verified,
                        fontWeight: FontWeight.w500)),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: uniqueStudents.length,
              separatorBuilder: (_, __) =>
                  const Divider(color: AppColors.marginRule, height: 1),
              itemBuilder: (context, index) {
                final s = uniqueStudents[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor:
                            AvatarHelper.colorFor(s['student_name']),
                        radius: 18,
                        child: Text(AvatarHelper.initialsFor(s['student_name']),
                            style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s['student_name'],
                                style: GoogleFonts.ibmPlexSans(
                                    fontWeight: FontWeight.w600, fontSize: 14)),
                            Text(s['reason'],
                                style: GoogleFonts.ibmPlexMono(
                                    color: AppColors.feedbackRed,
                                    fontSize: 12)),
                          ],
                        ),
                      ),
                      Text(
                        '${(s['average_score'] as num).toStringAsFixed(1)}%',
                        style: GoogleFonts.ibmPlexMono(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.feedbackRed),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _TrendPanel extends StatelessWidget {
  final List<dynamic> data;
  const _TrendPanel({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(color: AppColors.marginRule),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cohort Trend',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkPrimary)),
          Text('Average student progression over time',
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: AppColors.inkSecondary)),
          const SizedBox(height: 32),
          if (data.isEmpty)
            const SizedBox(
              height: 250,
              child: Center(
                  child: Text('Not enough data for trend line.',
                      style: TextStyle(color: AppColors.textSecondary))),
            )
          else
            SizedBox(
              height: 250,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (v) =>
                        FlLine(color: AppColors.border, strokeWidth: 0.5),
                  ),
                  titlesData: FlTitlesData(
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: data.length > 5
                            ? (data.length / 5).ceilToDouble()
                            : 1.0,
                        getTitlesWidget: (val, meta) {
                          final idx = val.toInt();
                          if (idx >= 0 && idx < data.length) {
                            String title = data[idx]['assignment_title'] ?? '';
                            // Shorten common words to prevent overlap
                            title = title.replaceAll(
                                RegExp(r'Assignment', caseSensitive: false),
                                'Asg');
                            title = title.replaceAll(
                                RegExp(r'Quiz', caseSensitive: false), 'Qz');
                            title = title.replaceAll(
                                RegExp(r'Midterm', caseSensitive: false),
                                'Mid');
                            if (title.length > 8)
                              title = '${title.substring(0, 6)}..';

                            return Padding(
                              padding: const EdgeInsets.only(top: 8.0),
                              child: Text(title,
                                  style: GoogleFonts.ibmPlexSans(
                                      fontSize: 10,
                                      color: AppColors.textSecondary,
                                      fontWeight: FontWeight.w500)),
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        getTitlesWidget: (val, meta) => Text('${val.toInt()}%',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 10, color: AppColors.textSecondary)),
                      ),
                    ),
                    topTitles:
                        AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles:
                        AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  minY: 0,
                  maxY: 100,
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: data
                          .asMap()
                          .entries
                          .map((e) => FlSpot(e.key.toDouble(),
                              (e.value['average_score'] as num).toDouble()))
                          .toList(),
                      isCurved: true,
                      color: AppColors.primaryIndigo,
                      barWidth: 3.5,
                      isStrokeCapRound: true,
                      dotData: FlDotData(show: true),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primaryIndigo.withOpacity(0.25),
                            AppColors.primaryIndigo.withOpacity(0.01),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}


class _AssessmentComponentBreakdownRow extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool isDesktop;
  const _AssessmentComponentBreakdownRow({required this.data, required this.isDesktop});

  @override
  Widget build(BuildContext context) {
    final mid = (data['midterm_score'] as num?)?.toDouble() ?? 0.0;
    final fin = (data['final_score'] as num?)?.toDouble() ?? 0.0;
    final intScore = (data['internal_score'] as num?)?.toDouble() ?? 0.0;
    final total = (data['total_score'] as num?)?.toDouble() ?? 0.0;

    final cards = [
      _ComponentCard(
        title: 'Midterm Average',
        value: '${mid.toStringAsFixed(1)} / 20',
        subtitle: 'Max 20 marks (Fixed)',
        color: const Color(0xFF2648C8),
      ),
      _ComponentCard(
        title: 'Final Exam Average',
        value: '${fin.toStringAsFixed(1)} / 50',
        subtitle: 'Max 50 marks (Fixed)',
        color: const Color(0xFF2648C8),
      ),
      _ComponentCard(
        title: 'Internal Combined',
        value: '${intScore.toStringAsFixed(1)} / 30',
        subtitle: 'Quiz, Assign, Proj (Max 30)',
        color: const Color(0xFFF59E0B),
      ),
      _ComponentCard(
        title: 'Total OBE Score',
        value: '${total.toStringAsFixed(1)} / 100',
        subtitle: 'Composite Average (Max 100)',
        color: const Color(0xFF2648C8),
      ),
    ];

    if (isDesktop) {
      return Container(
        decoration: BoxDecoration(
          color: AppColors.bgSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.marginRule),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                'HEC OBE Grade Component Breakdown (Cohort Average)',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: cards
                  .map((c) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: c,
                        ),
                      ))
                  .toList(),
            ),
          ],
        ),
      );
    } else {
      return Column(
        children: cards
            .map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: c,
                ))
            .toList(),
      );
    }
  }
}

class _ComponentCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color color;
  const _ComponentCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(),
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 11,
                  color: color,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(value,
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          Text(subtitle,
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 11, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

