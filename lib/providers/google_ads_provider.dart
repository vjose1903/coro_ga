import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../helpers/helpers.dart';
import '../services/mobile_ads_service.dart';

class GoogleAdsProvider extends ChangeNotifier {
  GoogleAdsProvider({required bool Function() isPremium})
    : _isPremium = isPremium {
    _ads.addListener(_onAdsChanged);
  }

  final bool Function() _isPremium;
  final _ads = MobileAdsService.instance;
  InterstitialAd? interstitialAd;
  RewardedAd? rewardedAd;
  bool _interstitialLoading = false;
  bool _rewardedLoading = false;
  bool _showing = false;
  bool _disposed = false;
  RewardedAdLocation? _rewardedLocation;

  bool get _canLoad => !_disposed && _ads.ready && !_isPremium();

  void _onAdsChanged() {
    if (!_canLoad) {
      final interstitial = interstitialAd;
      final rewarded = rewardedAd;
      interstitialAd = null;
      rewardedAd = null;
      if (interstitial != null) unawaited(interstitial.dispose());
      if (rewarded != null) unawaited(rewarded.dispose());
      return;
    }
    loadInterstitialAd();
    if (_rewardedLocation != null) loadRewardedAd(_rewardedLocation!);
  }

  void loadInterstitialAd({int attempt = 1}) {
    if (!_canLoad || interstitialAd != null || _interstitialLoading) return;
    _interstitialLoading = true;
    unawaited(
      InterstitialAd.load(
        adUnitId: AdHelper.getInterstitialAdUnitId(),
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitialLoading = false;
            if (!_canLoad) {
              unawaited(ad.dispose());
              return;
            }
            interstitialAd = ad;
          },
          onAdFailedToLoad: (error) {
            _interstitialLoading = false;
            debugPrint('Interstitial load failed: $error');
          },
        ),
      ).catchError((Object error) {
        _interstitialLoading = false;
        debugPrint('Interstitial request failed: $error');
      }),
    );
  }

  void showInterstitialAd({required VoidCallback onCloseFunction}) {
    final ad = interstitialAd;
    if (!_canLoad || _showing || ad == null) {
      onCloseFunction();
      loadInterstitialAd();
      return;
    }
    interstitialAd = null;
    _showing = true;
    bool finished = false;
    void finish() {
      if (finished) return;
      finished = true;
      _showing = false;
      unawaited(ad.dispose());
      onCloseFunction();
      loadInterstitialAd();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => finish(),
      onAdFailedToShowFullScreenContent: (_, error) {
        debugPrint('Interstitial show failed: $error');
        finish();
      },
    );
    unawaited(
      ad.show().catchError((Object error) {
        debugPrint('Interstitial show request failed: $error');
        finish();
      }),
    );
  }

  void loadRewardedAd(RewardedAdLocation location, {int attempt = 1}) {
    _rewardedLocation = location;
    if (!_canLoad || rewardedAd != null || _rewardedLoading) return;
    _rewardedLoading = true;
    unawaited(
      RewardedAd.load(
        adUnitId: AdHelper.getRewardedAdUnitId(location),
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _rewardedLoading = false;
            if (!_canLoad) {
              unawaited(ad.dispose());
              return;
            }
            rewardedAd = ad;
          },
          onAdFailedToLoad: (error) {
            _rewardedLoading = false;
            debugPrint('Rewarded load failed: $error');
          },
        ),
      ).catchError((Object error) {
        _rewardedLoading = false;
        debugPrint('Rewarded request failed: $error');
      }),
    );
  }

  void showRewardedAd({
    required VoidCallback onCloseFunction,
    required VoidCallback onRewardEarned,
    VoidCallback? onAdFailed,
  }) {
    final ad = rewardedAd;
    if (!_canLoad || _showing || ad == null) {
      onAdFailed?.call();
      if (onAdFailed == null) onCloseFunction();
      return;
    }
    rewardedAd = null;
    _showing = true;
    bool finished = false;
    void finish({bool failed = false}) {
      if (finished) return;
      finished = true;
      _showing = false;
      unawaited(ad.dispose());
      if (failed && onAdFailed != null) {
        onAdFailed();
      } else {
        onCloseFunction();
      }
      if (_rewardedLocation != null) loadRewardedAd(_rewardedLocation!);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => finish(),
      onAdFailedToShowFullScreenContent: (_, error) {
        debugPrint('Rewarded show failed: $error');
        finish(failed: true);
      },
    );
    unawaited(
      ad.show(onUserEarnedReward: (_, reward) => onRewardEarned()).catchError((
        Object error,
      ) {
        debugPrint('Rewarded show request failed: $error');
        finish(failed: true);
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _ads.removeListener(_onAdsChanged);
    final interstitial = interstitialAd;
    final rewarded = rewardedAd;
    if (interstitial != null) unawaited(interstitial.dispose());
    if (rewarded != null) unawaited(rewarded.dispose());
    super.dispose();
  }
}
