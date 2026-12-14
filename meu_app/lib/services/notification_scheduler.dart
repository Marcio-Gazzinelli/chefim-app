part of '../main.dart';

class NotificationScheduler {
  NotificationScheduler._();

  static final NotificationScheduler instance = NotificationScheduler._();

  final NotificationService _notifications = NotificationService.instance;
  final PreferencesService _preferences = PreferencesService.instance;
  final DatabaseService _database = DatabaseService.instance;

  Future<void> syncAll({required int? userId}) async {
    await syncPantry(userId: userId);
    await syncShopping(userId: userId);
  }

  Future<void> syncPantry({required int? userId}) async {
    try {
      final products = await _database.getProducts(userId: userId);
      await _syncExpiry(products);
      await _syncRecipes(products);
    } catch (error) {
      debugPrint(
        'Chefim: não foi possível atualizar alertas da despensa: $error',
      );
    }
  }

  Future<void> syncExpiry({required int? userId}) async {
    try {
      final products = await _database.getProducts(userId: userId);
      await _syncExpiry(products);
    } catch (error) {
      debugPrint(
        'Chefim: não foi possível atualizar alertas de validade: $error',
      );
    }
  }

  Future<void> syncRecipes({required int? userId}) async {
    try {
      final products = await _database.getProducts(userId: userId);
      await _syncRecipes(products);
    } catch (error) {
      debugPrint(
        'Chefim: não foi possível atualizar lembretes de receitas: $error',
      );
    }
  }

  Future<void> syncShopping({required int? userId}) async {
    try {
      await _notifications.cancelRange(
        NotificationService.shoppingStartId,
        NotificationService.shoppingEndId,
      );

      if (userId == null ||
          !_Plans.allows('shopping_list') ||
          !await _preferences.getShoppingNotifications()) {
        return;
      }

      final items = await _database.getShoppingItems(userId: userId);
      final pendingCount = items.where((item) => !item.checked).length;

      if (pendingCount == 0) {
        return;
      }

      final body = pendingCount == 1
          ? 'Você ainda possui 1 item pendente na lista de compras.'
          : 'Você ainda possui $pendingCount itens pendentes na lista de compras.';

      await _scheduleWeekly(
        id: NotificationService.shoppingStartId + DateTime.wednesday,
        weekday: DateTime.wednesday,
        hour: 18,
        title: 'Não esqueça sua lista',
        body: body,
        payload: 'shopping',
        channelId: 'chefim_shopping',
        channelName: 'Lista de compras',
        channelDescription: 'Lembretes de itens pendentes na lista de compras.',
      );

      await _scheduleWeekly(
        id: NotificationService.shoppingStartId + DateTime.saturday,
        weekday: DateTime.saturday,
        hour: 9,
        title: 'Não esqueça sua lista',
        body: body,
        payload: 'shopping',
        channelId: 'chefim_shopping',
        channelName: 'Lista de compras',
        channelDescription: 'Lembretes de itens pendentes na lista de compras.',
      );
    } catch (error) {
      debugPrint(
        'Chefim: não foi possível atualizar a lista de compras: $error',
      );
    }
  }

  Future<void> _syncExpiry(List<Product> products) async {
    await _notifications.cancelRange(
      NotificationService.expiryStartId,
      NotificationService.expiryEndId,
    );

    if (!await _preferences.getExpiryNotifications()) {
      return;
    }

    final warningDays = await _preferences.getExpiryWarningDays();
    final summaries = <DateTime, _ExpirySummary>{};

    for (final product in products) {
      final expiry = product.expiryDate;

      if (expiry == null) {
        continue;
      }

      final expiryDay = DateTime(expiry.year, expiry.month, expiry.day);
      final warningDay = expiryDay.subtract(Duration(days: warningDays));
      final expiredDay = expiryDay.add(const Duration(days: 1));

      summaries
          .putIfAbsent(warningDay, _ExpirySummary.new)
          .expiring
          .add(product.name);

      summaries
          .putIfAbsent(expiryDay, _ExpirySummary.new)
          .today
          .add(product.name);

      summaries
          .putIfAbsent(expiredDay, _ExpirySummary.new)
          .expired
          .add(product.name);
    }

    final now = DateTime.now();
    final entries = summaries.entries.where((entry) {
      final scheduled = DateTime(
        entry.key.year,
        entry.key.month,
        entry.key.day,
        9,
      );
      return scheduled.isAfter(now);
    }).toList()..sort((first, second) => first.key.compareTo(second.key));

    for (final entry in entries.take(400)) {
      final date = entry.key;
      final summary = entry.value;

      await _notifications.schedule(
        id: NotificationService.expiryStartId + _dateIdentifier(date),
        title: 'Atenção à validade',
        body: summary.message,
        scheduledAt: DateTime(date.year, date.month, date.day, 9),
        payload: summary.payload,
        channelId: 'chefim_expiry',
        channelName: 'Validade dos produtos',
        channelDescription:
            'Avisos sobre produtos próximos do vencimento ou vencidos.',
      );
    }
  }

  Future<void> _syncRecipes(List<Product> products) async {
    await _notifications.cancelRange(
      NotificationService.recipeStartId,
      NotificationService.recipeEndId,
    );

    if (!await _preferences.getRecipeNotifications()) {
      return;
    }

    final available = products.where((product) {
      final days = product.days;
      return product.quantity > 0 && (days == null || days >= 0);
    }).toList();

    if (available.length < 3) {
      return;
    }

    final names = available.take(3).map((product) => product.name).join(', ');
    final body =
        'Você tem $names e outros ingredientes disponíveis para preparar uma receita.';

    await _scheduleWeekly(
      id: NotificationService.recipeStartId + DateTime.tuesday,
      weekday: DateTime.tuesday,
      hour: 11,
      title: 'Que tal preparar algo diferente?',
      body: body,
      payload: 'recipes',
      channelId: 'chefim_recipes',
      channelName: 'Lembretes de receitas',
      channelDescription: 'Sugestões para aproveitar os produtos da despensa.',
    );

    await _scheduleWeekly(
      id: NotificationService.recipeStartId + DateTime.saturday,
      weekday: DateTime.saturday,
      hour: 11,
      title: 'Que tal preparar algo diferente?',
      body: body,
      payload: 'recipes',
      channelId: 'chefim_recipes',
      channelName: 'Lembretes de receitas',
      channelDescription: 'Sugestões para aproveitar os produtos da despensa.',
    );
  }

  Future<void> _scheduleWeekly({
    required int id,
    required int weekday,
    required int hour,
    required String title,
    required String body,
    required String payload,
    required String channelId,
    required String channelName,
    required String channelDescription,
  }) {
    return _notifications.schedule(
      id: id,
      title: title,
      body: body,
      scheduledAt: _nextWeekday(weekday, hour),
      payload: payload,
      channelId: channelId,
      channelName: channelName,
      channelDescription: channelDescription,
      repeat: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  DateTime _nextWeekday(int weekday, int hour) {
    final now = DateTime.now();
    var candidate = DateTime(now.year, now.month, now.day, hour);
    final daysUntil = (weekday - candidate.weekday + 7) % 7;

    candidate = candidate.add(Duration(days: daysUntil));

    if (!candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 7));
    }

    return candidate;
  }

  int _dateIdentifier(DateTime date) {
    return (date.year % 100) * 10000 + date.month * 100 + date.day;
  }
}

class _ExpirySummary {
  final List<String> expiring = [];
  final List<String> today = [];
  final List<String> expired = [];

  String get message {
    final parts = <String>[];

    if (expiring.isNotEmpty) {
      parts.add(
        expiring.length == 1
            ? '1 produto está próximo do vencimento'
            : '${expiring.length} produtos estão próximos do vencimento',
      );
    }

    if (today.isNotEmpty) {
      parts.add(
        today.length == 1
            ? '1 produto vence hoje'
            : '${today.length} produtos vencem hoje',
      );
    }

    if (expired.isNotEmpty) {
      parts.add(
        expired.length == 1
            ? '1 produto está vencido'
            : '${expired.length} produtos estão vencidos',
      );
    }

    return '${parts.join(', ')}.';
  }

  String get payload {
    if (expired.isNotEmpty && expiring.isEmpty && today.isEmpty) {
      return 'pantry:expired';
    }

    if (expired.isEmpty) {
      return 'pantry:expiring';
    }

    return 'pantry:all';
  }
}
