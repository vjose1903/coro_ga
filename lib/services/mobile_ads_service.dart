import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Coordinates consent and SDK initialization before any ad request.
class MobileAdsService extends ChangeNotifier {
  MobileAdsService._();

  static final MobileAdsService instance = MobileAdsService._();

  Future<void>? _initialization;
  bool _ready = false;
  bool _privacyOptionsRequired = false;
  bool _sdkInitialized = false;
  bool _retryableFailure = false;
  bool _showingPrivacyOptions = false;

  bool get ready => _ready;
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> retryIfNeeded() {
    if (_retryableFailure) {
      _initialization = null;
      _retryableFailure = false;
    }
    return initialize();
  }

  Future<void> _initialize() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      final updated = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => updated.complete(),
        (error) {
          debugPrint('Ad consent update failed: $error');
          _retryableFailure = true;
          updated.complete();
        },
      );
      await updated.future;
      if (!_retryableFailure) {
        final form = Completer<void>();
        await ConsentForm.loadAndShowConsentFormIfRequired((error) {
          if (error != null) {
            debugPrint('Ad consent form failed: $error');
            _retryableFailure = true;
          }
          form.complete();
        });
        await form.future;
      }
      await _refreshAvailability();
    } catch (error) {
      _retryableFailure = true;
      debugPrint('Mobile ads initialization failed: $error');
      notifyListeners();
    }
  }

  Future<void> _refreshAvailability() async {
    _privacyOptionsRequired =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    final canRequest = await ConsentInformation.instance.canRequestAds();
    if (canRequest && !_sdkInitialized) {
      await MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(
          tagForChildDirectedTreatment: TagForChildDirectedTreatment.yes,
          maxAdContentRating: MaxAdContentRating.g,
        ),
      );
      await MobileAds.instance.initialize();
      _sdkInitialized = true;
    }
    _ready = canRequest && _sdkInitialized;
    notifyListeners();
  }

  Future<void> showPrivacyOptions() async {
    if (!_privacyOptionsRequired || _showingPrivacyOptions) return;
    _showingPrivacyOptions = true;
    _ready = false;
    notifyListeners();
    try {
      await ConsentForm.showPrivacyOptionsForm((error) {
        if (error != null) debugPrint('Ad privacy options failed: $error');
      });
      await _refreshAvailability();
    } catch (error) {
      debugPrint('Ad privacy options failed: $error');
      _retryableFailure = true;
    } finally {
      _showingPrivacyOptions = false;
    }
  }
}
