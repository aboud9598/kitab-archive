import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Manages private app lock (salted SHA-256 PIN + biometrics) and screen privacy (`FLAG_SECURE`).
class AppLockService {
  AppLockService({
    FlutterSecureStorage? secureStorage,
    LocalAuthentication? localAuth,
  })  : _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _localAuth = localAuth ?? LocalAuthentication();

  static const String _keyPinHash = 'app_lock_pin_hash';
  static const String _keyPinSalt = 'app_lock_pin_salt';
  static const MethodChannel _privacyChannel =
      MethodChannel('iq.archive.kitab_archive/privacy');

  /// Temporarily suppresses auto-lock when launching the camera, gallery, or share sheet.
  static bool suppressNextResumeLock = false;

  final FlutterSecureStorage _secureStorage;
  final LocalAuthentication _localAuth;

  Future<bool> hasPin() async {
    try {
      final hash = await _secureStorage.read(key: _keyPinHash);
      return hash != null && hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.length < 4 || trimmed.length > 6) {
      throw ArgumentError('رمز القفل يجب أن يتكون من 4 إلى 6 أرقام.');
    }
    final salt = _generateSalt();
    final hash = hashPin(trimmed, salt);
    await _secureStorage.write(key: _keyPinSalt, value: salt);
    await _secureStorage.write(key: _keyPinHash, value: hash);
  }

  Future<bool> verifyPin(String pin) async {
    try {
      final salt = await _secureStorage.read(key: _keyPinSalt);
      final expectedHash = await _secureStorage.read(key: _keyPinHash);
      if (salt == null || expectedHash == null) return false;
      final candidate = hashPin(pin.trim(), salt);
      return _constantTimeEquals(candidate, expectedHash);
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPin() async {
    await _secureStorage.delete(key: _keyPinHash);
    await _secureStorage.delete(key: _keyPinSalt);
  }

  Future<bool> canUseBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      return supported && canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateWithBiometrics() async {
    try {
      final available = await canUseBiometrics();
      if (!available) return false;
      return await _localAuth.authenticate(
        localizedReason: 'تحقق من هويتك لفتح أرشيف الكتب الخاص',
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  /// Toggles Android `FLAG_SECURE` to block screenshots and hide previews in recent apps.
  Future<void> setScreenPrivacy(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _privacyChannel.invokeMethod<bool>(
        'setSecureFlag',
        {'enabled': enabled},
      );
    } catch (_) {
      // Safe no-op if platform channel is unavailable (e.g., widget tests).
    }
  }

  /// Computes a salted SHA-256 hex digest for [pin].
  static String hashPin(String pin, String salt) {
    final bytes = utf8.encode('$salt::$pin');
    return sha256.convert(bytes).toString();
  }

  static String _generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
