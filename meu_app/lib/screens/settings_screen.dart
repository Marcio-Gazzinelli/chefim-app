part of '../main.dart';

extension _SettingsScreen on _ChefimShellState {
  Widget settingsPage(bool notifications) {
    return _SettingsPage(notifications: notifications, userId: currentUserId);
  }
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({required this.notifications, required this.userId});

  final bool notifications;
  final int? userId;

  @override
  State<_SettingsPage> createState() {
    return _SettingsPageState();
  }
}

class _SettingsPageState extends State<_SettingsPage> {
  final PreferencesService _preferences = PreferencesService.instance;

  bool _loading = true;

  bool _dataSaver = false;

  bool _expiryNotifications = false;
  bool _recipeNotifications = false;
  bool _shoppingNotifications = false;
  int _expiryWarningDays = 3;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final dataSaver = await _preferences.getDataSaver();

    final expiryNotifications = await _preferences.getExpiryNotifications();

    final recipeNotifications = await _preferences.getRecipeNotifications();

    final shoppingNotifications = await _preferences.getShoppingNotifications();

    final expiryWarningDays = await _preferences.getExpiryWarningDays();

    if (!mounted) {
      return;
    }

    setState(() {
      _dataSaver = dataSaver;
      _expiryNotifications = expiryNotifications;
      _recipeNotifications = recipeNotifications;
      _shoppingNotifications = shoppingNotifications;
      _expiryWarningDays = expiryWarningDays;
      _loading = false;
    });
  }

  Future<void> _changeNightMode(bool value) async {
    nightMode.value = value;

    if (mounted) {
      setState(() {});
    }

    await _preferences.setNightMode(value);
  }

  Future<void> _changeDataSaver(bool value) async {
    setState(() {
      _dataSaver = value;
    });

    await _preferences.setDataSaver(value);
  }

  Future<void> _changeExpiryNotifications(bool value) async {
    if (value && !await _requestNotificationPermission()) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _expiryNotifications = value;
    });

    await _preferences.setExpiryNotifications(value);
    await NotificationScheduler.instance.syncExpiry(userId: widget.userId);
  }

  Future<void> _changeRecipeNotifications(bool value) async {
    if (value && !await _requestNotificationPermission()) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _recipeNotifications = value;
    });

    await _preferences.setRecipeNotifications(value);
    await NotificationScheduler.instance.syncRecipes(userId: widget.userId);
  }

  Future<void> _changeShoppingNotifications(bool value) async {
    if (value && !await _requestNotificationPermission()) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _shoppingNotifications = value;
    });

    await _preferences.setShoppingNotifications(value);
    await NotificationScheduler.instance.syncShopping(userId: widget.userId);
  }

  Future<void> _changeExpiryWarningDays(int value) async {
    setState(() {
      _expiryWarningDays = value;
    });

    await _preferences.setExpiryWarningDays(value);
    await NotificationScheduler.instance.syncExpiry(userId: widget.userId);
  }

  Future<bool> _requestNotificationPermission() async {
    final granted = await NotificationService.instance.requestPermission();

    if (granted) {
      return true;
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permita as notificações do Chefim nas configurações do celular.',
          ),
        ),
      );
    }

    return false;
  }

  Widget _settingSwitch({
    required String title,
    String? subtitleText,
    required bool value,
    required Future<void> Function(bool) onChanged,
  }) {
    return SwitchListTile(
      title: Text(title, style: type(12)),
      subtitle: subtitleText == null
          ? null
          : Text(subtitleText, style: type(10, color: muted)),
      value: value,
      activeTrackColor: green,
      onChanged: (newValue) async {
        await onChanged(newValue);
      },
    );
  }

  List<Widget> _generalSettings() {
    return [
      _settingSwitch(
        title: 'Modo noturno',
        value: nightMode.value,
        onChanged: _changeNightMode,
      ),
      _settingSwitch(
        title: 'Modo econômico de dados',
        subtitleText:
            'Reduz o uso de imagens e evita '
            'envios automáticos em dados móveis.',
        value: _dataSaver,
        onChanged: _changeDataSaver,
      ),
    ];
  }

  List<Widget> _notificationSettings() {
    return [
      _settingSwitch(
        title: 'Produtos perto do vencimento',
        value: _expiryNotifications,
        onChanged: _changeExpiryNotifications,
      ),
      ListTile(
        enabled: _expiryNotifications,
        title: Text('Avisar com antecedência', style: type(12)),
        subtitle: Text(
          'Escolha quantos dias antes do vencimento.',
          style: type(11, color: muted),
        ),
        trailing: DropdownButton<int>(
          value: _expiryWarningDays,
          dropdownColor: surface,
          style: type(12),
          underline: const SizedBox.shrink(),
          items: const [1, 2, 3, 5, 7]
              .map(
                (days) => DropdownMenuItem<int>(
                  value: days,
                  child: Text(days == 1 ? '1 dia' : '$days dias'),
                ),
              )
              .toList(),
          onChanged: _expiryNotifications
              ? (days) async {
                  if (days == null) {
                    return;
                  }

                  await _changeExpiryWarningDays(days);
                }
              : null,
        ),
      ),
      _settingSwitch(
        title: 'Lembretes de receitas',
        subtitleText:
            'Sugere aproveitar os produtos da despensa, sem gerar receitas '
            'automaticamente.',
        value: _recipeNotifications,
        onChanged: _changeRecipeNotifications,
      ),
      _settingSwitch(
        title: 'Lembretes da lista de compras',
        subtitleText:
            'Avisa quando ainda existem itens pendentes na sua lista.',
        value: _shoppingNotifications,
        onChanged: _changeShoppingNotifications,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return EntryPage(
      title: widget.notifications ? 'Notificações' : 'Configurações',
      builder: (_, _) {
        return [
          subtitle(
            widget.notifications
                ? 'Escolha os alertas que quer receber.'
                : 'Personalize sua experiência no Chefim.',
          ),
          if (_loading)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator(color: green)),
            )
          else
            panel(
              Column(
                children: widget.notifications
                    ? _notificationSettings()
                    : _generalSettings(),
              ),
              padding: EdgeInsets.zero,
            ),
        ];
      },
    );
  }
}
