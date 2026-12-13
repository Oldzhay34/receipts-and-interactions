import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../widgets/glass/glass_accessibility.dart';

/// A page that fades in (and, with [slide], moves in a little from the side).
///
/// When the user asked for less motion
/// ([GlassAccessibility.reduceMotion]) the page simply appears.
CustomTransitionPage<T> glassPage<T>({
  required LocalKey key,
  required Widget child,
  bool slide = false,
}) {
  return CustomTransitionPage<T>(
    key: key,
    child: child,
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    transitionsBuilder: (context, animation, secondaryAnimation, page) {
      if (GlassAccessibility.reduceMotion(context)) return page;
      final fade = animation.drive(CurveTween(curve: Curves.easeOut));
      Widget moving = page;
      if (slide) {
        moving = SlideTransition(
          position: animation.drive(
            Tween<Offset>(begin: const Offset(0.06, 0), end: Offset.zero)
                .chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: page,
        );
      }
      return FadeTransition(opacity: fade, child: moving);
    },
  );
}
