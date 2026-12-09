import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../../recipe/presentation/formatters.dart';
import '../../domain/entities/recommendation.dart';

/// One result: name, similarity, rating (with an "estimated" badge when the
/// rating is a model estimate), preparation time, and a "You rated" badge for
/// recipes the user has already rated.
class RecommendationCard extends StatelessWidget {
  const RecommendationCard({
    super.key,
    required this.recommendation,
    required this.onTap,
  });

  final Recommendation recommendation;
  final VoidCallback onTap;

  /// What a screen reader says for the whole card.
  static String semanticLabelOf(Recommendation r) {
    final parts = <String>[r.name];
    final similarity = r.similarity;
    if (similarity != null) parts.add('Match ${formatPercent(similarity)}');
    final rating = r.predictedRating;
    if (rating != null) {
      parts.add(
        'Rating ${formatRating(rating)} of 5'
        '${r.ratingIsEstimated ? ', estimated' : ''}',
      );
    }
    if (r.userRating != null) parts.add('You rated ${r.userRating} of 5');
    parts.add(formatMinutes(r.minutes));
    if (r.missingIngredients.isNotEmpty) {
      parts.add('Missing ${r.missingIngredients.length} ingredients');
    }
    return parts.join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = recommendation;
    final similarity = r.similarity;
    final rating = r.predictedRating;
    return GlassCard(
      onTap: onTap,
      semanticLabel: semanticLabelOf(r),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(r.name, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (similarity != null)
                  _Meta(
                    icon: Icons.donut_large_rounded,
                    text: '${formatPercent(similarity)} match',
                  ),
                if (rating != null)
                  _Meta(
                    icon: Icons.star_rounded,
                    text: formatRating(rating),
                  ),
                _Meta(
                  icon: Icons.schedule_rounded,
                  text: formatMinutes(r.minutes),
                ),
              ],
            ),
            if (r.ratingIsEstimated ||
                r.userRating != null ||
                r.missingIngredients.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  if (r.ratingIsEstimated && rating != null)
                    const RecipeBadge(label: 'estimated'),
                  if (r.userRating != null)
                    RecipeBadge(label: 'You rated ${r.userRating}'),
                  if (r.missingIngredients.isNotEmpty)
                    RecipeBadge(
                      label: 'Missing ${r.missingIngredients.length}',
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }
}

/// Small outlined label ("estimated", "You rated 4").
class RecipeBadge extends StatelessWidget {
  const RecipeBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(label, style: theme.textTheme.labelMedium),
      ),
    );
  }
}
