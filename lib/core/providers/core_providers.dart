import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'maintenance_provider.dart';
import '../models/api_response.dart';
import '../services/api_client.dart';
import '../services/secure_storage_service.dart';
import '../services/local_cache_service.dart';
import '../services/connectivity_service.dart';
import '../services/wallet_sync_manager.dart';
import '../utils/logger.dart';

/// 0. Connectivity Service Provider
final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  return ConnectivityService();
});

/// 1. Secure Storage Provider
final secureStorageProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

/// Incremented whenever a 401 cannot be recovered via silent token refresh.
final sessionExpiredCounterProvider = StateProvider<int>((ref) => 0);

/// 2. API Client Provider
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    secureStorage: ref.watch(secureStorageProvider),
    onSessionExpired: () {
      ref.read(sessionExpiredCounterProvider.notifier).state++;
      ref.invalidate(hasValidJwtProvider);
      ref.invalidate(sessionProvider);
    },
    onMaintenanceDetected: (data) {
      ref.read(maintenanceProvider.notifier).applyRealtimeConfig(data);
    },
  );
});

/// 2b. Central Real-time Wallet Synchronization Manager Provider
final walletSyncManagerProvider = Provider<WalletSyncManager>((ref) {
  final manager = WalletSyncManager(ref: ref);
  ref.onDispose(() => manager.dispose());
  return manager;
});

/// 3. Fast Local JWT Validation Provider (Non-network)
final hasValidJwtProvider = FutureProvider<bool>((ref) async {
  final storage = ref.watch(secureStorageProvider);
  final isTokenValid = await storage.isTokenValid();
  if (isTokenValid) return true;
  final hasRefresh = await storage.hasRefreshToken();
  return hasRefresh;
});

/// Non-Blocking Stale-While-Revalidate User Session Provider
class SessionNotifier extends AsyncNotifier<SessionUser?> {
  @override
  FutureOr<SessionUser?> build() {
    final cache = LocalCacheService.instance;
    final cachedMap = cache.get<Map<dynamic, dynamic>>(cache.profileBox, 'cached_user');
    SessionUser? cachedUser;

    if (cachedMap != null) {
      try {
        cachedUser = SessionUser.fromJson(Map<String, dynamic>.from(cachedMap));
      } catch (e) {
        AppLogger.warning('Failed to parse cached user profile', tag: 'Cache');
      }
    }

    _refreshInBackground();

    return cachedUser;
  }

  Future<void> _refreshInBackground() async {
    final secureStorage = ref.read(secureStorageProvider);
    final token = await secureStorage.getAccessToken();
    final hasRefresh = await secureStorage.hasRefreshToken();
    if ((token == null || token.isEmpty) && !hasRefresh) {
      AppLogger.warning('Profile API Skipped: No JWT or refresh token found in secure storage; clearing stale cached user', tag: 'Profile');
      await LocalCacheService.instance.delete(
        LocalCacheService.instance.profileBox,
        'cached_user',
      );
      state = const AsyncData(null);
      return;
    }

    AppLogger.info('====================================================', tag: 'Profile');
    AppLogger.info('Profile API Started: Endpoint=/user/profile', tag: 'Profile');
    if (token != null && token.isNotEmpty) {
      AppLogger.info('JWT Used: ${token.substring(0, token.length > 15 ? 15 : token.length)}...', tag: 'Profile');
    } else {
      AppLogger.info('JWT Used: [Refreshing via refresh token]', tag: 'Profile');
    }

    try {
      final apiClient = ref.read(apiClientProvider);
      ApiResponse<Map<String, dynamic>> response;
      try {
        response = await apiClient.get<Map<String, dynamic>>(
          '/user/profile',
          fromJson: (json) => json as Map<String, dynamic>,
        ).timeout(const Duration(seconds: 10));
      } catch (err) {
        AppLogger.warning('GET /user/profile failed or timed out: $err. Trying /auth/me...', tag: 'Profile');
        response = await apiClient.get<Map<String, dynamic>>(
          '/auth/me',
          fromJson: (json) => json as Map<String, dynamic>,
        ).timeout(const Duration(seconds: 10));
      }

      AppLogger.info('Profile Response Success: ${response.success}', tag: 'Profile');

      if (response.success && response.data != null) {
        final user = SessionUser.fromJson(response.data!);
        AppLogger.info('Profile Model Parsed: Name="${user.name}", Shop="${user.shopName}", RetailerId="${user.retailerId}", Phone="${user.phone}"', tag: 'Profile');

        await LocalCacheService.instance.put(
          LocalCacheService.instance.profileBox,
          'cached_user',
          user.toJson(),
        );

        state = AsyncData(user);
        AppLogger.info('Profile Provider Updated Successfully', tag: 'Profile');
      } else {
        AppLogger.warning('Profile API returned error: ${response.message}', tag: 'Profile');
      }
      AppLogger.info('====================================================', tag: 'Profile');
    } catch (e, stack) {
      AppLogger.error('Profile fetch error', tag: 'Profile', error: e, stackTrace: stack);
      AppLogger.info('====================================================', tag: 'Profile');
    }
  }

  Future<void> refreshProfile() async {
    state = const AsyncLoading();
    await _refreshInBackground();
  }

  Future<void> saveUser(SessionUser user) async {
    await LocalCacheService.instance.put(
      LocalCacheService.instance.profileBox,
      'cached_user',
      user.toJson(),
    );
    state = AsyncData(user);
  }
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, SessionUser?>(
  SessionNotifier.new,
);

class SessionUser {
  final String id;
  final String phone;
  final String name;
  final String? email;
  final String retailerId;
  final String accountType;
  final String kycStatus;
  final String? dob;
  final String? gender;
  final String? avatarUrl;
  final bool hasMpin;
  final bool hasSecurityPin;
  final bool securityPinEnabled;
  final bool hasWalletMpin;
  final int? walletMpinLength;
  final bool biometricPaymentEnabled;
  final bool isVerified;
  final bool isOnboarded;

  bool get isPersonal => accountType.toUpperCase() == 'PERSONAL';
  bool get isRetailer => !isPersonal;
  
  // Shop details
  final String? shopName;
  final String? shopAddress;
  final String? city;
  final String? state;
  final String? pincode;

  // Identity
  final String? aadhaarNumber;
  final String? panNumber;
  final String? gstNumber;

  // Timestamps
  final String? createdAt;

  SessionUser({
    required this.id,
    required this.phone,
    required this.name,
    this.email,
    required this.retailerId,
    this.accountType = 'RETAILER',
    required this.kycStatus,
    this.dob,
    this.gender,
    this.avatarUrl,
    required this.hasMpin,
    this.hasSecurityPin = false,
    this.securityPinEnabled = false,
    this.hasWalletMpin = false,
    this.walletMpinLength,
    this.biometricPaymentEnabled = false,
    required this.isVerified,
    required this.isOnboarded,
    this.shopName,
    this.shopAddress,
    this.city,
    this.state,
    this.pincode,
    this.aadhaarNumber,
    this.panNumber,
    this.gstNumber,
    this.createdAt,
  });

  factory SessionUser.fromJson(Map<String, dynamic> rawJson) {
    Map<String, dynamic> json = Map<String, dynamic>.from(rawJson);

    // Automatically unwrap nested 'data' or 'user' maps if present
    if (json.containsKey('data') && json['data'] is Map) {
      json = Map<String, dynamic>.from(json['data'] as Map);
    }
    if (json.containsKey('user') && json['user'] is Map) {
      json = Map<String, dynamic>.from(json['user'] as Map);
    }

    final String extractedId = (json['id'] ?? json['_id'] ?? json['userId'] ?? '').toString();
    final String extractedPhone = (json['phone'] ?? json['mobile'] ?? json['mobileNo'] ?? json['phoneNumber'] ?? '').toString();
    final String extractedName = (json['name'] ?? json['fullName'] ?? json['retailerName'] ?? json['username'] ?? '').toString();
    final String? extractedEmail = json['email']?.toString() ?? json['emailId']?.toString();
    final String extractedRetailerId = (json['retailerId'] ?? json['retailer_id'] ?? json['merchantId'] ?? json['merchant_id'] ?? '').toString();
    final String extractedAccountType = (json['accountType'] ?? json['account_type'] ?? 'RETAILER').toString().toUpperCase();
    final String extractedKycStatus = (json['kycStatus'] ?? json['kyc_status'] ?? (json['kyc'] is Map ? json['kyc']['status'] : null) ?? 'notStarted').toString();
    final String? extractedAvatar = json['avatarUrl']?.toString() ?? json['profilePhoto']?.toString() ?? json['photoUrl']?.toString() ?? json['avatar']?.toString();
    final String? extractedShopName = json['shopName']?.toString() ?? json['shop_name']?.toString() ?? json['businessName']?.toString();
    final String? extractedCreatedAt = json['createdAt']?.toString() ?? json['joinedDate']?.toString() ?? json['created_at']?.toString();

    final bool mpinFlag = json['hasWalletMpin'] == true || json['walletMpinConfigured'] == true || json['hasMpin'] == true || json['has_mpin'] == true;
    final bool secPinFlag = json['hasSecurityPin'] == true || json['securityPinConfigured'] == true;
    final bool secPinEnabledFlag = secPinFlag && (json['securityPinEnabled'] != false);
    final dynamic rawMpinLen = json['walletMpinLength'];
    final int? parsedMpinLen = (rawMpinLen is int && (rawMpinLen == 4 || rawMpinLen == 6))
        ? rawMpinLen
        : (rawMpinLen is num && (rawMpinLen.toInt() == 4 || rawMpinLen.toInt() == 6)
            ? rawMpinLen.toInt()
            : null);
    final bool bioPayFlag = json['biometricPaymentEnabled'] == true;

    final user = SessionUser(
      id: extractedId,
      phone: extractedPhone,
      name: extractedName,
      email: extractedEmail,
      retailerId: extractedRetailerId,
      accountType: extractedAccountType,
      kycStatus: extractedKycStatus,
      dob: json['dob']?.toString(),
      gender: json['gender']?.toString(),
      avatarUrl: extractedAvatar,
      hasMpin: mpinFlag,
      hasSecurityPin: secPinFlag,
      securityPinEnabled: secPinEnabledFlag,
      hasWalletMpin: mpinFlag,
      walletMpinLength: parsedMpinLen,
      biometricPaymentEnabled: bioPayFlag,
      isVerified: json['isVerified'] == true || json['is_verified'] == true,
      isOnboarded: json['isOnboarded'] == true || json['is_onboarded'] == true,
      shopName: extractedShopName,
      shopAddress: json['shopAddress']?.toString() ?? json['address']?.toString(),
      city: json['city']?.toString() ?? json['district']?.toString(),
      state: json['state']?.toString(),
      pincode: json['pincode']?.toString(),
      aadhaarNumber: json['aadhaarNumber']?.toString(),
      panNumber: json['panNumber']?.toString(),
      gstNumber: json['gstNumber']?.toString(),
      createdAt: extractedCreatedAt,
    );

    // Task 8 Debug Logs
    print('\n========== USER MODEL ==========');
    print('API Response Raw: $rawJson');
    print('Mapped User Model: id=${user.id}, name="${user.name}", phone="${user.phone}", retailerId="${user.retailerId}", accountType="${user.accountType}"');
    print('================================\n');

    return user;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'phone': phone,
    'name': name,
    'email': email,
    'retailerId': retailerId,
    'accountType': accountType,
    'kycStatus': kycStatus,
    'dob': dob,
    'gender': gender,
    'avatarUrl': avatarUrl,
    'hasMpin': hasMpin,
    'hasSecurityPin': hasSecurityPin,
    'securityPinEnabled': securityPinEnabled,
    'hasWalletMpin': hasWalletMpin,
    if (walletMpinLength != null) 'walletMpinLength': walletMpinLength,
    'biometricPaymentEnabled': biometricPaymentEnabled,
    'isVerified': isVerified,
    'isOnboarded': isOnboarded,
    'shopName': shopName,
    'shopAddress': shopAddress,
    'city': city,
    'state': state,
    'pincode': pincode,
    'aadhaarNumber': aadhaarNumber,
    'panNumber': panNumber,
    'gstNumber': gstNumber,
    'createdAt': createdAt,
  };
}

