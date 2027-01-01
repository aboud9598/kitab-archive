import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';

/// Persists app preferences and stores the Gemini API key securely.
class SettingsService {
  SettingsService({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const String _keyApiKey = 'gemini_api_key';
  static const String _keyModel = 'gemini_model';
  static const String _keyTemplate = 'filename_template';
  static const String _keyNormalizeDigits = 'normalize_arabic_digits';
  static const String _keyUseYearMonth = 'use_year_month_subfolders';
  static const String _keyDefaultFolder = 'default_folder';
  static const String _keyColorMode = 'scan_color_mode';
  static const String _keyMaxPages = 'max_pages_per_scan';
  static const String _keyAppLockEnabled = 'app_lock_enabled';
  static const String _keyUseBiometrics = 'use_biometrics';
  static const String _keyPreventScreenshots = 'prevent_screenshots';

  final FlutterSecureStorage _secureStorage;

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    String apiKey = '';
    try {
      apiKey = (await _secureStorage.read(key: _keyApiKey)) ?? '';
    } catch (_) {
      apiKey = '';
    }

    final savedModel = prefs.getString(_keyModel)?.trim();
    return AppSettings(
      geminiApiKey: apiKey.trim(),
      geminiModel: (savedModel != null && savedModel.isNotEmpty)
          ? savedModel
          : AppSettings.defaultModel,
      filenameTemplate:
          FilenameTemplate.fromStorageKey(prefs.getString(_keyTemplate)),
      normalizeArabicDigits: prefs.getBool(_keyNormalizeDigits) ?? true,
      useYearMonthSubfolders: prefs.getBool(_keyUseYearMonth) ?? true,
      defaultFolder:
          prefs.getString(_keyDefaultFolder)?.trim().isNotEmpty == true
              ? prefs.getString(_keyDefaultFolder)!.trim()
              : 'كتب واردة',
      scanColorMode:
          ScanColorMode.fromStorageKey(prefs.getString(_keyColorMode)),
      maxPagesPerScan: (prefs.getInt(_keyMaxPages) ?? 20).clamp(1, 100),
      appLockEnabled: prefs.getBool(_keyAppLockEnabled) ?? false,
      useBiometrics: prefs.getBool(_keyUseBiometrics) ?? true,
      preventScreenshots: prefs.getBool(_keyPreventScreenshots) ?? true,
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.write(
      key: _keyApiKey,
      value: settings.geminiApiKey.trim(),
    );
    await prefs.setString(
      _keyModel,
      settings.geminiModel.trim().isEmpty
          ? AppSettings.defaultModel
          : settings.geminiModel.trim(),
    );
    await prefs.setString(_keyTemplate, settings.filenameTemplate.storageKey);
    await prefs.setBool(_keyNormalizeDigits, settings.normalizeArabicDigits);
    await prefs.setBool(_keyUseYearMonth, settings.useYearMonthSubfolders);
    await prefs.setString(_keyDefaultFolder, settings.defaultFolder);
    await prefs.setString(_keyColorMode, settings.scanColorMode.storageKey);
    await prefs.setInt(_keyMaxPages, settings.maxPagesPerScan.clamp(1, 100));
    await prefs.setBool(_keyAppLockEnabled, settings.appLockEnabled);
    await prefs.setBool(_keyUseBiometrics, settings.useBiometrics);
    await prefs.setBool(_keyPreventScreenshots, settings.preventScreenshots);
  }
}
