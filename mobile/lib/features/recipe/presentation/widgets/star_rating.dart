import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';

/// Five tappable stars (1..5). Each star is a 44 pt button announced as
/// "Rate N out of 5 stars"; the chosen one is marked selected.
class StarRating extends StatelessWidget {
  const StarRating({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  static const stars = 5;

  /// The current rating (1..5), null if none.
  final int? value;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      children: <Widget>[
        for (var star = 1; star <= stars; star++)
          Semantics(
            button: true,
            enabled: enabled,
            selected: value == star,
            label: 'Rate $star out of $stars stars',
            excludeSemantics: true,
            onTap: enabled ? () => onChanged(star) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onChanged(star);
                    }
                  : null,
              child: SizedBox(
                width: GlassAccessibility.minTapTarget,
                height: GlassAccessibility.minTapTarget,
                child: Icon(
                  (value ?? 0) >= star
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: 30,
                  color: (value ?? 0) >= star
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
