import 'package:flutter_test/flutter_test.dart';
import 'package:meu_app/main.dart';

void main() {
  final service = RecipeIngredientAvailabilityService.instance;
  const label = 'Ovos Tipo Grande Brancos Categoria A';

  test('ovo genérico usa o lote comercial e desconta somente uma unidade', () {
    final lot = Product(label, null, id: 1, quantity: 12, unit: 'un');
    final egg = AiRecipeIngredient(
      name: 'Ovo', quantity: '1', unit: 'unidade', origin: 'extra',
    );
    final recipe = AiGeneratedRecipe(
      name: 'Blini', servings: 2, ingredients: [egg], steps: [], notes: [],
    );
    expect(service.availableIngredients(recipe: recipe, pantryProducts: [lot]), [egg]);
    expect(service.missingIngredients(recipe: recipe, pantryProducts: [lot]), isEmpty);
    expect(service.preview(recipe, [lot]).after, {lot: 11.0});
    for (final invalid in [
      Product(label, null, id: 2, quantity: 0, unit: 'un'),
      Product(label, DateTime(2000), id: 3, quantity: 12, unit: 'un'),
    ]) {
      expect(service.isAvailable(ingredient: egg, pantryProducts: [invalid]), isFalse);
      expect(service.preview(recipe, [invalid]).after, isEmpty);
    }
  });

  test('reconhece variações e plurais do mesmo alimento', () {
    for (final (stock, need) in [
      ('Ovos brancos 12 unidades', 'Ovo'),
      ('Ovos brancos 12 un', 'Ovo'),
      ('Ovos de galinha grandes', 'Eggs'),
      ('Cogumelos', 'Mushroom'),
      ('Dentes de alho', 'Garlic clove'),
      ('Batata doce', 'Sweet potatoes'),
      ('Folha de louro', 'Bay leaves'),
      ('Peito de frango', 'Chicken breasts'),
    ]) {
      expect(service.matchesProduct(Product(stock, null), need), isTrue,
          reason: '$stock / $need');
    }
  });

  test('mantém separados derivados, espécies e exigências específicas', () {
    for (final (stock, need) in [
      ('Ovo de chocolate', 'Ovo'),
      ('Ovo de codorna', 'Ovo'),
      ('Clara de ovo', 'Ovo'),
      ('Ovo em pó', 'Ovo'),
      ('Ovos grandes picados', 'Ovo'),
      ('Ovos grandes em rodelas', 'Ovo'),
      ('Ovos brancos cozidos', 'Ovo'),
      (label, 'Gema de ovo'),
      ('Ovo', label),
      ('Cogumelos em conserva', 'Cogumelo'),
      ('Farinha de batata doce', 'Batata doce'),
    ]) {
      expect(service.matchesProduct(Product(stock, null), need), isFalse,
          reason: '$stock / $need');
    }
  });
}
