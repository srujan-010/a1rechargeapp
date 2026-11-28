import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import '../utils/logger.dart';

abstract final class _Keys {
  static const String accessToken = 'access_token';
  static const String refreshToken = 'refresh_token';
  static const String tokenExpiry = 'token_expiry';
  static const String mpinHash = 'mpin_hash';
  static const String securityPinHash = 'security_pin_hash';
  static const String securityPinEnabled = 'security_pin_enabled';
  static const String walletMpinHash = 'wallet_mpin_hash';
  static const String biometricEnabled = 'biometric_enabled';
  static const String biometricPaymentEnabled = 'biometric_payment_enabled';
  static const String biometricPaymentDeviceId = 'biometric_payment_device_id';
  static const String biometricPaymentSecret = 'biometric_payment_secret';
  static const String retailerId = 'retailer_id';
  static const String fcmToken = 'fcm_token';
}

class SecureStorageService {
  SecureStorageService() : _storage = const FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true),
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      );

  final FlutterSecureStorage _storage;
  
  // Memory cache to prevent Web Crypto OperationError on rapid reads
  String? _cachedAccessToken;

  Box<String>? _webBox;

  Future<Box<String>> _getWebBox() async {
    if (_webBox != null) return _webBox!;
    _webBox = await Hive.openBox<String>('secure_storage_fallback');
    return _webBox!;
  }

  Future<void> _write(String key, String value) async {
    if (kIsWeb) {
      final box = await _getWebBox();
      await box.put(key, value);
    } else {
      await _storage.write(key: key, value: value);
    }
  }

  Future<String?> _read(String key) async {
    if (kIsWeb) {
      final box = await _getWebBox();
      return box.get(key);
    } else {
      return _storage.read(key: key);
    }
  }

  Future<void> _delete(String key) async {
    if (kIsWeb) {
      final box = await _getWebBox();
      await box.delete(key);
    } else {
      await _storage.delete(key: key);
    }
  }

  Future<void> _deleteAll() async {
    if (kIsWeb) {
      final box = await _getWebBox();
      await box.clear();
    } else {
      await _storage.deleteAll();
    }
  }

  // ─── Token Management ─────────────────────────────────────────────
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
    required DateTime expiry,
  }) async {
    _cachedAccessToken = accessToken;
    await Future.wait([
      _write(_Keys.accessToken, accessToken),
      _write(_Keys.refreshToken, refreshToken),
      _write(_Keys.tokenExpiry, expiry.toIso8601String()),
    ]);
    AppLogger.info('Tokens saved to secure storage');
  }

  Future<String?> getAccessToken() async {
    if (_cachedAccessToken != null) return _cachedAccessToken;
    _cachedAccessToken = await _read(_Keys.accessToken);
    return _cachedAccessToken;
  }

  Future<String?> getRefreshToken() async {
    return _read(_Keys.refreshToken);
  }

  Future<DateTime?> getTokenExpiry() async {
    final raw = await _read(_Keys.tokenExpiry);
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  Future<bool> isTokenValid() async {
    final token = await getAccessToken();
    final expiry = await getTokenExpiry();
    if (token == null || expiry == null) return false;
    return DateTime.now().isBefore(expiry);
  }

  Future<bool> hasRefreshToken() async {
    final token = await getRefreshToken();
    return token != null && token.isNotEmpty;
  }

  // ─── Security PIN Storage (App Access) ────────────────────────────
  Future<void> saveSecurityPinHash(String pinHash) async {
    await _write(_Keys.securityPinHash, pinHash);
    AppLogger.info('Security PIN hash saved to secure storage');
  }

  Future<String?> getSecurityPinHash() async {
    return _read(_Keys.securityPinHash);
  }

  Future<bool> hasSecurityPin() async {
    final hash = await getSecurityPinHash();
    return hash != null && hash.isNotEmpty;
  }

  Future<void> setSecurityPinEnabled({required bool enabled}) async {
    await _write(_Keys.securityPinEnabled, enabled.toString());
  }

  Future<bool> isSecurityPinEnabled() async {
    final raw = await _read(_Keys.securityPinEnabled);
    if (raw != null) return raw == 'true';
    return hasSecurityPin();
  }

  // ─── Wallet MPIN Storage (Payment Authorization) ─────────────────
  Future<void> saveWalletMpinHash(String mpinHash) async {
    await _write(_Keys.walletMpinHash, mpinHash);
    await _write(_Keys.mpinHash, mpinHash);
    AppLogger.info('Wallet MPIN hash saved to secure storage');
  }

  Future<String?> getWalletMpinHash() async {
    final wHash = await _read(_Keys.walletMpinHash);
    return wHash ?? _read(_Keys.mpinHash);
  }

  Future<bool> hasWalletMpin() async {
    final hash = await getWalletMpinHash();
    return hash != null && hash.isNotEmpty;
  }

  // Legacy MPIN methods
  Future<void> saveMpinHash(String mpinHash) async {
    await saveWalletMpinHash(mpinHash);
  }

  Future<String?> getMpinHash() async {
    return getWalletMpinHash();
  }

  Future<bool> hasMpin() async {
    return hasWalletMpin();
  }

  // ─── Biometric ────────────────────────────────────────────────────
  Future<void> setBiometricEnabled({required bool enabled}) async {
    await _write(
      _Keys.biometricEnabled,
      enabled.toString(),
    );
  }

  Future<bool> isBiometricEnabled() async {
    final raw = await _read(_Keys.biometricEnabled);
    return raw == 'true';
  }

  // ─── Biometric Wallet Payment Credentials (Separate from App Lock) ─
  Future<void> saveBiometricPaymentCredentials({
    required String deviceId,
    required String biometricSecret,
  }) async {
    await Future.wait([
      _write(_Keys.biometricPaymentEnabled, 'true'),
      _write(_Keys.biometricPaymentDeviceId, deviceId),
      _write(_Keys.biometricPaymentSecret, biometricSecret),
    ]);
  }

  Future<({String deviceId, String biometricSecret})?>
      getBiometricPaymentCredentials() async {
    final results = await Future.wait([
      _read(_Keys.biometricPaymentEnabled),
      _read(_Keys.biometricPaymentDeviceId),
      _read(_Keys.biometricPaymentSecret),
    ]);
    final enabled = results[0] == 'true';
    final deviceId = results[1];
    final secret = results[2];
    if (!enabled ||
        deviceId == null ||
        deviceId.isEmpty ||
        secret == null ||
        secret.isEmpty) {
      return null;
    }
    return (deviceId: deviceId, biometricSecret: secret);
  }

  Future<void> clearBiometricPaymentCredentials() async {
    await Future.wait([
      _write(_Keys.biometricPaymentEnabled, 'false'),
      _delete(_Keys.biometricPaymentDeviceId),
      _delete(_Keys.biometricPaymentSecret),
    ]);
  }

  // ─── Retailer ID (for quick access without full profile load) ─────
  Future<void> saveRetailerId(String id) async {
    await _write(_Keys.retailerId, id);
  }

  Future<String?> getRetailerId() async {
    return _read(_Keys.retailerId);
  }

  // ─── FCM Token ────────────────────────────────────────────────────
  Future<void> saveFcmToken(String token) async {
    await _write(_Keys.fcmToken, token);
  }

  Future<String?> getFcmToken() async {
    return _read(_Keys.fcmToken);
  }

  // ─── Full Clear (logout) ─────────────────────────────────────────
  Future<void> clearSession() async {
    final prevToken = _cachedAccessToken ?? await getAccessToken();
    AppLogger.info('SecureStorage: Clearing session. Token before deletion: $prevToken', tag: 'Auth');

    _cachedAccessToken = null;
    await Future.wait([
      _delete(_Keys.accessToken),
      _delete(_Keys.refreshToken),
      _delete(_Keys.tokenExpiry),
      _delete(_Keys.retailerId),
      _delete(_Keys.fcmToken),
      // MPIN hash and biometric preference are intentionally preserved across logout
      // so the user doesn't need to re-setup on next login
    ]);

    final afterToken = await getAccessToken();
    AppLogger.info('SecureStorage: Session cleared. Token after deletion: $afterToken', tag: 'Auth');
  }

  Future<void> clearAll() async {
    await _deleteAll();
    AppLogger.info('All secure storage data cleared');
  }
}
