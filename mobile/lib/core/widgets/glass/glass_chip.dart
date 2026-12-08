import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';
import 'glass_surface.dart';

/// Ingredient tag. Selectable ([onSelected]) and/or removable ([onDeleted]).
///
/// The pill itself is compact, but every touch target (the chip, the remove
/// button) is at least 44x44 pt.
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onSelected,
    this.onDeleted,
    this.deleteTooltip = 'Remove',
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final VoidCallback? onDeleted;
  final String deleteTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = GlassStyle.of(context);
    final foreground = selected ? style.onAccent : theme.colorScheme.onSurface;
    final pillRadius = BorderRadius.circular(999);
    final text = Text(
      label,
      style: theme.textTheme.labelLarge?.copyWith(color: foreground),
    );
    final remove = onDeleted;

    final pillContent = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Flexible: at large text scales the label wraps instead of pushing
        // the delete button out of the chip.
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(left: 14, right: remove == null ? 14 : 0),
            child: text,
          ),
        ),
        if (remove != null)
          Semantics(
            button: true,
            label: '$deleteTooltip $label',
            excludeSemantics: true,
            onTap: remove,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                remove();
              },
              child: SizedBox(
                width: GlassAccessibility.minTapTarget,
                height: GlassAccessibility.minTapTarget,
                child: Icon(Icons.close_rounded, size: 18, color: foreground),
              ),
            ),
          ),
      ],
    );

    final Widget pill = selected
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: style.accent,
              borderRadius: pillRadius,
            ),
            child: pillContent,
          )
        : GlassSurface(
            borderRadius: pillRadius,
            showShadow: false,
            child: pillContent,
          );

    final onSelect = onSelected;
    return Semantics(
      label: label,
      selected: selected,
      button: onSelect != null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: GlassAccessibility.minTapTarget,
          minHeight: GlassAccessibility.minTapTarget,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelect == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onSelect(!selected);
                },
          child: Center(widthFactor: 1, heightFactor: 1, child: pill),
        ),
      ),
    );
  }
}
