import 'dart:async';
import 'dart:math';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:provider/provider.dart';

import '../helpers/helpers.dart';
import '../providers/premium_provider.dart';
import '../services/mobile_ads_service.dart';

class GoogleBannerAd extends StatefulWidget {
  const GoogleBannerAd({
    required this.location,
    this.usePadding = true,
    super.key,
  });

  final AdLocation location;
  final bool usePadding;

  @override
  State<GoogleBannerAd> createState() => _GoogleBannerAdState();
}

class _GoogleBannerAdState extends State<GoogleBannerAd>
    with WidgetsBindingObserver {
  final _ads = MobileAdsService.instance;
  bool _initializationRequested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_ads.ready) {
      unawaited(_ads.retryIfNeeded());
    }
  }

  @override
  Widget build(BuildContext context) {
    final premium = context.watch<PremiumProvider>();
    if (premium.isLoading || premium.isPremium) {
      _initializationRequested = false;
      return const SizedBox.shrink();
    }
    if (!_initializationRequested) {
      _initializationRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !context.read<PremiumProvider>().isPremium) {
          unawaited(_ads.initialize());
        }
      });
    }
    return ListenableBuilder(
      listenable: _ads,
      builder: (context, _) {
        if (!_ads.ready) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.usePadding ? 16 : 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (!constraints.hasBoundedWidth || constraints.maxWidth < 200) {
                return const SizedBox.shrink();
              }
              final width = constraints.maxWidth.floor();
              final orientation = MediaQuery.orientationOf(context);
              return _BannerSlot(
                key: ValueKey((widget.location, width, orientation)),
                location: widget.location,
                width: width,
                orientation: orientation,
              );
            },
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class _BannerSlot extends StatefulWidget {
  const _BannerSlot({
    required this.location,
    required this.width,
    required this.orientation,
    super.key,
  });

  final AdLocation location;
  final int width;
  final Orientation orientation;

  @override
  State<_BannerSlot> createState() => _BannerSlotState();
}

class _BannerSlotState extends State<_BannerSlot> with WidgetsBindingObserver {
  BannerAd? _ad;
  AdSize? _size;
  Timer? _retry;
  int _failures = 0;
  bool _loading = false;
  bool _loaded = false;
  bool _foreground = true;
  final _random = Random();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _retry?.cancel();
      _retry = null;
    } else if (state == AppLifecycleState.resumed) {
      final wasBackground = !_foreground;
      _foreground = true;
      if (wasBackground && !_loaded && !_loading) unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (!mounted ||
        !_foreground ||
        _loading ||
        _ad != null ||
        !MobileAdsService.instance.ready)
      return;
    _loading = true;
    try {
      // Use the standard adaptive height to keep banners compact.
      // ignore: deprecated_member_use
      final size = await AdSize.getAnchoredAdaptiveBannerAdSize(
        widget.orientation,
        widget.width,
      );
      if (!mounted) return;
      if (!_foreground || !MobileAdsService.instance.ready) {
        _loading = false;
        return;
      }
      if (size == null) {
        _loading = false;
        _scheduleRetry();
        return;
      }
      _size = size;
      final unitId = AdHelper.getBannerAdUnitId(widget.location);
      final ad = BannerAd(
        adUnitId: unitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted || !identical(_ad, ad)) return;
            setState(() {
              _loading = false;
              _loaded = true;
              _failures = 0;
            });
          },
          onAdFailedToLoad: (ad, error) {
            if (!mounted || !identical(_ad, ad)) return;
            _ad = null;
            unawaited(ad.dispose());
            setState(() {
              _loading = false;
              _loaded = false;
            });
            final detail =
                'Banner ${widget.location.name}: '
                'width=${widget.width} domain=${error.domain} '
                'code=${error.code} message=${error.message} '
                'responseId=${error.responseInfo?.responseId}';
            debugPrint(detail);
            unawaited(FirebaseCrashlytics.instance.log(detail));
            _scheduleRetry();
          },
          onAdImpression: (_) {
            debugPrint('Banner impression: ${widget.location.name}');
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (error) {
      if (!mounted) return;
      debugPrint('Banner request failed: $error');
      final ad = _ad;
      _ad = null;
      if (ad != null) unawaited(ad.dispose());
      setState(() {
        _loading = false;
        _loaded = false;
      });
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    if (!mounted || !_foreground || _retry != null) return;
    // Back off on no fill and network failures; cap the delay at five minutes.
    final seconds = min(300, 30 * (1 << min(_failures, 4)));
    _failures++;
    final delay = Duration(
      seconds: seconds,
      milliseconds: _random.nextInt(1000),
    );
    _retry = Timer(delay, () {
      _retry = null;
      if (mounted) unawaited(_load());
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _ad == null || _size == null) {
      return const SizedBox.shrink();
    }
    return Center(
      child: SizedBox(
        width: _size!.width.toDouble(),
        height: _size!.height.toDouble(),
        child: AdWidget(ad: _ad!),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    final ad = _ad;
    _ad = null;
    if (ad != null) unawaited(ad.dispose());
    super.dispose();
  }
}
