part of '../main.dart';

enum PantryFilter { all, expiring, expired }

class ChefimShell extends StatefulWidget {
  const ChefimShell({super.key});

  @override
  State<ChefimShell> createState() => _ChefimShellState();
}

class _ChefimShellState extends State<ChefimShell> with WidgetsBindingObserver {
  int tab = 0;
  int? currentUserId;
  String? name;
  String? email;

  final products = <Product>[];

  PantryFilter pantryFilter = PantryFilter.all;
  int expiryWarningDays = 7;

  final TextEditingController pantrySearchController = TextEditingController();

  String pantrySearchQuery = '';

  bool sessionLoading = true;
  bool productsLoading = true;
  bool pantryClearing = false;
  String? productsError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _Plans.revision.addListener(_updatePlan);
    DatabaseService.instance.recipeStockRevision.addListener(loadProducts);

    NotificationDestinationController.instance.destination.addListener(
      _handleNotificationDestination,
    );

    _initializeApp();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        currentUserId != null &&
        !_Plans.activating) {
      _Plans.refresh();
    }
  }

  void _rename(String label) => setState(() => name = label);
  bool _shoppingEnabled = false;
  void _updatePlan() {
    if (!mounted) return;
    final shopping = _Plans.allows('shopping_list');
    if (shopping != _shoppingEnabled) {
      _shoppingEnabled = shopping;
      NotificationScheduler.instance.syncShopping(userId: currentUserId);
    }
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _Plans.revision.removeListener(_updatePlan);
    DatabaseService.instance.recipeStockRevision.removeListener(loadProducts);
    NotificationDestinationController.instance.destination.removeListener(
      _handleNotificationDestination,
    );

    pantrySearchController.dispose();

    super.dispose();
  }

  void setPantrySearch(String value) {
    setState(() {
      pantrySearchQuery = value;
    });
  }

  void clearPantrySearch() {
    pantrySearchController.clear();

    setState(() {
      pantrySearchQuery = '';
    });
  }

  void _resetPantrySearch() {
    pantrySearchController.clear();
    pantrySearchQuery = '';
  }

  Future<int> _readExpiryWarningDays() async {
    try {
      final savedDays = await PreferencesService.instance
          .getExpiryWarningDays();

      return savedDays > 0 ? savedDays : 7;
    } catch (_) {
      return 7;
    }
  }

  Future<void> _initializeApp() async {
    try {
      var savedUser = await _Account.restore();
      // Verifica os documentos nas sessões restauradas.
      if (savedUser != null) {
        if (!mounted) return;

        final accepted = await requestTermsAcceptance(context, savedUser.email);

        if (!mounted) return;

        if (!accepted) {
          await _Account.logout();
          await PreferencesService.instance.clearCurrentUserId();

          savedUser = null;
        }
      }

      final savedProducts = await DatabaseService.instance.getProducts(
        userId: savedUser?.id,
      );

      final savedExpiryWarningDays = await _readExpiryWarningDays();

      if (!mounted) return;

      setState(() {
        currentUserId = savedUser?.id;
        name = savedUser?.name;
        email = savedUser?.email;

        expiryWarningDays = savedExpiryWarningDays;

        products
          ..clear()
          ..addAll(savedProducts);

        sessionLoading = false;
        productsLoading = false;
        productsError = null;
      });

      if (savedUser != null) _Plans.refresh();
      _handleNotificationDestination();

      await NotificationScheduler.instance.syncAll(userId: savedUser?.id);
    } catch (_) {
      try {
        await PreferencesService.instance.clearCurrentUserId();
      } catch (_) {
        // Não restaura a conta se houver falha na validação.
      }

      if (!mounted) return;

      setState(() {
        currentUserId = null;
        name = null;
        email = null;

        products.clear();

        sessionLoading = false;
        productsLoading = false;

        productsError = 'Não foi possível carregar os dados do aplicativo.';
      });

      _handleNotificationDestination();
    }
  }

  Future<void> _reloadExpiryWarningDays() async {
    final savedExpiryWarningDays = await _readExpiryWarningDays();

    if (!mounted) return;

    setState(() {
      expiryWarningDays = savedExpiryWarningDays;
    });
  }

  Future<void> loadProducts() async {
    if (mounted) {
      setState(() {
        productsLoading = true;
        productsError = null;
      });
    }

    try {
      final savedProducts = await DatabaseService.instance.getProducts(
        userId: currentUserId,
      );

      if (!mounted) return;

      setState(() {
        products
          ..clear()
          ..addAll(savedProducts);

        productsLoading = false;
      });

      await NotificationScheduler.instance.syncPantry(userId: currentUserId);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        productsLoading = false;

        productsError = 'Não foi possível carregar a despensa.';
      });
    }
  }

  Future<void> startUserSession(AppUser user) async {
    final userId = user.id;

    if (userId == null) {
      throw StateError('A conta precisa ter um identificador.');
    }

    // Impede iniciar uma sessão sem os dois documentos.
    final accepted = await TermsService.instance.hasAccepted(user.email);

    if (!accepted) {
      throw StateError(
        'É necessário confirmar os Termos de Uso '
        'e a Política de Privacidade.',
      );
    }

    if (!mounted) return;

    await PreferencesService.instance.setCurrentUserId(userId);

    if (!mounted) return;

    _resetPantrySearch();

    setState(() {
      currentUserId = userId;
      name = user.name;
      email = user.email;
      pantryFilter = PantryFilter.all;
    });

    await loadProducts();

    await NotificationScheduler.instance.syncAll(userId: currentUserId);
  }

  Future<void> endUserSession() async {
    await _Account.logout();
    await PreferencesService.instance.clearCurrentUserId();

    if (!mounted) return;

    _resetPantrySearch();

    setState(() {
      currentUserId = null;
      name = null;
      email = null;

      pantryFilter = PantryFilter.all;
      tab = 0;
    });

    await loadProducts();

    await NotificationScheduler.instance.syncAll(userId: currentUserId);
  }

  Future<void> deleteCurrentAccount() async {
    final userId = currentUserId;
    final userEmail = email;

    if (userId == null) {
      throw StateError('Nenhuma conta está conectada.');
    }

    await _client.rpc('chefim_delete_me');
    await _Account.logout();
    // Remove o aceite vinculado à conta excluída.
    if (userEmail != null) {
      await TermsService.instance.clearAcceptance(userEmail);
    }

    await DatabaseService.instance.deleteUser(userId);

    try {
      await PreferencesService.instance.clearCurrentUserId();
    } catch (error) {
      debugPrint(
        'Não foi possível limpar imediatamente '
        'a sessão excluída: $error',
      );
    }

    if (!mounted) return;

    _resetPantrySearch();

    setState(() {
      currentUserId = null;
      name = null;
      email = null;

      pantryFilter = PantryFilter.all;
      tab = 0;
    });

    await loadProducts();

    await NotificationScheduler.instance.syncAll(userId: currentUserId);
  }

  void _handleNotificationDestination() {
    if (!mounted || sessionLoading) {
      return;
    }

    final destination = NotificationDestinationController.instance.consume();

    if (destination == null) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || sessionLoading) {
        return;
      }

      Navigator.of(context).popUntil((route) => route.isFirst);

      switch (destination) {
        case 'pantry:expiring':
          openPantry(PantryFilter.expiring);
          break;

        case 'pantry:expired':
          openPantry(PantryFilter.expired);
          break;

        case 'pantry:all':
          openPantry();
          break;

        case 'recipes':
          select(2);
          break;

        case 'shopping':
          premiumPage(true);
          break;
      }
    });
  }

  void select(int next) {
    if ((next == 2 || next == 3) && currentUserId != null) {
      _Plans.refresh();
    }
    if (next == 1) {
      _resetPantrySearch();
    }

    setState(() {
      tab = next;

      if (next == 1) {
        pantryFilter = PantryFilter.all;
      }
    });
  }

  void openPantry([PantryFilter filter = PantryFilter.all]) {
    _resetPantrySearch();

    setState(() {
      pantryFilter = filter;
      tab = 1;
    });
  }

  void setPantryFilter(PantryFilter filter) {
    setState(() {
      pantryFilter = filter;
    });
  }

  Future<void> scanProduct() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ScannerPage(userId: currentUserId)),
    );

    if (changed == true) {
      await loadProducts();
    }
  }

  Future<void> open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    if (!mounted) return;

    await _reloadExpiryWarningDays();
  }

  Future<void> _showAddProductOptions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Adicionar à despensa',
                  style: type(20, bold: true),
                ),
              ),
              ListTile(
                leading: badge(
                  Icons.qr_code_scanner_outlined,
                  softGreen,
                  darkGreen,
                  size: 46,
                ),
                title: const Text('Escanear produto'),
                subtitle: const Text('Usar o código de barras'),
                onTap: () => Navigator.pop(sheetContext, 'scan'),
              ),
              ListTile(
                leading: badge(
                  Icons.edit_note_rounded,
                  softGreen,
                  darkGreen,
                  size: 46,
                ),
                title: const Text('Adicionar manualmente'),
                subtitle: const Text('Preencher os dados do produto'),
                onTap: () => Navigator.pop(sheetContext, 'manual'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'scan') await scanProduct();
    if (action == 'manual') await addProduct();
  }

  @override
  Widget build(BuildContext context) {
    if (sessionLoading) {
      return const _ChefimSplashFinished();
    }

    final pages = [home(), pantry(), recipes(), profile()];

    return Scaffold(
      backgroundColor: canvas,
      body: SafeArea(child: pages[tab]),
      floatingActionButton: tab == 3
          ? null
          : FloatingActionButton(
              tooltip: 'Adicionar produto',
              backgroundColor: green,
              foregroundColor: nightMode.value
                  ? const Color(0xFF172019)
                  : Colors.white,
              shape: const CircleBorder(),
              onPressed: _showAddProductOptions,
              child: const Icon(Icons.add_rounded, size: 32),
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: surface,
            border: Border(top: BorderSide(color: line)),
          ),
          child: Row(
            children: [
              nav(0, 'Início', Icons.home_outlined),
              nav(1, 'Despensa', Icons.inventory_2_outlined),
              nav(2, 'Receitas', Icons.soup_kitchen_outlined),
              nav(3, 'Perfil', Icons.person_outline),
            ],
          ),
        ),
      ),
    );
  }

  Widget nav(int index, String title, IconData icon) {
    return Expanded(
      child: InkWell(
        onTap: () => select(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: index == tab ? green : muted, size: 25),
            const SizedBox(height: 4),
            Text(
              title,
              style: type(
                10,
                bold: index == tab,
                color: index == tab ? green : muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget section(String title, String detail) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Row(
        children: [
          Expanded(child: Text(title, style: type(15, bold: true))),
          Text(detail, style: type(11, color: muted)),
        ],
      ),
    );
  }

  void refresh(VoidCallback action) {
    setState(action);
  }
}
