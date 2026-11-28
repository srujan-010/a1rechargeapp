import 'package:flutter/foundation.dart';
import '../../../core/models/app_exception.dart';
import '../../../core/services/api_client.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/result.dart';
import '../domain/models/operator.dart';
import '../domain/models/recharge_result.dart';
import '../domain/recharge_repository.dart';
import '../domain/models/recent_contact.dart';
import '../../../core/services/local_cache_service.dart';
import '../domain/models/circle.dart';

class RechargeRepositoryImpl implements RechargeRepository {
  RechargeRepositoryImpl({required this.apiClient});

  final ApiClient apiClient;

  @override
  Future<Result<List<Operator>, AppException>> getOperators({required String serviceType}) async {
    try {
      debugPrint('==========================');
      debugPrint('STEP 1 - API REQUEST');
      debugPrint('==========================');
      debugPrint('Calling GET /api/master/operators');
      debugPrint('Request URL: /master/operators?service=$serviceType');
      
      int? statusCode;
      final response = await apiClient.get<List<dynamic>>(
        '/master/operators?service=$serviceType',
        fromJson: (json) {
          debugPrint('Raw JSON Response: $json');
          return json as List<dynamic>;
        },
      );
      
      debugPrint('Status Code: ${response.success ? "200 (Success)" : "Error"}');

      debugPrint('==========================');
      debugPrint('STEP 2 - PARSE');
      debugPrint('==========================');
      if (response.success && response.data != null) {
        final List<dynamic> data = (response.data as List?) ?? [];
        debugPrint('Raw JSON count: ${data.length}');
        
        final List<Operator> operators = [];
        for (var item in data) {
          if (item is Map) {
            final Map<String, dynamic> jsonMap = Map<String, dynamic>.from(item);
            final op = Operator.fromJson(jsonMap);
            operators.add(op);
            debugPrint('${op.name}\ncode=${op.shortCode}\nserviceType=${jsonMap['serviceType']}\ntype=${op.type}\n');
          }
        }
        
        debugPrint('Parsed operators count: ${operators.length}');
        
        debugPrint('==========================');
        debugPrint('STEP 3 - FILTER');
        debugPrint('==========================');
        debugPrint('Before filtering:\noperators.length = ${operators.length}');
        // We do not have any internal repository filtering here.
        debugPrint('After filtering:\nprepaid.length = ${operators.where((o) => o.type == OperatorType.prepaid).length}\npostpaid.length = ${operators.where((o) => o.type == OperatorType.postpaid).length}');
        
        return Success(operators);
      }
      return Failure(ServerException(message: response.message));
    } on AppException catch (e) {
      return Failure(e);
    } catch (e) {
      return Failure(UnknownException.from(e));
    }
  }

  @override
  Future<Result<List<Circle>, AppException>> getCircles() async {
    try {
      final response = await apiClient.get<List<dynamic>>(
        '/master/circles',
        fromJson: (json) => json as List<dynamic>,
      );
      if (response.success && response.data != null) {
        final List<dynamic> data = (response.data as List?) ?? [];
        final circles = data.whereType<Map<String, dynamic>>().map((json) => Circle.fromJson(json)).toList();
        return Success(circles);
      }
      return Failure(ServerException(message: response.message));
    } on AppException catch (e) {
      return Failure(e);
    } catch (e) {
      return Failure(UnknownException.from(e));
    }
  }



  @override
  Future<Result<RechargeReceipt, AppException>> processRecharge({
    required String phoneNumber,
    required String operatorId,
    required String operatorName,
    required String circleId,
    required String serviceType,
    required int amountPaise,
    String? mpin,
    String? biometricAuthToken,
    String? paymentMode,
    String? planId,
    String? planName,
    String? planType,
    String? selectedCategory,
    String? providerOperatorCode,
  }) async {
    try {
      AppLogger.info('[RECHARGE] Calling POST /services/recharge/initiate for $phoneNumber (Amount: ${amountPaise / 100})', tag: 'RechargeRepo');
      final response = await apiClient.post<RechargeReceipt>(
        '/services/recharge/initiate',
        data: {
          'mobileNumber': phoneNumber,
          'operatorId': operatorId,
          'operatorName': operatorName,
          'circleId': circleId,
          'serviceType': serviceType,
          'amountPaise': amountPaise,
          if (mpin != null) 'mpin': mpin,
          if (biometricAuthToken != null) 'biometricAuthToken': biometricAuthToken,
          if (paymentMode != null) 'paymentMode': paymentMode,
          if (planId != null) 'planId': planId,
          if (planName != null) 'planName': planName,
          if (planType != null) 'planType': planType,
          if (selectedCategory != null) 'selectedCategory': selectedCategory,
          if (providerOperatorCode != null) 'providerOperatorCode': providerOperatorCode,
        },
        fromJson: (json) {
          final dataMap = json is Map ? Map<String, dynamic>.from(json) : <String, dynamic>{};
          final receipt = RechargeReceipt.fromJson(dataMap);
          AppLogger.info('[RECHARGE] Deserialized RechargeReceipt: OrderID=${receipt.transactionId}, Status=${receipt.status.name}, OperatorRef=${receipt.operatorRef}', tag: 'RechargeRepo');
          return receipt;
        },
      );
      final receiptData = response.data;
      if (receiptData == null) {
        return Failure(ServerException(message: response.message));
      }
      final isProcessing = receiptData.status == RechargeStatus.processing || receiptData.status == RechargeStatus.pending;
      if (!response.success && !isProcessing) {
        return Failure(ServerException(message: response.message));
      }
      return Success(receiptData);
    } on AppException catch (e) {
      return Failure(e);
    } catch (e, st) {
      AppLogger.error('processRecharge failed', tag: 'RechargeRepo', error: e, stackTrace: st);
      return Failure(UnknownException.from(e));
    }
  }

  @override
  Future<List<RecentContact>> getRecentContacts() async {
    try {
      // 1. Check local cache first
      final box = LocalCacheService.instance.recentContactsBox;
      final List<dynamic>? rawList = box.get('history');
      
      List<RecentContact> localContacts = [];
      if (rawList != null) {
        localContacts = rawList
            .map((e) => RecentContact.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }

      // 2. Fetch from backend to sync
      try {
        final response = await apiClient.get('/user/recent-contacts');
        if (response.data != null && response.data is List) {
          final backendContacts = (response.data as List)
              .map((e) => RecentContact.fromJson(e as Map<String, dynamic>))
              .toList();
              
          // If backend has data, prefer backend data for now
          // (In a real app, you might merge based on timestamps)
          if (backendContacts.isNotEmpty) {
            await box.put('history', backendContacts.map((e) => e.toJson()).toList());
            return backendContacts;
          }
        }
      } catch (e) {
        // Silently fail backend sync and return local
        AppLogger.warning('Failed to sync recent contacts from backend', tag: 'RechargeRepo', error: e);
      }

      return localContacts;
    } catch (e) {
      AppLogger.error('Failed to get recent contacts', tag: 'RechargeRepo', error: e);
      return [];
    }
  }

  @override
  Future<void> saveRecentContact(RecentContact contact) async {
    try {
      final box = LocalCacheService.instance.recentContactsBox;
      final List<dynamic> rawList = box.get('history') ?? [];
      
      List<RecentContact> contacts = rawList
          .map((e) => RecentContact.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      // Find if contact exists
      final existingIndex = contacts.indexWhere((c) => c.phone == contact.phone);
      
      if (existingIndex != -1) {
        // Increment count and update timestamp/amount
        final existing = contacts[existingIndex];
        final updated = existing.copyWith(
          lastRechargeDate: contact.lastRechargeDate,
          lastRechargeAmountPaise: contact.lastRechargeAmountPaise,
          operatorId: contact.operatorId,
          circle: contact.circle,
          rechargeCount: existing.rechargeCount + 1,
        );
        contacts.removeAt(existingIndex);
        contacts.insert(0, updated);
      } else {
        // New contact
        contacts.insert(0, contact);
      }
      
      // Keep only top 10
      if (contacts.length > 10) {
        contacts = contacts.sublist(0, 10);
      }
      
      // Save locally
      await box.put('history', contacts.map((e) => e.toJson()).toList());
      
      // Sync to backend
      try {
        await apiClient.put(
          '/user/recent-contacts',
          data: {'contacts': contacts.map((e) => e.toJson()).toList()},
        );
      } catch (e) {
        AppLogger.warning('Failed to sync recent contacts to backend', tag: 'RechargeRepo', error: e);
      }
    } catch (e) {
      AppLogger.error('Failed to save recent contact', tag: 'RechargeRepo', error: e);
    }
  }

  @override
  Future<void> removeRecentContact(String phone) async {
    try {
      final box = LocalCacheService.instance.recentContactsBox;
      final List<dynamic>? rawList = box.get('history');
      if (rawList == null) return;
      
      List<RecentContact> contacts = rawList
          .map((e) => RecentContact.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      contacts.removeWhere((c) => c.phone == phone);
      await box.put('history', contacts.map((e) => e.toJson()).toList());
      
      // Sync to backend
      try {
        await apiClient.put(
          '/user/recent-contacts',
          data: {'contacts': contacts.map((e) => e.toJson()).toList()},
        );
      } catch (e) {
        // Ignore
      }
    } catch (e) {
      AppLogger.error('Failed to remove recent contact', tag: 'RechargeRepo', error: e);
    }
  }

  @override
  Future<Result<RechargeReceipt, AppException>> checkRechargeStatus(String orderId) async {
    try {
      AppLogger.info('[RECHARGE] Checking status for Order ID: $orderId', tag: 'RechargeRepo');
      final response = await apiClient.get<Map<String, dynamic>>(
        '/provider/a1topup/status/$orderId',
        fromJson: (json) => json as Map<String, dynamic>,
      );
      if (!response.success || response.data == null) {
        return Failure(ServerException(message: response.message));
      }
      final rawObj = response.data!;
      final Map<String, dynamic> data = (rawObj['data'] is Map<String, dynamic>)
          ? rawObj['data'] as Map<String, dynamic>
          : rawObj;

      final receipt = RechargeReceipt.fromJson({
        'orderId': orderId,
        'transactionId': orderId,
        ...data,
      });

      AppLogger.info('[RECHARGE] Provider response received', tag: 'RechargeRepo');
      AppLogger.info('[RECHARGE] Provider status: ${receipt.status.name.toUpperCase()}', tag: 'RechargeRepo');
      AppLogger.info('[RECHARGE] Order ID: ${receipt.transactionId}', tag: 'RechargeRepo');

      return Success(receipt);
    } on AppException catch (e) {
      return Failure(e);
    } catch (e, st) {
      AppLogger.error('checkRechargeStatus failed for orderId $orderId', tag: 'RechargeRepo', error: e, stackTrace: st);
      return Failure(UnknownException.from(e));
    }
  }

  @override
  Future<Result<Map<String, dynamic>, AppException>> calculatePayableAmount({
    required String phoneNumber,
    required String operatorId,
    required String operatorName,
    required String circleId,
    required String serviceType,
    required int amountPaise,
    String? planType,
  }) async {
    try {
      final response = await apiClient.post<Map<String, dynamic>>(
        '/services/recharge/calculate-payable',
        data: {
          'mobileNumber': phoneNumber,
          'operatorId': operatorId,
          'operatorName': operatorName,
          'circleId': circleId,
          'serviceType': serviceType,
          'amountPaise': amountPaise,
          if (planType != null) 'planType': planType,
        },
        fromJson: (json) => json is Map<String, dynamic> ? json : {},
      );
      if (!response.success || response.data == null) {
        return Failure(ServerException(message: response.message));
      }
      final rawObj = response.data!;
      final Map<String, dynamic> data = (rawObj['data'] is Map<String, dynamic>)
          ? rawObj['data'] as Map<String, dynamic>
          : rawObj;
      return Success(data);
    } on AppException catch (e) {
      return Failure(e);
    } catch (e, st) {
      AppLogger.error('calculatePayableAmount failed', tag: 'RechargeRepo', error: e, stackTrace: st);
      return Failure(UnknownException.from(e));
    }
  }

  @override
  Future<Result<Map<String, dynamic>, AppException>> createRazorpayRechargeOrder({
    required String phoneNumber,
    required String operatorId,
    required String operatorName,
    required String circleId,
    required String serviceType,
    required int amountPaise,
    String? planId,
    String? planName,
    String? planType,
    String? selectedCategory,
    String? providerOperatorCode,
  }) async {
    try {
      final cleanPlanId = (planId != null && planId.trim().isNotEmpty) ? planId.trim() : null;

      debugPrint('[RECHARGE ORDER PAYLOAD LOG] mobileNumber: $phoneNumber, operatorId: $operatorId, operatorName: $operatorName, circleId: $circleId, serviceType: $serviceType, amountPaise: $amountPaise, planId: $cleanPlanId, providerOperatorCode: $providerOperatorCode');

      final response = await apiClient.post<Map<String, dynamic>>(
        '/services/recharge/create-razorpay-order',
        data: {
          'mobileNumber': phoneNumber,
          'operatorId': operatorId,
          'operatorName': operatorName,
          'circleId': circleId,
          'serviceType': serviceType,
          'amountPaise': amountPaise,
          if (cleanPlanId != null) 'planId': cleanPlanId,
          if (planName != null && planName.trim().isNotEmpty) 'planName': planName,
          if (planType != null && planType.trim().isNotEmpty) 'planType': planType,
          if (selectedCategory != null && selectedCategory.trim().isNotEmpty) 'selectedCategory': selectedCategory,
          if (providerOperatorCode != null && providerOperatorCode.trim().isNotEmpty) 'providerOperatorCode': providerOperatorCode,
        },
        fromJson: (json) => json is Map<String, dynamic> ? json : {},
      );
      if (!response.success || response.data == null) {
        return Failure(ServerException(message: response.message));
      }
      final rawObj = response.data!;
      final Map<String, dynamic> data = (rawObj['data'] is Map<String, dynamic>)
          ? rawObj['data'] as Map<String, dynamic>
          : rawObj;
      return Success(data);
    } on AppException catch (e) {
      return Failure(e);
    } catch (e, st) {
      AppLogger.error('createRazorpayRechargeOrder failed', tag: 'RechargeRepo', error: e, stackTrace: st);
      return Failure(UnknownException.from(e));
    }
  }

  @override
  Future<Result<RechargeReceipt, AppException>> verifyRazorpayRechargePayment({
    required String internalTransactionId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    try {
      final response = await apiClient.post<RechargeReceipt>(
        '/services/recharge/verify-razorpay-payment',
        data: {
          'internalTransactionId': internalTransactionId,
          'razorpayOrderId': razorpayOrderId,
          'razorpayPaymentId': razorpayPaymentId,
          'razorpaySignature': razorpaySignature,
        },
        fromJson: (json) => RechargeReceipt.fromJson(json is Map ? Map<String, dynamic>.from(json) : {}),
      );
      if (!response.success || response.data == null) {
        return Failure(ServerException(message: response.message));
      }
      return Success(response.data!);
    } on AppException catch (e) {
      return Failure(e);
    } catch (e, st) {
      AppLogger.error('verifyRazorpayRechargePayment failed', tag: 'RechargeRepo', error: e, stackTrace: st);
      return Failure(UnknownException.from(e));
    }
  }
}
