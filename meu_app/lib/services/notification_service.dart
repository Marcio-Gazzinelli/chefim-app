part of '../main.dart';

class NotificationDestinationController {
  NotificationDestinationController._();

  static final NotificationDestinationController instance =
      NotificationDestinationController._();

  final ValueNotifier<String?> destination = ValueNotifier<String?>(null);

  void register(String? payload) {
    final normalized = payload?.trim();

    if (normalized == null || normalized.isEmpty) {
      return;
    }

    destination.value = normalized;
  }

  String? consume() {
    final current = destination.value;

    if (current != null) {
      destination.value = null;
    }

    return current;
  }
}

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const int expiryStartId = 10000000;
  static const int expiryEndId = 19999999;
  static const int recipeStartId = 20000000;
  static const int recipeEndId = 29999999;
  static const int shoppingStartId = 30000000;
  static const int shoppingEndId = 39999999;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  bool get isSupported {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  Future<void> initialize() async {
    if (_initialized || !isSupported) {
      return;
    }

    tz_data.initializeTimeZones();

    try {
      final timezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timezone.identifier));
    } catch (error) {
      debugPrint('Chefim: não foi possível identificar o fuso horário: $error');
      tz.setLocalLocation(tz.getLocation('America/Sao_Paulo'));
    }

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        NotificationDestinationController.instance.register(response.payload);
      },
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();

    if (launchDetails?.didNotificationLaunchApp == true) {
      NotificationDestinationController.instance.register(
        launchDetails?.notificationResponse?.payload,
      );
    }

    _initialized = true;
  }

  Future<bool> requestPermission() async {
    if (!isSupported) {
      return false;
    }

    await initialize();

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    return await android?.requestNotificationsPermission() ?? true;
  }

  Future<bool> notificationsEnabled() async {
    if (!isSupported) {
      return false;
    }

    await initialize();

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    return await android?.areNotificationsEnabled() ?? false;
  }

  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required String payload,
    required String channelId,
    required String channelName,
    required String channelDescription,
    DateTimeComponents? repeat,
  }) async {
    if (!isSupported) {
      return;
    }

    await initialize();

    final localDate = tz.TZDateTime.from(scheduledAt, tz.local);

    if (repeat == null && !localDate.isAfter(tz.TZDateTime.now(tz.local))) {
      return;
    }

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
      ),
    );

    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: localDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
      matchDateTimeComponents: repeat,
    );
  }

  Future<void> showTestNotification() async {
    if (!isSupported) {
      return;
    }

    await initialize();

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'chefim_test',
        'Teste de notificações',
        channelDescription: 'Canal utilizado para testar as notificações.',
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
      ),
    );

    await _plugin.show(
      id: 999999,
      title: 'Notificação de teste',
      body: 'As notificações do Chefim estão funcionando!',
      notificationDetails: details,
      payload: 'pantry:all',
    );
  }

  Future<void> cancelRange(int startId, int endId) async {
    if (!isSupported) {
      return;
    }

    await initialize();

    final pending = await _plugin.pendingNotificationRequests();

    for (final notification in pending) {
      if (notification.id >= startId && notification.id <= endId) {
        await _plugin.cancel(id: notification.id);
      }
    }
  }
}
