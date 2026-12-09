part of '../main.dart';

enum _StockMatch { absent, confirmed, checkPastaType }

class RecipeIngredientAvailabilityService {
  RecipeIngredientAvailabilityService._();

  static final instance = RecipeIngredientAvailabilityService._();

  // Só permite estas variedades quando a receita pede o ingrediente genérico.
  static const _genericStockNames = {
    'arroz': {'arroz parboilizado'},
    'batata doce': {'batata doce roxa'},
    'cebola': {'cebola branca', 'cebola roxa'},
    'carne moida': {'patinho moido'},
    'coxa de frango': {'coxa de frango sem pele'},
    'feijao': {'feijao carioca', 'feijao fradinho', 'feijao preto'},
    'oleo': {
      'oleo de girassol',
      'oleo de milho',
      'oleo de soja',
      'oleo vegetal',
    },
    'oleo vegetal': {'oleo de girassol', 'oleo de milho', 'oleo de soja'},
    'peito de frango': {
      'peito de frango congelado',
      'peito de frango sem osso',
      'peito de frango sem pele',
      'peito de frango sem pele e sem osso',
    },
    'sal': {'sal refinado', 'sal marinho'},
  };

  // Um ovo com tamanho, cor ou categoria definidos atende ao pedido genérico.
  static final _wholeEggLabel = RegExp(
    r'^ovos?(?: de galinha)?'
    r'(?:(?: tipo)? (?:pequenos?|medios?|grandes?|extras?|jumbo))?'
    r'(?: (?:brancos?|vermelhos?))?(?: categoria [ab])?'
    r'(?: [0-9]+ (?:unidades?|un))?$',
  );

  bool isAvailable({
    required AiRecipeIngredient ingredient,
    required List<Product> pantryProducts,
  }) {
    return pantryProducts
        .where(_isUsable)
        .any((product) => matchesProduct(product, ingredient.name));
  }

  List<AiRecipeIngredient> availableIngredients({
    required AiGeneratedRecipe recipe,
    required List<Product> pantryProducts,
  }) {
    return recipe.ingredients
        .where(
          (ingredient) => isAvailable(
            ingredient: ingredient,
            pantryProducts: pantryProducts,
          ),
        )
        .toList(growable: false);
  }

  List<AiRecipeIngredient> missingIngredients({
    required AiGeneratedRecipe recipe,
    required List<Product> pantryProducts,
  }) {
    return recipe.ingredients
        .where(
          (ingredient) => !isAvailable(
            ingredient: ingredient,
            pantryProducts: pantryProducts,
          ),
        )
        .toList(growable: false);
  }

  bool _isUsable(Product product) {
    final days = product.days;
    return product.quantity.isFinite &&
        product.quantity > 0 &&
        (days == null || days >= 0);
  }

  bool matchesProduct(Product product, String name) =>
      _match(product, name) != _StockMatch.absent;

  _StockMatch _match(Product product, String name) {
    final normalizer = IngredientNormalizerService.instance;

    // A igualdade textual deve ser avaliada antes de remover a marca cadastrada.
    final rawProductName = normalizer.normalizeText(product.name);
    final rawIngredientName = normalizer.normalizeText(name);
    if (rawProductName.isNotEmpty && rawProductName == rawIngredientName) {
      return _StockMatch.confirmed;
    }

    // Compara o nome comercial completo, retirando apenas o sufixo de
    // embalagem. A marca e o sabor continuam presentes nesta comparação.
    final productLabel = normalizer.stockLabel(product.name);
    if (productLabel.isNotEmpty &&
        productLabel == normalizer.stockLabel(name)) {
      return _StockMatch.confirmed;
    }

    final productName = normalizer.stockName(
      product.name,
      brand: product.brand,
    );
    final ingredientName = normalizer.stockName(name);
    if (productName.isEmpty || ingredientName.isEmpty) {
      return _StockMatch.absent;
    }
    if (productName == ingredientName ||
        (_genericStockNames[ingredientName]?.contains(productName) ?? false)) {
      return _StockMatch.confirmed;
    }

    final stock = normalizer.stockVariety(productName);
    if (ingredientName == 'ovo' && _wholeEggLabel.hasMatch(productLabel)) {
      return _StockMatch.confirmed;
    }
    final needed = normalizer.stockVariety(ingredientName);
    if (stock == null ||
        needed == null ||
        stock.categoryKey != needed.categoryKey) {
      return _StockMatch.absent;
    }
    if (stock.categoryKey == 'macarrao' &&
        !stock.hasVariety &&
        needed.hasVariety) {
      return _StockMatch.checkPastaType;
    }

    final compatible =
        (!needed.hasVariety || needed.varietyKey == stock.varietyKey) &&
        normalizer.matchType(stock, needed) != IngredientMatchType.incompatible;
    return compatible ? _StockMatch.confirmed : _StockMatch.absent;
  }

  ({
    Map<Product, double> after,
    Map<Product, Set<String>> pastaTypes,
    List<String> notices,
  })
  preview(AiGeneratedRecipe recipe, List<Product> stock) {
    final after = <Product, double>{};
    final pastaTypes = <Product, Set<String>>{};
    final notices = <String>[];

    // getProducts entrega os lotes na ordem de vencimento.
    for (final item in recipe.ingredients) {
      final confirmed = <Product>[];
      final provisional = <Product>[];

      for (final product in stock) {
        if (product.id == null || !_isUsable(product)) {
          continue;
        }
        final match = _match(product, item.name);
        if (match == _StockMatch.confirmed) {
          confirmed.add(product);
        }
        if (match == _StockMatch.checkPastaType) {
          provisional.add(product);
        }
      }

      if (confirmed.isEmpty && provisional.isEmpty) {
        continue;
      }

      final amount = _recipeAmount(item.quantity);
      if (amount == null) {
        notices.add('${item.name}: quantidade indefinida.');
        continue;
      }

      var remaining = amount;
      var compatible = false;
      for (final p in [...confirmed, ...provisional]) {
        final source = _stockMeasure(item.unit);
        final target = _stockMeasure(p.unit);
        if (source.$1.isEmpty || source.$1 != target.$1) {
          continue;
        }

        compatible = true;
        final balance = after[p] ?? p.quantity;
        final needed = remaining * source.$2 / target.$2;
        final used = needed.clamp(0.0, balance).toDouble();
        if (used > 0) {
          final leftover = balance - used;
          after[p] = leftover < 0.000000001 ? 0.0 : leftover;
          if (provisional.contains(p)) {
            (pastaTypes[p] ??= <String>{}).add(item.name);
          }
        }

        remaining -= used * target.$2 / source.$2;
        if (remaining < 0.0000001) {
          break;
        }
      }

      if (!compatible) {
        final units = {
          ...confirmed,
          ...provisional,
        }.map((p) => p.unit).toSet().join(', ');
        final check = provisional.isEmpty ? '' : ' Confira o tipo de macarrão.';
        notices.add(
          '${item.name}: a receita usa ${item.unit} e a despensa usa $units. '
          'Confira a quantidade manualmente.$check',
        );
      } else if (remaining >= 0.0000001) {
        notices.add(
          '${item.name}: faltam ${_formatAmount(remaining)} ${item.unit}.',
        );
      }
    }

    return (after: after, pastaTypes: pastaTypes, notices: notices);
  }
}

double? _recipeAmount(String text) {
  final value = text.trim().replaceAll(',', '.');
  final fraction = RegExp(r'^(?:(\d+)\s+)?(\d+)/(\d+)$').firstMatch(value);
  final amount = fraction == null
      ? double.tryParse(value)
      : double.parse(fraction[1] ?? '0') +
            double.parse(fraction[2]!) / double.parse(fraction[3]!);
  return amount != null && amount.isFinite && amount > 0 ? amount : null;
}

(String, double) _stockMeasure(String unit) {
  final key = IngredientNormalizerService.instance.normalizeText(unit);
  return switch (key) {
    'kg' ||
    'quilo' ||
    'quilos' ||
    'quilograma' ||
    'quilogramas' => ('massa', 1000),
    'g' || 'gr' || 'grama' || 'gramas' => ('massa', 1),
    'l' || 'litro' || 'litros' => ('volume', 1000),
    'ml' || 'mililitro' || 'mililitros' => ('volume', 1),
    'colher de sopa' || 'colheres de sopa' => ('volume', 15),
    'colher de cha' || 'colheres de cha' => ('volume', 5),
    'xicara' || 'xicaras' => ('volume', 240),
    'un' || 'und' || 'unidade' || 'unidades' => ('unidade', 1),
    _ => (key.replaceFirst(RegExp(r's$'), ''), 1),
  };
}
