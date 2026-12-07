import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/professor_tokens.dart';
import '../../../../shared/widgets/prof_badge.dart';
import '../../../../shared/widgets/prof_card.dart';

class RecentFeedbackWidget extends StatelessWidget {
  final List<Map<String, dynamic>> feedbackItems;

  const RecentFeedbackWidget({super.key, required this.feedbackItems});

  @override
  Widget build(BuildContext context) {
    if (feedbackItems.isEmpty) {
      return const SizedBox.shrink();
    }
    final tokens = context.t;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recent Instructor Feedback',
          style: GoogleFonts.ibmPlexSans(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: tokens.ink,
          ),
        ),
        const SizedBox(height: 12),
        ...feedbackItems.map((fb) {
          final courseId = fb['course_id'] as int? ?? 1;
          final assignmentId = fb['assignment_id'] as int? ?? 1;
          final title = fb['assignment_title'] as String? ?? 'Assignment';
          final courseCode = fb['course_code'] as String? ?? 'CS-101';
          final rawScore = fb['score'];
          final scoreLabel = rawScore != null ? '$rawScore pts' : 'Pending';
          final comment = fb['comment'] as String? ?? '';
          final dateStr = fb['date_label'] as String? ?? 'Recently';

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.sm),
              onTap: () => context.go('/courses/$courseId/assignments/$assignmentId'),
              child: ProfCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: tokens.passBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.rate_review_outlined,
                            color: tokens.passInk, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.ink),
                            ),
                            Text(
                              '$courseCode • Graded $dateStr',
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: 12, color: tokens.ink2),
                            ),
                          ],
                        ),
                      ),
                      ProfBadge(
                        label: scoreLabel,
                        color: rawScore != null ? tokens.accent : tokens.warnInk,
                      ),
                    ],
                  ),
                  if (comment.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(Radii.sm),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Text(
                        '"$comment"',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                          color: tokens.ink,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => context
                          .go('/courses/$courseId/assignments/$assignmentId'),
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      label: Text('View Details',
                          style: GoogleFonts.ibmPlexSans(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          );
        }),
      ],
    );
  }
}

