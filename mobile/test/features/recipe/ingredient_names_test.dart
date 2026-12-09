// The Dart port must name ingredients like the Python recommender
// (`normalize_ingredient`); the expected values below were produced by it.

import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/recipe/domain/ingredient_names.dart';

void main() {
  group('normalizeIngredient', () {
    const expected = <String, String>{
      'Potatos': 'potato',
      'potatoes': 'potato',
      'potato': 'potato',
      'Extra Virgin Olive Oil': 'olive oil',
      'chopped onions': 'onion',
      'Fresh Basil Leaves': 'basil leaf',
      'cookies': 'cookie',
      'leaves': 'leaf',
      'hummus': 'hummus',
      'Tomatoes, diced': 'tomato',
      'salt to taste': 'salt',
      'brussels sprouts': 'brussels sprout',
      'boxes': 'box',
      'berries': 'berry',
      'sweet potatoes': 'sweet potato',
      'eggs': 'egg',
      'glass': 'glass',
    };
    for (final entry in expected.entries) {
      test('"${entry.key}" -> "${entry.value}"', () {
        expect(normalizeIngredient(entry.key), entry.value);
      });
    }

    test('blank stays blank', () {
      expect(normalizeIngredient('  '), '');
    });
  });

  group('hasIngredient', () {
    test('plural spelling and cooking words do not matter', () {
      final keys = ingredientKeys(<String>['potato', 'Onion']);
      expect(hasIngredient('potatos', keys), isTrue);
      expect(hasIngredient('Potatoes', keys), isTrue);
      expect(hasIngredient('chopped onions', keys), isTrue);
    });

    test('a different ingredient is not matched', () {
      final keys = ingredientKeys(<String>['potato']);
      expect(hasIngredient('sweet potatoes', keys), isFalse);
      expect(hasIngredient('garlic', keys), isFalse);
    });
  });
}
