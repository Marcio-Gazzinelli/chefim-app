part of '../main.dart';

class RecipeLoadingScreen extends StatefulWidget {
  const RecipeLoadingScreen({
    super.key,
    this.onGenerationStarted,
    this.ranked,
    this.offset = 0,
    required this.products,
    required this.pantryProducts,
    required this.userId,
    required this.servings,
  });

  final List<TheMealDbRankedRecipe>? ranked;
  final int offset;
  final VoidCallback? onGenerationStarted;
  final List<Product> products;
  final List<Product> pantryProducts;
  final int? userId;
  final int servings;

  @override
  State<RecipeLoadingScreen> createState() => _RecipeLoadingScreenState();
}

class _RecipeLoadingScreenState extends State<RecipeLoadingScreen> {
  final _requestKey = AiRecipeService.newKey();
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
      if (!_isActive) return;

      _generate();

      if (_generating && _error == null) {
        widget.onGenerationStarted?.call();
      }
    });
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

      final recognized = widget.products
          .where((product) {
            final days = product.days;

            return product.quantity.isFinite &&
                product.quantity > 0 &&
                (days == null || days >= 0) &&
                IngredientNormalizerService.instance.identify(product.name) !=
                    null;
          })
          .toList(growable: false);

      if (recognized.isEmpty) {
        if (!_isActive) return;

        setState(() {
          _error =
              'Nenhum ingrediente selecionado pôde ser usado. '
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
        ranking =
            widget.ranked ??
            await TheMealDbRankingService.instance.searchAndRankProducts(
              products: recognized,
              pantryProducts: widget.pantryProducts,
            );
      } catch (error) {
        debugPrint(
          'Chefim: referências indisponíveis; usando geração direta: $error',
        );
      }

      if (!_isActive) return;

      final trustedReference = ranking
          .where((r) => r.isTrustedReference)
          .skip(widget.offset)
          .firstOrNull;
      late final AiGeneratedRecipe recipe;

      if (trustedReference == null) {
        debugPrint(
          'Chefim: geração direta; nenhuma referência atingiu '
          'a confiança necessária.',
        );

        setState(() {
          _stage = 'Criando uma receita adequada aos ingredientes';
        });

        recipe = await AiRecipeService.instance.generateDirectRecipe(
          products: recognized,
          requestKey: _requestKey,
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

      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;

      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => RecipeResultScreen(
            recipe: recipe,
            nextRecipe: RecipeLoadingScreen(
              products: widget.products,
              pantryProducts: widget.pantryProducts,
              userId: widget.userId,
              servings: widget.servings,
              onGenerationStarted: widget.onGenerationStarted,
              ranked: ranking,
              offset: widget.offset + 1,
            ),
            notice: _notice,
            userId: widget.userId,
            pantryProducts: widget.pantryProducts,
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
        if (mounted) {
          setState(() => _canRetry = true);
        }
      });
    } catch (error, stackTrace) {
      debugPrint('Chefim: erro ao gerar receita: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;

      setState(() {
        _error = error is StateError
            ? error.message
            : 'Não foi possível gerar sua receita. Tente novamente.';
        _canRetry = true;
      });
    } finally {
      _generating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = theme.scaffoldBackgroundColor;
    final error = _error;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        title: const Text('Gerar receita'),
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
      ),
      body: ColoredBox(
        color: backgroundColor,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error == null) ...[
                    ColoredBox(
                      color: backgroundColor,
                      child: Image.asset(
                        'assets/animations/chefim_loading.webp',
                        width: 320,
                        height: 320,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.high,
                        semanticLabel: 'Chefim preparando sua receita',
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _stage,
                        style: theme.textTheme.titleLarge,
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
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                      },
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
      ),
    );
  }
}
