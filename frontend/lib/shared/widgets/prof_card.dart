import 'package:flutter/material.dart';

import '../../core/theme/professor_tokens.dart';
import '../../core/motion.dart';

class ProfCard extends StatefulWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool leadingStripe;

  const ProfCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.onTap,
    this.leadingStripe = false,
  });

  @override
  State<ProfCard> createState() => _ProfCardState();
}

class _ProfCardState extends State<ProfCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bool isClickable = widget.onTap != null;
    final tokens = context.t;
    final defaultBg = tokens.surface;
    final hoverBg = tokens.surface2;
    final defaultBorder = tokens.border;
    final hoverBorder = tokens.border2;

    final bgColor = _isHovered && isClickable ? hoverBg : defaultBg;
    final borderColor = _isHovered && isClickable ? hoverBorder : defaultBorder;

    Widget card = AnimatedContainer(
      duration: context.motion(Dur.component),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border(
          top: BorderSide(color: borderColor, width: 1),
          right: BorderSide(color: borderColor, width: 1),
          bottom: BorderSide(color: borderColor, width: 1),
          left: BorderSide(
            color: widget.leadingStripe ? tokens.accent : borderColor,
            width: widget.leadingStripe ? 4 : 1,
          ),
        ),
        boxShadow: _isHovered && isClickable ? tokens.shadowMd : const [],
      ),
      child: Material(
        // Cards can contain interactive ListTiles. Give their ink reactions
        // a Material surface inside the animated background decoration.
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: isClickable
            ? InkWell(
                onTap: widget.onTap,
                onHover: (hovered) => setState(() => _isHovered = hovered),
                borderRadius: BorderRadius.circular(Radii.lg),
                child: Padding(padding: widget.padding, child: widget.child),
              )
            : Padding(padding: widget.padding, child: widget.child),
      ),
    );

    if (isClickable) {
      return Semantics(button: true, child: card);
    }

    return card;
  }
}
