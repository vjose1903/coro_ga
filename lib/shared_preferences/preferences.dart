import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PrefsType { bool, string, int, double, undefined }

class Preferences {
  static late SharedPreferences _prefs;

  static bool _isFirstTimeOpen = true;
  static bool _isTutorialDone = false;

  static bool _isDarkMode = false;
  static bool _isSystemMode = false;

  static Future init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  static bool get isDarkMode {
    return _prefs.getBool('isDarkMode') ?? _isDarkMode;
  }

  static set isDarkMode(bool value) {
    _isDarkMode = value;
    _prefs.setBool('isDarkMode', value);
  }
  // ==============================================================
  // ==============================================================

  static bool get isFirstTimeOpen {
    return _prefs.getBool('isFirstTimeOpen') ?? _isFirstTimeOpen;
  }

  static set isFirstTimeOpen(bool value) {
    _isFirstTimeOpen = value;
    _prefs.setBool('isFirstTimeOpen', value);
  }

  // ==============================================================
  // ==============================================================

  static bool get isTutorialDone {
    return _prefs.getBool('isTutorialDone') ?? _isTutorialDone;
  }

  static set isTutorialDone(bool value) {
    _isTutorialDone = value;
    _prefs.setBool('isTutorialDone', value);
  }

  // ==============================================================
  // ==============================================================

  static bool get isSystemMode {
    return _prefs.getBool('isSystemMode') ?? _isSystemMode;
  }

  static set isSystemMode(bool value) {
    _isSystemMode = value;
    _prefs.setBool('isSystemMode', value);
  }

  // ==============================================================
  // ==============================================================

  // Idioma: 'system' = usar idioma del dispositivo, 'es' = español, 'en' = inglés
  static String get languageCode {
    return _prefs.getString('languageCode') ?? 'system';
  }

  static set languageCode(String value) {
    _prefs.setString('languageCode', value);
  }

  // Zero keeps finished games indefinitely.
  static int get historyRetentionDays => _prefs.getInt('historyRetentionDays') ?? 0;

  static Future<bool> setHistoryRetentionDays(int days) =>
      _prefs.setInt('historyRetentionDays', days);

  // ==============================================================
  // ==============================================================

  // 🔧 FLAG DE PRUEBAS: Cambiar a true para simular versión premium (solo funciona en debug)
  static const bool _kTestPremium = false;

  static bool get isPremium {
    return (kDebugMode && _kTestPremium) ||
        (_prefs.getBool('isPremium') ?? false);
  }

  static set isPremium(bool value) {
    _prefs.setBool('isPremium', value);
  }

  // ==============================================================
  // Cached ad unit ids (Remote Config fallback)
  // ==============================================================

  static String get cachedAndroidAdIds {
    return _prefs.getString('cachedAndroidAdIds') ?? '';
  }

  static set cachedAndroidAdIds(String value) {
    _prefs.setString('cachedAndroidAdIds', value);
  }

  static String get cachedIosAdIds {
    return _prefs.getString('cachedIosAdIds') ?? '';
  }

  static set cachedIosAdIds(String value) {
    _prefs.setString('cachedIosAdIds', value);
  }

  // ==============================================================
  // Modos de visualizacion por partida
  // ==============================================================

  static Map<String, dynamic> _getPartidaViewModes() {
    final rawValue = _prefs.getString('partidaViewModes');
    if (rawValue == null || rawValue.isEmpty) return <String, dynamic>{};

    try {
      final decoded = json.decode(rawValue);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry('$key', value));
      }
    } catch (_) {}

    return <String, dynamic>{};
  }

  static String getPartidaViewMode(int partidaId) {
    final viewModes = _getPartidaViewModes();
    return viewModes['$partidaId']?.toString() ?? 'current';
  }

  static void setPartidaViewMode(int partidaId, String mode) {
    final viewModes = _getPartidaViewModes();
    viewModes['$partidaId'] = mode;
    _prefs.setString('partidaViewModes', json.encode(viewModes));
  }
}
