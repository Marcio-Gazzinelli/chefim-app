import 'dart:convert';

import 'package:bcrypt/bcrypt.dart';
import 'package:flutter/foundation.dart'
    show compute, TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as ads;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:openfoodfacts/openfoodfacts.dart' as off;
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

part 'core/app_theme.dart';

part 'models/app_user.dart';
part 'models/catalog_product.dart';
part 'models/product.dart';
part 'models/recipe.dart';
part 'models/saved_recipe.dart';

part 'widgets/common_widgets.dart';

part 'screens/about_screen.dart';
part 'screens/account_screen.dart';
part 'screens/chefim_shell.dart';
part 'screens/home_screen.dart';
part 'screens/login_screen.dart';
part 'screens/pantry_screen.dart';
part 'screens/privacy_policy_screen.dart';
part 'screens/profile_screen.dart';
part 'screens/recipe_search_screen.dart';
part 'screens/recipes_screen.dart';
part 'screens/register_screen.dart';
part 'screens/scanner_screen.dart';
part 'screens/settings_screen.dart';
part 'screens/shopping_list_screen.dart';
part 'screens/splash_screen.dart';
part 'screens/terms_screen.dart';
part 'screens/recipe_loading_screen.dart';
part 'screens/recipe_result_screen.dart';
part 'screens/terms_acceptance_screen.dart';

part 'services/barcode_parser_service.dart';
part 'services/cosmos_catalog_service.dart';
part 'services/database_service.dart';
part 'services/label_ocr_service.dart';
part 'services/notification_scheduler.dart';
part 'services/notification_service.dart';
part 'services/password_service.dart';
part 'services/preferences_service.dart';
part 'services/product_catalog_service.dart';
part 'services/recipe_ingredient_availability_service.dart';
part 'services/recipe_suggestion_service.dart';
part 'services/supabase_catalog_service.dart';
part 'services/themealdb_service.dart';
part 'services/themealdb_ranking_service.dart';
part 'services/ingredient_normalizer_service.dart';
part 'services/ai_recipe_service.dart';
part 'services/terms_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  _configureOpenFoodFacts();

  await SupabaseCatalogService.initialize();
  await _restorePreferences();

  try {
    await NotificationService.instance.initialize();
  } catch (error) {
    debugPrint('Chefim: não foi possível iniciar as notificações: $error');
  }

  runApp(const ChefimApp());

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await ads.MobileAds.instance.initialize();
    } catch (error) {
      debugPrint('Chefim: não foi possível iniciar o AdMob: $error');
    }
  }
}

/// Configura a identificação do aplicativo nas consultas ao Open Food Facts.
void _configureOpenFoodFacts() {
  off.OpenFoodAPIConfiguration.userAgent = off.UserAgent(
    name: 'Chefim',
    url: 'https://github.com/Marcio-Gazzinelli/chefim-app',
  );

  off.OpenFoodAPIConfiguration.globalLanguages = const [
    off.OpenFoodFactsLanguage.PORTUGUESE,
  ];
}

/// Recupera as preferências salvas.
///
/// Caso ocorra algum problema na leitura, o aplicativo inicia no modo claro.
Future<void> _restorePreferences() async {
  try {
    nightMode.value = await PreferencesService.instance.getNightMode();
  } catch (_) {
    nightMode.value = false;
  }
}

class ChefimApp extends StatelessWidget {
  const ChefimApp({super.key});

  ThemeData _buildTheme(Brightness brightness) {
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: chefimPrimary,
          brightness: brightness,
        ).copyWith(
          primary: brightness == Brightness.light ? chefimPrimary : green,
          onPrimary: brightness == Brightness.light
              ? Colors.white
              : const Color(0xFF172019),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: canvas,
      fontFamily: 'Roboto',
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: nightMode,
      builder: (context, isNight, child) {
        final brightness = isNight ? Brightness.dark : Brightness.light;

        return MaterialApp(
          title: 'Chefim',
          debugShowCheckedModeBanner: false,
          theme: _buildTheme(brightness),
          home: const SplashScreen(),
        );
      },
    );
  }
}
