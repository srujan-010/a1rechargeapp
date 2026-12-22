// lib/core/config/app_config.dart
// Environment configuration loaded from --dart-define values at build time.
// Usage:
//   flutter run --dart-define=ENV=dev --dart-define=USE_MOCK_API=true
//   flutter run --dart-define=ENV=prod --dart-define=BASE_URL=https://api.a1recharge.com
//
// SECURITY: Never commit real API keys or base URLs with embedded credentials.
// Use --dart-define or CI secrets injection — never hardcode in source.

import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:io';
import '../utils/logger.dart';

enum Environment { dev, staging, prod }

abstract final class AppConfig {
  // ─── Dart-define injection (compile-time constants) ───────────────
  static const String _env =
      String.fromEnvironment('ENV', defaultValue: '');

  static const String _baseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: '', 
  );

  static const String _lanIp = String.fromEnvironment(
    'LAN_IP',
    defaultValue: '',
  );

  static late String _initializedBaseUrl;

  static const bool _useLocalBackend = bool.fromEnvironment(
    'USE_LOCAL_BACKEND',
    defaultValue: false,
  );

  static const bool _useMockApi = bool.fromEnvironment(
    'USE_MOCK_API',
    defaultValue: false, // Switch to real API
  );

  // ─── Public accessors ─────────────────────────────────────────────
  static Environment get environment {
    switch (_env) {
      case 'prod':
        return Environment.prod;
      case 'staging':
        return Environment.staging;
      case 'dev':
        return Environment.dev;
      default:
        return kReleaseMode ? Environment.prod : Environment.dev;
    }
  }

  static bool get isProduction => environment == Environment.prod;
  static bool get isDevelopment => environment == Environment.dev;
  static bool get useMockApi => _useMockApi;

  static Future<void> init() async {
    if (_baseUrl.isNotEmpty) {
      _initializedBaseUrl = _baseUrl;
      AppLogger.info('API Base URL configured as (from BASE_URL): $_initializedBaseUrl', tag: 'Config');
      return;
    }

    if (isDevelopment) {
      if (kIsWeb) {
        _initializedBaseUrl = _useLocalBackend
            ? 'http://localhost:5000/api'
            : 'https://a1rechargeapp.onrender.com/api';
      } else if (Platform.isAndroid) {
        // Detect emulator vs physical device
        bool isEmulator = false;
        try {
          final deviceInfo = DeviceInfoPlugin();
          final androidInfo = await deviceInfo.androidInfo;
          isEmulator = !androidInfo.isPhysicalDevice;
        } catch (_) {
          isEmulator = false;
        }

        if (isEmulator) {
          // Android Emulator: 10.0.2.2 routes to host machine
          _initializedBaseUrl = 'http://10.0.2.2:5000/api';
        } else if (_lanIp.isNotEmpty) {
          // Physical device with explicit --dart-define=LAN_IP=...
          _initializedBaseUrl = 'http://$_lanIp:5000/api';
        } else {
          // Physical device without explicit LAN_IP: use HTTPS production API
          // so shared debug/profile APKs never fail on unreachable LAN IPs or Android cleartext blocks
          _initializedBaseUrl = 'https://a1rechargeapp.onrender.com/api';
        }
      } else {
        _initializedBaseUrl = 'http://localhost:5000/api';
      }
    } else {
      _initializedBaseUrl = 'https://a1rechargeapp.onrender.com/api';
    }
    
    print('\nAPI Base URL:\n$_initializedBaseUrl\n');
    AppLogger.info('API Base URL configured as: $_initializedBaseUrl', tag: 'Config');
  }

  static String get baseUrl => _initializedBaseUrl;

  // ─── App constants ────────────────────────────────────────────────
  static const String appName = 'A1 Recharge';
  static const String packageId = 'com.a1recharge.app';
  static const String supportPhone = '+91 9975600499';
  static const String supportWhatsApp = '919975600499';
  static const String supportEmail = 'vasavitechsolutions06@gmail.com';

  // ─── Timeout durations ────────────────────────────────────────────
  // Increased to 90 seconds to generously accommodate Render's free tier cold starts
  static const Duration connectTimeout = Duration(seconds: 90);
  static const Duration receiveTimeout = Duration(seconds: 90);
  static const Duration sendTimeout = Duration(seconds: 90);

  // ─── Session / Security ───────────────────────────────────────────
  /// Inactivity auto-logout duration
  static const Duration inactivityTimeout = Duration(minutes: 15);
  static const int maxPinAttempts = 5;
  static const int otpLength = 6;
  static const int pinLength = 6;
  static const int otpResendSeconds = 60;

  // ─── Pagination ───────────────────────────────────────────────────
  static const int defaultPageSize = 20;
  static const int transactionPageSize = 20;
  static const int planPageSize = 30;

  // ─── Mock API latency (simulates slow 3G) ─────────────────────────
  static const Duration mockLatencyMin = Duration(milliseconds: 800);
  static const Duration mockLatencyMax = Duration(milliseconds: 2000);

  // SSL Pinning — Extension point: enable before production release
  // See: lib/core/services/api_client.dart → _configureSslPinning()
  // TODO: Replace with real certificate SHA-256 fingerprints before go-live
  static const bool enableSslPinning = false;
  static const List<String> sslPinFingerprints = [];
}
