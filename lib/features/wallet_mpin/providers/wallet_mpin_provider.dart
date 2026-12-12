import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/biometric_service.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/local_cache_service.dart';
import '../../../core/services/secure_storage_service.dart';
import '../repository/wallet_mpin_repository.dart';

final walletMpinProvider = StateNotifierProvider<WalletMpinNotifier, WalletMpinState>((ref) {
  return WalletMpinNotifier(
    ref,
    ref.read(walletMpinRepositoryProvider),
    ref.read(secureStorageProvider),
    BiometricService(),
  );
});

class WalletMpinState {
  final bool isLoading;
  final bool isConfigLoading;
  final bool isBiometricProcessing;
  final String? error;
  final String? successMessage;
  final String? resetToken;

  // Status
  final bool? walletMpinConfigured;
  final int? confirmedMpinLength;
  final DateTime? configUpdatedAt;
  final bool biometricPaymentEnabled;
  final bool? isLocked;
  final DateTime? lockUntil;
  final int? failedAttempts;

  /// Safe display getter; MPIN input widgets MUST check [isConfigConfirmed] first
  /// so an unconfirmed state never renders a default 6-digit box.
  int get walletMpinLength => confirmedMpinLength ?? 6;
  bool get isConfigConfirmed => confirmedMpinLength != null && walletMpinConfigured != null;

  WalletMpinState({
    this.isLoading = false,
    this.isConfigLoading = false,
    this.isBiometricProcessing = false,
    this.error,
    this.successMessage,
    this.resetToken,
    this.walletMpinConfigured,
    this.confirmedMpinLength,
    this.configUpdatedAt,
    this.biometricPaymentEnabled = false,
    this.isLocked,
    this.lockUntil,
    this.failedAttempts,
  });

  WalletMpinState copyWith({
    bool? isLoading,
    bool? isConfigLoading,
    bool? isBiometricProcessing,
    String? error,
    String? successMessage,
    String? resetToken,
    bool? walletMpinConfigured,
    int? confirmedMpinLength,
    DateTime? configUpdatedAt,
    bool? biometricPaymentEnabled,
    bool? isLocked,
    DateTime? lockUntil,
    int? failedAttempts,
  }) {
    return WalletMpinState(
      isLoading: isLoading ?? this.isLoading,
      isConfigLoading: isConfigLoading ?? this.isConfigLoading,
      isBiometricProcessing: isBiometricProcessing ?? this.isBiometricProcessing,
      error: error, // always allow clearing error
      successMessage: successMessage, // always allow clearing success
      resetToken: resetToken ?? this.resetToken,
      walletMpinConfigured: walletMpinConfigured ?? this.walletMpinConfigured,
      confirmedMpinLength: confirmedMpinLength ?? this.confirmedMpinLength,
      configUpdatedAt: configUpdatedAt ?? this.configUpdatedAt,
      biometricPaymentEnabled: biometricPaymentEnabled ?? this.biometricPaymentEnabled,
      isLocked: isLocked ?? this.isLocked,
      lockUntil: lockUntil ?? this.lockUntil,
      failedAttempts: failedAttempts ?? this.failedAttempts,
    );
  }
}

class WalletMpinNotifier extends StateNotifier<WalletMpinState> {
  final Ref _ref;
  final WalletMpinRepository _repository;
  final SecureStorageService _secureStorage;
  final BiometricService _biometricService;

  StreamSubscription<NetworkStatus>? _connectivitySub;
  Future<void>? _inFlightFetch;
  int _fetchSeq = 0;

  WalletMpinNotifier(
    this._ref,
    this._repository,
    this._secureStorage,
    this._biometricService,
  ) : super(WalletMpinState()) {
    _init();
  }

  void _init() {
    final initialUser = _ref.read(sessionProvider).valueOrNull;
    _hydrateFromSessionOrCache(initialUser);

    _ref.listen<AsyncValue<SessionUser?>>(sessionProvider, (prev, next) {
      final prevUser = prev?.valueOrNull;
      final nextUser = next.valueOrNull;
      if (nextUser == null) {
        _fetchSeq++;
        state = WalletMpinState();
        return;
      }
      if (prevUser?.id != nextUser.id ||
          prevUser?.walletMpinLength != nextUser.walletMpinLength) {
        _hydrateFromSessionOrCache(nextUser);
        fetchStatus();
      }
    });

    _connectivitySub = _ref.read(connectivityServiceProvider).statusStream.listen((status) {
      if (status == NetworkStatus.online && _ref.read(sessionProvider).valueOrNull != null) {
        fetchStatus();
      }
    });

    if (initialUser != null) {
      fetchStatus();
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  String? _cacheKeyForUser(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    return 'wallet_mpin_config_$userId';
  }

  void _hydrateFromSessionOrCache(SessionUser? user) {
    if (user == null) return;

    // 1. Check per-user local cache if confirmed length isn't loaded yet
    final key = _cacheKeyForUser(user.id);
    if (key != null) {
      try {
        final raw = LocalCacheService.instance.get<Map<dynamic, dynamic>>(
          LocalCacheService.instance.profileBox,
          key,
        );
        if (raw != null) {
          final map = Map<String, dynamic>.from(raw);
          final cachedLen = map['walletMpinLength'];
          final parsedLen = (cachedLen is int && (cachedLen == 4 || cachedLen == 6))
              ? cachedLen
              : null;
          final cachedUpdated = map['updatedAt'] != null
              ? DateTime.tryParse(map['updatedAt'].toString())
              : null;
          if (parsedLen != null &&
              (state.configUpdatedAt == null ||
                  cachedUpdated == null ||
                  !cachedUpdated.isBefore(state.configUpdatedAt!))) {
            state = state.copyWith(
              walletMpinConfigured: map['walletMpinConfigured'] as bool?,
              confirmedMpinLength: parsedLen,
              biometricPaymentEnabled: map['biometricPaymentEnabled'] as bool? ?? false,
              configUpdatedAt: cachedUpdated,
            );
          }
        }
      } catch (_) {}
    }

    // 2. SessionUser from /user/profile or /auth/me or /auth/verify-otp takes priority over cache
    if (user.walletMpinLength == 4 || user.walletMpinLength == 6) {
      state = state.copyWith(
        walletMpinConfigured: user.hasWalletMpin,
        confirmedMpinLength: user.walletMpinLength,
        biometricPaymentEnabled: user.biometricPaymentEnabled,
      );
      _persistConfigCache(
        userId: user.id,
        configured: user.hasWalletMpin,
        length: user.walletMpinLength!,
        biometricEnabled: user.biometricPaymentEnabled,
      );
    }
  }

  void _persistConfigCache({
    required String userId,
    required bool configured,
    required int length,
    required bool biometricEnabled,
    DateTime? updatedAt,
  }) {
    final key = _cacheKeyForUser(userId);
    if (key == null) return;
    LocalCacheService.instance.put(
      LocalCacheService.instance.profileBox,
      key,
      {
        'userId': userId,
        'walletMpinConfigured': configured,
        'walletMpinLength': length,
        'biometricPaymentEnabled': biometricEnabled,
        'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
      },
    );
  }

  Future<void> fetchStatus() {
    if (_inFlightFetch != null) return _inFlightFetch!;

    final seq = ++_fetchSeq;
    final completer = Completer<void>();
    _inFlightFetch = completer.future;

    () async {
      state = state.copyWith(isConfigLoading: true, error: null);
      try {
        final status = await _repository.getStatus();
        if (seq != _fetchSeq) return;

        final lengthRaw = status['walletMpinLength'];
        final parsedLength = (lengthRaw is int && (lengthRaw == 4 || lengthRaw == 6))
            ? lengthRaw
            : 6;
        final configured = status['walletMpinConfigured'] as bool? ?? false;
        final bioEnabled = status['biometricPaymentEnabled'] as bool? ?? false;
        final updatedAt = status['walletMpinUpdatedAt'] != null
            ? DateTime.tryParse(status['walletMpinUpdatedAt'].toString())
            : DateTime.now();

        final user = _ref.read(sessionProvider).valueOrNull;
        if (user != null) {
          _persistConfigCache(
            userId: user.id,
            configured: configured,
            length: parsedLength,
            biometricEnabled: bioEnabled,
            updatedAt: updatedAt,
          );
        }

        state = state.copyWith(
          isConfigLoading: false,
          isLoading: false,
          walletMpinConfigured: configured,
          confirmedMpinLength: parsedLength,
          configUpdatedAt: updatedAt,
          biometricPaymentEnabled: bioEnabled,
          isLocked: status['isLocked'] as bool?,
          lockUntil: status['lockUntil'] != null ? DateTime.tryParse(status['lockUntil'].toString()) : null,
          failedAttempts: status['failedAttempts'] as int?,
        );
      } catch (e) {
        if (seq == _fetchSeq) {
          // Never overwrite a confirmed 4/6 length on transient failure
          state = state.copyWith(isConfigLoading: false, isLoading: false, error: e.toString());
        }
      } finally {
        _inFlightFetch = null;
        if (!completer.isCompleted) completer.complete();
      }
    }();

    return completer.future;
  }

  Future<bool> createMpin(String mpin, {int? mpinLength}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final effectiveLength = mpinLength ?? mpin.length;
      await _repository.createMpin(mpin, mpinLength: effectiveLength);
      final now = DateTime.now();
      final user = _ref.read(sessionProvider).valueOrNull;
      if (user != null) {
        _persistConfigCache(
          userId: user.id,
          configured: true,
          length: effectiveLength,
          biometricEnabled: state.biometricPaymentEnabled,
          updatedAt: now,
        );
      }
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN created successfully',
        walletMpinConfigured: true,
        confirmedMpinLength: effectiveLength,
        configUpdatedAt: now,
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
      final now = DateTime.now();
      final user = _ref.read(sessionProvider).valueOrNull;
      if (user != null) {
        _persistConfigCache(
          userId: user.id,
          configured: true,
          length: effectiveLength,
          biometricEnabled: state.biometricPaymentEnabled,
          updatedAt: now,
        );
      }
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN changed successfully',
        confirmedMpinLength: effectiveLength,
        configUpdatedAt: now,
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
      final now = DateTime.now();
      final user = _ref.read(sessionProvider).valueOrNull;
      if (user != null) {
        _persistConfigCache(
          userId: user.id,
          configured: true,
          length: effectiveLength,
          biometricEnabled: state.biometricPaymentEnabled,
          updatedAt: now,
        );
      }
      state = state.copyWith(
        isLoading: false,
        successMessage: 'MPIN reset successfully',
        resetToken: null, // clear token
        walletMpinConfigured: true,
        confirmedMpinLength: effectiveLength,
        configUpdatedAt: now,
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
