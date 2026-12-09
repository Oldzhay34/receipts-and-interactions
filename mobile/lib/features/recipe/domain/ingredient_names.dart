// Ingredient names as the recommender sees them.
//
// The recommender matches ingredients after normalising them (lower case,
// no punctuation, cooking words removed, plural to singular): "Potatoes",
// "potatos" and "potato" are one ingredient. The recipe detail lists the
// recipe's own wording, so to tell which of its lines the user has, the same
// normalisation is applied here. This is a port of `normalize_ingredient` in
// `src/recsys/features/ingredients.py`; keep the two in step.

/// Words that describe preparation, not the ingredient.
const _modifiers = <String>{
  'fresh',
  'freshly',
  'dried',
  'dry',
  'chopped',
  'finely',
  'coarsely',
  'minced',
  'sliced',
  'diced',
  'grated',
  'shredded',
  'crushed',
  'ground',
  'whole',
  'large',
  'medium',
  'small',
  'extra',
  'virgin',
  'cold',
  'warm',
  'frozen',
  'thawed',
  'canned',
  'drained',
  'rinsed',
  'peeled',
  'seeded',
  'pitted',
  'boneless',
  'skinless',
  'unsalted',
  'salted',
  'raw',
  'cooked',
  'roasted',
  'toasted',
  'melted',
  'softened',
  'optional',
};

/// Modifiers of more than one word (removed first).
const _multiWordModifiers = <String>['room temperature', 'to taste'];

/// Words ending in "s" that are not plurals.
const _keepS = <String>{
  'hummus',
  'couscous',
  'molasses',
  'asparagus',
  'oats',
  'grits',
  'greens',
  'citrus',
  'swiss',
  'bass',
  'watercress',
  'lemongrass',
  'brussels',
  'schnapps',
};

/// "-ves" plurals whose singular ends in "f".
const _vesToF = <String>{
  'leaves',
  'halves',
  'loaves',
  'calves',
  'knives',
  'shelves',
  'wolves',
};

/// "-ies" plurals whose singular ends in "ie".
const _iesToIe = <String>{
  'cookies',
  'brownies',
  'veggies',
  'smoothies',
  'pierogies',
};

final _punctuation = RegExp(r'[^a-z0-9\s]+');
final _spaces = RegExp(r'\s+');

String _singular(String token) {
  if (token.length <= 3 || _keepS.contains(token)) return token;
  if (token.endsWith('ies') && token.length > 4) {
    return _iesToIe.contains(token)
        ? token.substring(0, token.length - 1)
        : '${token.substring(0, token.length - 3)}y';
  }
  if (token.endsWith('ves') && token.length > 4) {
    return _vesToF.contains(token)
        ? '${token.substring(0, token.length - 3)}f'
        : token.substring(0, token.length - 1);
  }
  if ((token.endsWith('ches') ||
          token.endsWith('shes') ||
          token.endsWith('xes') ||
          token.endsWith('zes') ||
          token.endsWith('oes')) &&
      token.length > 4) {
    return token.substring(0, token.length - 2);
  }
  if (token.endsWith('s') &&
      !token.endsWith('ss') &&
      !token.endsWith('us') &&
      !token.endsWith('is')) {
    return token.substring(0, token.length - 1);
  }
  return token;
}

/// The recommender's name for [text]: "Chopped Potatoes" -> "potato".
String normalizeIngredient(String text) {
  var cleaned = text.toLowerCase().trim();
  cleaned = cleaned.replaceAll(_punctuation, ' ');
  cleaned = cleaned.replaceAll(_spaces, ' ').trim();
  if (cleaned.isEmpty) return '';
  for (final phrase in _multiWordModifiers) {
    cleaned = cleaned.replaceAll(RegExp('\\b$phrase\\b'), ' ');
  }
  final tokens = cleaned.replaceAll(_spaces, ' ').trim().split(' ')
    ..removeWhere((token) => token.isEmpty);
  final kept = tokens.where((token) => !_modifiers.contains(token)).toList();
  final words = kept.isEmpty ? tokens : kept;
  return words.map(_singular).join(' ').trim();
}

/// The set of names to compare against: every name in [names], normalised.
Set<String> ingredientKeys(Iterable<String> names) => <String>{
      for (final name in names) ...<String>{
        name.toLowerCase().trim(),
        normalizeIngredient(name),
      }..remove(''),
    };

/// Whether the recipe line [ingredient] is one of the ingredients in [keys]
/// (from [ingredientKeys]).
bool hasIngredient(String ingredient, Set<String> keys) =>
    keys.contains(ingredient.toLowerCase().trim()) ||
    keys.contains(normalizeIngredient(ingredient));
