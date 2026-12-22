import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/professor_tokens.dart';
import '../../data/course_labels.dart';

/// Cross-course Professor Command Center banner displaying live grading,
/// appeal, and proctoring queues with responsive KPI & quick-action controls.
class ProfessorCommandCenter extends StatefulWidget {
  final Map<String, dynamic> dashboardData;
  final List<Map<String, dynamic>> activeCourses;
  final void Function(int courseId, int assignmentId) onOpenAssignment;
  final void Function(int courseId) onNewAssessment;
  final void Function(int courseId) onOpenAnalytics;

  const ProfessorCommandCenter({
    super.key,
    required this.dashboardData,
    required this.activeCourses,
    required this.onOpenAssignment,
    required this.onNewAssessment,
    required this.onOpenAnalytics,
  });

  @override
  State<ProfessorCommandCenter> createState() => _ProfessorCommandCenterState();
}

class _ProfessorCommandCenterState extends State<ProfessorCommandCenter> {
  bool _collapsed = false;

  Future<void> _pickCourseAndRun(
    BuildContext context,
    String sheetTitle,
    void Function(int courseId) callback,
  ) async {
    if (widget.activeCourses.isEmpty) return;
    if (widget.activeCourses.length == 1) {
      final cid = (widget.activeCourses.first['id'] as num?)?.toInt();
      if (cid != null) callback(cid);
      return;
    }

    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.t.surface,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  sheetTitle,
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.t.ink,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.activeCourses.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: context.t.border),
                  itemBuilder: (_, i) {
                    final c = widget.activeCourses[i];
                    final cid = (c['id'] as num?)?.toInt();
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: context.t.accentSoft,
                        child: Text(
                          (c['code']?.toString() ?? 'CS').characters.take(3).string,
                          style: GoogleFonts.ibmPlexMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: context.t.accentInk,
                          ),
                        ),
                      ),
                      title: Text(
                        c['title']?.toString() ?? 'Course',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.ibmPlexSans(
                          fontWeight: FontWeight.w600,
                          color: context.t.ink,
                        ),
                      ),
                      subtitle: Text(
                        '${c['code'] ?? ''} • ${classLabel(c)} • ${c['semester'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          color: context.t.ink2,
                        ),
                      ),
                      onTap: cid == null ? null : () => Navigator.pop(ctx, cid),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) callback(selected);
  }

  @override
  Widget build(BuildContext context) {
    final stats =
        (widget.dashboardData['stats'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
    final gradingQueue =
        (widget.dashboardData['grading_queue'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    final appealsQueue =
        (widget.dashboardData['pending_appeals_queue'] as List<dynamic>? ??
                const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    final examQueue =
        (widget.dashboardData['flagged_exams_queue'] as List<dynamic>? ??
                const [])
            .whereType<Map<String, dynamic>>()
            .toList();

    final pendingGrading = (stats['pending_submissions'] as num?)?.toInt() ?? 0;
    final openAppeals = (stats['pending_appeals'] as num?)?.toInt() ?? 0;
    final flaggedExams = (stats['flagged_attempts'] as num?)?.toInt() ?? 0;
    final liveExams = (stats['live_exams'] as num?)?.toInt() ?? 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: context.t.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.dashboard_customize_rounded,
                      size: 18,
                      color: context.t.accentInk,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'COMMAND CENTER  /  LIVE QUEUE',
                          style: GoogleFonts.ibmPlexMono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: context.t.accentInk,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Cross-Course Action Queue',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: context.t.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.activeCourses.isNotEmpty) ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.add_task_rounded, size: 16),
                      label: const Text('New Assessment'),
                      style: FilledButton.styleFrom(
                        backgroundColor: context.t.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                      ),
                      onPressed: () => _pickCourseAndRun(
                        context,
                        'Select Course for New Assessment',
                        widget.onNewAssessment,
                      ),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.insights_rounded, size: 16),
                      label: const Text('Analytics'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.t.ink,
                        side: BorderSide(color: context.t.border2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                      ),
                      onPressed: () => _pickCourseAndRun(
                        context,
                        'Select Course Analytics',
                        widget.onOpenAnalytics,
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: _collapsed
                        ? 'Expand Command Center'
                        : 'Collapse Command Center',
                    icon: Icon(
                      _collapsed
                          ? Icons.expand_more_rounded
                          : Icons.expand_less_rounded,
                      color: context.t.ink2,
                    ),
                    onPressed: () => setState(() => _collapsed = !_collapsed),
                  ),
                ],
              ),
            ],
          ),
          if (!_collapsed) ...[
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, kpiBox) {
                final kpis = [
                  _CommandKpiTile(
                    label: 'Pending Grading',
                    value: '$pendingGrading',
                    tone: pendingGrading > 0
                        ? context.t.warnInk
                        : context.t.passInk,
                  ),
                  _CommandKpiTile(
                    label: 'Open Appeals',
                    value: '$openAppeals',
                    tone:
                        openAppeals > 0 ? context.t.critInk : context.t.passInk,
                  ),
                  _CommandKpiTile(
                    label: 'Flagged Exams',
                    value: '$flaggedExams',
                    tone: flaggedExams > 0
                        ? context.t.critInk
                        : context.t.passInk,
                  ),
                  _CommandKpiTile(
                    label: 'Live Sessions',
                    value: '$liveExams',
                    tone: liveExams > 0 ? context.t.accentInk : context.t.ink2,
                  ),
                ];

                if (kpiBox.maxWidth >= 860) {
                  return Row(
                    children: [
                      Expanded(child: kpis[0]),
                      const SizedBox(width: 10),
                      Expanded(child: kpis[1]),
                      const SizedBox(width: 10),
                      Expanded(child: kpis[2]),
                      const SizedBox(width: 10),
                      Expanded(child: kpis[3]),
                    ],
                  );
                }
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: kpis[0]),
                        const SizedBox(width: 10),
                        Expanded(child: kpis[1]),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: kpis[2]),
                        const SizedBox(width: 10),
                        Expanded(child: kpis[3]),
                      ],
                    ),
                  ],
                );
              },
            ),
            if (gradingQueue.isNotEmpty ||
                appealsQueue.isNotEmpty ||
                examQueue.isNotEmpty) ...[
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, qBox) {
                  final panes = <Widget>[
                    if (gradingQueue.isNotEmpty)
                      _QueueSectionCard(
                        title: 'Grading Queue',
                        icon: Icons.rate_review_outlined,
                        accentColor: context.t.warnInk,
                        items: gradingQueue,
                        badgeBuilder: (item) =>
                            '${item['pending_count']} pending',
                        onTap: widget.onOpenAssignment,
                      ),
                    if (appealsQueue.isNotEmpty)
                      _QueueSectionCard(
                        title: 'Open Grade Appeals',
                        icon: Icons.gavel_rounded,
                        accentColor: context.t.critInk,
                        items: appealsQueue,
                        badgeBuilder: (item) =>
                            '${item['pending_appeals']} open',
                        onTap: widget.onOpenAssignment,
                      ),
                    if (examQueue.isNotEmpty)
                      _QueueSectionCard(
                        title: 'Proctored Exams',
                        icon: Icons.shield_outlined,
                        accentColor: context.t.accentInk,
                        items: examQueue,
                        badgeBuilder: (item) {
                          final flagged =
                              (item['flagged_count'] as num?)?.toInt() ?? 0;
                          final active =
                              (item['active_count'] as num?)?.toInt() ?? 0;
                          return flagged > 0
                              ? '$flagged flagged'
                              : '$active live';
                        },
                        onTap: widget.onOpenAssignment,
                      ),
                  ];

                  if (qBox.maxWidth >= 900 && panes.length > 1) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < panes.length; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          Expanded(child: panes[i]),
                        ],
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (int i = 0; i < panes.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        panes[i],
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _CommandKpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color tone;

  const _CommandKpiTile({
    required this.label,
    required this.value,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.t.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.ibmPlexSans(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: tone,
                letterSpacing: -0.6,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.ibmPlexSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.t.ink2,
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueSectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accentColor;
  final List<Map<String, dynamic>> items;
  final String Function(Map<String, dynamic>) badgeBuilder;
  final void Function(int courseId, int assignmentId) onTap;

  const _QueueSectionCard({
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.items,
    required this.badgeBuilder,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.t.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: context.t.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...items.take(3).map((item) {
            final cid = (item['course_id'] as num?)?.toInt();
            final aid = (item['assignment_id'] as num?)?.toInt();
            return InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: (cid != null && aid != null) ? () => onTap(cid, aid) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item['assignment_title']?.toString() ?? 'Assessment',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: context.t.ink,
                            ),
                          ),
                          Text(
                            item['course_code']?.toString().isNotEmpty == true
                                ? '${item['course_code']} • ${item['course_title'] ?? ''}'
                                : (item['course_title']?.toString() ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 11,
                              color: context.t.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: accentColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeBuilder(item),
                        style: GoogleFonts.ibmPlexMono(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
