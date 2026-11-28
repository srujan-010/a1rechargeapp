// test/features/wallet/wallet_sync_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:a1_recharge/core/constants/transaction_assets.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_balance.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_transaction.dart';

void main() {
  group('Authoritative Wallet Balance Model Tests', () {
    test('1. Deserializes integer paise from backend API correctly', () {
      final json = {
        'walletBalancePaise': 1358,
        'holdAmountPaise': 0,
        'availablePaise': 1358,
        'currency': 'INR',
        'walletFundingMode': 'ADMIN_ONLY',
      };

      final balance = WalletBalance.fromJson(json);

      expect(balance.ledgerBalancePaise, 1358);
      expect(balance.onHoldPaise, 0);
      expect(balance.availablePaise, 1358);
      expect(balance.balancePaise, 1358);
    });

    test('2. Correctly calculates available balance with holds', () {
      final json = {
        'walletBalancePaise': 150000, // ₹1,500.00
        'holdAmountPaise': 25000,    // ₹250.00 hold
        'availablePaise': 125000,     // ₹1,250.00 spendable
      };

      final balance = WalletBalance.fromJson(json);

      expect(balance.ledgerBalancePaise, 150000);
      expect(balance.onHoldPaise, 25000);
      expect(balance.availablePaise, 125000);
      // Available must NEVER include hold amount
      expect(balance.availablePaise < balance.ledgerBalancePaise, isTrue);
    });

    test('3. Serialization and deserialization from cache preserves all paise fields', () {
      final original = WalletBalance(
        availablePaise: 1358,
        ledgerBalancePaise: 1358,
        onHoldPaise: 0,
        pendingSettlementPaise: 0,
        lastUpdated: DateTime.now(),
        walletId: 'RET0001',
        walletFundingMode: 'ADMIN_ONLY',
      );

      final cachedMap = original.toJson();
      final restored = WalletBalance.fromJson(cachedMap);

      expect(restored.availablePaise, original.availablePaise);
      expect(restored.ledgerBalancePaise, original.ledgerBalancePaise);
      expect(restored.onHoldPaise, original.onHoldPaise);
    });
  });

  group('Authoritative Wallet Transaction Model Tests', () {
    test('4. Correctly parses Admin Credit transaction from backend statement', () {
      final json = {
        'id': 'TXN_ADM_001',
        'type': 'credit',
        'serviceType': 'admin_credit',
        'operatorName': 'Admin',
        'transactionTitle': 'ADMIN CREDIT',
        'customerIdentifier': '',
        'amount': 1000, // 1000 paise = ₹10.00
        'commission': 0,
        'status': 'success',
        'createdAt': '2026-11-07T12:00:00.000Z',
        'completedAt': '2026-11-07T12:00:00.000Z',
        'paymentMethod': 'ADMIN',
        'referenceNumber': 'ADM_REF_100',
        'description': 'Approved wallet adjustment',
        'reason': 'Approved wallet adjustment',
        'performedBy': 'System Admin',
        'adminName': 'System Admin',
      };

      final txn = WalletTransaction.fromJson(json);

      expect(txn.id, 'TXN_ADM_001');
      expect(txn.isCredit, isTrue);
      expect(txn.isDebit, isFalse);
      expect(txn.amountPaise, 1000);
      expect(txn.serviceType, 'admin_credit');
      expect(txn.transactionTitle, 'Admin Credit');
      expect(txn.paymentMethod, 'ADMIN');
      expect(txn.reason, 'Approved wallet adjustment');
      expect(txn.adminName, 'System Admin');
      expect(txn.status, TransactionStatus.success);
      expect(txn.category, TransactionCategory.walletCredit);
    });

    test('5. Correctly parses Admin Debit transaction from backend statement', () {
      final json = {
        'id': 'TXN_ADM_002',
        'type': 'debit',
        'serviceType': 'admin_debit',
        'operatorName': 'Admin',
        'transactionTitle': 'ADMIN DEBIT',
        'customerIdentifier': '',
        'amount': 500, // 500 paise = ₹5.00
        'commission': 0,
        'status': 'success',
        'createdAt': '2026-11-07T12:05:00.000Z',
        'completedAt': '2026-11-07T12:05:00.000Z',
        'paymentMethod': 'ADMIN',
        'referenceNumber': 'ADM_REF_200',
        'description': 'Penalty adjustment',
        'reason': 'Penalty adjustment',
        'performedBy': 'Senior Admin',
        'adminName': 'Senior Admin',
      };

      final txn = WalletTransaction.fromJson(json);

      expect(txn.id, 'TXN_ADM_002');
      expect(txn.isCredit, isFalse);
      expect(txn.isDebit, isTrue);
      expect(txn.amountPaise, 500);
      expect(txn.serviceType, 'admin_debit');
      expect(txn.transactionTitle, 'Admin Debit');
      expect(txn.paymentMethod, 'ADMIN');
      expect(txn.reason, 'Penalty adjustment');
      expect(txn.adminName, 'Senior Admin');
      expect(txn.status, TransactionStatus.success);
      expect(txn.category, TransactionCategory.walletDebit);
    });

    test('6. Serialization and restoration retains admin metadata and reason', () {
      final original = WalletTransaction(
        id: 'TXN_TEST_01',
        serviceType: 'admin_credit',
        operatorName: 'Admin',
        transactionTitle: 'ADMIN CREDIT',
        customerIdentifier: '9876543210',
        amountPaise: 1000,
        commissionEarnedPaise: 0,
        status: TransactionStatus.success,
        createdAt: DateTime.parse('2026-11-07T12:00:00.000Z'),
        completedAt: DateTime.parse('2026-11-07T12:00:00.000Z'),
        paymentMethod: 'ADMIN',
        referenceId: 'REF_999',
        reason: 'Authorized credit',
        adminName: 'Operations Lead',
        type: 'credit',
      );

      final map = original.toJson();
      final restored = WalletTransaction.fromJson(map);

      expect(restored.id, original.id);
      expect(restored.isCredit, isTrue);
      expect(restored.reason, 'Authorized credit');
      expect(restored.adminName, 'Operations Lead');
      expect(restored.amountPaise, 1000);
    });

    test('7. Parses canonical wallet-funded recharge with Net Wallet Debit (₹184.07), gross amount (₹185.00), commission (+₹0.93), and balances', () {
      final json = {
        'id': '6aef18df5c1bca75a19f53b8',
        'type': 'debit',
        'serviceType': 'mobile_recharge',
        'operatorName': 'Airtel',
        'transactionTitle': 'Mobile Recharge',
        'customerIdentifier': '9100562703',
        'amount': 18407, // Net Wallet Debit: 18407 paise = ₹184.07
        'amountPaise': 18407,
        'grossAmountPaise': 18500, // Gross Recharge: ₹185.00
        'netDebitPaise': 18407,
        'commission': 93, // Commission: ₹0.93
        'commissionEarnedPaise': 93,
        'status': 'success',
        'createdAt': '2026-11-02T14:43:00.000Z',
        'completedAt': '2026-11-02T14:43:02.000Z',
        'paymentMethod': 'WALLET',
        'referenceNumber': 'A1R1729012345',
        'referenceId': 'A1R1729012345',
        'apiReference': 'PRV_AIRTEL_999',
        'closingBalancePaise': 1358, // Balance after recharge: ₹13.58
        'openingBalancePaise': 19765, // Balance before recharge: ₹197.65
      };

      final txn = WalletTransaction.fromJson(json);

      expect(txn.id, '6aef18df5c1bca75a19f53b8');
      expect(txn.isDebit, isTrue);
      expect(txn.amountPaise, 18407); // Net wallet debit
      expect(txn.grossAmountPaise, 18500); // Gross
      expect(txn.netDebitPaise, 18407);
      expect(txn.commissionEarnedPaise, 93); // Commission
      expect(txn.closingBalancePaise, 1358); // Balance after
      expect(txn.openingBalancePaise, 19765); // Balance before
      expect(txn.category, TransactionCategory.recharge);
      expect(txn.operatorName, 'Airtel');
      expect(txn.customerIdentifier, '9100562703');
      expect(txn.referenceId, 'A1R1729012345');
    });

    test('8. Serialization and restoration retains grossAmountPaise, netDebitPaise, openingBalancePaise, and closingBalancePaise', () {
      final original = WalletTransaction(
        id: 'RCH_CANONICAL_01',
        serviceType: 'mobile_recharge',
        operatorName: 'Airtel',
        transactionTitle: 'Mobile Recharge',
        customerIdentifier: '9100562703',
        amountPaise: 18407,
        grossAmountPaise: 18500,
        netDebitPaise: 18407,
        commissionEarnedPaise: 93,
        closingBalancePaise: 1358,
        openingBalancePaise: 19765,
        status: TransactionStatus.success,
        createdAt: DateTime.parse('2026-11-02T14:43:00.000Z'),
        completedAt: DateTime.parse('2026-11-02T14:43:02.000Z'),
        paymentMethod: 'WALLET',
        referenceId: 'A1R1729012345',
        type: 'debit',
      );

      final map = original.toJson();
      final restored = WalletTransaction.fromJson(map);

      expect(restored.grossAmountPaise, 18500);
      expect(restored.netDebitPaise, 18407);
      expect(restored.commissionEarnedPaise, 93);
      expect(restored.amountPaise, 18407);
      expect(restored.closingBalancePaise, 1358);
      expect(restored.openingBalancePaise, 19765);
    });

    test('9. displayAmountPaise returns gross recharge amount (₹10.00) while preserving netDebitPaise (₹9.96)', () {
      final json = {
        'id': 'RCH_10_01',
        'type': 'debit',
        'serviceType': 'mobile_recharge',
        'operatorName': 'Airtel',
        'transactionTitle': 'Mobile Recharge',
        'customerIdentifier': '9100562703',
        'amount': 996, // Net Wallet Debit: ₹9.96
        'amountPaise': 996,
        'grossAmountPaise': 1000, // Actual Recharge Amount: ₹10.00
        'netDebitPaise': 996,
        'commission': 4, // Commission: ₹0.04
        'commissionEarnedPaise': 4,
        'status': 'success',
        'createdAt': '2026-11-28T10:00:00.000Z',
        'completedAt': '2026-11-28T10:00:02.000Z',
        'paymentMethod': 'WALLET',
        'referenceNumber': 'A1R_10_TEST',
      };

      final txn = WalletTransaction.fromJson(json);

      expect(txn.displayAmountPaise, 1000); // Main UI amount: ₹10.00
      expect(txn.grossAmountPaise, 1000);   // Recharge Amount: ₹10.00
      expect(txn.commissionEarnedPaise, 4); // Commission: +₹0.04
      expect(txn.netDebitPaise, 996);       // Net Wallet Debit: ₹9.96
    });

    test('10. TransactionAssets resolves distinct operator & service metadata without prefix guessing', () {
      WalletTransaction makeTxn(String service, String operatorName) => WalletTransaction(
            id: 'T_$service\_$operatorName',
            status: TransactionStatus.success,
            serviceType: service,
            transactionTitle: service,
            operatorName: operatorName,
            customerIdentifier: '9100562703',
            amountPaise: 1000,
            commissionEarnedPaise: 0,
            createdAt: DateTime.now(),
            completedAt: DateTime.now(),
            paymentMethod: 'WALLET',
            referenceId: 'REF',
          );

      final airtel = TransactionAssets.resolve(makeTxn('mobile_recharge', 'Airtel'));
      final jio = TransactionAssets.resolve(makeTxn('mobile_recharge', 'Jio'));
      final vi = TransactionAssets.resolve(makeTxn('mobile_recharge', 'Vi'));
      final bsnl = TransactionAssets.resolve(makeTxn('mobile_recharge', 'BSNL'));
      final dth = TransactionAssets.resolve(makeTxn('dth', 'Tata Play'));
      final elec = TransactionAssets.resolve(makeTxn('electricity', 'BESCOM'));
      final adminCr = TransactionAssets.resolve(makeTxn('admin_credit', 'Admin'));
      final topup = TransactionAssets.resolve(makeTxn('wallet_topup', 'UPI'));

      expect(airtel.label, 'Airtel');
      expect(airtel.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887698/airtellogo_zkdtst.jpg');
      expect(jio.label, 'Jio');
      expect(jio.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/jiologo_zjyrmz.jpg');
      expect(vi.label, 'Vi');
      expect(vi.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/vilogo_xljxmw.jpg');
      expect(bsnl.label, 'BSNL');
      expect(bsnl.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795888563/bsnllogo_bsyasg.jpg');
      expect(dth.label, 'Tata Play');
      expect(dth.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795892080/Tata_Sky_Satellite_Logo_rap0sk.png');
      expect(TransactionAssets.resolve(makeTxn('dth', 'Dish TV')).logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/dishtvlogojpg_knnvbu.jpg');
      expect(TransactionAssets.resolve(makeTxn('dth', 'Sun Direct')).logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/sundirectlogo_pprjm3.jpg');
      expect(TransactionAssets.resolve(makeTxn('dth', 'Videocon D2H')).logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/videoconlogojpg_c0yjws.jpg');
      expect(elec.label, 'Electricity Bill');
      expect(adminCr.label, 'Admin Credit');
      expect(adminCr.logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795897436/admincredit_fyxdgm.png');
      expect(TransactionAssets.resolve(makeTxn('admin_credit', 'Wallet Top-up')).logoUrl, 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795897436/admincredit_fyxdgm.png');
      expect(TransactionAssets.resolve(makeTxn('admin_debit', 'Admin')).assetPath, 'assets/images/admin_debit.png');
      expect(topup.label, 'Wallet Top-up');

      // Each operator/service has distinct fallback icon/color
      expect(airtel.accentColor != jio.accentColor, isTrue);
      expect(jio.accentColor != vi.accentColor, isTrue);
      expect(elec.fallbackIcon != topup.fallbackIcon, isTrue);
    });

    test('11. Admin Credit uses human-readable displayRefId while preserving original referenceId', () {
      final json = {
        'id': 'ADM_TX_1',
        'type': 'credit',
        'serviceType': 'admin_credit',
        'operatorName': 'Wallet Top-up',
        'transactionTitle': 'Admin Credit',
        'amount': 50000,
        'status': 'success',
        'createdAt': '2026-11-29T00:00:00.000Z',
        'completedAt': '2026-11-29T00:00:00.000Z',
        'paymentMethod': 'ADMIN',
        'referenceNumber': '7819835a-6acf-4db3-ad11-889093912345',
        'displayRefId': 'ACR-20261129-0001',
        'description': 'Credited by Admin',
      };

      final txn = WalletTransaction.fromJson(json);

      expect(txn.transactionTitle, 'Admin Credit');
      expect(txn.operatorName, 'Wallet Top-up');
      expect(txn.displayReferenceId, 'ACR-20261129-0001');
      expect(txn.referenceId, '7819835a-6acf-4db3-ad11-889093912345');
    });
  });
}

