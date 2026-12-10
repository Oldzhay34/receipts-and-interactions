import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../theme/glass_style.dart';
import 'glass_accessibility.dart';
import 'glass_surface.dart';

/// One tab of a [GlassNavBar].
@immutable
class GlassNavItem {
  const GlassNavItem({required this.icon, required this.label, this.activeIcon});

  final IconData icon;
  final IconData? activeIcon;
  final String label;
}

/// Floating bottom tab bar on glass, inside the bottom safe area.
///
/// Every tab is at least 44x44 pt, exposes tab semantics with its selected
/// state, and gives a selection haptic when a different tab is chosen.
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  }) : assert(items.length >= 2, 'a tab bar needs at least two tabs');

  final List<GlassNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = GlassStyle.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: GlassSurface(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        borderRadius: BorderRadius.circular(style.radius + 8),
        child: Row(
          children: <Widget>[
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _NavTab(
                  item: items[i],
                  selected: i == currentIndex,
                  color: i == currentIndex
                      ? style.accent
                      : theme.colorScheme.onSurfaceVariant,
                  onTap: () {
                    if (i != currentIndex) HapticFeedback.selectionClick();
                    onSelected(i);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Largest text scale of a tab label.
const double glassNavLabelMaxScale = 1.35;

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.item,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final GlassNavItem item;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        );
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: GlassAccessibility.minTapTarget,
            minWidth: GlassAccessibility.minTapTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  selected ? (item.activeIcon ?? item.icon) : item.icon,
                  color: color,
                  size: 24,
                ),
                const SizedBox(height: 2),
                // Like the system tab bar, the labels grow only a little with
                // Dynamic Type: four of them must fit in one row. The full
                // label is still read out by screen readers.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: glassNavLabelMaxScale,
                  child: Text(
                    item.label,
                    style: labelStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
