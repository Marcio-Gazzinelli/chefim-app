import 'package:flutter_test/flutter_test.dart';
import 'package:meu_app/main.dart';

void main() {
  final service = RecipeIngredientAvailabilityService.instance;
  AiRecipeIngredient ingredient(String name, String quantity, String unit) =>
      AiRecipeIngredient(name: name, quantity: quantity, unit: unit, origin: 'selecionado');
  AiGeneratedRecipe recipe(List<AiRecipeIngredient> items) => AiGeneratedRecipe(
      name: 'Teste', servings: 2, ingredients: items, steps: const [], notes: const []);

  test('arroz não dá disponibilidade nem baixa aos derivados', () {
    final stock = [Product('Arroz Branco Camil 1 kg', null, id: 1, quantity: 1000, unit: 'g')];
    final items = [for (final name in ['Macarrão de arroz', 'Panqueca de arroz', 'Vinagre de arroz',
      'Farinha de arroz', 'Papel de arroz']) ingredient(name, '100', 'g')];
    for (final item in items) {
      expect(service.isAvailable(ingredient: item, pantryProducts: stock), isFalse);
    }
    expect(service.preview(recipe(items), stock).after, isEmpty);
    expect(service.preview(recipe([ingredient('Arroz', '300', 'g')]), stock).after[stock.first], 700);
  });

  test('o ingrediente base não dá estoque a um produto derivado nem o inverso', () {
    for (final pair in [
      ('Sugo de tomate', 'Purê de tomate'),
      ('Molho de tomate', 'Tomato Puree'),
      ('Passata', 'Polpa de tomate'),
      ('Tomate', 'Sugo de tomate'),
      ('Caldo de frango', 'Caldo de carne'),
      ('Leite de coco', 'Leite condensado'),
      ('Geleia de manga', 'Manga'),
      ('Biscoito de arroz integral', 'Arroz integral'),
      ('Vinagre de maçã', 'Vinagre de arroz'),
      ('Chicken', 'Chicken pie'),
    ]) {
      for (final (stockName, name) in [pair, (pair.$2, pair.$1)]) {
        final stock = [Product(stockName, null, id: 1, quantity: 300, unit: 'g')];
        final item = ingredient(name, '100', 'g');
        expect(service.isAvailable(ingredient: item, pantryProducts: stock), isFalse,
            reason: '$stockName / $name');
        expect(service.preview(recipe([item]), stock).after, isEmpty);
      }
    }
  });

  test('nomes equivalentes e rótulos comerciais dão baixa no lote correto', () {
    final sauce = Product('Sugo de tomate Aurora 300 g', null, brand: 'Aurora',
        id: 1, quantity: 300, unit: 'g');
    final puree = Product('Purê de tomate', null, id: 2, quantity: 200, unit: 'g');
    final result = service.preview(recipe([
      ingredient('Tomato puree', '50', 'g'), ingredient('Molho ao sugo', '100', 'g'),
    ]), [sauce, puree]);
    expect(result.after, {sauce: 200.0, puree: 150.0});
  });

  test('macarrão sem formato atende espaguete com aviso no lote genérico', () {
    final generic = Product('Macarrão', null, id: 1, quantity: 1000, unit: 'g');
    final exact = Product('Macarrão Espaguete', null, id: 2, quantity: 100, unit: 'g');
    final penne = Product('Macarrão Penne', null, id: 3, quantity: 500, unit: 'g');
    final spaghetti = ingredient('Macarrão Espaguete', '300', 'g');
    expect(service.isAvailable(ingredient: spaghetti, pantryProducts: [generic]), isTrue);
    expect(service.isAvailable(ingredient: spaghetti, pantryProducts: [penne]), isFalse);
    final result = service.preview(recipe([spaghetti, ingredient('Cebola', '1', 'un')]),
        [generic, penne, exact]);
    expect(result.after, {exact: 0.0, generic: 800.0});
    expect(result.pastaTypes, {generic: {'Macarrão Espaguete'}});
    expect(result.notices, isEmpty);
  });

  test('reserva vários lotes, agrega usos repetidos e limita ao saldo', () {
    final a = Product('Arroz', null, id: 1, unit: 'kg', quantity: 0.2);
    final b = Product('Arroz', null, id: 2, unit: 'g', quantity: 250);
    final expired = Product('Arroz', DateTime(2000), id: 3, unit: 'g', quantity: 999);
    final result = service.preview(recipe([
      ingredient('Arroz', '1/4', 'kg'), ingredient('Arroz', '300', 'g'),
    ]), [expired, a, b]);
    expect(result.after, {a: 0.0, b: 0.0});
    expect(result.notices.single, contains('100 g'));
  });

  test('medidas indefinidas e incompatíveis não descontam', () {
    final stock = [Product('Sal', null, id: 1, quantity: 1, unit: 'kg')];
    final result = service.preview(recipe([
      ingredient('Sal', 'a gosto', ''), ingredient('Sal', '1', 'colher de sopa'),
    ]), stock);
    expect(result.after, isEmpty);
    expect(result.notices, hasLength(2));
  });

  test('consumo integral não deixa resíduos de ponto flutuante', () {
    final product = Product('Arroz', null, id: 1, quantity: 0.4, unit: 'kg');
    final result = service.preview(recipe([
      ingredient('Arroz', '100', 'g'),
      ingredient('Arroz', '300', 'g'),
    ]), [product]);
    expect(result.after, {product: 0.0});
  });
}
