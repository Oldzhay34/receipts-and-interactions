import 'package:flutter/widgets.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';

/// Soft colour gradient behind the app, so the glass blur has something to
/// show. With reduced transparency it becomes a flat colour.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = GlassStyle.of(context);
    final decoration = GlassAccessibility.reduceTransparency(context)
        ? BoxDecoration(color: style.backgroundGradient.first)
        : BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: style.backgroundGradient,
            ),
          );
    // Fill the available space: a Scaffold body is loosely constrained, so a
    // short or scrollable child would otherwise leave the rest uncovered.
    return SizedBox.expand(
      child: DecoratedBox(decoration: decoration, child: child),
    );
  }
}
