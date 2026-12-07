import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:motor/motor.dart' as motor;

/// Shared ProfessorOS motion timings and easing.
abstract final class AppCurves {
  static const Curve out = Cubic(.22, 1, .36, 1);
  static const Curve io = Cubic(.4, 0, .2, 1);
  static final Curve spring =
      const motor.MaterialSpringMotion.standardSpatialDefault().toCurve;
  static const Curve inn = Cubic(.4, 0, 1, 1);
}

abstract final class Dur {
  static const micro = Duration(milliseconds: 150);
  static const component = Duration(milliseconds: 220);
  static const section = Duration(milliseconds: 380);
  static const page = Duration(milliseconds: 480);
}

extension MotionContext on BuildContext {
  bool get reduceMotion => MediaQuery.disableAnimationsOf(this);
  Duration motion(Duration duration) => reduceMotion ? Duration.zero : duration;
}

class ProfessorPageTransition extends CustomTransitionPage<void> {
  ProfessorPageTransition({required super.child, required BuildContext context})
      : super(
          transitionDuration: context.motion(Dur.page),
          reverseTransitionDuration: context.motion(Dur.component),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: AppCurves.out,
              reverseCurve: AppCurves.inn,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .012),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
        );
}
