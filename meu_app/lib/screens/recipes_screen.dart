part of '../main.dart';

extension _RecipesScreen on _ChefimShellState {
  Widget recipes() {
    return _RecipeIngredientsScreen(
      products: products,
      userId: currentUserId,
      loading: productsLoading,
      error: productsError,
      onRetry: loadProducts,
      onSaved: () => open(ScaledRecipesPage(userId: currentUserId)),
      onOpenPantry: () => openPantry(),
    );
  }
}

enum _RecipeExpiryGroup {
  today('Vencendo hoje'),
  week('Nos próximos 7 dias'),
  fortnight('De 8 a 15 dias'),
  month('De 16 a 30 dias'),
  later('Validade acima de 30 dias'),
  unknown('Sem validade cadastrada'),
  expired('Vencidos');

  const _RecipeExpiryGroup(this.label);

  final String label;

  static _RecipeExpiryGroup fromDays(int? days) => switch (days) {
    null => unknown,
    < 0 => expired,
    0 => today,
    <= 7 => week,
    <= 15 => fortnight,
    <= 30 => month,
    _ => later,
  };
}

class _RecipeIngredientsScreen extends StatefulWidget {
  const _RecipeIngredientsScreen({
    required this.products,
    required this.userId,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onSaved,
    required this.onOpenPantry,
  });

  final List<Product> products;
  final int? userId;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onSaved;
  final VoidCallback onOpenPantry;

  @override
  State<_RecipeIngredientsScreen> createState() =>
      _RecipeIngredientsScreenState();
}

class _RecipeIngredientsScreenState extends State<_RecipeIngredientsScreen> {
  static const _release = bool.fromEnvironment('dart.vm.product');
  static const _preview = bool.fromEnvironment('CHEFIM_PREVIEW_AD');

  static const _adUnit = _release
      ? 'ca-app-pub-6738103395451040/5347087527'
      : 'ca-app-pub-3940256099942544/1033173712';

  static const _selectionLimit = 3;
  static const int _minServings = 1;
  static const int _maxServings = 50;

  final _selectedKeys = <Object>{};
  final TextEditingController _servingsController = TextEditingController(
    text: '2',
  );

  ads.InterstitialAd? _readyAd;
  DateTime? _loadedAt;
  bool _mayRequest = false;
  bool _loadingAd = false;
  bool _closed = false;
  bool _recipeFlowOpen = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_closed ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android) {
        return;
      }

      if (!_release) {
        if (_preview) {
          _mayRequest = true;
          _preloadAd();
        }
        return;
      }

      ads.ConsentInformation.instance.requestConsentInfoUpdate(
        ads.ConsentRequestParameters(),
        () {
          if (_closed) return;

          ads.ConsentForm.loadAndShowConsentFormIfRequired((_) {
            _checkAdPermission();
          });
        },
        (_) {
          _checkAdPermission();
        },
      );
    });
  }

  Future<void> _checkAdPermission() async {
    if (_closed) return;

    try {
      _mayRequest = await ads.ConsentInformation.instance.canRequestAds();

      if (_mayRequest && !_closed) {
        await _preloadAd();
      }
    } catch (error) {
      debugPrint('Chefim: consentimento indisponível: $error');
    }
  }

  Future<void> _preloadAd() async {
    if (!_mayRequest || _closed || _readyAd != null || _loadingAd) {
      return;
    }

    _loadingAd = true;

    try {
      await ads.InterstitialAd.load(
        adUnitId: _adUnit,
        request: const ads.AdRequest(),
        adLoadCallback: ads.InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingAd = false;

            if (_closed) {
              ad.dispose();
              return;
            }

            _readyAd = ad;
            _loadedAt = DateTime.now();
          },
          onAdFailedToLoad: (error) {
            _loadingAd = false;
            debugPrint('Chefim: anúncio indisponível: ${error.code}');
          },
        ),
      );
    } catch (error) {
      _loadingAd = false;
      debugPrint('Chefim: falha ao preparar anúncio: $error');
    }
  }

  void _showReadyAd() {
    final ad = _readyAd;
    if (ad == null) return;

    _readyAd = null;

    if (DateTime.now().difference(_loadedAt!) >= const Duration(hours: 1)) {
      ad.dispose();
      return;
    }

    ad.fullScreenContentCallback = ads.FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        debugPrint('Chefim: falha ao exibir anúncio: ${error.message}');
      },
    );

    ad.show().catchError((Object error) {
      ad.dispose();
      debugPrint('Chefim: falha ao exibir anúncio: $error');
    });
  }

  int? get _servings {
    final value = int.tryParse(_servingsController.text.trim());

    if (value == null || value < _minServings || value > _maxServings) {
      return null;
    }

    return value;
  }

  void _changeServings(int change) {
    final current = _servings ?? 2;
    final next = (current + change).clamp(_minServings, _maxServings);
    setState(() => _servingsController.text = next.toString());
  }

  @override
  void dispose() {
    _closed = true;
    _readyAd?.dispose();
    _servingsController.dispose();
    super.dispose();
  }

  Object _productKey(Product product) => product.id ?? product;

  bool _hasStock(Product product) =>
      product.quantity.isFinite && product.quantity > 0;

  bool _canSelect(Product product) =>
      _hasStock(product) &&
      _RecipeExpiryGroup.fromDays(product.days) != _RecipeExpiryGroup.expired;

  @override
  void didUpdateWidget(covariant _RecipeIngredientsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.userId != widget.userId) {
      _selectedKeys.clear();
    }

    if (widget.loading || widget.error != null) return;

    final availableKeys = widget.products
        .where(_canSelect)
        .map(_productKey)
        .toSet();

    _selectedKeys.retainAll(availableKeys);
  }

  void _toggle(Product product, bool selected) {
    if (!_canSelect(product)) return;

    if (selected && _selectedKeys.length >= _selectionLimit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione até 3 ingredientes.')),
      );
      return;
    }

    if (selected) {
      _preloadAd();
    }

    setState(() {
      final key = _productKey(product);

      if (selected) {
        _selectedKeys.add(key);
      } else {
        _selectedKeys.remove(key);
      }
    });
  }

  Future<void> _generate() async {
    if (_recipeFlowOpen) return;

    final available = {
      for (final product in widget.products.where(_canSelect))
        _productKey(product): product,
    };

    final selected = _selectedKeys
        .map((key) => available[key])
        .whereType<Product>()
        .toList();

    if (selected.isEmpty) {
      setState(() => _selectedKeys.clear());
      return;
    }

    final servings = _servings;

    if (servings == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe uma quantidade de 1 a 50 pessoas.'),
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _recipeFlowOpen = true);

    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => RecipeLoadingScreen(
            onGenerationStarted: _showReadyAd,
            products: selected,
            servings: servings,
            pantryProducts: widget.products,
            userId: widget.userId,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _recipeFlowOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = <_RecipeExpiryGroup, List<Product>>{};

    for (final product in widget.products.where(_hasStock)) {
      final group = _RecipeExpiryGroup.fromDays(product.days);
      (groups[group] ??= []).add(product);
    }

    for (final group in groups.values) {
      group.sort((first, second) {
        final firstDate = first.expiryDate;
        final secondDate = second.expiryDate;

        if (firstDate != null && secondDate != null) {
          final byDate = firstDate.compareTo(secondDate);
          if (byDate != 0) return byDate;
        }

        return first.name.toLowerCase().compareTo(second.name.toLowerCase());
      });
    }

    final availableCount = widget.products.where(_canSelect).length;
    final count = widget.products.where((product) {
      return _canSelect(product) &&
          _selectedKeys.contains(_productKey(product));
    }).length;

    final ready = !widget.loading && widget.error == null;

    return scroll([
      topbar(
        'Receitas',
        action: IconButton(
          tooltip: 'Receitas salvas',
          onPressed: widget.onSaved,
          icon: Icon(Icons.bookmark_border_rounded, color: darkGreen, size: 27),
        ),
      ),
      if (widget.loading)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (widget.error != null)
        panel(
          Column(
            children: [
              Icon(Icons.error_outline, color: red, size: 36),
              const SizedBox(height: 12),
              Text(widget.error!, textAlign: TextAlign.center, style: type(14)),
              TextButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        )
      else if (availableCount == 0) ...[
        _emptyIngredients(),
        const SizedBox(height: 18),
      ] else ...[
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: softGreen,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: line),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'O que vamos cozinhar hoje?',
                      style: type(19, bold: true),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Escolha até 3 ingredientes da sua despensa e descubra novas receitas.',
                      style: type(13).copyWith(height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Icon(Icons.restaurant_rounded, size: 48, color: darkGreen),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _servingsCard(),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                'Ingredientes selecionados',
                style: type(13, bold: true),
              ),
            ),
            Text(
              '$count de $_selectionLimit',
              style: type(13, bold: true, color: darkGreen),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            for (int i = 0; i < _selectionLimit; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 6,
                  decoration: BoxDecoration(
                    color: i < count ? green : line,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: green,
              foregroundColor: nightMode.value
                  ? const Color(0xFF172019)
                  : Colors.white,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed:
                count == 0 || _recipeFlowOpen || !ready || _servings == null
                ? null
                : _generate,
            icon: const Icon(Icons.auto_awesome),
            label: Text(
              _recipeFlowOpen ? 'Preparando receita...' : 'Gerar receita',
            ),
          ),
        ),
        const SizedBox(height: 22),
      ],
      if (ready)
        for (final group in _RecipeExpiryGroup.values)
          if (groups[group] case final products?) _buildGroup(group, products),
    ], bottomPadding: 100);
  }

  Widget _servingsCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final heading = Row(
            children: [
              Icon(Icons.people_outline_rounded, color: darkGreen, size: 27),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Para quantas pessoas?', style: type(13, bold: true)),
                    const SizedBox(height: 4),
                    Text('De 1 a 50 porções', style: type(11, color: muted)),
                  ],
                ),
              ),
            ],
          );

          final controls = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Diminuir quantidade',
                onPressed: _servings == _minServings
                    ? null
                    : () => _changeServings(-1),
                icon: const Icon(Icons.remove_circle_outline),
                color: darkGreen,
              ),
              SizedBox(
                width: 48,
                child: TextField(
                  controller: _servingsController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: type(18, bold: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                tooltip: 'Aumentar quantidade',
                onPressed: _servings == _maxServings
                    ? null
                    : () => _changeServings(1),
                icon: const Icon(Icons.add_circle_outline),
                color: darkGreen,
              ),
            ],
          );

          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;

          if (constraints.maxWidth < 320 * scale) {
            return Column(
              children: [heading, const SizedBox(height: 8), controls],
            );
          }

          return Row(
            children: [
              Expanded(child: heading),
              controls,
            ],
          );
        },
      ),
    );
  }

  Widget _emptyIngredients() {
    final hasExpired = widget.products.any(
      (product) =>
          _hasStock(product) &&
          _RecipeExpiryGroup.fromDays(product.days) ==
              _RecipeExpiryGroup.expired,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: softGreen, shape: BoxShape.circle),
            child: Icon(Icons.restaurant_rounded, color: darkGreen, size: 44),
          ),
          const SizedBox(height: 18),
          Text(
            'Vamos preparar algo gostoso?',
            style: type(20, bold: true),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Text(
            hasExpired
                ? 'Você não possui ingredientes disponíveis. Confira os produtos da sua despensa.'
                : 'Adicione ingredientes à sua despensa para que o Chefim possa criar receitas para você.',
            style: type(14).copyWith(height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: green,
                foregroundColor: nightMode.value
                    ? const Color(0xFF172019)
                    : Colors.white,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: widget.onOpenPantry,
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Ir para minha despensa'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroup(_RecipeExpiryGroup group, List<Product> products) {
    final expired = group == _RecipeExpiryGroup.expired;
    final warningColor = nightMode.value
        ? const Color(0xFFFFC46B)
        : const Color(0xFFAD6500);

    final groupColor = switch (group) {
      _RecipeExpiryGroup.today => warningColor,
      _RecipeExpiryGroup.week => warningColor,
      _RecipeExpiryGroup.fortnight => darkGreen,
      _RecipeExpiryGroup.month => darkGreen,
      _RecipeExpiryGroup.later => darkGreen,
      _RecipeExpiryGroup.unknown => muted,
      _RecipeExpiryGroup.expired => red,
    };

    final groupIcon = switch (group) {
      _RecipeExpiryGroup.today => Icons.alarm_rounded,
      _RecipeExpiryGroup.week => Icons.access_time_rounded,
      _RecipeExpiryGroup.fortnight => Icons.calendar_today_outlined,
      _RecipeExpiryGroup.month => Icons.calendar_month_outlined,
      _RecipeExpiryGroup.later => Icons.event_available_outlined,
      _RecipeExpiryGroup.unknown => Icons.help_outline_rounded,
      _RecipeExpiryGroup.expired => Icons.event_busy_outlined,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(groupIcon, color: groupColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.label,
                  style: type(14, bold: true, color: groupColor),
                ),
              ),
              Text(
                '${products.length} ${products.length == 1 ? 'item' : 'itens'}',
                style: type(11, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (int i = 0; i < products.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: line, indent: 16, endIndent: 16),
                  CheckboxListTile(
                    activeColor: green,
                    checkColor: Colors.white,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    selected:
                        !expired &&
                        _selectedKeys.contains(_productKey(products[i])),
                    selectedTileColor: softGreen,
                    value:
                        !expired &&
                        _selectedKeys.contains(_productKey(products[i])),
                    onChanged: !_canSelect(products[i])
                        ? null
                        : (value) => _toggle(products[i], value == true),
                    title: Text(
                      products[i].name,
                      style: type(14, bold: true, color: expired ? muted : ink),
                    ),
                    subtitle: Text(
                      products[i].hasExpiryDate
                          ? '${products[i].quantityLabel} · ${products[i].date}'
                          : products[i].quantityLabel,
                      style: type(11, color: expired ? red : muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
