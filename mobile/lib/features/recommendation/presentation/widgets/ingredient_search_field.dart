import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/glass/glass.dart';
import '../../domain/usecases/recommendation_usecases.dart';
import '../controllers/ingredient_search_controller.dart';
import '../controllers/query_controller.dart';

/// Search field with autocomplete and the chips of the chosen ingredients.
class IngredientSearchField extends ConsumerStatefulWidget {
  const IngredientSearchField({super.key});

  @override
  ConsumerState<IngredientSearchField> createState() =>
      _IngredientSearchFieldState();
}

class _IngredientSearchFieldState extends ConsumerState<IngredientSearchField> {
  final _controller = TextEditingController();
  String? _notice;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add(String name) {
    final result =
        ref.read(recommendationQueryProvider.notifier).addIngredient(name);
    setState(() {
      _notice = switch (result) {
        AddIngredientResult.duplicate => '$name is already in your list.',
        AddIngredientResult.limitReached =>
          'You can use up to ${RecommendationLimits.maxIngredients} ingredients.',
        _ => null,
      };
    });
    if (result == AddIngredientResult.added ||
        result == AddIngredientResult.duplicate) {
      _controller.clear();
      ref.read(ingredientSearchProvider.notifier).clear();
    }
  }

  /// "Done" on the keyboard: the best suggestion, or the text as typed (the
  /// server accepts free text and reports the ones it does not know).
  void _submit(String text) {
    final search = ref.read(ingredientSearchProvider);
    final typed = text.trim();
    if (typed.isEmpty) return;
    final best = search.query == typed && search.suggestions.isNotEmpty
        ? search.suggestions.first
        : typed;
    _add(best);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = ref.watch(recommendationQueryProvider);
    final search = ref.watch(ingredientSearchProvider);
    final chosen = query.ingredients.map((e) => e.toLowerCase()).toSet();
    final suggestions = <String>[
      for (final name in search.suggestions)
        if (!chosen.contains(name.toLowerCase())) name,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GlassTextField(
          label: 'Ingredient',
          hint: 'e.g. garlic',
          icon: Icons.search_rounded,
          controller: _controller,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (text) {
            if (_notice != null) setState(() => _notice = null);
            ref.read(ingredientSearchProvider.notifier).onQueryChanged(text);
          },
          onSubmitted: _submit,
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(_notice!, style: theme.textTheme.bodySmall),
            ),
          ),
        if (search.failure != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                search.failure!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final name in suggestions)
                  _SuggestionTile(name: name, onTap: () => _add(name)),
              ],
            ),
          ),
        if (query.ingredients.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: <Widget>[
              for (final name in query.ingredients)
                GlassChip(
                  label: name,
                  selected: true,
                  deleteTooltip: 'Remove ingredient',
                  onDeleted: () => ref
                      .read(recommendationQueryProvider.notifier)
                      .removeIngredient(name),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One autocomplete row: a 44 pt button that adds the ingredient.
class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Add ingredient $name',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: GlassAccessibility.minTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.add_circle_outline_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(name, style: theme.textTheme.bodyLarge)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
