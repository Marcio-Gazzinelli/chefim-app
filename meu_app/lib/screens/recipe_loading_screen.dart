part of '../main.dart';

class RecipeLoadingScreen extends StatefulWidget {
  const RecipeLoadingScreen({
    super.key,
    required this.products,
    required this.servings,
  });

  final List<Product> products;
  final int servings;

  @override
  State<RecipeLoadingScreen> createState() => _RecipeLoadingScreenState();
}

class _RecipeLoadingScreenState extends State<RecipeLoadingScreen> {
  String _stage = 'Preparando os ingredientes';
  String? _notice;
  String? _error;
  bool _canRetry = false;
  bool _generating = false;

  bool get _isActive => mounted && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isActive) _generate();
    });
  }

  String _joinNotice(String? current, String next) {
    if (current == null || current.trim().isEmpty) return next;
    return '$current $next';
  }

  Future<void> _generate() async {
    if (_generating) return;
    _generating = true;

    setState(() {
      _stage = 'Preparando os ingredientes';
      _notice = null;
      _error = null;
      _canRetry = false;
    });

    try {
      AiRecipeService.instance.checkRateLimit();
      final recognized = widget.products.where((product) {
        final days = product.days;
        return product.quantity.isFinite &&
            product.quantity > 0 &&
            (days == null || days >= 0) &&
            IngredientNormalizerService.instance.identify(product.name) != null;
      }).toList(growable: false);

      if (recognized.isEmpty) {
        if (!_isActive) return;
        setState(() {
          _error = 'Nenhum ingrediente selecionado pôde ser usado. '
              'Volte e escolha outros produtos da despensa.';
        });
        return;
      }

      if (!_isActive) return;
      setState(() {
        _stage = 'Avaliando a proximidade culinária';
        if (recognized.length != widget.products.length) {
          _notice = 'Alguns ingredientes selecionados ficaram de fora.';
        }
      });

      List<TheMealDbRankedRecipe> ranking = const [];
      try {
        ranking = await TheMealDbRankingService.instance
            .searchAndRankProducts(products: recognized);
      } catch (error) {
        debugPrint(
          'Chefim: referências indisponíveis; usando geração direta: $error',
        );
      }

      if (!_isActive) return;

      TheMealDbRankedRecipe? trustedReference;
      for (final candidate in ranking) {
        if (candidate.isTrustedReference) {
          trustedReference = candidate;
          break;
        }
      }

      late final AiGeneratedRecipe recipe;
      if (trustedReference == null) {
        setState(() {
          _stage = 'Criando uma receita adequada aos ingredientes';
          _notice = _joinNotice(
            _notice,
            'A receita foi criada diretamente porque nenhuma referência '
            'culinária atingiu o nível de confiança necessário.',
          );
        });
        recipe = await AiRecipeService.instance.generateDirectRecipe(
          products: recognized,
          servings: widget.servings,
        );
      } else {
        setState(() {
          _stage = 'Adaptando uma referência culinária compatível';
        });
        recipe = await AiRecipeService.instance.adaptRecipe(
          products: recognized,
          reference: trustedReference.recipe,
          servings: widget.servings,
          proximity: trustedReference.proximityRequestJson(),
        );
      }

      if (!_isActive) return;

      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => RecipeResultScreen(
            recipe: recipe,
            notice: _notice,
          ),
        ),
      );
    } on AiRecipeRateLimitException catch (error) {
      if (!_isActive) return;
      setState(() {
        _error = error.toString();
        _canRetry = false;
      });
      Future<void>.delayed(error.retryAfter, () {
        if (mounted) setState(() => _canRetry = true);
      });
    } catch (error) {
      debugPrint('Chefim: erro ao gerar receita: $error');
      if (!_isActive) return;
      setState(() {
        _error = 'Não foi possível gerar sua receita. Tente novamente.';
        _canRetry = true;
      });
    } finally {
      _generating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Gerar receita')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error == null) ...[
                  const Icon(Icons.soup_kitchen_outlined, size: 52),
                  const SizedBox(height: 24),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 24),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _stage,
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ] else ...[
                  Text(error, textAlign: TextAlign.center),
                  if (_canRetry) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _generating ? null : _generate,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Voltar aos ingredientes'),
                  ),
                ],
                if (_notice case final notice?) ...[
                  const SizedBox(height: 12),
                  Text(notice, textAlign: TextAlign.center),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
