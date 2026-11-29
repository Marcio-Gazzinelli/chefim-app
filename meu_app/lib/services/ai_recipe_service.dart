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
      name: json['nome'] as String,
      quantity: json['quantidade'] as String,
      unit: json['unidade'] as String,
      origin: json['origem'] as String,
    );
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
  });

  final String name;
  final int servings;
  final List<AiRecipeIngredient> ingredients;
  final List<String> steps;
  final List<String> notes;
  final Map<String, dynamic>? scalingData;

  factory AiGeneratedRecipe.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? scalingData,
  }) {
    return AiGeneratedRecipe(
      name: json['nome'] as String,
      servings: json['porcoes'] as int,
      ingredients: (json['ingredientes'] as List)
          .map(
            (item) => AiRecipeIngredient.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .toList(),
      steps: List<String>.from(json['preparo'] as List),
      notes: List<String>.from((json['observacoes'] as List?) ?? []),
      scalingData: scalingData,
    );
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
    final usesLegacyDefault = product.quantity == 1 &&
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
    Map<String, Object>? proximity,
  }) async {
    return _generateRecipe(
      products: products,
      servings: servings,
      reference: reference,
      proximity: proximity,
    );
  }

  Future<AiGeneratedRecipe> generateDirectRecipe({
    required List<Product> products,
    required int servings,
  }) {
    return _generateRecipe(
      products: products,
      servings: servings,
    );
  }

  Future<AiGeneratedRecipe> _generateRecipe({
    required List<Product> products,
    required int servings,
    Recipe? reference,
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
      if (reference != null && proximity != null)
        'proximidade': proximity,
    };

    return _requestRecipe(payload, servings);
  }

  Future<AiGeneratedRecipe> scaleRecipe(
    AiGeneratedRecipe recipe,
    int servings,
  ) {
    final data = recipe.scalingData;
    if (data == null) {
      throw StateError('A receita-base não está disponível.');
    }
    return _requestRecipe(
      {...data, 'modo': 'escala', 'porcoes': servings},
      servings,
    );
  }

  Future<AiGeneratedRecipe> _requestRecipe(
    Map<String, dynamic> payload,
    int servings,
  ) async {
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

    var session = supabase.auth.currentSession;

    // Cria uma identidade anônima somente quando necessário.
    if (session == null) {
      try {
        final response = await supabase.auth.signInAnonymously();
        session = response.session;
      } catch (error) {
        debugPrint('Chefim: erro na autenticação anônima: $error');

        throw StateError(
          'Não foi possível conectar ao serviço de receitas. '
          'Tente novamente.',
        );
      }
    }

    if (session == null) {
      throw StateError('Não foi possível iniciar a sessão de receitas.');
    }

    final uri = apiUri.resolve('/recipes/adapt');

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Authorization': 'Bearer ${session.accessToken}',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 90));

    if (response.statusCode == 429) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      final delay = Duration(seconds: seconds != null && seconds > 0 ? seconds : 60);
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
