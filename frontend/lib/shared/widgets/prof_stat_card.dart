import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/professor_tokens.dart';

class ProfStatCard extends StatelessWidget {
  final String value;
  final String label;
  final String? delta;
  final bool deltaPositive;
  final Color? accentColor;

  const ProfStatCard({
    super.key,
    required this.value,
    required this.label,
    this.delta,
    this.deltaPositive = true,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.t;
    final topBorderColor = accentColor ?? tokens.border2;
    final bgColor = tokens.surface;
    final borderColor = tokens.border;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppRadius.r8),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Semantic top border
          Container(
            height: 2,
            width: 32,
            color: topBorderColor,
            margin: const EdgeInsets.only(bottom: 16),
          ),
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.ibmPlexSans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: tokens.ink2,
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: GoogleFonts.ibmPlexMono(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ),
          if (delta != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  deltaPositive ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 14,
                  color: deltaPositive ? tokens.passInk : tokens.critInk,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    delta!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tokens.ink2,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

