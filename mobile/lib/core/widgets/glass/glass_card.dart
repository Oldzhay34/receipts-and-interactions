import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'glass_accessibility.dart';
import 'glass_surface.dart';

/// A padded glass panel. With [onTap] it becomes a button: at least 44x44 pt,
/// button semantics and a light haptic tick.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final card = GlassSurface(padding: padding, child: child);
    final tap = onTap;
    if (tap == null) {
      return Semantics(container: true, label: semanticLabel, child: card);
    }
    return Semantics(
      button: true,
      label: semanticLabel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: GlassAccessibility.minTapTarget,
          minHeight: GlassAccessibility.minTapTarget,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            tap();
          },
          child: card,
        ),
      ),
    );
  }
}
