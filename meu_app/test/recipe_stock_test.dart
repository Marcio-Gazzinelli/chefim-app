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

  test('reconhece rótulos comerciais e usa os mesmos lotes na baixa', () {
    for (final (label, brand, name) in [
      ('Feijão Preto Camil Tipo 1 Pacote de 1 kg', null, 'Feijão'),
      ('Arroz Parboilizado Tio João Tipo 1 (500 g)', null, 'Arroz'),
      ('Leite UHT Integral Itambé Caixa 1 L', null, 'Milk'),
      ('Massa Alimentícia Parafuso Renata Pacote 500 g', null, 'Fusilli'),
      ('Óleo de Soja Refinado Liza Garrafa 900 mL', 'Liza', 'Óleo vegetal'),
      ('Tomate-cereja', null, 'Tomates cereja bem picados'),
      ('Cebola roxa', null, 'Cebolas em fatias'),
      ('Carne Moída Patinho 500 g', null, 'Ground beef'),
      ('Peito de Frango Sadia Congelado 1 kg', null, 'Peito de frango'),
      ('Filé de peito de frango Sadia Embalagem 1 kg', null, 'Chicken breasts'),
    ]) {
      final lot = Product(
        label,
        null,
        id: 1,
        brand: brand,
        quantity: 300,
        unit: 'g',
      );
      final item = ingredient(name, '100', 'g');
      final dish = recipe([item]);
      expect(
        service.availableIngredients(recipe: dish, pantryProducts: [lot]),
        [item],
        reason: '$label / $name',
      );
      expect(
        service.missingIngredients(recipe: dish, pantryProducts: [lot]),
        isEmpty,
      );
      expect(service.preview(dish, [lot]).after, {lot: 200.0});
    }
  });

  test('preserva a variedade exigida e distingue derivados com embalagem', () {
    for (final (label, name) in [
      ('Feijão carioca Camil 1 kg', 'Feijão preto'),
      ('Feijão preto em conserva Lata 300 g', 'Feijão'),
      ('Leite condensado Italac Caixa 395 g', 'Leite'),
      ('Leite UHT Integral Itambé Caixa 1 L', 'Leite desnatado'),
      ('Cebola', 'Cebola roxa'),
      ('Azeite', 'Óleo de soja'),
      ('Peito de frango', 'Peito de frango sem osso'),
      ('Biscoito de arroz Pacote 100 g', 'Arroz'),
    ]) {
      final lot = Product(label, null, id: 1, quantity: 300, unit: 'g');
      final item = ingredient(name, '100', 'g');
      expect(
        service.isAvailable(ingredient: item, pantryProducts: [lot]),
        isFalse,
        reason: '$label / $name',
      );
      expect(service.preview(recipe([item]), [lot]).after, isEmpty);
    }
  });

  test('reconhece cortes isolados na geração e na baixa do estoque', () {
    final normalizer = IngredientNormalizerService.instance;
    for (final (label, category, cut, name) in [
      ('Lombo Sadia Pacote de 1 kg', 'carne_suina', 'lombo', 'Pork loin'),
      ('Costelinha', 'carne_suina', 'costela', 'Costela de porco'),
      ('Pernil', 'carne_suina', 'pernil', 'Pork leg'),
      ('Costela', 'carne_bovina', 'costela', 'Beef ribs'),
      ('Alcatra', 'carne_bovina', 'alcatra', 'Rump steak'),
      ('Picanha', 'carne_bovina', 'picanha', 'Rump cap'),
      ('Filé-mignon', 'carne_bovina', 'file_mignon', 'Beef tenderloin'),
      ('Coxas', 'frango', 'coxa', 'Coxa de frango'),
      ('Asas', 'frango', 'asa', 'Chicken wings'),
      ('Lombo de boi', 'carne_bovina', 'lombo', 'Beef loin'),
    ]) {
      final identified = normalizer.identifyDetailed(label);
      expect(identified?.categoryKey, category, reason: label);
      expect(identified?.varietyKey, cut, reason: label);
      expect(normalizer.searchTermsForIngredient(identified!), isNotEmpty);
      final product = Product(label, null, id: 1, quantity: 500, unit: 'g');
      final item = ingredient(name, '100', 'g');
      expect(
        service.isAvailable(ingredient: item, pantryProducts: [product]),
        isTrue,
        reason: '$label / $name',
      );
      expect(service.preview(recipe([item]), [product]).after, {
        product: 400.0,
      });
    }
  });

  test('mantém separados cortes próximos e espécies explícitas', () {
    final normalizer = IngredientNormalizerService.instance;
    expect(
      normalizer.identifyDetailed('Lombo bovino')?.categoryKey,
      'carne_bovina',
    );
    expect(normalizer.identifyDetailed('Lombo de cordeiro'), isNull);
    expect(normalizer.identifyDetailed('Farofa sabor lombo'), isNull);

    for (final (label, name) in [
      ('Lombo bovino', 'Lombo suíno'),
      ('Lombo', 'Lombo bovino'),
      ('Costelinha', 'Costela bovina'),
      ('Filé-mignon suíno', 'Filé-mignon'),
      ('Asas', 'Coxa de frango'),
      ('Pernil', 'Lombo suíno'),
      ('Alcatra', 'Picanha'),
    ]) {
      expect(
        service.matchesProduct(Product(label, null), name),
        isFalse,
        reason: '$label / $name',
      );
    }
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
