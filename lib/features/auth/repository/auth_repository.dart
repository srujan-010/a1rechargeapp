import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/secure_storage_service.dart';
import '../../../core/services/local_cache_service.dart';
import '../../../core/utils/logger.dart';
import '../../../core/models/app_exception.dart';

class AuthResponse {
  final bool isNewUser;
  final String? phone;
  final String? tempSessionToken;
  final SessionUser? user;

  AuthResponse({
    required this.isNewUser,
    this.phone,
    this.tempSessionToken,
    this.user,
  });
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    apiClient: ref.watch(apiClientProvider),
    secureStorage: ref.watch(secureStorageProvider),
  );
});

class AuthRepository {
  final ApiClient apiClient;
  final SecureStorageService secureStorage;

  AuthRepository({
    required this.apiClient,
    required this.secureStorage,
  });

  /// Normalizes Indian mobile numbers to exactly 10 digits without double +91.
  static String normalizeIndianMobile(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (!RegExp(r'^\d{10}$').hasMatch(digits)) {
      throw const ValidationException(
        message: 'Invalid mobile number. Please enter a valid 10-digit number.',
        code: 'INVALID_MOBILE',
      );
    }
    return digits;
  }

  /// 1. Send OTP via Fast2SMS WhatsApp API
  Future<void> sendOtp(String phoneNumber) async {
    final cleanPhone = normalizeIndianMobile(phoneNumber);
    final response = await apiClient.post<Map<String, dynamic>>(
      '/auth/send-otp',
      data: {'mobile': cleanPhone},
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (!response.success) {
      throw ServerException(
        message: response.message.isNotEmpty
            ? response.message
            : 'Unable to send OTP. Please try again.',
      );
    }
  }

  /// 2. Verify OTP sent via Fast2SMS WhatsApp API
  Future<AuthResponse> verifyOtpAndLogin({
    required String phone,
    required String smsCode,
  }) async {
    final cleanPhone = normalizeIndianMobile(phone);
    final response = await apiClient.post<Map<String, dynamic>>(
      '/auth/verify-otp',
      data: {
        'mobile': cleanPhone,
        'otp': smsCode,
      },
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final data = response.data!;
      final bool isNewUser = data['isNewUser'] == true;

      if (isNewUser) {
        return AuthResponse(
          isNewUser: true,
          phone: data['mobile'] ?? cleanPhone,
          tempSessionToken: data['tempSessionToken'],
        );
      } else {
        final String? accessToken = data['accessToken'] ?? data['token'];
        final String? refreshToken = data['refreshToken'] as String?;
        if (accessToken != null) {
          await secureStorage.saveTokens(
            accessToken: accessToken,
            refreshToken: (refreshToken != null && refreshToken.isNotEmpty)
                ? refreshToken
                : accessToken,
            expiry: DateTime.now().add(const Duration(days: 30)),
          );

          SessionUser? user;
          if (data['user'] != null && data['user'] is Map) {
            try {
              user = SessionUser.fromJson(data['user'] as Map<String, dynamic>);
            } catch (_) {}
          }

          return AuthResponse(isNewUser: false, user: user);
        } else {
          throw const UnknownException(message: 'Backend did not return an access token');
        }
      }
    } else {
      throw ServerException(message: response.message ?? 'Invalid OTP code');
    }
  }

  /// 3. Resend OTP via Fast2SMS WhatsApp API
  Future<void> resendOtp(String phone) async {
    final cleanPhone = normalizeIndianMobile(phone);
    final response = await apiClient.post<Map<String, dynamic>>(
      '/auth/resend-otp',
      data: {'mobile': cleanPhone},
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (!response.success) {
      throw ServerException(message: response.message ?? 'Failed to resend OTP.');
    }
  }

  /// 4. Register Retailer after OTP verification using tempSessionToken
  Future<void> registerRetailer({
    required String tempSessionToken,
    required String name,
    String? accountType,
    String? shopName,
    bool? hasPhysicalShop,
    String? businessType,
    String? address,
    String? email,
    String? state,
    String? district,
    String? pincode,
    String? referralCode,
    bool termsAccepted = true,
  }) async {
    final payload = {
      'accountType': accountType ?? 'RETAILER',
      'name': name,
      'termsAccepted': termsAccepted,
      if (shopName != null && shopName.isNotEmpty) 'shopName': shopName,
      if (hasPhysicalShop != null) 'hasPhysicalShop': hasPhysicalShop,
      if (businessType != null && businessType.isNotEmpty) 'businessType': businessType,
      if (address != null && address.isNotEmpty) 'address': address,
      if (email != null && email.isNotEmpty) 'email': email,
      if (state != null && state.isNotEmpty) 'state': state,
      if (district != null && district.isNotEmpty) 'district': district,
      if (pincode != null && pincode.isNotEmpty) 'pincode': pincode,
      if (referralCode != null && referralCode.isNotEmpty) 'referralCode': referralCode,
    };

    final response = await apiClient.post<Map<String, dynamic>>(
      '/auth/register',
      data: payload,
      headers: {'Authorization': 'Bearer $tempSessionToken'},
      fromJson: (json) => json as Map<String, dynamic>,
    );

    if (response.success && response.data != null) {
      final responseData = response.data!;
      final String? accessToken = responseData['token'] ?? responseData['accessToken'];
      final String? refreshToken = responseData['refreshToken'] as String?;
      if (accessToken != null) {
        await secureStorage.saveTokens(
          accessToken: accessToken,
          refreshToken: (refreshToken != null && refreshToken.isNotEmpty)
              ? refreshToken
              : accessToken,
          expiry: DateTime.now().add(const Duration(days: 30)),
        );
      } else {
        throw const UnknownException(message: 'Backend did not return an access token after registration');
      }
    } else {
      throw ServerException(message: response.message ?? 'Registration failed.');
    }
  }

  Future<void> logout() async {
    final tokenBefore = await secureStorage.getAccessToken();
    final refreshTokenBefore = await secureStorage.getRefreshToken();
    AppLogger.info('====================================================', tag: 'Auth');
    AppLogger.info('Logout Repository: Initiating full session destruction', tag: 'Auth');
    AppLogger.info('Tokens Before Deletion: AccessToken=$tokenBefore, RefreshToken=$refreshTokenBefore', tag: 'Auth');

    await secureStorage.clearSession();
    await LocalCacheService.instance.clearAll();

    final tokenAfter = await secureStorage.getAccessToken();
    final refreshTokenAfter = await secureStorage.getRefreshToken();
    AppLogger.info('Tokens After Deletion: AccessToken=$tokenAfter, RefreshToken=$refreshTokenAfter', tag: 'Auth');
    AppLogger.info('Logout Repository: Session and local cache completely destroyed.', tag: 'Auth');
    AppLogger.info('====================================================', tag: 'Auth');
  }
}
