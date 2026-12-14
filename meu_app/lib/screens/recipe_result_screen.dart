part of '../main.dart';

class RecipeResultScreen extends StatefulWidget {
  const RecipeResultScreen({
    super.key,
    required this.recipe,
    required this.userId,
    required this.pantryProducts,
    this.notice,
    this.savedRecipeId,
    this.nextRecipe,
  });

  final AiGeneratedRecipe recipe;
  final int? userId;
  final List<Product> pantryProducts;
  final String? notice;
  final int? savedRecipeId;
  final RecipeLoadingScreen? nextRecipe;

  @override
  State<RecipeResultScreen> createState() => _RecipeResultScreenState();
}

class _RecipeResultScreenState extends State<RecipeResultScreen> {
  bool _saving = false;
  late bool _saved;

  @override
  void initState() {
    super.initState();
    _saved = widget.savedRecipeId != null;
  }

  late AiGeneratedRecipe recipe = widget.recipe;
  bool _next = false;
  Future<void> _another() async {
    if (_next || _openingStock || _saving || _adjusting) return;
    setState(() => _next = true);
    if (!await _Plans.generation(context) || !mounted) {
      if (mounted) setState(() => _next = false);
      return;
    }
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(builder: (_) => widget.nextRecipe!),
    );
  }

  bool _adjusting = false;
  bool _openingStock = false;
  bool _stockUpdated = false;
  late List<Product> _stock = widget.pantryProducts;

  Future<void> _updateStock() async {
    if (_next || _openingStock || _stockUpdated || _adjusting) return;
    setState(() => _openingStock = true);
    try {
      final stock = await DatabaseService.instance.getProducts(
        userId: widget.userId,
      );
      if (!mounted) return;
      setState(() => _stock = stock);
      final preview = RecipeIngredientAvailabilityService.instance.preview(
        recipe,
        stock,
      );
      final balances = await Navigator.of(context).push<Map<Product, double>>(
        MaterialPageRoute(
          builder: (_) => _RecipeStockPage(
            userId: widget.userId,
            balances: preview.after,
            pastaTypes: preview.pastaTypes,
            notices: preview.notices,
          ),
        ),
      );
      if (!mounted || balances == null) return;
      setState(() {
        _stockUpdated = true;
        _stock = [
          for (final p in stock)
            if ((balances[p] ?? p.quantity) > 0)
              p.copyWith(quantity: balances[p] ?? p.quantity),
        ];
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Despensa atualizada.')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível carregar a despensa.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingStock = false);
    }
  }

  Future<void> _adjustServings(int? servings) async {
    if (servings == null || servings == recipe.servings || _adjusting) return;
    setState(() => _adjusting = true);

    try {
      if (!await _Plans.permission(context, 'recipe_scaling') || !mounted) {
        return;
      }
      final updated = await AiRecipeService.instance.scaleRecipe(
        recipe,
        servings,
      );
      if (!mounted) return;
      setState(() {
        recipe = updated;
        _saved = false;
      });
    } on AiRecipeRateLimitException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível ajustar as porções.')),
      );
    } finally {
      if (mounted) setState(() => _adjusting = false);
    }
  }

  String _ingredientText(AiRecipeIngredient ingredient) {
    final amount = [
      ingredient.quantity,
      ingredient.unit,
    ].where((part) => part.trim().isNotEmpty).join(' ');

    return amount.isEmpty ? ingredient.name : '${ingredient.name} · $amount';
  }

  String get _servingsLabel =>
      '${recipe.servings} ${recipe.servings == 1 ? 'porção' : 'porções'}';

  Future<void> _saveRecipe() async {
    if (_saving || _saved) return;

    setState(() => _saving = true);

    try {
      if (!await _Plans.permission(context, 'save_recipes') || !mounted) {
        if(mounted)setState(()=>_saving=false);
        return;
      }
      await DatabaseService.instance.insertSavedRecipe(
        userId: widget.userId,
        recipe: recipe,
      );

      if (!mounted) return;

      setState(() {
        _saving = false;
        _saved = true;
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Receita salva!')));
    } catch (error) {
      debugPrint('Chefim: erro ao salvar receita: $error');

      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar a receita.')),
      );
    }
  }

  Future<void> _copy(
    BuildContext context,
    Map<String, List<String>> sections,
  ) async {
    final text = StringBuffer()
      ..writeln(recipe.name)
      ..writeln(_servingsLabel);

    if (recipe.estimatedCaloriesTotal case final calories?) {
      text.writeln('Calorias estimadas: ~$calories kcal no total');
    }

    if (recipe.estimatedCaloriesPerServing case final calories?) {
      text.writeln('~$calories kcal por porção');
    }

    for (final section in sections.entries) {
      if (section.value.isEmpty) continue;

      text
        ..writeln()
        ..writeln(section.key)
        ..writeln(section.value.join('\n'));
    }

    try {
      await Clipboard.setData(ClipboardData(text: text.toString().trimRight()));

      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Receita copiada!')));
    } catch (_) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível copiar a receita.')),
      );
    }
  }

  Widget _section({
    required BuildContext context,
    required String title,
    required List<String> entries,
    IconData? icon,
    Color? iconColor,
    String? helper,
  }) {
    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: iconColor ?? darkGreen, size: 21),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text(title, style: textTheme.titleMedium)),
              ],
            ),
            if (helper != null) ...[
              const SizedBox(height: 6),
              Text(helper, style: type(11, color: muted)),
            ],
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(entry),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final availability = RecipeIngredientAvailabilityService.instance;
    final availableIngredients = availability.availableIngredients(
      recipe: recipe,
      pantryProducts: _stock,
    );
    final missingIngredients = availability.missingIngredients(
      recipe: recipe,
      pantryProducts: _stock,
    );

    final sections = {
      'Ingredientes encontrados na despensa': [
        for (final ingredient in availableIngredients)
          '• ${_ingredientText(ingredient)}',
      ],
      'Ingredientes não encontrados na despensa': [
        for (final ingredient in missingIngredients)
          '• ${_ingredientText(ingredient)}',
      ],
      'Modo de preparo': [
        for (var index = 0; index < recipe.steps.length; index++)
          '${index + 1}. ${recipe.steps[index]}',
      ],
      'Observações': [for (final note in recipe.notes) '• $note'],
    };

    return Scaffold(
      appBar: AppBar(title: Text(_saved ? 'Receita salva' : 'Receita gerada')),
      body: SafeArea(
        child: scroll([
          Card(
            color: colors.primaryContainer,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.restaurant_menu, color: colors.onPrimaryContainer),
                  const SizedBox(height: 12),
                  Text(
                    recipe.name,
                    style: text.headlineSmall?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _servingsLabel,
                    style: text.bodyMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  if (recipe.estimatedCaloriesPerServing != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          Icons.local_fire_department_outlined,
                          color: colors.onPrimaryContainer,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '~${recipe.estimatedCaloriesPerServing} kcal por porção'
                            '${recipe.estimatedCaloriesTotal == null ? '' : ' · '
                                      '~${recipe.estimatedCaloriesTotal} kcal no total'}',
                            style: text.bodyMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Estimativa baseada nos ingredientes e quantidades. '
                      'O valor real pode variar.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (recipe.scalingData != null) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    _Plans.allows('recipe_scaling')
                        ? 'Ajustar porções'
                        : '🔒 Ajustar porções',
                  ),
                ),
                DropdownButton<int>(
                  value: recipe.servings,
                  items: [
                    for (var servings = 1; servings <= 50; servings++)
                      DropdownMenuItem(
                        value: servings,
                        child: Text('$servings'),
                      ),
                  ],
                  onChanged: _adjusting || _openingStock
                      ? null
                      : _adjustServings,
                ),
              ],
            ),
            if (_adjusting) const LinearProgressIndicator(),
          ],
          if (widget.notice case final message?) ...[
            const SizedBox(height: 12),
            Text(message, style: text.bodyMedium),
          ],
          if (missingIngredients.isEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: softGreen,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, color: darkGreen),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Todos os ingredientes foram encontrados na sua despensa.',
                    ),
                  ),
                ],
              ),
            ),
          ],
          _section(
            context: context,
            title: 'Ingredientes encontrados na despensa',
            entries: sections['Ingredientes encontrados na despensa']!,
            icon: Icons.inventory_2_outlined,
          ),
          _section(
            context: context,
            title: 'Ingredientes não encontrados na despensa',
            entries: sections['Ingredientes não encontrados na despensa']!,
            icon: Icons.warning_amber_rounded,
            iconColor: Colors.orange.shade700,
            helper: 'Confira se você já possui esses itens antes de comprar.',
          ),
          _section(
            context: context,
            title: 'Modo de preparo',
            entries: sections['Modo de preparo']!,
            icon: Icons.format_list_numbered,
          ),
          _section(
            context: context,
            title: 'Observações',
            entries: sections['Observações']!,
            icon: Icons.info_outline,
          ),
          const SizedBox(height: 20),
          if (widget.nextRecipe != null) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
              ),
              onPressed: _next || _stockUpdated || _adjusting || _saving
                  ? null
                  : _another,
              icon: _next
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.autorenew),
              label: Text(_next ? 'Gerando...' : 'Gerar outra receita'),
            ),
            const SizedBox(height: 10),
          ],
          FilledButton.icon(
            onPressed: _next || _saved || _saving ? null : _saveRecipe,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    !_Plans.allows('save_recipes')
                        ? Icons.lock_outline
                        : _saved
                        ? Icons.bookmark
                        : Icons.bookmark_add_outlined,
                  ),
            label: Text(
              _saving
                  ? 'Salvando...'
                  : _saved
                  ? 'Receita salva'
                  : 'Salvar receita',
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () => _copy(context, sections),
            icon: const Icon(Icons.copy),
            label: const Text('Copiar receita'),
          ),
          FilledButton.icon(
            onPressed: _adjusting || _openingStock || _stockUpdated
                ? null
                : _updateStock,
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(
              _stockUpdated ? 'Despensa atualizada' : 'Atualizar ingredientes',
            ),
          ),
        ]),
      ),
    );
  }
}

class _RecipeStockPage extends StatefulWidget {
  const _RecipeStockPage({
    required this.userId,
    required this.balances,
    required this.pastaTypes,
    required this.notices,
  });
  final int? userId;
  final Map<Product, double> balances;
  final Map<Product, Set<String>> pastaTypes;
  final List<String> notices;

  @override
  State<_RecipeStockPage> createState() => _RecipeStockPageState();
}

class _RecipeStockPageState extends State<_RecipeStockPage> {
  final selected = <Product>{};
  bool saving = false;
  String? error;

  Future<void> _apply() async {
    if (saving || selected.isEmpty || error != null) return;
    setState(() => saving = true);
    final changes = {for (final p in selected) p: widget.balances[p]!};
    try {
      await DatabaseService.instance.consumeRecipeStock(widget.userId, changes);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Não foi possível atualizar. Volte à receita e reabra a prévia para conferir os saldos.';
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context, changes);
  }

  @override
  Widget build(BuildContext context) {
    final balances = widget.balances;
    final enabled = !saving && error == null;
    final all = balances.isNotEmpty && selected.length == balances.length;
    final colors = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Atualizar despensa')),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (balances.isNotEmpty) ...[
                Text('Quais produtos você usou?', style: styles.titleLarge),
                const SizedBox(height: 6),
                const Text(
                  'Confira o saldo de cada lote e marque os que deseja atualizar.',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Selecionar tudo'),
                  value: all,
                  onChanged: !enabled
                      ? null
                      : (value) => setState(() {
                          selected.clear();
                          if (value == true) selected.addAll(balances.keys);
                        }),
                ),
                for (final entry in balances.entries)
                  Card.outlined(
                    margin: const EdgeInsets.only(bottom: 10),
                    color: selected.contains(entry.key)
                        ? colors.primaryContainer
                        : null,
                    child: CheckboxListTile(
                      value: selected.contains(entry.key),
                      title: Text(entry.key.name, style: styles.titleMedium),
                      controlAffinity: ListTileControlAffinity.trailing,
                      onChanged: !enabled
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                selected.add(entry.key);
                              } else {
                                selected.remove(entry.key);
                              }
                            }),
                      subtitle: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (entry.key.expiryDate != null)
                              Text('Validade · ${entry.key.date}'),
                            Wrap(
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                Text('Antes  ${entry.key.quantityLabel}'),
                                Text(
                                  'Depois  ${_formatAmount(entry.value)} ${_displayUnit(entry.key.unit, entry.value)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            if (entry.value == 0) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Será removido da despensa.',
                                style: TextStyle(color: colors.error),
                              ),
                            ],
                            if (widget.pastaTypes.containsKey(entry.key)) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Confira o tipo de macarrão. A receita pede ${widget.pastaTypes[entry.key]!.join(', ')}.',
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.kitchen_outlined,
                        size: 40,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.notices.isEmpty
                            ? 'Nenhum ingrediente encontrado na despensa.'
                            : 'Nenhum saldo disponível para baixa automática.',
                        textAlign: TextAlign.center,
                        style: styles.titleMedium,
                      ),
                    ],
                  ),
                ),
              for (final notice in widget.notices)
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(notice),
                ),
              if (error != null)
                Text(error!, style: TextStyle(color: colors.error)),
            ],
          ),
        ),
        bottomNavigationBar: balances.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    onPressed: !enabled || selected.isEmpty ? null : _apply,
                    icon: const Icon(Icons.check),
                    label: Text(
                      saving
                          ? 'Atualizando…'
                          : selected.isEmpty
                          ? 'Atualizar despensa'
                          : 'Atualizar despensa (${selected.length})',
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
