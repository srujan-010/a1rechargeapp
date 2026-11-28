import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/biometric_service.dart';
import '../../../core/services/secure_storage_service.dart';
import '../repository/wallet_mpin_repository.dart';

final walletMpinProvider = StateNotifierProvider<WalletMpinNotifier, WalletMpinState>((ref) {
  return WalletMpinNotifier(
    ref.read(walletMpinRepositoryProvider),
    ref.read(secureStorageProvider),
    BiometricService(),
  );
});

class WalletMpinState {
  final bool isLoading;
  final bool isBiometricProcessing;
  final String? error;
  final String? successMessage;
  final String? resetToken;

  // Status
  final bool? walletMpinConfigured;
  final int walletMpinLength;
  final bool biometricPaymentEnabled;
  final bool? isLocked;
  final DateTime? lockUntil;
  final int? failedAttempts;

  WalletMpinState({
    this.isLoading = false,
    this.isBiometricProcessing = false,
    this.error,
    this.successMessage,
    this.resetToken,
    this.walletMpinConfigured,
    this.walletMpinLength = 6,
    this.biometricPaymentEnabled = false,
    this.isLocked,
    this.lockUntil,
    this.failedAttempts,
  });

  WalletMpinState copyWith({
    bool? isLoading,
    bool? isBiometricProcessing,
    String? error,
    String? successMessage,
    String? resetToken,
    bool? walletMpinConfigured,
    int? walletMpinLength,
    bool? biometricPaymentEnabled,
    bool? isLocked,
    DateTime? lockUntil,
    int? failedAttempts,
  }) {
    return WalletMpinState(
      isLoading: isLoading ?? this.isLoading,
      isBiometricProcessing: isBiometricProcessing ?? this.isBiometricProcessing,
      error: error, // always allow clearing error
      successMessage: successMessage, // always allow clearing success
      resetToken: resetToken ?? this.resetToken,
      walletMpinConfigured: walletMpinConfigured ?? this.walletMpinConfigured,
      walletMpinLength: walletMpinLength ?? this.walletMpinLength,
      biometricPaymentEnabled: biometricPaymentEnabled ?? this.biometricPaymentEnabled,
      isLocked: isLocked ?? this.isLocked,
      lockUntil: lockUntil ?? this.lockUntil,
      failedAttempts: failedAttempts ?? this.failedAttempts,
    );
  }
}

class WalletMpinNotifier extends StateNotifier<WalletMpinState> {
  final WalletMpinRepository _repository;
  final SecureStorageService _secureStorage;
  final BiometricService _biometricService;

  WalletMpinNotifier(
    this._repository,
    this._secureStorage,
    this._biometricService,
  ) : super(WalletMpinState()) {
    fetchStatus();
  }

  Future<void> fetchStatus() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final status = await _repository.getStatus();
      final lengthRaw = status['walletMpinLength'];
      final parsedLength = (lengthRaw is int && (lengthRaw == 4 || lengthRaw == 6))
          ? lengthRaw
          : 6;
      state = state.copyWith(
        isLoading: false,
        walletMpinConfigured: status['walletMpinConfigured'] as bool?,
        walletMpinLength: parsedLength,
        biometricPaymentEnabled: status['biometricPaymentEnabled'] as bool? ?? false,
        isLocked: status['isLocked'] as bool?,
        lockUntil: status['lockUntil'] != null ? DateTime.tryParse(status['lockUntil']) : null,
        failedAttempts: status['failedAttempts'] as int?,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<bool> createMpin(String mpin, {int? mpinLength}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final effectiveLength = mpinLength ?? mpin.length;
      await _repository.createMpin(mpin, mpinLength: effectiveLength);
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN created successfully',
        walletMpinConfigured: true,
        walletMpinLength: effectiveLength,
      );
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  Future<bool> verifyMpin(String mpin) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _repository.verifyMpin(mpin);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      // Re-fetch status to update lock status if failed
      fetchStatus();
      return false;
    }
  }

  Future<bool> changeMpin(
    String currentMpin,
    String newMpin, {
    int? newMpinLength,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final effectiveLength = newMpinLength ?? newMpin.length;
      await _repository.changeMpin(
        currentMpin,
        newMpin,
        newMpinLength: effectiveLength,
      );
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN changed successfully',
        walletMpinLength: effectiveLength,
      );
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  Future<bool> sendForgotOtp() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _repository.sendForgotOtp();
      state = state.copyWith(isLoading: false, successMessage: 'OTP sent');
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  Future<bool> verifyForgotOtp({String? otp, String? accessToken}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final token = await _repository.verifyForgotOtp(otp: otp, accessToken: accessToken);
      state = state.copyWith(isLoading: false, resetToken: token);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  Future<bool> resetMpin(String newMpin, {int? newMpinLength}) async {
    if (state.resetToken == null) {
      state = state.copyWith(error: 'Reset token not found');
      return false;
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      final effectiveLength = newMpinLength ?? newMpin.length;
      await _repository.resetMpin(
        state.resetToken!,
        newMpin,
        newMpinLength: effectiveLength,
      );
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN reset successfully',
        resetToken: null, // clear token
        walletMpinConfigured: true,
        walletMpinLength: effectiveLength,
      );
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  String _generateRandomToken(int byteLength) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  Future<BiometricCapability> checkBiometricCapability() {
    return _biometricService.checkCapability();
  }

  Future<bool> enableBiometricPayment(String mpin) async {
    state = state.copyWith(isBiometricProcessing: true, error: null);
    try {
      final capability = await _biometricService.checkCapability();
      if (capability != BiometricCapability.available) {
        final msg = capability == BiometricCapability.notEnrolled
            ? 'No fingerprint or face enrolled on this device. Please enroll in device settings.'
            : 'Biometric authentication is not available on this device.';
        state = state.copyWith(isBiometricProcessing: false, error: msg);
        return false;
      }

      final authResult = await _biometricService.authenticate(
        reason: 'Verify your fingerprint or face to enable biometric wallet payments',
      );
      if (authResult != BiometricAuthResult.success) {
        state = state.copyWith(
          isBiometricProcessing: false,
          error: authResult == BiometricAuthResult.cancelled
              ? 'Biometric verification cancelled'
              : 'Biometric verification failed',
        );
        return false;
      }

      final deviceId = 'dev_${_generateRandomToken(16)}';
      final biometricSecret = _generateRandomToken(32);

      await _repository.enableBiometricPayment(
        mpin: mpin,
        deviceId: deviceId,
        biometricSecret: biometricSecret,
      );
      await _secureStorage.saveBiometricPaymentCredentials(
        deviceId: deviceId,
        biometricSecret: biometricSecret,
      );

      state = state.copyWith(
        isBiometricProcessing: false,
        biometricPaymentEnabled: true,
        successMessage: 'Biometric payment authentication enabled',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isBiometricProcessing: false, error: e.toString());
      return false;
    }
  }

  Future<bool> disableBiometricPayment() async {
    state = state.copyWith(isBiometricProcessing: true, error: null);
    try {
      await _repository.disableBiometricPayment();
      await _secureStorage.clearBiometricPaymentCredentials();
      state = state.copyWith(
        isBiometricProcessing: false,
        biometricPaymentEnabled: false,
        successMessage: 'Biometric payment authentication disabled',
      );
      return true;
    } catch (e) {
      state = state.copyWith(isBiometricProcessing: false, error: e.toString());
      return false;
    }
  }

  /// Prompts native biometric authentication and exchanges device-bound secret
  /// for a single-use short-lived paymentAuthToken from backend.
  /// Returns null if user cancels or biometric is unavailable (MPIN fallback).
  Future<String?> authorizeWithBiometric({
    String reason = 'Authenticate to authorize wallet payment',
  }) async {
    if (!state.biometricPaymentEnabled) return null;

    state = state.copyWith(isBiometricProcessing: true, error: null);
    try {
      final creds = await _secureStorage.getBiometricPaymentCredentials();
      if (creds == null) {
        state = state.copyWith(
          isBiometricProcessing: false,
          error: 'Biometric payment is enabled on another device. Use Wallet MPIN or re-enable on this device.',
        );
        return null;
      }

      final capability = await _biometricService.checkCapability();
      if (capability != BiometricCapability.available) {
        state = state.copyWith(isBiometricProcessing: false);
        return null;
      }

      final authResult = await _biometricService.authenticate(reason: reason);
      if (authResult != BiometricAuthResult.success) {
        state = state.copyWith(isBiometricProcessing: false);
        return null;
      }

      final token = await _repository.authorizeBiometricPayment(
        deviceId: creds.deviceId,
        biometricSecret: creds.biometricSecret,
      );
      state = state.copyWith(isBiometricProcessing: false);
      return token;
    } catch (e) {
      state = state.copyWith(isBiometricProcessing: false, error: e.toString());
      return null;
    }
  }

  void clearError() {
    state = state.copyWith(error: null, successMessage: null);
  }
}
