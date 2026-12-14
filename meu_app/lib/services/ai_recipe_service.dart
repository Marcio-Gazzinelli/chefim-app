part of '../main.dart';

class AiRecipeIngredient {
  const AiRecipeIngredient({
    required this.name,
    required this.quantity,
    required this.unit,
    required this.origin,
  });

  final String name;
  final String quantity;
  final String unit;
  final String origin;

  factory AiRecipeIngredient.fromJson(Map<String, dynamic> json) {
    return AiRecipeIngredient(
      name: (json['nome'] ?? '').toString(),
      quantity: (json['quantidade'] ?? '').toString(),
      unit: (json['unidade'] ?? '').toString(),
      origin: (json['origem'] ?? 'adicional').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'nome': name,
      'quantidade': quantity,
      'unidade': unit,
      'origem': origin,
    };
  }
}

class AiGeneratedRecipe {
  const AiGeneratedRecipe({
    required this.name,
    required this.servings,
    required this.ingredients,
    required this.steps,
    required this.notes,
    this.scalingData,
    this.estimatedCaloriesTotal,
    this.estimatedCaloriesPerServing,
  });

  final String name;
  final int servings;
  final List<AiRecipeIngredient> ingredients;
  final List<String> steps;
  final List<String> notes;
  final Map<String, dynamic>? scalingData;

  final int? estimatedCaloriesTotal;
  final int? estimatedCaloriesPerServing;

  static int? _positiveInt(dynamic value) {
    final number = value is num
        ? value
        : num.tryParse(value?.toString().replaceAll(',', '.') ?? '');

    if (number == null || !number.isFinite || number <= 0) {
      return null;
    }

    return number.round();
  }

  factory AiGeneratedRecipe.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? scalingData,
  }) {
    final servings = _positiveInt(json['porcoes']) ?? 0;
    final totalCalories = _positiveInt(json['calorias_totais_estimadas']);
    final caloriesPerServing =
        _positiveInt(json['calorias_por_porcao']) ??
        (totalCalories == null || servings <= 0
            ? null
            : (totalCalories / servings).round());

    return AiGeneratedRecipe(
      name: (json['nome'] ?? '').toString(),
      servings: servings,
      ingredients: ((json['ingredientes'] as List?) ?? const [])
          .map(
            (item) => AiRecipeIngredient.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      steps: ((json['preparo'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
      notes: ((json['observacoes'] as List?) ?? const [])
          .map((item) => item.toString())
          .toList(),
      estimatedCaloriesTotal: totalCalories,
      estimatedCaloriesPerServing: caloriesPerServing,
      scalingData: scalingData ?? json['scalingData'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'nome': name,
      'porcoes': servings,
      if (scalingData != null) 'scalingData': scalingData,
      'ingredientes': ingredients
          .map((ingredient) => ingredient.toJson())
          .toList(),
      'preparo': steps,
      'observacoes': notes,
      if (estimatedCaloriesTotal != null)
        'calorias_totais_estimadas': estimatedCaloriesTotal,
      if (estimatedCaloriesPerServing != null)
        'calorias_por_porcao': estimatedCaloriesPerServing,
    };
  }
}

class AiRecipeRateLimitException implements Exception {
  const AiRecipeRateLimitException(this.retryAfter);

  final Duration retryAfter;

  @override
  String toString() =>
      'Limite de uso atingido. Aguarde ${retryAfter.inSeconds} segundos.';
}

class AiRecipeService {
  AiRecipeService._();

  static final instance = AiRecipeService._();
  final Map<bool, DateTime> _blockedUntil = {};

  static String newKey() {
    final random = math.Random.secure();
    return [8, 4, 4, 4, 12]
        .map(
          (len) => List.generate(
            len,
            (_) => random.nextInt(16).toRadixString(16),
          ).join(),
        )
        .join('-');
  }

  void checkRateLimit({bool scaling = false}) {
    final until = _blockedUntil[scaling];
    if (until != null) {
      final remaining = until.difference(DateTime.now());
      if (remaining > Duration.zero) {
        throw AiRecipeRateLimitException(
          Duration(seconds: (remaining.inMilliseconds / 1000).ceil()),
        );
      }
      _blockedUntil.remove(scaling);
    }
  }

  // Configurável na execução do Flutter.
  static const String _baseUrl = String.fromEnvironment(
    'CHEFIM_API_URL',
    defaultValue: '',
  );

  bool _hasConfirmedStockQuantity(Product product) {
    final normalizedUnit = product.unit.trim().toLowerCase();
    final usesLegacyDefault =
        product.quantity == 1 &&
        const {'unidade', 'unidades', 'un', 'und'}.contains(normalizedUnit) &&
        !product.hasPackageInfo;

    // Produtos antigos ou cadastrados sem quantidade recebem automaticamente
    // "1 unidade". Esse valor serve para manter o item utilizável no app, mas
    // não representa uma medida de estoque confirmada para a receita.
    return !usesLegacyDefault;
  }

  Future<AiGeneratedRecipe> adaptRecipe({
    required List<Product> products,
    required Recipe reference,
    required int servings,
    String? requestKey,
    Map<String, Object>? proximity,
  }) async {
    return _generateRecipe(
      products: products,
      servings: servings,
      reference: reference,
      requestKey: requestKey,
      proximity: proximity,
    );
  }

  Future<AiGeneratedRecipe> generateDirectRecipe({
    required List<Product> products,
    required int servings,
    String? requestKey,
  }) {
    return _generateRecipe(
      products: products,
      servings: servings,
      requestKey: requestKey,
    );
  }

  Future<AiGeneratedRecipe> _generateRecipe({
    required List<Product> products,
    required int servings,
    Recipe? reference,
    String? requestKey,
    Map<String, Object>? proximity,
  }) async {
    if (servings < 1 || servings > 50) {
      throw ArgumentError('Informe de 1 a 50 pessoas.');
    }
    if (products.isEmpty || products.length > 3) {
      throw ArgumentError('Selecione de 1 a 3 produtos.');
    }

    final validProducts = products.every((product) {
      final days = product.days;

      return product.quantity.isFinite &&
          product.quantity > 0 &&
          (days == null || days >= 0);
    });

    if (!validProducts) {
      throw ArgumentError('A seleção contém produtos sem estoque ou vencidos.');
    }

    final payload = {
      'modo': reference == null ? 'direta' : 'referencia',
      'porcoes': servings,
      'produtos': products.map((product) {
        final identified = IngredientNormalizerService.instance
            .identifyDetailed(product.name);
        final hasConfirmedQuantity = _hasConfirmedStockQuantity(product);

        return {
          'nome': product.name,
          'categoria': identified?.categoryKey,
          'variedade': identified?.varietyKey,
          'quantidade_informada': hasConfirmedQuantity,
          'quantidade': hasConfirmedQuantity ? product.quantity : null,
          'unidade': hasConfirmedQuantity ? product.unit : null,
        };
      }).toList(),
      if (reference != null)
        'referencia': {
          'id': reference.id,
          'nome': reference.name,
          'ingredientes': reference.ingredients
              .map((ingredient) => ingredient.name)
              .toList(),
          // TheMealDB conserva a medida textual original em unit.
          'medidas_originais': reference.ingredients.map((ingredient) {
            return {
              'nome': ingredient.name,
              'medida': ingredient.quantity == null
                  ? ingredient.unit
                  : '${ingredient.quantity} ${ingredient.unit}'.trim(),
            };
          }).toList(),
          'rendimento_original': reference.servings > 0
              ? reference.servings
              : null,
          'preparo': reference.steps,
        },
      if (reference != null && proximity != null) 'proximidade': proximity,
    };

    return _requestRecipe(payload, servings, requestKey: requestKey);
  }

  Future<AiGeneratedRecipe> scaleRecipe(
    AiGeneratedRecipe recipe,
    int servings,
  ) {
    final data = recipe.scalingData;
    if (data == null) {
      throw StateError('A receita-base não está disponível.');
    }
    return _requestRecipe({
      ...data,
      'modo': 'escala',
      'porcoes': servings,
    }, servings);
  }

  Future<AiGeneratedRecipe> _requestRecipe(
    Map<String, dynamic> payload,
    int servings, {
    String? requestKey,
  }) async {
    final scaling = payload['modo'] == 'escala';
    checkRateLimit(scaling: scaling);
    // Para builds de distribuição, passe CHEFIM_API_URL via --dart-define.
    // Não existe dependência obrigatória de localhost, USB ou Wrangler.
    final apiUri = Uri.tryParse(_baseUrl);
    if (apiUri == null ||
        apiUri.scheme != 'https' ||
        apiUri.host.isEmpty ||
        apiUri.userInfo.isNotEmpty) {
      throw StateError('API do Chefim não configurada (HTTPS).');
    }

    final supabase = Supabase.instance.client;

    final session = supabase.auth.currentSession;
    if (session == null || session.user.isAnonymous) {
      throw StateError('Entre na sua conta para gerar receitas.');
    }
    final requestId = requestKey ?? newKey();
    final uri = apiUri.resolve('/recipes/adapt');

    Future<http.Response> send() => http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Idempotency-Key': requestId,
            'Authorization': 'Bearer ${session.accessToken}',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 90));

    late http.Response response;
    try {
      response = await send();
    } on http.ClientException {
      response = await send();
    }
    if (!scaling) _Plans.refresh();
    if (response.statusCode == 429) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      final delay = Duration(
        seconds: seconds != null && seconds > 0 ? seconds : 60,
      );
      _blockedUntil[scaling] = DateTime.now().add(delay);
      throw AiRecipeRateLimitException(delay);
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      if (response.statusCode == 200) rethrow;
    }

    if (response.statusCode != 200) {
      final message = decoded is Map ? decoded['error'] : null;
      throw StateError(
        message is String && message.isNotEmpty
            ? message
            : 'Falha ao gerar receita. HTTP ${response.statusCode}',
      );
    }

    if (decoded is! Map || decoded['receita'] is! Map) {
      throw const FormatException('Resposta inesperada do backend.');
    }

    final base = decoded['receita_base'] ?? payload['receita_base'];
    final generated = AiGeneratedRecipe.fromJson(
      Map<String, dynamic>.from(decoded['receita'] as Map),
      scalingData: base is Map
          ? {
              'receita_base': base,
              'produtos': payload['produtos'],
              'modo': 'escala',
            }
          : null,
    );

    if (generated.name.trim().isEmpty ||
        generated.servings != servings ||
        generated.ingredients.isEmpty ||
        generated.steps.length < 3) {
      throw const FormatException('A IA retornou uma receita incompleta.');
    }

    return generated;
  }
}
