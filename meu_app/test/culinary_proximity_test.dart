import 'package:flutter_test/flutter_test.dart';
import 'package:meu_app/main.dart';

Recipe _recipe({
  required String id,
  required String name,
  required List<String> ingredients,
  required List<String> steps,
}) {
  return Recipe(
    id: id,
    name: name,
    servings: 0,
    preparationMinutes: 0,
    ingredients: [
      for (final ingredient in ingredients)
        RecipeIngredient(name: ingredient),
    ],
    steps: steps,
    source: 'test',
  );
}

void main() {
  test(
    'prioriza prato próximo, aceita strogonoff adaptável e rejeita forno',
    () {
      const selectedNames = [
        'Frango',
        'Macarrão',
        'Molho de tomate',
      ];
      final normalizer = IngredientNormalizerService.instance;
      final ranking = TheMealDbRankingService.instance.rankRecipes(
        [
          _recipe(
            id: 'forno',
            name: 'Baked chicken pasta',
            ingredients: const [
              'Chicken breast',
              'Penne',
              'Tomato sauce',
              'Mozzarella',
              'Eggs',
              'Milk',
            ],
            steps: const [
              'Boil the pasta until cooked.',
              'Mix everything in a baking dish.',
              'Bake in the oven for 60 minutes.',
            ],
          ),
          _recipe(
            id: 'strogonoff',
            name: 'Chicken stroganoff with rice',
            ingredients: const [
              'Chicken breast',
              'Rice',
              'Double cream',
              'Tomato puree',
              'Mushrooms',
              'Onion',
            ],
            steps: const [
              'Brown the chicken in a pan.',
              'Add tomato puree and cream to make the sauce.',
              'Serve the stroganoff with the cooked rice.',
            ],
          ),
          _recipe(
            id: 'molho',
            name: 'Chicken spaghetti in tomato sauce',
            ingredients: const [
              'Chicken breast',
              'Spaghetti',
              'Tomato sauce',
              'Onion',
              'Garlic',
            ],
            steps: const [
              'Cook the spaghetti until al dente.',
              'Brown the chicken in a pan.',
              'Add the tomato sauce and combine with the spaghetti.',
            ],
          ),
        ],
        selectedIngredients: normalizer.identifyAll(selectedNames),
        productNames: selectedNames,
      );

      expect(ranking.map((item) => item.recipe.id), [
        'molho',
        'strogonoff',
        'forno',
      ]);
      expect(ranking[0].isTrustedReference, isTrue);
      expect(ranking[1].confidence, greaterThan(ranking[2].confidence));
      expect(ranking[2].isTrustedReference, isFalse);
      expect(
        ranking[2].proximity.hasHardTechniqueConflict,
        isTrue,
      );
    },
  );

  test(
    'aceita Brazilian carrot cake para cenoura, chocolate em pó e fermento',
    () {
      const selectedNames = [
        'Cenoura',
        'Chocolate em pó',
        'Fermento',
      ];
      final normalizer = IngredientNormalizerService.instance;
      final ranking = TheMealDbRankingService.instance.rankRecipes(
        [
          _recipe(
            id: '53485',
            name: 'Brazilian carrot cake',
            ingredients: const [
              'Vegetable Oil',
              'Plain Flour',
              'Caster Sugar',
              'Baking Powder',
              'Carrots',
              'Eggs',
              'Milk',
              'Cocoa Powder',
              'Caster Sugar',
            ],
            steps: const [
              'Blend the carrots, oil and eggs until smooth.',
              'Mix with flour, sugar and baking powder.',
              'Bake the cake until cooked through.',
              'Heat milk, cocoa powder and sugar for the drizzle.',
            ],
          ),
        ],
        selectedIngredients: normalizer.identifyAll(selectedNames),
        productNames: selectedNames,
      );

      expect(ranking, hasLength(1));
      expect(ranking.single.matchedCount, 3);
      expect(ranking.single.isTrustedReference, isTrue);
      expect(
        ranking.single.confidence,
        greaterThanOrEqualTo(CulinaryProximity.minimumConfidence),
      );
    },
  );
}
