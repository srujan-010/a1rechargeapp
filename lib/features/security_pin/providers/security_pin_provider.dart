import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/api_client.dart';
import '../../../core/utils/logger.dart';

class SecurityPinState {
  final bool? securityPinConfigured;
  final bool? securityPinEnabled;
  final bool isAppUnlocked;
  final bool isLocked;
  final DateTime? lockUntil;
  final int failedAttempts;
  final bool isLoading;
  final String? errorMessage;
  final String? resetToken;

  const SecurityPinState({
    this.securityPinConfigured,
    this.securityPinEnabled,
    this.isAppUnlocked = false,
    this.isLocked = false,
    this.lockUntil,
    this.failedAttempts = 0,
    this.isLoading = false,
    this.errorMessage,
    this.resetToken,
  });

  bool get isProtectionActive =>
      (securityPinConfigured ?? false) && (securityPinEnabled ?? true);

  SecurityPinState copyWith({
    bool? securityPinConfigured,
    bool? securityPinEnabled,
    bool? isAppUnlocked,
    bool? isLocked,
    DateTime? lockUntil,
    int? failedAttempts,
    bool? isLoading,
    String? errorMessage,
    String? resetToken,
  }) {
    return SecurityPinState(
      securityPinConfigured: securityPinConfigured ?? this.securityPinConfigured,
      securityPinEnabled: securityPinEnabled ?? this.securityPinEnabled,
      isAppUnlocked: isAppUnlocked ?? this.isAppUnlocked,
      isLocked: isLocked ?? this.isLocked,
      lockUntil: lockUntil ?? this.lockUntil,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      resetToken: resetToken ?? this.resetToken,
    );
  }
}

class SecurityPinNotifier extends StateNotifier<SecurityPinState> {
  final ApiClient _apiClient;
  final Ref _ref;
  Completer<void>? _initCompleter;

  SecurityPinNotifier(this._apiClient, this._ref) : super(const SecurityPinState()) {
    ensureInitialized();
  }

  /// Fast startup initialization: reads local secure storage immediately so the router
  /// never flashes the dashboard before checking PIN status, then syncs with server.
  Future<void> ensureInitialized() async {
    if (_initCompleter != null) return _initCompleter!.future;
    _initCompleter = Completer<void>();

    try {
      final storage = _ref.read(secureStorageProvider);
      final results = await Future.wait([
        storage.hasSecurityPin(),
        storage.isSecurityPinEnabled(),
      ]);
      final localHasPin = results[0];
      final localEnabled = results[1];

      if (localHasPin || localEnabled) {
        state = state.copyWith(
          securityPinConfigured: localHasPin || localEnabled,
          securityPinEnabled: localEnabled,
        );
        // Complete immediately using local cache so startup is instant, then refresh from server
        if (!_initCompleter!.isCompleted) _initCompleter!.complete();
        unawaited(fetchStatus());
      } else {
        // Wait briefly for server status (e.g. fresh install / web session)
        await fetchStatus().timeout(const Duration(milliseconds: 1000), onTimeout: () {});
        if (!_initCompleter!.isCompleted) _initCompleter!.complete();
      }
    } catch (_) {
      if (_initCompleter != null && !_initCompleter!.isCompleted) {
        _initCompleter!.complete();
      }
    }
    return _initCompleter!.future;
  }

  String _hashPin(String pin) {
    return sha256.convert(utf8.encode(pin)).toString();
  }

  void lockApp() {
    state = state.copyWith(isAppUnlocked: false);
    AppLogger.info('[SECURITY_PIN] Application locked', tag: 'SECURITY_PIN');
  }

  void unlockApp() {
    state = state.copyWith(isAppUnlocked: true, failedAttempts: 0);
    AppLogger.info('[SECURITY_PIN] Application unlocked', tag: 'SECURITY_PIN');
  }

  Future<void> fetchStatus() async {
    final storage = _ref.read(secureStorageProvider);
    final bool localHasPin = await storage.hasSecurityPin();
    final bool localEnabled = await storage.isSecurityPinEnabled();

    try {
      final response = await _apiClient.get(ApiEndpoints.securityPinStatus);
      if (response.success && response.data != null) {
        final Map<String, dynamic> data = response.data is Map<String, dynamic>
            ? (response.data['data'] is Map<String, dynamic> ? response.data['data'] : response.data)
            : {};
        final bool isConfigured = (data['securityPinConfigured'] as bool? ?? false) || localHasPin;
        final bool isEnabled = isConfigured && (data['securityPinEnabled'] as bool? ?? true);
        final bool isLocked = data['isLocked'] as bool? ?? false;
        final int failedAttempts = data['failedAttempts'] as int? ?? 0;
        DateTime? lockUntil;
        if (data['lockUntil'] != null) {
          lockUntil = DateTime.tryParse(data['lockUntil'].toString());
        }

        await storage.setSecurityPinEnabled(enabled: isEnabled);

        state = state.copyWith(
          securityPinConfigured: isConfigured,
          securityPinEnabled: isEnabled,
          isLocked: isLocked,
          lockUntil: lockUntil,
          failedAttempts: failedAttempts,
        );
        AppLogger.info('[SECURITY_PIN] configured=$isConfigured, enabled=$isEnabled', tag: 'SECURITY_PIN');
      } else {
        state = state.copyWith(
          securityPinConfigured: localHasPin || localEnabled,
          securityPinEnabled: localEnabled,
        );
      }
    } catch (_) {
      final user = _ref.read(sessionProvider).valueOrNull;
      final bool isConfigured = user?.hasSecurityPin == true || localHasPin;
      final bool isEnabled = isConfigured && (user?.securityPinEnabled ?? localEnabled);
      if (isConfigured) {
        state = state.copyWith(
          securityPinConfigured: true,
          securityPinEnabled: isEnabled,
          errorMessage: 'Unable to sync Security PIN status. Using local security state.',
        );
      } else {
        // Do not assume Security PIN is disabled when API fails and local state is unknown
        state = state.copyWith(
          errorMessage: 'Unable to verify Security PIN status. Please check your connection.',
        );
      }
    }
  }

  /// Toggles Security PIN protection ON or OFF.
  /// Disabling protection requires verifying the existing 6-digit Security PIN
  /// and preserves the saved PIN hash so re-enabling does not require creating a new PIN.
  Future<bool> toggleSecurityPin({required bool enabled, String? pin}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinToggle,
        data: {
          'enabled': enabled,
          if (pin != null) 'securityPin': pin,
        },
      );

      if (response.success) {
        final storage = _ref.read(secureStorageProvider);
        await storage.setSecurityPinEnabled(enabled: enabled);
        if (pin != null) {
          await storage.saveSecurityPinHash(_hashPin(pin));
        }

        state = state.copyWith(
          isLoading: false,
          securityPinConfigured: true,
          securityPinEnabled: enabled,
          isAppUnlocked: true,
        );
        return true;
      }

      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty
            ? response.message
            : 'Failed to update Security PIN setting',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceAll('Exception: ', ''),
      );
      return false;
    }
  }

  Future<bool> createSecurityPin(String pin) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinCreate,
        data: {'securityPin': pin},
      );
      if (response.success) {
        final storage = _ref.read(secureStorageProvider);
        await storage.saveSecurityPinHash(_hashPin(pin));
        await storage.setSecurityPinEnabled(enabled: true);

        state = state.copyWith(isLoading: false, securityPinConfigured: true, securityPinEnabled: true);
        unlockApp();
        await fetchStatus();
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty ? response.message : 'Failed to create Security PIN',
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> verifySecurityPin(String pin) async {
    AppLogger.info('[SECURITY_PIN] Verification started', tag: 'SECURITY_PIN');
    state = state.copyWith(isLoading: true, errorMessage: null);
    final pinHash = _hashPin(pin);
    final storage = _ref.read(secureStorageProvider);

    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinVerify,
        data: {'securityPin': pin},
      );

      if (response.success) {
        await storage.saveSecurityPinHash(pinHash);
        await storage.setSecurityPinEnabled(enabled: true);
        state = state.copyWith(isLoading: false, failedAttempts: 0);
        AppLogger.info('[SECURITY_PIN] Verification successful', tag: 'SECURITY_PIN');
        unlockApp();
        return true;
      }

      final newAttempts = state.failedAttempts + 1;
      state = state.copyWith(
        isLoading: false,
        failedAttempts: newAttempts,
        errorMessage: response.message.isNotEmpty ? response.message : 'Incorrect Security PIN',
      );
      AppLogger.info('[SECURITY_PIN] Verification failed', tag: 'SECURITY_PIN');
      return false;
    } catch (e) {
      // Offline fallback verification via secure SHA-256 hash
      final savedHash = await storage.getSecurityPinHash();
      if (savedHash != null && savedHash == pinHash) {
        state = state.copyWith(isLoading: false, failedAttempts: 0);
        AppLogger.info('[SECURITY_PIN] Verification successful (offline)', tag: 'SECURITY_PIN');
        unlockApp();
        return true;
      }

      final newAttempts = state.failedAttempts + 1;
      state = state.copyWith(
        isLoading: false,
        failedAttempts: newAttempts,
        errorMessage: 'Incorrect Security PIN',
      );
      AppLogger.info('[SECURITY_PIN] Verification failed', tag: 'SECURITY_PIN');
      return false;
    }
  }

  Future<bool> changeSecurityPin(String currentPin, String newPin) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinChange,
        data: {
          'currentSecurityPin': currentPin,
          'newSecurityPin': newPin,
        },
      );
      if (response.success) {
        final storage = _ref.read(secureStorageProvider);
        await storage.saveSecurityPinHash(_hashPin(newPin));
        await storage.setSecurityPinEnabled(enabled: true);
        state = state.copyWith(isLoading: false);
        await fetchStatus();
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty ? response.message : 'Failed to change Security PIN',
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> sendForgotOtp() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(ApiEndpoints.securityPinForgotSendOtp);
      if (response.success) {
        state = state.copyWith(isLoading: false);
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty ? response.message : 'Failed to send OTP',
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> verifyForgotOtp(String otp) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinForgotVerifyOtp,
        data: {'otp': otp},
      );
      if (response.success && response.data != null) {
        final Map<String, dynamic> dataMap = response.data is Map<String, dynamic>
            ? (response.data['data'] is Map<String, dynamic> ? response.data['data'] : response.data)
            : {};
        final token = dataMap['resetToken'] as String?;
        state = state.copyWith(isLoading: false, resetToken: token);
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty ? response.message : 'Invalid OTP',
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  Future<bool> resetSecurityPin(String newPin) async {
    if (state.resetToken == null) {
      state = state.copyWith(errorMessage: 'Reset token missing. Verify OTP again.');
      return false;
    }
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _apiClient.post(
        ApiEndpoints.securityPinReset,
        data: {
          'resetToken': state.resetToken,
          'newSecurityPin': newPin,
        },
      );
      if (response.success) {
        final storage = _ref.read(secureStorageProvider);
        await storage.saveSecurityPinHash(_hashPin(newPin));
        await storage.setSecurityPinEnabled(enabled: true);

        state = state.copyWith(isLoading: false, securityPinConfigured: true, resetToken: null);
        unlockApp();
        await fetchStatus();
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: response.message.isNotEmpty ? response.message : 'Failed to reset Security PIN',
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }
}

final securityPinProvider = StateNotifierProvider<SecurityPinNotifier, SecurityPinState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return SecurityPinNotifier(apiClient, ref);
});
