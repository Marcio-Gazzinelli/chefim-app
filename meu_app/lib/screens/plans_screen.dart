part of '../main.dart';

typedef _Map = Map<String, dynamic>;

class _Plans {
  static final revision = ValueNotifier<int>(0);
  static List<_Map> options = [];
  static _Map? current;
  static int used = 0;
  static DateTime? renewal;
  static int serial = 0;
  static bool activating = false;
  static int get limit => current?['daily_limit'] as int? ?? 0;
  static int get remaining => (limit - used).clamp(0, limit);
  static bool allows(String feature) => current?[feature] == true;
  static String price(_Map plan) => plan['price_cents'] == 0
      ? 'Grátis'
      : 'R\$ ${(plan['price_cents'] / 100).toStringAsFixed(2).replaceAll('.', ',')}/mês';
  static String benefits(_Map p) => [
    '${p['daily_limit']} receitas por dia',
    if (p['shopping_list']) 'Lista de compras',
    if (p['recipe_scaling']) 'Ajuste de porções',
    if (p['save_recipes']) 'Receitas salvas',
    if (!p['show_ads']) 'Sem anúncios',
  ].join('\n');
  static void notify() {
    AdMobService.instance.allowed = allows('show_ads') && remaining > 0;
    revision.value++;
  }

  static void clear() {
    serial++;
    options = [];
    current = null;
    used = 0;
    renewal = null;
    notify();
  }

  static Future<bool> refresh([String? choice]) async {
    if (activating) return false;
    activating = choice != null;
    final ticket = ++serial;
    try {
      final uid = _client.auth.currentUser?.id;
      if (uid == null) return false;
      final data = await _client.rpc(
        'chefim_state',
        params: {'choice': choice},
      );
      if (ticket != serial || uid != _client.auth.currentUser?.id) return false;
      options = (data['plans'] as List).cast<_Map>();
      current = options.where((p) => p['id'] == data['current']).firstOrNull;
      renewal = DateTime.tryParse(data['renewal'] ?? '')?.toLocal();
      used = data['used'];
      notify();
      return true;
    } catch (_) {
      return false;
    } finally {
      if (choice != null) activating = false;
    }
  }

  static Future<void> manage(BuildContext c) async {
    if (!await refresh()) {
      if (c.mounted) {
        _message(c, 'Não foi possível consultar os planos. Confira a conexão.');
      }
      return;
    }
    if (c.mounted) {
      await Navigator.push(
        c,
        MaterialPageRoute(builder: (_) => const _PlanPage()),
      );
    }
  }

  static Future<bool> ensure(BuildContext c) async {
    if (!await refresh()) {
      if (c.mounted) {
        _message(c, 'Confira sua conexão e tente consultar o plano novamente.');
      }
      return false;
    }
    if (current == null && c.mounted) {
      await Navigator.push(
        c,
        MaterialPageRoute(builder: (_) => const _PlanPage()),
      );
    }
    return current != null;
  }

  static Future<bool> permission(BuildContext c, String feature) async {
    if (!await ensure(c) || !c.mounted) return false;
    if (allows(feature)) return true;
    if (await _confirm(
          c,
          'Recurso premium',
          'Este recurso está disponível nos planos Cozinheiro e Chefe.',
          'Conhecer planos',
        ) &&
        c.mounted) {
      await manage(c);
    }
    return allows(feature);
  }

  static Future<bool> generation(BuildContext c) async {
    if (!await ensure(c) || !c.mounted) return false;
    if (remaining == 0) {
      final more = options.any((p) => p['daily_limit'] > limit);
      const msg =
          'Seu limite diário foi atingido. As receitas serão liberadas à meia-noite, no horário de Brasília.';
      if (!more) {
        _message(c, msg);
        return false;
      }
      if (await _confirm(c, 'Limite atingido', msg, 'Ver planos') &&
          c.mounted) {
        await manage(c);
      }
    }
    if (remaining > 0 && allows('show_ads')) AdMobService.instance.prepare();
    return remaining > 0;
  }

  static Widget summary(BuildContext c, {bool full = false}) {
    final date = renewal;
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  current == null ? 'Meu plano' : 'Plano ${current!['name']}',
                  style: type(16, bold: true),
                ),
              ),
              TextButton(
                onPressed: () => manage(c),
                child: Text(full ? 'Gerenciar' : 'Planos'),
              ),
            ],
          ),
          if (current != null) ...[
            if (full) Text('${price(current!)} · Ativo'),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: limit == 0 ? 0 : (used / limit).clamp(0.0, 1.0),
              color: green,
              backgroundColor: softGreen,
              minHeight: 7,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 8),
            Text(
              '$used de $limit utilizadas hoje · $remaining disponíveis',
              style: type(12),
            ),
            if (full && date != null)
              Text(
                'Renovação simulada em ${date.day}/${date.month}/${date.year}',
                style: type(12, color: muted),
              ),
          ] else
            const Text(
              'Consulte os planos para liberar a geração de receitas.',
            ),
        ],
      ),
    );
  }
}

class _PlanPage extends StatefulWidget {
  const _PlanPage();
  @override
  State<_PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<_PlanPage> {
  bool busy = false;
  Future<void> choose(_Map p) async {
    if (busy) return;
    final free = p['id'] == 'basic';
    if (free && _Plans.current != null) {
      if (!await _confirm(
            context,
            'Cancelar assinatura?',
            'Você voltará ao Básico agora. As listas e receitas salvas ficarão guardadas, com acesso suspenso.',
            'Voltar ao Básico',
          ) ||
          !mounted) {
        return;
      }
    }
    setState(() => busy = true);
    final ok = await _Plans.refresh(p['id']);
    if (!mounted) return;
    if (!ok) {
      setState(() => busy = false);
      _message(
        context,
        'Não foi possível confirmar o plano. Consulte seu perfil.',
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        icon: Icon(Icons.check_circle_rounded, color: green, size: 54),
        title: Text(free ? 'Plano Básico ativado!' : 'Pagamento aprovado!'),
        content: SingleChildScrollView(
          child: Text(
            '${p['name']} · ${_Plans.price(p)}\n\n${_Plans.benefits(p)}\n\n${free ? 'Plano gratuito.' : 'Simulação acadêmica. Nenhuma cobrança foi feita.'}',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (mounted) {
      setState(() => busy = false);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Planos do Chefim')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text('Escolha seu plano', style: type(24, bold: true)),
            const SizedBox(height: 6),
            const Text(
              'Todos incluem despensa, scanner e alertas de validade. Assinaturas simuladas, sem cobrança.',
            ),
            const SizedBox(height: 16),
            PlanComparison(plans: _Plans.options),
            if (busy) const LinearProgressIndicator(),
            for (final p in _Plans.options) card(p),
          ],
        ),
      ),
    ),
  );
  Widget card(_Map p) {
    final popular = p['id'] == 'cook';
    final active = _Plans.current?['id'] == p['id'];
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        border: Border.all(
          color: popular ? green : Theme.of(context).dividerColor,
          width: popular ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (popular)
            Text(
              '★ MAIS POPULAR',
              style: type(11, color: darkGreen, bold: true),
            ),
          Text(p['name'], style: type(21, bold: true)),
          Text(_Plans.price(p), style: type(17, color: darkGreen, bold: true)),
          const SizedBox(height: 12),
          for (final line in _Plans.benefits(p).split('\n'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, size: 18, color: green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(line)),
                ],
              ),
            ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: green),
            onPressed: active || busy ? null : () => choose(p),
            child: Text(
              active
                  ? 'Plano atual'
                  : p['id'] == 'basic' && _Plans.current != null
                  ? 'Cancelar e voltar ao Básico'
                  : 'Escolher ${p['name']}',
            ),
          ),
        ],
      ),
    );
  }
}

class PlanComparison extends StatelessWidget {
  const PlanComparison({super.key, required this.plans});
  final List<Map<String, dynamic>> plans;
  @override
  Widget build(BuildContext context) {
    Widget cell(String label, {bool heading = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: type(12, bold: heading),
      ),
    );
    TableRow row(String name, Widget Function(Map<String, dynamic>) value) =>
        TableRow(children: [cell(name), for (final p in plans) value(p)]);
    Widget flag(bool enabled) => Semantics(
      label: enabled ? 'Incluído' : 'Indisponível',
      child: Icon(
        enabled ? Icons.check_circle_outline : Icons.remove,
        color: enabled ? green : muted,
        size: 18,
      ),
    );
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: const {0: FlexColumnWidth(1.4), 2: FlexColumnWidth(1.4)},
      border: TableBorder(
        horizontalInside: BorderSide(color: Theme.of(context).dividerColor),
      ),
      children: [
        row('Plano', (p) => cell(p['name'], heading: true)),
        row(
          'Receitas/dia',
          (p) => cell(p['daily_limit'].toString(), heading: true),
        ),
        row('Compras', (p) => flag(p['shopping_list'])),
        row('Porções', (p) => flag(p['recipe_scaling'])),
        row('Salvar', (p) => flag(p['save_recipes'])),
        row('Sem anúncios', (p) => flag(!p['show_ads'])),
      ],
    );
  }
}
