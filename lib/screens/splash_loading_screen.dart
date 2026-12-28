import 'dart:async';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../firebase_options.dart';
import '../l10n/app_localizations.dart';
import '../providers/premium_provider.dart';
import '../services/internet_connection_service.dart';
import '../services/mobile_ads_service.dart';
import '../services/purchase_service.dart';
import '../shared_preferences/preferences.dart';
import '../themes/app_themes.dart';
import '../widgets/widgets.dart';

class SplashLoadingScreen extends StatefulWidget {
  const SplashLoadingScreen({super.key});

  @override
  State<SplashLoadingScreen> createState() => _SplashLoadingScreenState();
}

class _SplashLoadingScreenState extends State<SplashLoadingScreen> {
  double _progress = 0;
  bool _hasError = false;
  bool _isOffline = false;
  bool _checkingConnection = false;
  bool _initializing = false;
  bool _initialized = false;
  bool _navigating = false;
  Timer? _connectionTimer;

  @override
  void initState() {
    super.initState();
    _connectionTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      unawaited(_checkConnection());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkConnection());
    });
  }

  @override
  void dispose() {
    _connectionTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkConnection() async {
    if (!mounted || _checkingConnection || _navigating) return;
    _checkingConnection = true;
    final connected = await InternetConnectionService.hasConnection();
    _checkingConnection = false;
    if (!mounted) return;
    if (_isOffline != !connected) {
      setState(() => _isOffline = !connected);
    }
    if (!connected || _hasError || _initializing) return;
    if (_initialized) {
      _navigating = true;
      _connectionTimer?.cancel();
      unawaited(Navigator.of(context).pushReplacementNamed('home'));
    } else {
      unawaited(_startInitialization());
    }
  }

  void _retryInitialization() {
    setState(() => _hasError = false);
    unawaited(_checkConnection());
  }

  Future<void> _startInitialization() async {
    if (!mounted || _initializing) return;
    _initializing = true;
    setState(() {
      _progress = 0;
      _hasError = false;
    });

    final steps = _buildSteps();
    final totalWeight = steps.fold<double>(0, (sum, step) => sum + step.weight);
    double completedWeight = 0;

    for (final step in steps) {
      if (!mounted) return;
      try {
        await step.action();
      } catch (e) {
        if (!mounted) return;
        debugPrint('Init step failed: ${step.label} -> $e');
        if (step.isRequired) {
          _initializing = false;
          setState(() {
            _hasError = true;
          });
          return;
        }
      }
      completedWeight += step.weight;
      if (!mounted) return;
      setState(() => _progress = (completedWeight / totalWeight).clamp(0, 1));
    }

    if (!mounted) return;
    _initializing = false;
    _initialized = true;
    // Confirm connectivity again before leaving the loading screen.
    await _checkConnection();
  }

  List<_InitStep> _buildSteps() {
    final premiumProvider = context.read<PremiumProvider>();
    final steps = <_InitStep>[
      _InitStep(
        label: 'Inicializando Firebase',
        weight: 1,
        action: _initializeFirebase,
      ),
      _InitStep(
        label: 'Cargando compras',
        weight: 1,
        action: () => PurchaseService.instance.initialize(
          onPurchaseComplete: (success) {
            if (success) premiumProvider.setPremium(true);
          },
        ),
        isRequired: false,
      ),
    ];

    if (!Preferences.isPremium) {
      steps.add(_InitStep(
        label: 'Configurando anuncios',
        weight: 1,
        action: _initializeMobileAds,
        isRequired: false,
      ));
    }

    return steps;
  }

  Future<void> _initializeFirebase() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
  }

  Future<void> _initializeMobileAds() async {
    unawaited(MobileAdsService.instance.initialize());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final textColor = theme.colorScheme.onSurface.withValues(alpha: 0.85);
    final backgroundColor = Preferences.isDarkMode ? AppThemes.themeColor_1 : Colors.white;
    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ResponsiveLayoutBuilder(
                useMediaQuery: true,
                builder: (context, constraints, info) {
                  final useLandscapeLayout = info.useLandscapeLayout;

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      useLandscapeLayout
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(24),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.25),
                                        blurRadius: 20,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(24),
                                    child: Image.asset(
                                      'assets/icon/icon.png',
                                      width: 120,
                                      height: 120,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      TextScale(
                                        'Coro Games',
                                        style: theme.textTheme.headlineSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.2,
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      LinearProgressIndicator(
                                        value: _isOffline ? 0 : _hasError ? null : _progress,
                                        color: AppThemes.colorPrimero,
                                        backgroundColor: AppThemes.themeColor_3,
                                      ),
                                      const SizedBox(height: 12),
                                      TextScale(
                                        _hasError ? l10n.loadingDataError : l10n.loadingData,
                                        textAlign: TextAlign.left,
                                        style: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                                      ),
                                      if (_isOffline) ...[
                                        const SizedBox(height: 12),
                                        _InternetRequiredLabel(message: l10n.internetRequired),
                                        const SizedBox(height: 8),
                                        _InternetRestoredHint(message: l10n.internetRestoredHint),
                                      ],
                                      if (_hasError) ...[
                                        const SizedBox(height: 16),
                                        ElevatedButton(
                                          onPressed: _retryInitialization,
                                          child: TextScale(l10n.loading),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const SizedBox(height: 12),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(24),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.25),
                                        blurRadius: 20,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(24),
                                    child: Image.asset(
                                      'assets/icon/icon.png',
                                      width: 120,
                                      height: 120,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                TextScale(
                                  'Coro Games',
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                LinearProgressIndicator(
                                  value: _isOffline ? 0 : _hasError ? null : _progress,
                                  color: AppThemes.colorPrimero,
                                  backgroundColor: AppThemes.themeColor_3,
                                ),
                                const SizedBox(height: 12),
                                TextScale(
                                  _hasError ? l10n.loadingDataError : l10n.loadingData,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                                ),
                                if (_isOffline) ...[
                                  const SizedBox(height: 12),
                                  _InternetRequiredLabel(message: l10n.internetRequired),
                                  const SizedBox(height: 8),
                                  _InternetRestoredHint(message: l10n.internetRestoredHint),
                                ],
                                if (_hasError) ...[
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    onPressed: _retryInitialization,
                                    child: TextScale(l10n.loading),
                                  ),
                                ],
                              ],
                            ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InternetRestoredHint extends StatelessWidget {
  const _InternetRestoredHint({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      message,
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
        fontSize: 12,
      ),
    );
  }
}

class _InternetRequiredLabel extends StatelessWidget {
  const _InternetRequiredLabel({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFC107),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const ExcludeSemantics(
              child: Icon(Icons.wifi_off, color: Color(0xFF211800)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF211800), fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InitStep {
  _InitStep({
    required this.label,
    required this.weight,
    required this.action,
    this.isRequired = true,
  });

  final String label;
  final double weight;
  final Future<void> Function() action;
  final bool isRequired;
}
