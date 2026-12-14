import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as ads;

/// Gerencia os anúncios intersticiais durante a sessão do aplicativo.
/// Nenhuma operação de publicidade é necessária para gerar uma receita.
class AdMobService {
  AdMobService._();

  static final instance = AdMobService._();

  static const _preview = bool.fromEnvironment('CHEFIM_PREVIEW_AD');
  static const _adUnit = kReleaseMode
      ? 'ca-app-pub-6738103395451040/5347087527'
      : 'ca-app-pub-3940256099942544/1033173712';

  static const _intervalSeconds = int.fromEnvironment(
    'CHEFIM_AD_INTERVAL_SECONDS',
    defaultValue: 120,
  );
  static const _maxAdAge = Duration(hours: 1);
  static const _retryInterval = Duration(seconds: 30);

  final Stopwatch _clock = Stopwatch()..start();
  ads.InterstitialAd? _readyAd;
  Duration? _loadedAt;
  Duration? _lastShownAt;
  Duration? _lastLoadAttempt;
  bool _mayRequest = false;
  bool _consentChecked = false;
  bool _sdkInitialized = false;
  bool _preparing = false;
  bool _loadingAd = false;
  bool _showingAd = false;

  bool allowed = false;
  bool get _enabled =>
      allowed &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      (kReleaseMode || _preview);

  /// Consulta o consentimento na primeira preparação da sessão, inicializa
  /// o SDK somente se autorizado e mantém um anúncio em cache.
  Future<void> prepare() async {
    if (!_enabled || _preparing || _showingAd) return;
    _preparing = true;
    try {
      if (!_consentChecked) {
        if (kReleaseMode) {
          await _requestConsent();
        }
        _consentChecked = true;
      }
      _mayRequest =
          !kReleaseMode ||
          await ads.ConsentInformation.instance.canRequestAds();
      if (!_mayRequest) {
        _discardReadyAd();
        return;
      }
      if (!_sdkInitialized) {
        await ads.MobileAds.instance.initialize();
        _sdkInitialized = true;
      }
      await _preloadAd();
    } catch (error) {
      _mayRequest = false;
      debugPrint('Chefim: falha ao preparar publicidade: $error');
    } finally {
      _preparing = false;
    }
  }

  Future<void> _requestConsent() {
    final completed = Completer<void>();
    void finish() {
      if (!completed.isCompleted) completed.complete();
    }

    ads.ConsentInformation.instance.requestConsentInfoUpdate(
      ads.ConsentRequestParameters(),
      () {
        try {
          ads.ConsentForm.loadAndShowConsentFormIfRequired((error) {
            if (error != null) {
              debugPrint('Chefim: formulário de consentimento: $error');
            }
            finish();
          });
        } catch (error) {
          debugPrint('Chefim: formulário de consentimento: $error');
          finish();
        }
      },
      (error) {
        debugPrint('Chefim: consulta de consentimento: $error');
        // O SDK pode conservar uma autorização válida de sessão anterior.
        finish();
      },
    );
    return completed.future;
  }

  bool get _expired =>
      _loadedAt == null || _clock.elapsed - _loadedAt! >= _maxAdAge;

  void _discardReadyAd() {
    final ad = _readyAd;
    _readyAd = null;
    _loadedAt = null;
    ad?.dispose();
  }

  Future<void> _preloadAd() async {
    if (!allowed ||
        !_mayRequest ||
        !_sdkInitialized ||
        _loadingAd ||
        _showingAd) {
      return;
    }
    if (_readyAd != null && !_expired) return;
    _discardReadyAd();
    final previousAttempt = _lastLoadAttempt;
    if (previousAttempt != null &&
        _clock.elapsed - previousAttempt < _retryInterval) {
      return;
    }

    _loadingAd = true;
    _lastLoadAttempt = _clock.elapsed;
    try {
      await ads.InterstitialAd.load(
        adUnitId: _adUnit,
        request: const ads.AdRequest(),
        adLoadCallback: ads.InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingAd = false;
            if (!_mayRequest) {
              ad.dispose();
              return;
            }
            _readyAd = ad;
            _loadedAt = _clock.elapsed;
          },
          onAdFailedToLoad: (error) {
            _loadingAd = false;
            debugPrint('Chefim: anúncio indisponível: ${error.code}');
          },
        ),
      );
    } catch (error) {
      _loadingAd = false;
      debugPrint('Chefim: falha ao carregar anúncio: $error');
    }
  }

  /// Exibe somente um anúncio já disponível; nunca aguarda carregamento.
  /// O callback é compatível com RecipeLoadingScreen.onGenerationStarted.
  void showReadyAd() {
    if (!_enabled || !_mayRequest || _preparing || _showingAd) return;
    final lastShown = _lastShownAt;
    final interval = Duration(
      seconds: _intervalSeconds < 0 ? 0 : _intervalSeconds,
    );
    if (lastShown != null && _clock.elapsed - lastShown < interval) return;

    final ad = _readyAd;
    if (ad == null || _expired) {
      _discardReadyAd();
      return;
    }

    _readyAd = null;
    _loadedAt = null;
    _showingAd = true;
    var finished = false;

    void finish() {
      if (finished) return;
      finished = true;
      _showingAd = false;
      ad.dispose();
      // A próxima receita já poderá ter um anúncio em cache.
      _lastLoadAttempt = null;
      unawaited(prepare());
    }

    ad.fullScreenContentCallback = ads.FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        _lastShownAt = _clock.elapsed;
      },
      onAdDismissedFullScreenContent: (_) => finish(),
      onAdFailedToShowFullScreenContent: (_, error) {
        debugPrint('Chefim: falha ao exibir anúncio: $error');
        finish();
      },
    );

    unawaited(_show(ad, finish));
  }

  Future<void> _show(ads.InterstitialAd ad, void Function() finish) async {
    try {
      await ad.show();
    } catch (error) {
      debugPrint('Chefim: falha ao exibir anúncio: $error');
      finish();
    }
  }
}
