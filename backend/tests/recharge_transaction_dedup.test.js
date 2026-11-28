const mongoose = require('mongoose');
const { getStatement } = require('../controllers/walletController');
const walletService = require('../services/wallet/wallet.service');
const { creditRetailerWallet, debitRetailerWallet } = require('../controllers/adminWalletController');
const User = require('../models/User');
const Wallet = require('../models/Wallet');
const WalletLedger = require('../models/WalletLedger');
const RechargeTransaction = require('../models/RechargeTransaction');
const Transaction = require('../models/Transaction');

describe('Customer-Facing Transaction History Aggregation & Deduplication Audit', () => {
  let retailerUser;
  let adminUser;

  beforeAll(async () => {
    // Connect to test db if not connected
    if (mongoose.connection.readyState === 0) {
      await mongoose.connect('mongodb://localhost:27017/a1recharge_test');
    }

    retailerUser = await User.create({
      name: 'Ajay Retailer Test',
      phone: `9100${Date.now().toString().slice(-6)}`,
      role: 'retailer',
      retailerId: `RET_DEDUP_${Date.now()}`,
      isActive: true,
      accountType: 'BUSINESS',
    });

    adminUser = await User.create({
      name: 'Super Admin',
      phone: `9999${Date.now().toString().slice(-6)}`,
      role: 'admin',
      retailerId: `ADM_DEDUP_${Date.now()}`,
      isActive: true,
    });

    await Wallet.create({
      userId: retailerUser._id,
      balancePaise: 50000, // ₹500.00
      onHoldPaise: 0,
      currency: 'INR',
    });
  });

  afterAll(async () => {
    if (retailerUser) {
      await User.deleteOne({ _id: retailerUser._id });
      await Wallet.deleteOne({ userId: retailerUser._id });
      await WalletLedger.deleteMany({ userId: retailerUser._id });
      await RechargeTransaction.deleteMany({ userId: retailerUser._id });
      await Transaction.deleteMany({ userId: retailerUser._id });
    }
    if (adminUser) {
      await User.deleteOne({ _id: adminUser._id });
    }
  });

  test('1. Wallet-funded recharge returns EXACTLY ONE card with Net Wallet Debit (₹184.07), NOT gross (₹185.00), and NO duplicate ledger card', async () => {
    const orderId = `A1R_TEST_${Date.now()}`;
    const grossPaise = 18500; // ₹185.00
    const commissionPaise = 93; // ₹0.93
    const netDebitPaise = 18407; // ₹184.07

    // 1. Create RechargeTransaction
    const rechargeTxn = await RechargeTransaction.create({
      orderId,
      userId: retailerUser._id,
      mobileNumber: '9100562703',
      amount: 185.0,
      grossAmountPaise: grossPaise,
      commissionAmount: 0.93,
      commissionAmountPaise: commissionPaise,
      payableAmount: 184.07,
      netPayablePaise: netDebitPaise,
      operatorCode: 'AIRTEL',
      circleCode: 'AP',
      status: 'INITIATED',
      paymentMethod: 'WALLET',
      internalOperatorName: 'Airtel',
    });

    // 2. Create global Transaction
    await Transaction.create({
      userId: retailerUser._id,
      type: 'debit',
      amountPaise: grossPaise,
      payableAmountPaise: netDebitPaise,
      commissionEarnedPaise: commissionPaise,
      status: 'initiated',
      service: 'mobile_recharge',
      referenceId: orderId,
      mobileNumber: '9100562703',
      operatorName: 'Airtel',
      paymentMethod: 'wallet',
    });

    // 3. Settle via walletService
    await walletService.reserveWalletAmount({
      userId: retailerUser._id,
      netPayablePaise: netDebitPaise,
      orderId,
      paymentMethod: 'WALLET',
    });

    const settleResult = await walletService.settleWalletOrder({
      userId: retailerUser._id,
      orderId,
      netPayablePaise: netDebitPaise,
    });

    expect(settleResult.success).toBe(true);

    // Verify WalletLedger has exactly 1 debit entry for this recharge
    const debitLedger = await WalletLedger.findOne({
      userId: retailerUser._id,
      referenceType: 'RECHARGE',
      referenceId: rechargeTxn._id,
    });
    expect(debitLedger).toBeDefined();
    expect(debitLedger.amountPaise).toBe(18407);

    // 4. Call getStatement API
    let statementData = null;
    const mockReq = {
      user: retailerUser,
      query: { page: 1, limit: 20 },
    };
    const mockRes = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn().mockImplementation(data => { statementData = data; }),
    };

    await getStatement(mockReq, mockRes, jest.fn());

    expect(mockRes.status).toHaveBeenCalledWith(200);
    expect(statementData.success).toBe(true);

    // Filter cards associated with this recharge order
    const matchingCards = statementData.data.filter(
      item => item.referenceNumber === orderId || item.referenceId === orderId || (item.description && item.description.includes(orderId))
    );

    // CRITICAL ASSERTION: EXACTLY ONE CARD FOR THE RECHARGE!
    expect(matchingCards.length).toBe(1);

    const card = matchingCards[0];

    // Assert that the customer-facing amount is the Net Wallet Debit (₹184.07), not the gross amount
    expect(card.amount).toBe(18407);
    expect(card.amountPaise).toBe(18407);
    expect(card.grossAmountPaise).toBe(18500);
    expect(card.netDebitPaise).toBe(18407);
    expect(card.commissionEarnedPaise).toBe(93);

    // Assert operator and title
    expect(card.operatorName).toBe('Airtel'); // NOT 'System'!
    expect(card.transactionTitle).toBe('Mobile Recharge');
    expect(card.customerIdentifier).toBe('9100562703');
    expect(card.status).toBe('success');
    // Original A1Topup orderId reference must remain untouched (no custom RCH- ref)
    expect(card.referenceNumber).toBe(orderId);
    expect(card.displayRefId).toBeUndefined();

    // Assert authoritative historical wallet balance snapshots
    expect(card.closingBalancePaise).toBe(debitLedger.balanceAfterPaise);
    expect(card.openingBalancePaise).toBe(debitLedger.previousBalancePaise);

    // Assert that NO card exists with operatorName 'System' and amount 18407
    const systemDuplicates = statementData.data.filter(
      item => item.operatorName === 'System' && item.amount === 18407
    );
    expect(systemDuplicates.length).toBe(0);
  });

  test('2. Independent manual wallet top-up (+₹185.00) remains independently visible alongside the recharge', async () => {
    const topupRef = `TOPUP_MOCK_${Date.now()}`;
    await WalletLedger.create({
      userId: retailerUser._id,
      transactionType: 'CREDIT',
      amountPaise: 18500, // ₹185.00
      previousBalancePaise: 31593,
      balanceAfterPaise: 50093,
      amount: 185.0,
      previousBalance: 315.93,
      balanceAfter: 500.93,
      referenceType: 'RAZORPAY_WALLET_CREDIT',
      referenceId: topupRef,
      description: 'Online wallet top-up via UPI',
      remark: 'UPI_TOPUP',
    });

    let statementData = null;
    await getStatement(
      { user: retailerUser, query: { page: 1, limit: 20 } },
      { status: jest.fn().mockReturnThis(), json: data => { statementData = data; } },
      jest.fn()
    );

    const topupCard = statementData.data.find(item => item.referenceNumber === topupRef || item.referenceId === topupRef);
    expect(topupCard).toBeDefined();
    expect(topupCard.type).toBe('credit');
    expect(topupCard.amount).toBe(18500);
    expect(topupCard.transactionTitle).toBe('Wallet Top-up');
    expect(topupCard.closingBalancePaise).toBe(50093);
  });

  test('3. Admin Credit and Admin Debit remain independently visible with reasons', async () => {
    const creditRef = `ADM_CR_${Date.now()}`;
    const debitRef = `ADM_DB_${Date.now()}`;

    // Admin Credit ₹10.00 (1000 paise)
    await creditRetailerWallet(
      {
        user: adminUser,
        body: {
          retailerUserId: retailerUser._id.toString(),
          amountPaise: 1000,
          remark: 'Dispute refund adjustment',
          referenceId: creditRef,
        },
      },
      { status: jest.fn().mockReturnThis(), json: jest.fn() },
      jest.fn()
    );

    // Admin Debit ₹5.00 (500 paise)
    await debitRetailerWallet(
      {
        user: adminUser,
        body: {
          retailerUserId: retailerUser._id.toString(),
          amountPaise: 500,
          remark: 'Recovery adjustment',
          referenceId: debitRef,
        },
      },
      { status: jest.fn().mockReturnThis(), json: jest.fn() },
      jest.fn()
    );

    let statementData = null;
    await getStatement(
      { user: retailerUser, query: { page: 1, limit: 20 } },
      { status: jest.fn().mockReturnThis(), json: data => { statementData = data; } },
      jest.fn()
    );

    const creditCard = statementData.data.find(i => i.referenceNumber === creditRef);
    expect(creditCard).toBeDefined();
    expect(creditCard.type).toBe('credit');
    expect(creditCard.amount).toBe(1000);
    expect(creditCard.transactionTitle).toBe('Admin Credit');
    expect(creditCard.operatorName).toBe('Wallet Top-up');
    expect(creditCard.displayRefId).toMatch(/^ACR-\d{8}-\d{4}$/);
    expect(creditCard.reason).toBe('Dispute refund adjustment');

    const debitCard = statementData.data.find(i => i.referenceNumber === debitRef);
    expect(debitCard).toBeDefined();
    expect(debitCard.type).toBe('debit');
    expect(debitCard.amount).toBe(500);
    expect(debitCard.transactionTitle).toBe('Admin Debit');
    expect(debitCard.displayRefId).toMatch(/^ADB-\d{8}-\d{4}$/);
    expect(debitCard.reason).toBe('Recovery adjustment');
  });

  test('4. UPI-funded recharge displays UPI payment amount with NO wallet debit', async () => {
    const upiOrderId = `UPI_RCH_${Date.now()}`;

    await RechargeTransaction.create({
      orderId: upiOrderId,
      userId: retailerUser._id,
      mobileNumber: '9888888888',
      amount: 299.0,
      grossAmountPaise: 29900,
      commissionAmount: 0,
      commissionAmountPaise: 0,
      payableAmount: 299.0,
      netPayablePaise: 29900,
      operatorCode: 'JIO',
      circleCode: 'MH',
      status: 'SUCCESS',
      paymentMethod: 'RAZORPAY_UPI',
      internalOperatorName: 'Jio',
    });

    let statementData = null;
    await getStatement(
      { user: retailerUser, query: { page: 1, limit: 20 } },
      { status: jest.fn().mockReturnThis(), json: data => { statementData = data; } },
      jest.fn()
    );

    const upiCard = statementData.data.find(i => i.referenceNumber === upiOrderId);
    expect(upiCard).toBeDefined();
    expect(upiCard.amount).toBe(29900);
    expect(upiCard.paymentMethod).toBe('RAZORPAY_UPI');
    expect(upiCard.closingBalancePaise).toBeNull(); // No wallet deduction
  });

  test('5. Failed recharge with released hold does NOT create duplicate debit card', async () => {
    const failOrderId = `FAIL_RCH_${Date.now()}`;

    const failedTxn = await RechargeTransaction.create({
      orderId: failOrderId,
      userId: retailerUser._id,
      mobileNumber: '9777777777',
      amount: 50.0,
      grossAmountPaise: 5000,
      commissionAmount: 0,
      payableAmount: 50.0,
      netPayablePaise: 5000,
      operatorCode: 'VI',
      circleCode: 'DL',
      status: 'FAILED',
      paymentMethod: 'WALLET',
      internalOperatorName: 'Vi',
    });

    // Internal hold release ledger entry
    await WalletLedger.create({
      userId: retailerUser._id,
      transactionType: 'CREDIT',
      amountPaise: 5000,
      previousBalancePaise: 40000,
      balanceAfterPaise: 40000,
      referenceType: 'HOLD_RELEASE',
      referenceId: failedTxn._id,
      description: `Hold release for ${failOrderId}`,
    });

    let statementData = null;
    await getStatement(
      { user: retailerUser, query: { page: 1, limit: 20 } },
      { status: jest.fn().mockReturnThis(), json: data => { statementData = data; } },
      jest.fn()
    );

    const failCards = statementData.data.filter(i => i.referenceNumber === failOrderId);
    expect(failCards.length).toBe(1);
    expect(failCards[0].status).toBe('failed');

    // Ensure the hold release ledger entry is NOT shown as a separate card
    const holdReleaseCards = statementData.data.filter(i => i.description && i.description.includes(`Hold release for ${failOrderId}`));
    expect(holdReleaseCards.length).toBe(0);
  });

  test('6. Concurrent generateReadableRef calls produce strictly unique sequential IDs', async () => {
    const { generateReadableRef } = require('../services/referenceGenerator.service');
    const results = await Promise.all([
      generateReadableRef('ACR'),
      generateReadableRef('ACR'),
      generateReadableRef('ACR'),
      generateReadableRef('ACR'),
      generateReadableRef('ACR'),
    ]);

    const unique = new Set(results);
    expect(unique.size).toBe(5);
    for (const ref of results) {
      expect(ref).toMatch(/^ACR-\d{8}-\d{4}$/);
    }
  });
});
