part of '../main.dart';

enum CulinaryMethod {
  sauce,
  stew,
  boiled,
  baked,
  fried,
  grilled,
  raw,
  dough,
  unknown,
}

extension CulinaryMethodLabel on CulinaryMethod {
  String get requestValue => switch (this) {
        CulinaryMethod.sauce => 'molho/panela',
        CulinaryMethod.stew => 'ensopado',
        CulinaryMethod.boiled => 'cozimento em água',
        CulinaryMethod.baked => 'forno',
        CulinaryMethod.fried => 'fritura',
        CulinaryMethod.grilled => 'grelha',
        CulinaryMethod.raw => 'preparo frio',
        CulinaryMethod.dough => 'massa/forno',
        CulinaryMethod.unknown => 'não identificado',
      };
}

class CulinaryProximity {
  const CulinaryProximity({
    required this.confidence,
    required this.method,
    required this.missingEssentialIngredients,
    required this.techniqueWarnings,
    required this.hasHardTechniqueConflict,
  });

  static const double minimumConfidence = 0.62;

  final double confidence;
  final CulinaryMethod method;
  final List<String> missingEssentialIngredients;
  final List<String> techniqueWarnings;
  final bool hasHardTechniqueConflict;

  bool get isTrusted =>
      confidence >= minimumConfidence && !hasHardTechniqueConflict;

  Map<String, Object> toRequestJson() => {
        'confianca': double.parse(confidence.toStringAsFixed(4)),
        'limite_confianca': minimumConfidence,
        'metodo': method.requestValue,
        'ingredientes_essenciais_ausentes': missingEssentialIngredients,
        'conflito_tecnica': hasHardTechniqueConflict,
      };
}

class TheMealDbRankedRecipe {
  const TheMealDbRankedRecipe({
    required this.recipe,
    required this.matchedIngredients,
    required this.extraIngredients,
    required this.score,
    required this.proximity,
    this.exactMatches = 0,
    this.substitutions = const [],
    this.availableMarketIngredients = const [],
  });

  final Recipe recipe;
  final List<String> matchedIngredients;
  final List<String> extraIngredients;
  final int score;
  final int exactMatches;
  final List<String> substitutions;
  final List<String> availableMarketIngredients;
  final CulinaryProximity proximity;

  int get matchedCount => matchedIngredients.length;
  int get directMatches => matchedCount - substitutions.length;
  int get extraCount => extraIngredients.length;
  double get confidence => proximity.confidence;
  bool get isTrustedReference => proximity.isTrusted;

  Map<String, Object> proximityRequestJson() => {
        ...proximity.toRequestJson(),
        'ingredientes_cobertos': matchedIngredients,
        'substituicoes': substitutions,
        'disponiveis_mercado': availableMarketIngredients,
      };
}

class TheMealDbRankingService {
  TheMealDbRankingService._();

  static final instance = TheMealDbRankingService._();

  final IngredientNormalizerService _normalizer =
      IngredientNormalizerService.instance;

  static const int _maxSearchTermsPerIngredient = 6;
  static const int _maxCandidatesForDetails = 10;
  static const Duration _requestSpacing = Duration(milliseconds: 350);

  static const Set<String> _basicIngredients = {
    'water',
    'salt',
    'pepper',
    'black pepper',
    'ground black pepper',
    'oil',
    'vegetable oil',
    'olive oil',
  };

  static const Set<String> _proteinKeys = {
    'frango',
    'carne_bovina',
    'carne_suina',
    'bacon',
    'linguica',
    'presunto',
    'peixe',
    'camarao',
    'lula',
    'tofu',
    'ovo',
  };

  static const Set<String> _starchKeys = {
    'macarrao',
    'macarrao_arroz',
    'arroz',
    'batata',
    'batata_doce',
    'pao',
    'tapioca',
    'mandioca',
    'quinoa',
  };

  static const Set<String> _tomatoBaseKeys = {
    'tomate',
    'molho_tomate',
    'extrato_tomate',
  };

  static const Set<String> _creamyBaseKeys = {
    'creme_de_leite',
    'requeijao',
    'cream_cheese',
    'iogurte',
  };

  static const Set<String> _binderKeys = {
    'ovo',
    'queijo',
    'creme_de_leite',
    'requeijao',
    'cream_cheese',
    'leite',
    'farinha_trigo',
    'amido_milho',
    'farinha_rosca',
  };

  static const Set<String> _leavenerKeys = {
    'fermento_quimico',
    'fermento_biologico',
    'fermento_generico',
    'bicarbonato',
  };

  Future<List<TheMealDbRankedRecipe>> searchAndRankProducts({
    required List<Product> products,
    List<Product> pantryProducts = const [],
  }) async {
    final usableProducts = products
        .where((product) {
          final days = product.days;
          return product.quantity > 0 &&
              product.quantity.isFinite &&
              (days == null || days >= 0);
        })
        .toList(growable: false);

    final selection = _identifySelection(
      [
        for (final product in usableProducts)
          _ProductSelectionInput(product.name, product.days),
      ],
    );

    return _searchAndRankSelection(selection, [
      for (final p in [...products, ...pantryProducts])
        if (p.quantity.isFinite && p.quantity > 0 && (p.days ?? 0) >= 0) p.name,
    ]);
  }

  Future<List<TheMealDbRankedRecipe>> searchAndRank({
    required List<String> productNames,
  }) {
    final selection = _identifySelection(
      [for (final name in productNames) _ProductSelectionInput(name, null)],
    );
    return _searchAndRankSelection(selection, productNames);
  }

  Future<List<TheMealDbRankedRecipe>> _searchAndRankSelection(
    List<_PantrySelection> selection,
    List<String> pantryNames,
  ) async {
    if (selection.isEmpty) return [];
    final market = await _marketCosts(pantryNames);

    final primaryTermGroups = [
      for (final item in selection)
        _normalizer.searchTermsForIngredient(item.ingredient),
    ];
    final recipes = await _loadRecipes(primaryTermGroups);
    var ranking = await compute(_rankInBackground, (recipes, selection, market));

    if (ranking.isNotEmpty &&
        ranking.first.matchedCount == selection.length &&
        ranking.first.isTrustedReference) {
      return ranking;
    }

    final fallbackTermGroups = <Set<String>>[];
    for (var index = 0; index < selection.length; index++) {
      final expanded = _normalizer.searchTermsForIngredient(
        selection[index].ingredient,
        includeAdaptations: true,
      );
      final fallback = {...expanded}..removeAll(primaryTermGroups[index]);
      if (fallback.isNotEmpty) fallbackTermGroups.add(fallback);
    }

    if (fallbackTermGroups.isEmpty) return ranking;

    try {
      final fallback = await _loadRecipes(fallbackTermGroups);
      final combined = {
        for (final recipe in [...recipes, ...fallback]) recipe.id: recipe,
      };
      ranking = await compute(
        _rankInBackground,
        (combined.values.toList(), selection, market),
      );
    } catch (_) {
      if (ranking.isEmpty) rethrow;
    }

    return ranking;
  }

  List<_PantrySelection> _identifySelection(
    List<_ProductSelectionInput> inputs,
  ) {
    final ingredients = <(String, String?), _PantrySelection>{};

    for (final input in inputs) {
      final ingredient = _normalizer.identifyDetailed(input.name);
      if (ingredient == null) continue;

      final key = (ingredient.categoryKey, ingredient.varietyKey);
      final candidate = _PantrySelection(
        ingredient: ingredient,
        daysUntilExpiry: input.daysUntilExpiry,
      );
      final previous = ingredients[key];

      if (previous == null ||
          _expiryUrgency(candidate.daysUntilExpiry) >
              _expiryUrgency(previous.daysUntilExpiry)) {
        ingredients[key] = candidate;
      }
    }

    return ingredients.values.toList(growable: false);
  }

  Future<List<Recipe>> _loadRecipes(
    List<Set<String>> searchTermGroups,
  ) async {
    final service = TheMealDbService.instance;
    final candidatesById = <String, TheMealDbSummary>{};
    final matchedGroupsById = <String, Set<int>>{};
    final termHitsById = <String, int>{};
    var failedSearches = 0;

    for (var groupIndex = 0;
        groupIndex < searchTermGroups.length;
        groupIndex++) {
      final terms = searchTermGroups[groupIndex]
          .map((term) => term.trim().toLowerCase())
          .where((term) => term.isNotEmpty)
          .toSet()
          .take(_maxSearchTermsPerIngredient);

      for (final term in terms) {
        try {
          final candidates = await service.searchByIngredientsCached([term]);

          for (final candidate in candidates) {
            candidatesById.putIfAbsent(candidate.id, () => candidate);
            matchedGroupsById
                .putIfAbsent(candidate.id, () => <int>{})
                .add(groupIndex);
            termHitsById.update(
              candidate.id,
              (hits) => hits + 1,
              ifAbsent: () => 1,
            );
          }
        } on TheMealDbRateLimitException {
          // Pare imediatamente: a tela pode recorrer à geração direta.
          rethrow;
        } catch (_) {
          failedSearches++;
        }

        await Future<void>.delayed(_requestSpacing);
      }
    }

    final candidates = candidatesById.values.toList()
      ..sort((first, second) {
        final firstCoverage = matchedGroupsById[first.id]?.length ?? 0;
        final secondCoverage = matchedGroupsById[second.id]?.length ?? 0;
        final coverage = secondCoverage.compareTo(firstCoverage);
        if (coverage != 0) return coverage;

        final hits = (termHitsById[second.id] ?? 0)
            .compareTo(termHitsById[first.id] ?? 0);
        if (hits != 0) return hits;

        return first.name.compareTo(second.name);
      });

    final recipes = <Recipe>[];
    var failedDetails = 0;

    for (final candidate in candidates.take(_maxCandidatesForDetails)) {
      try {
        final recipe = await service.getRecipeByIdCached(candidate.id);
        if (recipe != null) recipes.add(recipe);
      } on TheMealDbRateLimitException {
        if (recipes.isEmpty) rethrow;
        return recipes;
      } catch (_) {
        failedDetails++;
      }

      await Future<void>.delayed(_requestSpacing);
    }

    if (failedSearches > 0 || failedDetails > 0) {
      debugPrint(
        'TheMealDB: busca concluída com $failedSearches consulta(s) de '
        'ingrediente e $failedDetails detalhe(s) indisponível(is).',
      );
    }

    return recipes;
  }

  List<TheMealDbRankedRecipe> rankRecipes(
    List<Recipe> recipes, {
    required List<NormalizedIngredient> selectedIngredients,
    List<String> productNames = const [],
  }) {
    final selection = productNames.isEmpty
        ? [
            for (final ingredient in selectedIngredients)
              _PantrySelection(
                ingredient: IdentifiedIngredient(
                  originalName: ingredient.name,
                  category: ingredient,
                ),
              ),
          ]
        : _identifySelection(
            [
              for (final name in productNames)
                _ProductSelectionInput(name, null),
            ],
          );
    return _rank(recipes, selection);
  }

  List<TheMealDbRankedRecipe> _rank(
    Iterable<Recipe> recipes,
    List<_PantrySelection> selection, [
    Map<String, double> market = const {},
  ]) {
    return recipes.map((recipe) => _evaluate(recipe, selection, market)).toList()
      ..sort((a, b) {
        final confidence = b.confidence.compareTo(a.confidence);
        if (confidence != 0) return confidence;

        final coverage = b.matchedCount.compareTo(a.matchedCount);
        if (coverage != 0) return coverage;

        final direct = b.directMatches.compareTo(a.directMatches);
        if (direct != 0) return direct;

        final missing = a.proximity.missingEssentialIngredients.length
            .compareTo(b.proximity.missingEssentialIngredients.length);
        if (missing != 0) return missing;

        final score = b.score.compareTo(a.score);
        if (score != 0) return score;

        return a.recipe.name.compareTo(b.recipe.name);
      });
  }

  TheMealDbRankedRecipe _evaluate(
    Recipe recipe,
    List<_PantrySelection> selection,
    Map<String, double> market,
  ) {
    var assignments = <BigInt, _IngredientAssignment>{
      BigInt.zero: const _IngredientAssignment(),
    };

    for (var recipeIndex = 0;
        recipeIndex < recipe.ingredients.length;
        recipeIndex++) {
      final ingredient = recipe.ingredients[recipeIndex];
      final identified = _normalizer.identifyDetailed(ingredient.name);
      final isBasic = _isBasicIngredient(ingredient.name, identified);
      final matches = [
        for (final product in selection)
          _matchQuality(product.ingredient, identified),
      ];

      final next = <BigInt, _IngredientAssignment>{};
      for (final entry in assignments.entries) {
        final used = entry.key;
        final assignment = entry.value;
        _keepBest(
          next,
          used,
          isBasic ? assignment : assignment.withExtra(ingredient.name),
        );

        for (var selectionIndex = 0;
            selectionIndex < selection.length;
            selectionIndex++) {
          final bit = BigInt.one << selectionIndex;
          if ((used & bit) != BigInt.zero) continue;

          final quality = matches[selectionIndex];
          if (quality == _CulinaryMatchQuality.none) continue;

          _keepBest(
            next,
            used | bit,
            assignment.withMatch(
              recipeIngredient: ingredient.name,
              recipeIngredientIndex: recipeIndex,
              selectionIndex: selectionIndex,
              product: selection[selectionIndex],
              quality: quality,
            ),
          );
        }
      }
      assignments = next;
    }

    final best = assignments.values.reduce(
      (first, second) => first.compareTo(second) >= 0 ? first : second,
    );
    final method = _detectMethod(recipe);
    final recipeName = _normalizer.normalizeText(recipe.name);
    final missingEssentials = <String>[];
    var essentialCount = 0;

    for (var index = 0; index < recipe.ingredients.length; index++) {
      final ingredient = recipe.ingredients[index];
      final identified = _normalizer.identifyDetailed(ingredient.name);
      if (!_isEssentialIngredient(
        identified,
        ingredient.name,
        recipeName,
        method,
      )) {
        continue;
      }
      essentialCount++;
      if (!best.matchedRecipeIndexes.contains(index)) {
        missingEssentials.add(ingredient.name);
      }
    }

    final warnings = <String>[];
    final selectedRoles = _mealRolesForSelection(selection);
    final matchedRoles = <String>{};
    for (final index in best.matchedSelectionIndexes) {
      matchedRoles.addAll(
        _mealRolesForKey(selection[index].ingredient.categoryKey),
      );
    }

    final allSteps = _normalizer.normalizeText(recipe.steps.join(' '));
    final selectedHasPasta = selection.any(
      (item) => {'macarrao', 'macarrao_arroz'}
          .contains(item.ingredient.categoryKey),
    );
    final selectedHasBinder = selection.any(
      (item) => _binderKeys.contains(item.ingredient.categoryKey),
    );
    final longBakeAfterCookingPasta = selectedHasPasta &&
        method == CulinaryMethod.baked &&
        RegExp(r'\b(?:cook|boil|cozinh|ferv)\w*\b').hasMatch(allSteps) &&
        _containsLongBake(recipe.steps);

    var hardTechniqueConflict = false;
    if (method == CulinaryMethod.baked &&
        selectedHasPasta &&
        !selectedHasBinder &&
        missingEssentials.length >= 2) {
      hardTechniqueConflict = true;
      warnings.add(
        'A técnica de forno depende de ingredientes estruturais ausentes.',
      );
    }
    if (longBakeAfterCookingPasta) {
      hardTechniqueConflict = true;
      warnings.add(
        'A referência cozinha a massa e ainda aplica forno prolongado.',
      );
    }

    final coverage = selection.isEmpty
        ? 0.0
        : best.matched.length / selection.length;
    final quality = selection.isEmpty
        ? 0.0
        : best.qualityPoints / (selection.length * 100);
    final essentialCoverage = essentialCount == 0
        ? 1.0
        : (1 - missingEssentials.length / essentialCount)
            .clamp(0.0, 1.0)
            .toDouble();
    final techniqueScore = hardTechniqueConflict
        ? 0.15
        : warnings.isEmpty
            ? 1.0
            : 0.65;
    final substitutionScore = selection.isEmpty
        ? 0.0
        : (1 - best.substitutions.length / selection.length)
            .clamp(0.0, 1.0)
            .toDouble();
    final roleCompatibility = selectedRoles.isEmpty
        ? 1.0
        : selectedRoles.where(matchedRoles.contains).length /
            selectedRoles.length;
    final expiryScore = _expiryCoverage(
      selection,
      best.matchedSelectionIndexes,
    );
    final extraPenalty = (best.extras.length * 0.018)
        .clamp(0.0, 0.16)
        .toDouble();
    final hasStrongSelectedCoverage = selection.length >= 2 &&
        best.matched.length == selection.length &&
        quality >= 0.70 &&
        best.substitutions.length < selection.length;

    var confidence = 0.34 * coverage +
        0.23 * quality +
        0.14 * essentialCoverage +
        0.14 * techniqueScore +
        0.08 * substitutionScore +
        0.04 * roleCompatibility +
        0.03 * expiryScore -
        extraPenalty;

    if (coverage < 0.67) {
      confidence = confidence.clamp(0.0, 0.58).toDouble();
    }
    if (best.substitutions.length == selection.length && selection.isNotEmpty) {
      confidence = confidence.clamp(0.0, 0.60).toDouble();
    }
    // Ingredientes essenciais ausentes normalmente serão adicionados à lista.
    // Isso não torna a referência inadequada quando ela cobre fortemente todos
    // os produtos escolhidos. É o caso de bolos, que naturalmente também
    // exigem farinha, ovos, açúcar e gordura além dos itens selecionados.
    if (missingEssentials.length >= 3 && !hasStrongSelectedCoverage) {
      confidence = confidence.clamp(0.0, 0.58).toDouble();
    }
    if (hardTechniqueConflict) {
      confidence = confidence.clamp(0.0, 0.55).toDouble();
    }
    final available = <String>[];
    var marketPenalty = 0.0;
    for (final name in recipe.ingredients.map((item) => item.name).toSet()) {
      final cost = market[_normalizer.normalizeText(name)];
      if (cost == 0) available.add(name);
      if (cost != null) marketPenalty += cost;
    }
    confidence = (confidence - marketPenalty).clamp(0.0, 1.0).toDouble();

    final proximity = CulinaryProximity(
      confidence: confidence,
      method: method,
      missingEssentialIngredients: List.unmodifiable(missingEssentials),
      techniqueWarnings: List.unmodifiable(warnings),
      hasHardTechniqueConflict: hardTechniqueConflict,
    );

    return TheMealDbRankedRecipe(
      recipe: recipe,
      availableMarketIngredients: available,
      matchedIngredients: List.unmodifiable(best.matched),
      extraIngredients: List.unmodifiable(best.extras),
      exactMatches: best.exact,
      substitutions: List.unmodifiable(best.substitutions),
      proximity: proximity,
      score: (confidence * 1000).round() +
          best.matched.length * 10 +
          best.exact * 2 -
          best.extras.length,
    );
  }

  _CulinaryMatchQuality _matchQuality(
    IdentifiedIngredient product,
    IdentifiedIngredient? recipeIngredient,
  ) {
    if (recipeIngredient == null) return _CulinaryMatchQuality.none;

    return switch (_normalizer.matchType(product, recipeIngredient)) {
      IngredientMatchType.exact => _CulinaryMatchQuality.exact,
      IngredientMatchType.sameCategory => _CulinaryMatchQuality.sameCategory,
      IngredientMatchType.differentVariety =>
        _CulinaryMatchQuality.differentVariety,
      IngredientMatchType.incompatible =>
        _sharesSubstitutionRole(
          product.categoryKey,
          recipeIngredient.categoryKey,
        )
            ? _CulinaryMatchQuality.sameRole
            : _CulinaryMatchQuality.none,
      IngredientMatchType.unknown => _CulinaryMatchQuality.none,
    };
  }

  bool _sharesSubstitutionRole(String first, String second) {
    final firstRoles = _substitutionRolesForKey(first);
    final secondRoles = _substitutionRolesForKey(second);
    return firstRoles.any(secondRoles.contains);
  }

  Set<String> _substitutionRolesForKey(String key) {
    if (_proteinKeys.contains(key)) return const {'protein'};
    if (_starchKeys.contains(key)) return const {'starch'};
    if (_tomatoBaseKeys.contains(key)) return const {'tomato_base'};
    if (_creamyBaseKeys.contains(key)) return const {'creamy_base'};
    return const {};
  }

  Set<String> _mealRolesForKey(String key) {
    if (_proteinKeys.contains(key)) return const {'protein'};
    if (_starchKeys.contains(key)) return const {'starch'};
    if (_tomatoBaseKeys.contains(key) ||
        _creamyBaseKeys.contains(key) ||
        {'leite_coco', 'molho_soja', 'caldo'}.contains(key)) {
      return const {'sauce'};
    }
    return const {};
  }

  Set<String> _mealRolesForSelection(List<_PantrySelection> selection) => {
        for (final item in selection)
          ..._mealRolesForKey(item.ingredient.categoryKey),
      };

  bool _isBasicIngredient(
    String name,
    IdentifiedIngredient? identified,
  ) {
    if (_basicIngredients.contains(_normalizer.normalizeText(name))) {
      return true;
    }
    return {'agua', 'sal', 'pimenta', 'oleo', 'azeite'}
        .contains(identified?.categoryKey);
  }

  bool _isEssentialIngredient(
    IdentifiedIngredient? ingredient,
    String originalName,
    String recipeName,
    CulinaryMethod method,
  ) {
    if (ingredient == null || _isBasicIngredient(originalName, ingredient)) {
      return false;
    }

    final key = ingredient.categoryKey;
    final normalizedName = _normalizer.normalizeText(originalName);
    if (recipeName.contains(normalizedName) ||
        normalizedName.contains(recipeName)) {
      return true;
    }
    if (_proteinKeys.contains(key) ||
        _starchKeys.contains(key) ||
        _leavenerKeys.contains(key)) {
      return true;
    }
    if (method == CulinaryMethod.baked || method == CulinaryMethod.dough) {
      return _binderKeys.contains(key) ||
          {'acucar', 'manteiga', 'margarina'}.contains(key);
    }
    if (recipeName.contains('stroganoff') ||
        recipeName.contains('strogonoff')) {
      return _creamyBaseKeys.contains(key) || _proteinKeys.contains(key);
    }
    if (recipeName.contains('carbonara')) {
      return {'ovo', 'queijo', 'bacon', 'macarrao'}.contains(key);
    }
    if (method == CulinaryMethod.sauce || method == CulinaryMethod.stew) {
      return _tomatoBaseKeys.contains(key) ||
          _creamyBaseKeys.contains(key) ||
          {'leite_coco', 'caldo'}.contains(key);
    }
    return false;
  }

  CulinaryMethod _detectMethod(Recipe recipe) {
    final text = _normalizer.normalizeText(
      '${recipe.name} ${recipe.steps.join(' ')}',
    );
    if (RegExp(r'\b(cake|bread|bolo|pao|massa de torta)\b').hasMatch(text)) {
      return CulinaryMethod.dough;
    }
    if (RegExp(r'\b(bake|baked|oven|roast|forno|assar|assado|gratin)\w*\b')
        .hasMatch(text)) {
      return CulinaryMethod.baked;
    }
    if (RegExp(r'\b(stew|stewed|ensop|curry|simmer)\w*\b').hasMatch(text)) {
      return CulinaryMethod.stew;
    }
    if (RegExp(r'\b(stroganoff|strogonoff|sauce|molho|creamy)\b')
        .hasMatch(text)) {
      return CulinaryMethod.sauce;
    }
    if (RegExp(r'\b(deep fry|fried|fry|frit)\w*\b').hasMatch(text)) {
      return CulinaryMethod.fried;
    }
    if (RegExp(r'\b(grill|barbecue|grelh|churrasc)\w*\b').hasMatch(text)) {
      return CulinaryMethod.grilled;
    }
    if (RegExp(r'\b(salad|salada|raw|cru)\w*\b').hasMatch(text)) {
      return CulinaryMethod.raw;
    }
    if (RegExp(r'\b(boil|boiled|cook the pasta|cozinhe|ferva)\w*\b')
        .hasMatch(text)) {
      return CulinaryMethod.boiled;
    }
    return CulinaryMethod.unknown;
  }

  bool _containsLongBake(List<String> steps) {
    for (final step in steps) {
      final normalized = _normalizer.normalizeText(step);
      if (!RegExp(r'\b(bake|oven|forno|assar|asse)\w*\b')
          .hasMatch(normalized)) {
        continue;
      }
      for (final match
          in RegExp(r'\b(\d{1,3})\s*(?:minutes?|minutos?|mins?)\b')
              .allMatches(normalized)) {
        final minutes = int.tryParse(match.group(1) ?? '');
        if (minutes != null && minutes > 30) return true;
      }
      if (RegExp(r'\b(?:one|uma)\s+hour\b|\b1\s+hora\b')
          .hasMatch(normalized)) {
        return true;
      }
    }
    return false;
  }

  void _keepBest(
    Map<BigInt, _IngredientAssignment> assignments,
    BigInt used,
    _IngredientAssignment candidate,
  ) {
    final previous = assignments[used];
    if (previous == null || candidate.compareTo(previous) > 0) {
      assignments[used] = candidate;
    }
  }
}

Future<Map<String, double>> _marketCosts(List<String> pantryNames) async {
  WidgetsFlutterBinding.ensureInitialized();
  final normalize = IngredientNormalizerService.instance.normalizeText;
  final stock = pantryNames.map(normalize).map((n) => ' $n ').toSet();
  final rules = jsonDecode(await rootBundle.loadString('assets/mercado_br.json')) as List;
  final costs = <String, double>{};
  for (final rule in rules) {
    final aliases = (rule['nomes'] as List).cast<String>().map(normalize).toList();
    final available = aliases.any((alias) => stock.any((n) => n.contains(' $alias ')));
    for (final alias in aliases) {
      costs[alias] = available ? 0.0 : (rule['alternativa'] == null ? 0.10 : 0.025);
    }
  }
  return costs;
}

List<TheMealDbRankedRecipe> _rankInBackground(
  (List<Recipe>, List<_PantrySelection>, Map<String, double>) input,
) {
  final (recipes, selection, market) = input;
  return TheMealDbRankingService.instance._rank(recipes, selection, market);
}

class _ProductSelectionInput {
  const _ProductSelectionInput(this.name, this.daysUntilExpiry);

  final String name;
  final int? daysUntilExpiry;
}

class _PantrySelection {
  const _PantrySelection({
    required this.ingredient,
    this.daysUntilExpiry,
  });

  final IdentifiedIngredient ingredient;
  final int? daysUntilExpiry;
}

enum _CulinaryMatchQuality {
  exact(100),
  sameCategory(88),
  differentVariety(72),
  sameRole(48),
  none(0);

  const _CulinaryMatchQuality(this.points);
  final int points;
}

class _IngredientAssignment implements Comparable<_IngredientAssignment> {
  const _IngredientAssignment({
    this.matched = const [],
    this.extras = const [],
    this.substitutions = const [],
    this.matchedSelectionIndexes = const [],
    this.matchedRecipeIndexes = const [],
    this.exact = 0,
    this.qualityPoints = 0,
    this.expiryPoints = 0,
  });

  final List<String> matched;
  final List<String> extras;
  final List<String> substitutions;
  final List<int> matchedSelectionIndexes;
  final List<int> matchedRecipeIndexes;
  final int exact;
  final int qualityPoints;
  final double expiryPoints;

  _IngredientAssignment withExtra(String ingredient) {
    return _IngredientAssignment(
      matched: matched,
      extras: [...extras, ingredient],
      substitutions: substitutions,
      matchedSelectionIndexes: matchedSelectionIndexes,
      matchedRecipeIndexes: matchedRecipeIndexes,
      exact: exact,
      qualityPoints: qualityPoints,
      expiryPoints: expiryPoints,
    );
  }

  _IngredientAssignment withMatch({
    required String recipeIngredient,
    required int recipeIngredientIndex,
    required int selectionIndex,
    required _PantrySelection product,
    required _CulinaryMatchQuality quality,
  }) {
    final isSubstitution =
        quality == _CulinaryMatchQuality.differentVariety ||
            quality == _CulinaryMatchQuality.sameRole;
    return _IngredientAssignment(
      matched: [...matched, product.ingredient.originalName],
      extras: extras,
      substitutions: [
        ...substitutions,
        if (isSubstitution)
          '$recipeIngredient → ${product.ingredient.originalName}',
      ],
      matchedSelectionIndexes: [...matchedSelectionIndexes, selectionIndex],
      matchedRecipeIndexes: [...matchedRecipeIndexes, recipeIngredientIndex],
      exact: exact + (quality == _CulinaryMatchQuality.exact ? 1 : 0),
      qualityPoints: qualityPoints + quality.points,
      expiryPoints: expiryPoints + _expiryUrgency(product.daysUntilExpiry),
    );
  }

  @override
  int compareTo(_IngredientAssignment other) {
    final coverage = matched.length.compareTo(other.matched.length);
    if (coverage != 0) return coverage;

    final quality = qualityPoints.compareTo(other.qualityPoints);
    if (quality != 0) return quality;

    final expiry = expiryPoints.compareTo(other.expiryPoints);
    if (expiry != 0) return expiry;

    return other.extras.length.compareTo(extras.length);
  }
}

double _expiryUrgency(int? days) {
  if (days == null || days > 30) return 0;
  if (days <= 0) return 1;
  if (days <= 3) return 0.8;
  if (days <= 7) return 0.6;
  if (days <= 15) return 0.3;
  return 0.1;
}

double _expiryCoverage(
  List<_PantrySelection> selection,
  List<int> matchedIndexes,
) {
  final total = selection.fold<double>(
    0,
    (sum, item) => sum + _expiryUrgency(item.daysUntilExpiry),
  );
  if (total == 0) return 0.5;

  final matched = matchedIndexes.fold<double>(
    0,
    (sum, index) => sum + _expiryUrgency(selection[index].daysUntilExpiry),
  );
  return (matched / total).clamp(0.0, 1.0).toDouble();
}
