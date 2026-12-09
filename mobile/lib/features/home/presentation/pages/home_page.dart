import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';

/// Placeholder of the recommendation screen (P5.2 fills it).
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  static const _sample = <String>['chicken', 'garlic', 'lemon'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('Recipes', style: theme.textTheme.headlineLarge),
        ),
        const SizedBox(height: 16),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('What do you have?', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: <Widget>[
                  for (final ingredient in _sample)
                    GlassChip(label: ingredient, selected: true),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Ingredient search and recommendations arrive in the next '
                'version.',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
