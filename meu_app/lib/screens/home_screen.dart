part of '../main.dart';

extension _HomeScreen on _ChefimShellState {
  Widget home() {
    final expired = products.where((p) => (p.days ?? 0) < 0).length;
    final expiring = products.where((p) {
      final days = p.days;
      return days != null && days >= 0 && days <= expiryWarningDays;
    }).length;
    final attentionFilter = expired > 0
        ? PantryFilter.expired
        : expiring > 0
        ? PantryFilter.expiring
        : PantryFilter.all;

    return scroll([
      Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Chefim',
                    style: type(27, bold: true, color: green),
                  ),
                  TextSpan(text: '.', style: type(27, bold: true)),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Configurações de notificações',
            onPressed: () => open(settingsPage(true)),
            icon: Icon(Icons.notifications_none_rounded, color: ink, size: 26),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _homeWelcome(),
      const SizedBox(height: 22),
      Text('O que vamos fazer hoje?', style: type(20, bold: true)),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final twoColumns = constraints.maxWidth >= 310 * scale;
          final width = twoColumns
              ? (constraints.maxWidth - 12) / 2
              : constraints.maxWidth;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _homeAction(
                width,
                'Vamos cozinhar',
                Icons.soup_kitchen_outlined,
                () => select(2),
                primaryAction: true,
              ),
              _homeAction(
                width,
                'Ver despensa',
                Icons.inventory_2_outlined,
                () => openPantry(),
              ),
              _homeAction(
                width,
                'Lista de compras',
                _Plans.allows('shopping_list')
                    ? Icons.shopping_cart_outlined
                    : Icons.lock_outline,
                () => premiumPage(true),
              ),
              _homeAction(
                width,
                'Minhas receitas',
                _Plans.allows('save_recipes')
                    ? Icons.bookmark_border_rounded
                    : Icons.lock_outline,
                () => premiumPage(false),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
      _homeAttention(expired, expiring, attentionFilter),
      const SizedBox(height: 24),
      Text('Resumo da sua despensa', style: type(19, bold: true)),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final naturalWidth = (constraints.maxWidth - 20) / 3;
          final minimumWidth = 140.0 * scale;
          final width = naturalWidth > minimumWidth
              ? naturalWidth
              : minimumWidth;
          final loading = productsLoading || productsError != null;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _homeStat(
                    width,
                    loading ? '…' : '${products.length}',
                    'Produtos cadastrados',
                    Icons.inventory_2_outlined,
                    softGreen,
                    darkGreen,
                    PantryFilter.all,
                  ),
                  const SizedBox(width: 10),
                  _homeStat(
                    width,
                    loading ? '…' : '$expiring',
                    'Perto de vencer',
                    Icons.access_time_rounded,
                    gold,
                    nightMode.value
                        ? const Color(0xFFFFD47A)
                        : const Color(0xFF98620B),
                    PantryFilter.expiring,
                  ),
                  const SizedBox(width: 10),
                  _homeStat(
                    width,
                    loading ? '…' : '$expired',
                    'Produtos vencidos',
                    Icons.event_busy_outlined,
                    rose,
                    red,
                    PantryFilter.expired,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ], bottomPadding: 100);
  }

  Widget _homeWelcome() {
    final firstName = name?.trim().split(RegExp(r'\s+')).first ?? '';
    final greeting = firstName.isEmpty ? 'Olá!' : 'Olá, $firstName!';

    const textColor = Color(0xFF172019);

    final message = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(greeting, style: type(27, bold: true, color: textColor)),
        const SizedBox(height: 8),
        Text(
          'Eu sou o Chefim, seu companheiro na cozinha!',
          style: type(16, color: textColor).copyWith(height: 1.4),
        ),
      ],
    );

    const mascot = ClipRRect(
      borderRadius: BorderRadius.all(Radius.circular(24)),
      child: Image(
        image: AssetImage('assets/images/mascote_chefim.png'),
        width: 132,
        height: 132,
        fit: BoxFit.contain,
        semanticLabel: 'Mascote Chefim acenando',
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;

          if (constraints.maxWidth < 280 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: mascot),
                const SizedBox(height: 12),
                message,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              mascot,
              const SizedBox(width: 12),
              Expanded(child: message),
            ],
          );
        },
      ),
    );
  }

  Widget _homeAction(
    double width,
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool primaryAction = false,
  }) {
    final foreground = primaryAction
        ? (nightMode.value ? const Color(0xFF172019) : Colors.white)
        : ink;
    return SizedBox(
      width: width,
      child: Material(
        color: primaryAction ? green : surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: primaryAction ? green : line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 112),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 29,
                  color: primaryAction ? foreground : darkGreen,
                ),
                const SizedBox(height: 12),
                Text(label, style: type(16, bold: true, color: foreground)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _homeAttention(int expired, int expiring, PantryFilter filter) {
    final hasAttention = expired > 0 || expiring > 0;
    final heading = productsLoading
        ? 'Consultando validade'
        : productsError != null
        ? 'Acompanhe a validade'
        : hasAttention
        ? 'Atenção à despensa!'
        : 'Tudo em dia!';
    final expiredText =
        '$expired produto${expired == 1 ? '' : 's'} vencido${expired == 1 ? '' : 's'}';
    final expiringText =
        '$expiring produto${expiring == 1 ? '' : 's'} perto de vencer';
    final detail = productsLoading
        ? 'Carregando seus produtos…'
        : productsError != null
        ? 'Não foi possível consultar a validade.'
        : expired > 0 && expiring > 0
        ? '$expiredText e $expiringText.'
        : expired > 0
        ? '$expiredText.'
        : expiring > 0
        ? '$expiringText.'
        : 'Nenhum produto perto de vencer.';
    return Material(
      color: hasAttention ? gold : softGreen,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPantry(filter),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                hasAttention
                    ? Icons.warning_amber_rounded
                    : Icons.event_available_outlined,
                size: 29,
                color: hasAttention ? red : darkGreen,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(heading, style: type(16, bold: true)),
                    const SizedBox(height: 5),
                    Text(detail, style: type(14)),
                    const SizedBox(height: 8),
                    Text(
                      'Ver produtos',
                      style: type(14, bold: true, color: darkGreen),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: ink),
            ],
          ),
        ),
      ),
    );
  }

  Widget _homeStat(
    double width,
    String value,
    String label,
    IconData icon,
    Color background,
    Color foreground,
    PantryFilter filter,
  ) {
    return SizedBox(
      width: width,
      child: Material(
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPantry(filter),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                badge(icon, background, foreground, size: 40),
                const SizedBox(height: 10),
                Text(value, style: type(25, bold: true)),
                const SizedBox(height: 4),
                Text(label, style: type(13).copyWith(height: 1.3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
