import 'package:material_ui/material_ui.dart';

import '../feedback/haptics.dart';
import 'glass/glass.dart';

/// One small fact on a [RecipeRow]: an icon and a text ("45 min").
@immutable
class RecipeRowDetail {
  const RecipeRowDetail(this.icon, this.text);

  final IconData icon;
  final String text;
}

/// A list row for a recipe, for long lists (history, favourites).
///
/// A row is translucent but NOT blurred: a long list of blurred surfaces
/// makes scrolling stutter, so lists share the one blur of the screen header
/// and the tab bar. The text area is the button (at least 44 pt, announced as
/// [semanticLabel]); [trailing] keeps its own semantics.
class RecipeRow extends StatelessWidget {
  const RecipeRow({
    super.key,
    required this.title,
    required this.details,
    required this.semanticLabel,
    this.onTap,
    this.trailing,
  });

  final String title;
  final List<RecipeRowDetail> details;
  final String semanticLabel;

  /// Null when the row cannot be opened (e.g. the recipe left the catalogue).
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tap = onTap;
    final text = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: GlassAccessibility.minTapTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: theme.textTheme.titleMedium),
            if (details.isNotEmpty) const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: <Widget>[
                for (final detail in details)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        detail.icon,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          detail.text,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    return GlassSurface(
      blurSigma: 0,
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Semantics(
              button: tap != null,
              enabled: tap != null,
              label: semanticLabel,
              excludeSemantics: true,
              onTap: tap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: tap == null
                    ? null
                    : () {
                        Haptics.selection();
                        tap();
                      },
                child: text,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
