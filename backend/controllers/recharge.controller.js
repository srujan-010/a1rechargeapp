const a1TopupProvider = require('../services/providers/a1topup/provider.service');
const fast2smsService = require('../services/fast2sms.service');
const notificationService = require('../services/notification.service');
const { resolveProviderOperatorCode, isBsnlOperator } = require('../utils/operatorMapper');
const { normalizeStatus, logStatusCheckAudit } = require('../utils/statusNormalizer');

const ProviderWallet = require('../models/ProviderWallet');
const ProviderOperator = require('../models/ProviderOperator');
const ProviderCircle = require('../models/ProviderCircle');
const User = require('../models/User');
const mongoose = require('mongoose');
const reviewerService = require('../services/reviewer.service');

// @desc    Check health of the A1 Topup provider
// @route   GET /api/provider/a1topup/health
// @access  Private (Admin only)
const checkProviderHealth = async (req, res, next) => {
  try {
    const healthStatus = await a1TopupProvider.health();

    if (!healthStatus.success) {
      res.status(503);
      throw new Error(`Provider Health Check Failed: ${healthStatus.message}`);
    }

    res.status(200).json({
      success: true,
      data: healthStatus,
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Check and update balance of the A1 Topup provider
// @route   GET /api/provider/a1topup/balance
// @access  Private (Admin only)
const checkProviderBalance = async (req, res, next) => {
  try {
    const balanceData = await a1TopupProvider.balance();

    // Update Provider Wallet in DB
    let wallet = await ProviderWallet.findOne({ providerName: 'A1Topup' });
    if (!wallet) {
      wallet = new ProviderWallet({ providerName: 'A1Topup' });
    }

    wallet.balance = balanceData.balance;
    wallet.currency = balanceData.currency;
    wallet.lastCheckedAt = Date.now();
    await wallet.save();

    res.status(200).json({
      success: true,
      data: {
        providerName: wallet.providerName,
        balance: wallet.balance,
        currency: wallet.currency,
        lastCheckedAt: wallet.lastCheckedAt,
      },
    });
  } catch (error) {
    // Retain last successfully fetched balance from DB — never reset to ₹0 on failure
    const lastWallet = await ProviderWallet.findOne({ providerName: 'A1Topup' }).lean().catch(() => null);
    const statusCode = error.statusCode || (error.code === 'PROVIDER_AUTH_FAILED' ? 401 : 502);
    return res.status(statusCode).json({
      success: false,
      code: error.code || 'PROVIDER_BALANCE_ERROR',
      message: error.message || 'Unable to fetch provider balance. Please retry.',
      retryable: true,
      data: lastWallet
        ? {
            providerName: lastWallet.providerName,
            balance: lastWallet.balance,
            currency: lastWallet.currency || 'INR',
            lastCheckedAt: lastWallet.lastCheckedAt,
            isCachedFallback: true,
          }
        : null,
    });
  }
};

// @desc    Fetch supported operators from provider
// @route   GET /api/provider/a1topup/operators
// @access  Private (Admin only)
const getOperators = async (req, res, next) => {
  try {
    const operatorsData = await a1TopupProvider.operators();
    res.status(200).json(operatorsData);
  } catch (error) {
    next(error);
  }
};

// @desc    Fetch plans from provider
// @route   GET /api/provider/a1topup/plans
// @access  Private (Admin only)
const getPlans = async (req, res, next) => {
  try {
    const { operator, circle } = req.query;
    if (!operator || !circle) {
      res.status(400);
      throw new Error('Operator and circle are required to fetch plans');
    }
    const plansData = await a1TopupProvider.plans(operator, circle);
    res.status(200).json(plansData);
  } catch (error) {
    next(error);
  }
};

const RechargeTransaction = require('../models/RechargeTransaction');
const Transaction = require('../models/Transaction');
const CommissionHistory = require('../models/CommissionHistory');
const walletService = require('../services/wallet/wallet.service');
const commissionService = require('../services/commission/commission.service');
const financialService = require('../services/financial/financial.service');
const ledgerService = require('../services/ledger/ledger.service');
const crypto = require('crypto');
const Razorpay = require('razorpay');
const { getRazorpayKeyId } = require('../config/walletConfig');

/**
 * Initialize Razorpay instance for recharge orders
 */
const getRazorpayInstance = () => {
  const key_id = (process.env.RAZORPAY_KEY_ID || '').trim();
  const key_secret = (process.env.RAZORPAY_KEY_SECRET || '').trim();
  if (!key_id || !key_secret) {
    throw new Error('Razorpay credentials missing in environment');
  }
  return new Razorpay({ key_id, key_secret });
};

/**
 * Calculate payable amount and commission breakdown server-side in Integer Paise
 */
const calculateRechargePayableHelper = async ({ serviceType = 'mobile', operatorCode, operatorName, amount, amountPaise, userId, planType, accountType = 'BUSINESS' }) => {
  const grossPaise = amountPaise ? Math.round(Number(amountPaise)) : Math.round((Number(amount) || 0) * 100);

  if (grossPaise <= 0) {
    return {
      accountType: 'BUSINESS',
      commissionRecordId: null,
      grossAmountPaise: 0,
      commissionAmountPaise: 0,
      netPayablePaise: 0,
      rechargeAmount: 0,
      rechargeAmountPaise: 0,
      commissionAmount: 0,
      commissionAmountPaise: 0,
      commissionPercentage: 0,
      payableAmount: 0,
      payableAmountPaise: 0,
      currency: 'INR',
    };
  }

  const fin = await financialService.calculateRechargeFinancials({
    serviceType,
    operatorCode,
    operatorName,
    grossAmountPaise: grossPaise,
    userId,
    planType,
    accountType,
  });

  const grossRupees = Number((fin.grossAmountPaise / 100).toFixed(2));
  const commissionRupees = Number((fin.commissionAmountPaise / 100).toFixed(2));
  const netPayableRupees = Number((fin.netPayablePaise / 100).toFixed(2));

  return {
    accountType: fin.accountType,
    commissionRecordId: fin.commissionRecordId,
    grossAmountPaise: fin.grossAmountPaise,
    commissionAmountPaise: fin.commissionAmountPaise,
    netPayablePaise: fin.netPayablePaise,
    rechargeAmount: grossRupees,
    rechargeAmountPaise: fin.grossAmountPaise,
    commissionAmount: commissionRupees,
    commissionAmountPaise: fin.commissionAmountPaise,
    commissionPercentage: fin.effectiveCommissionPercent,
    payableAmount: netPayableRupees,
    payableAmountPaise: fin.netPayablePaise,
    currency: 'INR',
  };
};

/**
 * Process retailer commission and record CommissionHistory safely and idempotently
 */
const processSuccessCommission = async ({ transaction, globalTransaction, userId, orderId, mobileNumber, operator, operatorCode, amount, planType, serviceType = 'mobile' }) => {
  try {
    if (!transaction) return;

    if (transaction.commissionCalculated) {
      console.log(`[COMMISSION IDEMPOTENT] Commission already processed for orderId ${orderId}. Skipping.`);
      return;
    }

    const txnId = transaction._id || transaction.id;

    const existingHist = await CommissionHistory.findOne({ transactionId: txnId }).catch(() => null);
    if (existingHist) {
      if (typeof transaction.save === 'function') {
        transaction.commissionCalculated = true;
        await transaction.save().catch(() => { });
      } else if (txnId) {
        await RechargeTransaction.updateOne({ _id: txnId }, { $set: { commissionCalculated: true } }).catch(() => { });
      }
      console.log(`[COMMISSION IDEMPOTENT] CommissionHistory record already exists for orderId ${orderId}. Skipping.`);
      return;
    }

    const grossPaise = transaction.grossAmountPaise || Math.round((Number(amount) || 0) * 100);

    const fin = await financialService.calculateRechargeFinancials({
      serviceType,
      operatorCode: operatorCode || transaction.operatorCode,
      operatorName: operator ? operator.name : (transaction.internalOperatorName || ''),
      grossAmountPaise: grossPaise,
      userId,
      planType: planType || transaction.planType,
      accountType: transaction.accountType,
    });

    const safeValRupees = (paise) => Number((paise / 100).toFixed(2));

    await CommissionHistory.create({
      transactionId: txnId,
      userId,
      operatorCode: String(operatorCode || transaction.operatorCode || 'UNKNOWN'),
      rechargeAmountPaise: fin.grossAmountPaise,
      providerCommissionAmountPaise: fin.providerCommissionAmountPaise,
      retailerCommissionAmountPaise: fin.retailerCommissionAmountPaise,
      companyProfitAmountPaise: fin.companyProfitAmountPaise,
      rechargeAmount: safeValRupees(fin.grossAmountPaise),
      providerCommissionPercentage: fin.providerCommissionPercentage,
      providerCommissionAmount: safeValRupees(fin.providerCommissionAmountPaise),
      retailerCommissionPercentage: fin.retailerCommissionPercentage,
      retailerCommissionAmount: safeValRupees(fin.retailerCommissionAmountPaise),
      companyProfitPercentage: fin.companyProfitPercentage,
      companyProfitAmount: safeValRupees(fin.companyProfitAmountPaise),
    });

    if (typeof transaction.save === 'function') {
      transaction.commissionCalculated = true;
      await transaction.save().catch(() => { });
    } else if (txnId) {
      await RechargeTransaction.updateOne({ _id: txnId }, { $set: { commissionCalculated: true } }).catch(() => { });
    }

    if (globalTransaction && typeof globalTransaction.save === 'function') {
      globalTransaction.commissionEarnedPaise = fin.commissionAmountPaise;
      await globalTransaction.save().catch(() => { });
    }

    console.log('\n====================================================');
    console.log('[COMMISSION HISTORY RECORDED]');
    console.log(`orderId: ${orderId}`);
    console.log(`grossAmountPaise: ${fin.grossAmountPaise}`);
    console.log(`commissionAmountPaise: ${fin.commissionAmountPaise}`);
    console.log('====================================================\n');

  } catch (err) {
    console.error(`[COMMISSION PROCESSING ERROR] orderId=${orderId}:`, err.message);
  }
};

// @desc    Calculate Payable Amount and Commission preview server-side
// @route   POST /api/provider/a1topup/calculate-payable
// @access  Private
const calculateRechargePayable = async (req, res, next) => {
  try {
    let { serviceType = 'mobile', operatorCode, operatorName, operatorId, circle, circleId, amount, amountPaise, planType } = req.body;
    if (amountPaise && !amount) amount = amountPaise / 100;
    amount = amount || 0;

    let operator;
    if (mongoose.Types.ObjectId.isValid(operatorId)) {
      operator = await ProviderOperator.findById(operatorId);
    }
    if (!operator && operatorId) {
      const codeLookup = String(operatorId || '').toUpperCase().trim();
      operator = await ProviderOperator.findOne({ code: codeLookup });
    }
    if (!operator && (operatorName || operatorId)) {
      const searchKey = String(operatorName || operatorId).trim().split(' ')[0];
      operator = await ProviderOperator.findOne({ name: new RegExp(searchKey, 'i') });
    }

    const resolvedCode = operator ? operator.code : (operatorCode || operatorId);
    const resolvedName = operator ? operator.name : operatorName;

    const userAccountType = (req.user && req.user.accountType) ? String(req.user.accountType).toUpperCase() : 'RETAILER';

    const details = await calculateRechargePayableHelper({
      serviceType,
      operatorCode: resolvedCode,
      operatorName: resolvedName,
      amount,
      userId: req.user._id,
      planType,
      accountType: userAccountType,
    });

    console.log('\n====================================================');
    console.log('[COMMISSION DEBUG]');
    console.log(`accountType: ${userAccountType}`);
    console.log(`serviceType: ${serviceType}`);
    console.log(`operator: ${resolvedName || 'N/A'}`);
    console.log(`rechargeAmount: ${amount}`);
    console.log(`Calculated payableAmount: ${details.payableAmount}`);
    console.log('====================================================\n');

    res.status(200).json({
      success: true,
      data: details,
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Create Razorpay Order for Recharge (Server-side commission & payable calculation)
// @route   POST /api/provider/a1topup/create-razorpay-order
// @access  Private (Retailer)
const createRazorpayRechargeOrder = async (req, res, next) => {
  let transaction;
  let globalTransaction;
  try {
    const userId = req.user._id;

    // Reviewer Sandbox Safety Guard: Block live Razorpay recharge orders
    if (reviewerService.isReviewerUser(req.user)) {
      return res.status(400).json({
        success: false,
        message: 'Online payment gateways are disabled for Reviewer Test Account. Please use test wallet balance.',
      });
    }
    let mobileNumber = req.body.mobileNumber || req.body.phoneNumber || req.body.subscriberNumber || 'N/A';
    let {
      amount,
      amountPaise,
      operatorId,
      circleId,
      serviceType = 'mobile',
      planId,
      planName,
      planType,
      selectedCategory,
      providerOperatorCode: reqProviderOpCode,
    } = req.body;

    if (amountPaise && !amount) {
      amount = amountPaise / 100;
    }
    amount = amount || 0;

    // Clean planId: if planId is empty string or whitespace, treat as null
    if (typeof planId === 'string' && planId.trim() === '') {
      planId = null;
    }

    const rawOpCode = req.body.operatorCode || reqProviderOpCode;
    const effectiveOperatorId = (operatorId && String(operatorId).trim() !== '')
      ? operatorId
      : (rawOpCode || req.body.operatorName);

    if (!mobileNumber || mobileNumber === 'N/A' || !amount || amount <= 0 || !effectiveOperatorId) {
      return res.status(400).json({
        success: false,
        code: 'INVALID_PAYLOAD',
        message: 'Missing or invalid required fields for recharge order creation.',
      });
    }

    // Resolve Provider Mapping
    let operator;
    if (operatorId && mongoose.Types.ObjectId.isValid(operatorId)) {
      operator = await ProviderOperator.findById(operatorId);
    }
    if (!operator && effectiveOperatorId) {
      const codeLookup = String(effectiveOperatorId || '').toUpperCase().trim();
      operator = await ProviderOperator.findOne({ code: codeLookup });
    }
    if (!operator && rawOpCode) {
      const codeLookup = String(rawOpCode).toUpperCase().trim();
      operator = await ProviderOperator.findOne({ code: codeLookup });
    }
    if (!operator && (req.body.operatorName || effectiveOperatorId)) {
      const searchWord = String(req.body.operatorName || effectiveOperatorId).trim().split(' ')[0];
      operator = await ProviderOperator.findOne({ name: new RegExp(searchWord, 'i') });
    }
    if (!operator || !operator.status) {
      return res.status(400).json({
        success: false,
        code: 'INVALID_OPERATOR',
        message: `Invalid or disabled operator ID '${operatorId || effectiveOperatorId}'`,
      });
    }

    let operatorCode = operator.code;
    const providerOperatorCode = resolveProviderOperatorCode({
      operator,
      operatorId: operator._id.toString(),
      operatorName: req.body.operatorName || operator.name,
      planType,
      selectedCategory,
      planName,
      providerOperatorCode: reqProviderOpCode || rawOpCode,
    });
    if (operator.serviceType?.toUpperCase() !== 'DTH' && serviceType !== 'dth') {
      operatorCode = providerOperatorCode;
    }

    let circle;
    if (circleId && mongoose.Types.ObjectId.isValid(circleId)) {
      circle = await ProviderCircle.findById(circleId);
    } else if (circleId) {
      circle = await ProviderCircle.findOne({ code: String(circleId).trim() });
    }
    if (!circle) {
      circle = await ProviderCircle.findOne({ code: '4' });
    }
    const circleCode = circle ? circle.code : '4';

    // Calculate Commission & Net Payable Amount
    const payableDetails = await calculateRechargePayableHelper({
      serviceType,
      operatorCode,
      operatorName: req.body.operatorName || operator.name,
      amount,
      userId,
      planType,
    });

    const payableAmount = payableDetails.payableAmount;
    const payableAmountPaise = payableDetails.payableAmountPaise;
    const commissionAmount = payableDetails.commissionAmount;

    if (!Number.isFinite(payableAmountPaise) || payableAmountPaise < 0) {
      return res.status(400).json({
        success: false,
        code: 'COMMISSION_CALCULATION_ERROR',
        message: 'Commission calculation produced an invalid payable amount. Please try again.',
      });
    }

    const orderId = `A1R${Date.now()}${Math.floor(Math.random() * 1000)}`;

    // Create Razorpay SDK order for payableAmountPaise (e.g., 9800 paise for ₹98 payable)
    const razorpay = getRazorpayInstance();
    const razorpayOrder = await razorpay.orders.create({
      amount: payableAmountPaise,
      currency: 'INR',
      receipt: orderId,
      notes: {
        internalTransactionId: orderId,
        retailerId: userId.toString(),
        userId: userId.toString(),
        serviceType,
        operatorId: operator._id.toString(),
        circleId: String(circleId || circleCode),
        rechargeAmount: amount,
        commissionAmount,
        payableAmount,
      },
    });

    // Create internal RechargeTransaction record in PAYMENT_PENDING state
    transaction = await RechargeTransaction.create({
      orderId,
      clientOrderId: orderId,
      userId,
      providerName: 'A1Topup',
      mobileNumber,
      amount,
      accountType: payableDetails.accountType,
      commissionRecordId: payableDetails.commissionRecordId,
      commissionPercent: payableDetails.commissionPercentage,
      commissionAmount,
      payableAmount,
      operatorCode,
      circleCode,
      status: 'PAYMENT_PENDING',
      paymentMethod: 'RAZORPAY_UPI',
      razorpayOrderId: razorpayOrder.id,
      operatorId: operator._id.toString(),
      serviceType,
      planId: planId || null,
      planName: planName || null,
      planType: planType || null,
      providerOperatorCode,
      internalOperatorId: operator._id.toString(),
      internalOperatorName: req.body.operatorName || operator.name,
    });

    globalTransaction = await Transaction.create({
      userId,
      type: 'debit',
      amountPaise: Math.round(amount * 100),
      payableAmountPaise,
      accountType: payableDetails.accountType,
      commissionRecordId: payableDetails.commissionRecordId,
      commissionEarnedPaise: Math.round(commissionAmount * 100),
      status: 'initiated',
      service: serviceType === 'dth' ? 'dth' : 'mobile_recharge',
      referenceId: orderId,
      description: `Recharge for ${mobileNumber} - ${operator.name}`,
      recipientName: mobileNumber,
      mobileNumber: mobileNumber,
      operatorName: operator.name,
      operatorId: operator._id.toString(),
      paymentMethod: 'razorpay',
      razorpayOrderId: razorpayOrder.id,
    });

    console.log(`[RAZORPAY RECHARGE ORDER CREATED] orderId=${orderId}, razorpayOrderId=${razorpayOrder.id}, rechargeAmount=${amount}, payableAmount=${payableAmount}`);

    return res.status(200).json({
      success: true,
      message: 'Razorpay order created for recharge',
      data: {
        internalTransactionId: orderId,
        razorpayOrderId: razorpayOrder.id,
        razorpayKeyId: getRazorpayKeyId(),
        rechargeAmount: amount,
        rechargeAmountPaise: Math.round(amount * 100),
        commissionAmount,
        commissionAmountPaise: Math.round(commissionAmount * 100),
        payableAmount,
        payableAmountPaise,
        currency: 'INR',
      },
    });
  } catch (error) {
    console.error('[RAZORPAY RECHARGE ORDER ERROR]:', error);
    next(error);
  }
};

/**
 * UNIFIED A1TOPUP RECHARGE EXECUTION ENGINE
 * Shared between Wallet Recharge and Razorpay/UPI Recharge
 */
const dispatchA1TopupRecharge = async ({ transaction, globalTransaction, userId }) => {
  console.log('\n====================================================');
  console.log('[A1TOPUP RECHARGE INITIATION STARTED]');
  console.log(`internalTransactionId: ${transaction.orderId}`);
  console.log(`paymentMethod: ${transaction.paymentMethod}`);
  console.log(`mobileNumber: ${transaction.mobileNumber}`);
  console.log(`rechargeAmount: ${transaction.amount}`);
  console.log(`payableAmount: ${transaction.payableAmount}`);
  console.log(`commissionAmount: ${transaction.commissionAmount}`);
  console.log(`operatorCode: ${transaction.operatorCode}`);
  console.log(`circleCode: ${transaction.circleCode}`);
  console.log(`serviceType: ${transaction.serviceType}`);
  console.log('====================================================\n');

  transaction.providerRequestSent = true;
  transaction.status = 'PROCESSING';
  await transaction.save();

  if (globalTransaction) {
    globalTransaction.status = 'processing';
    await globalTransaction.save();
  }

  console.log('\n====================================================');
  console.log('[A1TOPUP MAPPING]');
  console.log(`internalCircleId=${transaction.circleCode || 'N/A'}`);
  console.log(`internalCircleName=Maharashtra`);
  console.log(`providerCircleCode=${transaction.circleCode}`);
  console.log(`operatorCode=${transaction.operatorCode}`);
  console.log(`amount=${transaction.amount}`);
  console.log('====================================================\n');

  // Execute HTTP GET request to A1Topup provider /recharge/api
  let providerResponse = await a1TopupProvider.recharge({
    orderId: transaction.orderId,
    mobileNumber: transaction.mobileNumber,
    amount: transaction.amount,
    operatorCode: transaction.operatorCode,
    circleCode: transaction.circleCode,
    serviceType: transaction.serviceType,
    accountType: transaction.accountType,
  });

  const safeProviderTxId = (!providerResponse.providerTransactionId || providerResponse.providerTransactionId === 'N/A') ? null : providerResponse.providerTransactionId;

  console.log(`[A1TOPUP ADAPTER RESULT] orderId=${transaction.orderId}, status=${providerResponse.status}, providerTransactionId=${safeProviderTxId || 'N/A'}`);

  transaction.providerTransactionId = safeProviderTxId || transaction.providerTransactionId || null;
  transaction.operatorReference = providerResponse.operatorReference || transaction.operatorReference || null;
  transaction.providerStatus = providerResponse.status;
  transaction.providerMessage = providerResponse.message || null;

  if (globalTransaction) {
    globalTransaction.providerTransactionId = safeProviderTxId || globalTransaction.providerTransactionId || null;
    globalTransaction.providerMessage = providerResponse.message || null;
  }

  if (providerResponse.status === 'SUCCESS') {
    transaction.status = 'SUCCESS';
    transaction.completedAt = new Date();
    await transaction.save();

    if (globalTransaction) {
      globalTransaction.status = 'success';
      globalTransaction.apiReference = safeProviderTxId || transaction.orderId;
      globalTransaction.completedAt = new Date();
      await globalTransaction.save();
    }

    if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
      const netPayablePaise = transaction.netPayablePaise || Math.round((transaction.payableAmount || transaction.amount) * 100);
      await walletService.settleWalletOrder({
        userId,
        orderId: transaction.orderId,
        netPayablePaise,
      }).catch(e => console.error('[Wallet Settlement Error]:', e.message));
    }

    await processSuccessCommission({
      transaction,
      globalTransaction,
      userId,
      orderId: transaction.orderId,
      mobileNumber: transaction.mobileNumber,
      operator: { name: transaction.internalOperatorName },
      operatorCode: transaction.operatorCode,
      amount: transaction.amount,
      planType: transaction.planType,
      serviceType: transaction.serviceType,
    });

    notificationService.sendRechargeSuccess({
      userId,
      transactionId: safeProviderTxId || transaction.orderId,
      orderId: transaction.orderId,
      operator: transaction.internalOperatorName || 'Operator',
      amount: transaction.amount,
      number: transaction.mobileNumber,
      commissionAmount: transaction.commissionAmount,
    });

    if (transaction.commissionAmount && Number(transaction.commissionAmount) > 0) {
      notificationService.notifyCommissionEarned({
        userId,
        commissionAmount: transaction.commissionAmount,
      });
    }

  } else if (providerResponse.status === 'FAILED') {
    transaction.status = 'FAILED';
    transaction.failureReason = providerResponse.message || 'Recharge failed at provider';
    transaction.completedAt = new Date();
    await transaction.save();

    if (globalTransaction) {
      globalTransaction.status = 'failed';
      globalTransaction.failureReason = transaction.failureReason;
      globalTransaction.completedAt = new Date();
      await globalTransaction.save();
    }

    if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
      const netPayablePaise = transaction.netPayablePaise || Math.round((transaction.payableAmount || transaction.amount) * 100);
      await walletService.releaseOrderHold({
        userId,
        orderId: transaction.orderId,
        netPayablePaise,
      }).catch(e => console.error('[Wallet Release Error]:', e.message));
    } else if (transaction.razorpayPaymentId) {
      try {
        const razorpay = getRazorpayInstance();
        const payablePaise = transaction.netPayablePaise || Math.round((transaction.payableAmount || transaction.amount) * 100);
        await razorpay.payments.refund(transaction.razorpayPaymentId, {
          amount: payablePaise,
          notes: { reason: 'Recharge failed at provider', orderId: transaction.orderId },
        });
        transaction.status = 'REFUNDED';
        if (globalTransaction) globalTransaction.status = 'reversed';
        await transaction.save();
        if (globalTransaction) await globalTransaction.save();
        console.log(`[RAZORPAY REFUND SUCCESS] Refunded ${payablePaise} paise for payment ${transaction.razorpayPaymentId}`);
      } catch (rfErr) {
        console.error(`[RAZORPAY REFUND ERROR] Failed to auto-refund ${transaction.razorpayPaymentId}:`, rfErr.message);
      }
    }

    notificationService.sendRechargeFailed({
      userId,
      transactionId: safeProviderTxId || transaction.orderId,
      orderId: transaction.orderId,
      operator: transaction.internalOperatorName || 'Operator',
      amount: transaction.amount,
      number: transaction.mobileNumber,
      reason: transaction.failureReason,
    });

  } else {
    // Provider status is PENDING / PROCESSING / UNKNOWN -> Status remains PROCESSING
    transaction.status = 'PROCESSING';
    await transaction.save();

    if (globalTransaction) {
      globalTransaction.status = 'processing';
      globalTransaction.apiReference = safeProviderTxId || transaction.orderId;
      await globalTransaction.save();
    }

    notificationService.sendRechargePending({
      userId,
      transactionId: safeProviderTxId || transaction.orderId,
      orderId: transaction.orderId,
      operator: transaction.internalOperatorName || 'Operator',
      amount: transaction.amount,
      number: transaction.mobileNumber,
    });

    const rechargePoller = require('../utils/rechargePoller');
    rechargePoller.startPolling(transaction.orderId);
  }

  return providerResponse;
};

// @desc    Verify Razorpay Payment and Execute Recharge
// @route   POST /api/provider/a1topup/verify-razorpay-payment
// @access  Private (Retailer)
const verifyRazorpayRechargePayment = async (req, res, next) => {
  const startTime = Date.now();
  console.log('[RZP VERIFY] start');

  const { internalTransactionId, razorpayOrderId, razorpayPaymentId, razorpaySignature } = req.body;
  const userId = req.user._id;

  console.log(`[RZP VERIFY] auth complete: ${Date.now() - startTime}ms`);

  if (!internalTransactionId || !razorpayOrderId || !razorpayPaymentId || !razorpaySignature) {
    return res.status(400).json({
      success: false,
      code: 'MISSING_PAYMENT_DETAILS',
      message: 'Missing required Razorpay payment details for verification.',
    });
  }

  try {
    const orderLookupStart = Date.now();
    const transaction = await RechargeTransaction.findOne({
      orderId: internalTransactionId,
      userId,
    });
    console.log(`[RZP VERIFY] order lookup: ${Date.now() - orderLookupStart}ms`);

    if (!transaction) {
      return res.status(404).json({
        success: false,
        code: 'TRANSACTION_NOT_FOUND',
        message: 'Recharge transaction record not found.',
      });
    }

    const globalTxStart = Date.now();
    const globalTransaction = await Transaction.findOne({ referenceId: internalTransactionId });
    console.log(`[RZP VERIFY] transaction lookup: ${Date.now() - globalTxStart}ms`);

    // Idempotency Guard: If transaction is already verified or dispatched
    if (transaction.razorpayPaymentId === razorpayPaymentId || (transaction.providerRequestSent && ['SUCCESS', 'FAILED', 'PROCESSING', 'PENDING'].includes(transaction.status))) {
      console.log(`[RAZORPAY RECHARGE VERIFICATION IDEMPOTENT] Transaction ${internalTransactionId} already verified/dispatched with status ${transaction.status}`);
      console.log(`[RZP VERIFY] completed (idempotent): ${Date.now() - startTime}ms`);
      return res.status(200).json({
        success: transaction.status !== 'FAILED',
        message: `Payment already verified and recharge status is ${transaction.status}`,
        data: {
          transactionId: transaction.orderId,
          referenceId: transaction.orderId,
          operatorRef: transaction.operatorReference || transaction.providerTransactionId || 'N/A',
          status: (transaction.status || 'PROCESSING').toLowerCase(),
          amountPaise: Math.round(transaction.amount * 100),
          commissionAmountPaise: Math.round((transaction.commissionAmount || 0) * 100),
          payableAmountPaise: Math.round((transaction.payableAmount || transaction.amount) * 100),
          mobileNumber: transaction.mobileNumber,
          operatorName: transaction.internalOperatorName || 'Operator',
          timestamp: transaction.completedAt || transaction.updatedAt,
          isDuplicate: true,
        },
      });
    }

    // Cryptographic Signature Verification
    const sigStart = Date.now();
    const expectedSignature = crypto
      .createHmac('sha256', (process.env.RAZORPAY_KEY_SECRET || '').trim())
      .update(`${razorpayOrderId}|${razorpayPaymentId}`)
      .digest('hex');

    const isValidSignature = expectedSignature === razorpaySignature.trim();
    console.log(`[RZP VERIFY] signature verified: ${Date.now() - sigStart}ms`);

    if (!isValidSignature && process.env.NODE_ENV === 'production') {
      transaction.status = 'FAILED';
      transaction.failureReason = 'Razorpay payment signature verification failed (Tampered payment)';
      await transaction.save();
      if (globalTransaction) {
        globalTransaction.status = 'failed';
        globalTransaction.failureReason = transaction.failureReason;
        await globalTransaction.save();
      }
      return res.status(400).json({
        success: false,
        code: 'INVALID_SIGNATURE',
        message: 'Razorpay payment signature verification failed.',
      });
    }

    // Save Razorpay Payment ID & Signature, set status to PROCESSING
    const updateStart = Date.now();
    transaction.razorpayPaymentId = razorpayPaymentId;
    transaction.razorpaySignature = razorpaySignature;
    transaction.status = 'PROCESSING';
    await transaction.save();

    if (globalTransaction) {
      globalTransaction.razorpayPaymentId = razorpayPaymentId;
      globalTransaction.status = 'processing';
      await globalTransaction.save();
    }
    console.log(`[RZP VERIFY] transaction update: ${Date.now() - updateStart}ms`);

    console.log(`[RZP VERIFY] completed: ${Date.now() - startTime}ms`);

    // Return successful verification response quickly to client
    res.status(200).json({
      success: true,
      message: 'Payment verified successfully. Recharge processing initiated.',
      data: {
        transactionId: transaction.orderId,
        referenceId: transaction.orderId,
        operatorRef: transaction.operatorReference || transaction.providerTransactionId || 'N/A',
        status: 'processing',
        amountPaise: Math.round(transaction.amount * 100),
        commissionAmountPaise: Math.round((transaction.commissionAmount || 0) * 100),
        payableAmountPaise: Math.round((transaction.payableAmount || transaction.amount) * 100),
        mobileNumber: transaction.mobileNumber,
        operatorName: transaction.internalOperatorName || 'Operator',
        timestamp: transaction.updatedAt || new Date(),
        failureReason: null,
      },
    });

    // Execute provider recharge asynchronously in background without holding HTTP open
    setImmediate(async () => {
      try {
        console.log(`[RZP VERIFY BACKGROUND] Starting async recharge submission for ${transaction.orderId}...`);
        const bgStart = Date.now();
        await dispatchA1TopupRecharge({ transaction, globalTransaction, userId });
        console.log(`[RZP VERIFY BACKGROUND] Async recharge dispatch completed for ${transaction.orderId} in ${Date.now() - bgStart}ms`);
      } catch (bgErr) {
        console.error(`[RZP VERIFY BACKGROUND ERROR] Failed for ${transaction.orderId}:`, bgErr.message);
      }
    });

  } catch (error) {
    console.error('[RAZORPAY VERIFY & RECHARGE ERROR]:', error);
    next(error);
  }
};

// @desc    Execute a recharge transaction
// @route   POST /api/recharge/mobile
// @access  Private (Retailer)
const executeRecharge = async (req, res, next) => {
  console.log(`[${new Date().toISOString()}] [2] CONTROLLER ENTERED: executeRecharge`);
  let orderId = `A1R${Date.now()}${Math.floor(Math.random() * 1000)}`;
  let amountForRollback = 0;
  let walletReserved = false;
  let transaction;
  let globalTransaction;

  // Compatibility Layer for Flutter payload (accept mobileNumber, phoneNumber, or subscriberNumber)
  let mobileNumber = req.body.mobileNumber || req.body.phoneNumber || req.body.subscriberNumber || 'N/A';
  let {
    amount,
    operatorId,
    circleId,
    amountPaise,
    mpin,
    paymentMode = 'wallet',
    planId,
    planName,
    planType,
    selectedCategory,
    providerOperatorCode: reqProviderOpCode,
  } = req.body;
  const userId = req.user._id;

  // Convert amountPaise to amount (INR) if provided
  if (amountPaise && !amount) {
    amount = amountPaise / 100;
  }
  amount = amount || 0;

  try {
    // Reviewer Sandbox Safety Guard: Zero live provider calls, isolated test balance debit
    if (reviewerService.isReviewerUser(req.user)) {
      const inputMpin = req.body.walletMpin || mpin;
      if (inputMpin) {
        const isMatch = await req.user.matchWalletMpin(inputMpin);
        if (!isMatch) {
          return res.status(400).json({ success: false, error: 'Invalid Wallet MPIN' });
        }
      }

      const simulatedReceipt = await reviewerService.simulateRechargePayment({
        user: req.user,
        orderId,
        mobileNumber,
        amount,
        operatorCode: reqProviderOpCode || operatorId || 'TEST',
        circleCode: circleId || '4',
        serviceType: 'mobile',
        internalOperatorName: planName || 'Reviewer Sandbox Operator',
      });

      return res.status(200).json({
        success: true,
        data: simulatedReceipt,
      });
    }

    // Requirement 1: Create transaction record immediately in INITIATED status
    transaction = await RechargeTransaction.create({
      orderId,
      clientOrderId: orderId,
      userId,
      providerName: 'A1Topup',
      mobileNumber,
      amount,
      operatorCode: operatorId || 'UNKNOWN',
      circleCode: circleId || '4',
      status: 'INITIATED',
      reservedAmount: 0,
      operatorId: operatorId || null,
      serviceType: req.body.serviceType || 'mobile',
      planId: planId || null,
      planName: planName || null,
      planType: planType || null,
      internalOperatorId: operatorId || null,
      internalOperatorName: req.body.operatorName || null,
    });

    globalTransaction = await Transaction.create({
      userId,
      type: 'debit',
      amountPaise: amount * 100,
      status: 'initiated',
      service: req.body.serviceType || 'mobile_recharge',
      referenceId: orderId,
      description: `Recharge for ${mobileNumber}`,
      recipientName: mobileNumber,
      mobileNumber: mobileNumber,
      operatorName: operatorId || 'Operator',
      operatorId: operatorId || null,
      paymentMethod: paymentMode,
    });

    console.log(`[TXN CREATED] orderId=${orderId}, status=INITIATED, mobile=${mobileNumber}, amount=${amount}`);

    // Helper to handle validation / pre-check failures
    const handlePreCheckFailure = async (step, errorMsg, statusCode = 400, details = null) => {
      console.log(`\n====================================================`);
      console.log(`[RECHARGE VALIDATION FAILURE]`);
      console.log(`- Step / Validation Name: ${step}`);
      console.log(`- Input Values:`, details || { mobileNumber, amount, amountPaise, operatorId, circleId, paymentMode, mpin: mpin ? '******' : 'MISSING' });
      console.log(`- Failure Reason: ${errorMsg}`);
      console.log(`====================================================\n`);

      if (transaction) {
        transaction.status = 'FAILED';
        transaction.failureReason = errorMsg;
        transaction.completedAt = new Date();
        await transaction.save().catch(e => console.error(e));
      }

      if (globalTransaction) {
        globalTransaction.status = 'failed';
        globalTransaction.failureReason = errorMsg;
        globalTransaction.completedAt = new Date();
        await globalTransaction.save().catch(e => console.error(e));
      }

      if (walletReserved) {
        await walletService.releaseReservation(userId, amountForRollback).catch(e => console.error('Release reservation error:', e));
        walletReserved = false;
      }

      notificationService.sendRechargeFailed({
        userId,
        transactionId: orderId,
        orderId,
        operator: String(operatorId || 'Operator'),
        amount,
        number: mobileNumber,
        reason: errorMsg,
      });

      return res.status(statusCode).json({
        success: false,
        code: step === "MPIN Validation" ? "INVALID_MPIN" : (step === "Payload Validation" ? "INVALID_PAYLOAD" : "RECHARGE_FAILED"),
        message: errorMsg,
        error: errorMsg,
        reason: errorMsg,
        failureReason: errorMsg,
        step,
        details,
        data: {
          transactionId: orderId,
          referenceId: orderId,
          operatorRef: 'N/A',
          status: 'failed',
          amountPaise: amount * 100,
          mobileNumber: mobileNumber,
          operatorName: String(operatorId || 'Operator').toUpperCase(),
          timestamp: transaction ? transaction.createdAt : new Date(),
          failureReason: errorMsg,
        }
      });
    };

    // Step 3: BEFORE payload validation
    console.log(`[${new Date().toISOString()}] [3] BEFORE payload validation:`, { mobileNumber, amount, amountPaise, operatorId, serviceType: req.body.serviceType });

    if (!mobileNumber || mobileNumber === 'N/A' || !amount || amount <= 0 || !operatorId) {
      return await handlePreCheckFailure("Payload Validation", "Missing or invalid required fields", 400, { mobileNumber, amount, operatorId });
    }

    // Step 4: AFTER payload validation
    console.log(`[${new Date().toISOString()}] [4] AFTER payload validation: PASS`);

    // Wallet MPIN or Biometric Payment Token Validation (Required ONLY if paymentMode is wallet)
    if (String(paymentMode || 'wallet').toLowerCase() === 'wallet') {
      const biometricAuthToken = req.body.biometricAuthToken;
      if (biometricAuthToken) {
        const { verifyBiometricPaymentToken } = require('./walletMpinController');
        const isBioValid = await verifyBiometricPaymentToken({ token: biometricAuthToken, userId });
        if (!isBioValid) {
          return await handlePreCheckFailure("Biometric Validation", "Invalid or expired biometric payment authorization. Please use Wallet MPIN.", 401);
        }
      } else {
        const inputMpin = req.body.walletMpin || mpin;
        if (!inputMpin) {
          return await handlePreCheckFailure("MPIN Validation", "Missing Wallet MPIN", 400);
        }
        const isMatch = await req.user.matchMpin(inputMpin);
        if (!isMatch) {
          return await handlePreCheckFailure("MPIN Validation", "Invalid Wallet MPIN", 400);
        }
      }
    }

    // Step 5: AFTER MPIN validation
    console.log(`[${new Date().toISOString()}] [5] AFTER MPIN validation: PASS`);

    // Resolve Provider Mapping
    let operator;
    if (mongoose.Types.ObjectId.isValid(operatorId)) {
      operator = await ProviderOperator.findById(operatorId);
    }

    if (!operator) {
      const codeLookup = String(operatorId || '').toUpperCase().trim();
      operator = await ProviderOperator.findOne({ code: codeLookup, provider: 'A1Topup' });
    }

    if (!operator) {
      const slug = String(operatorId || '').toLowerCase().trim();
      const legacyMap = {
        'jio': 'RC', 'reliance jio': 'RC', 'jio-topup': 'RC', 'jio_topup': 'RC', 'jio topup': 'RC',
        'airtel': 'A', 'airtel-topup': 'A', 'airtel_topup': 'A', 'airtel topup': 'A',
        'vi': 'V', 'vodafone': 'V', 'idea': 'V', 'vi-topup': 'V', 'vi_topup': 'V', 'vi topup': 'V',
        'bsnl': 'BT', 'bsnl-topup': 'BT', 'bsnl topup': 'BT', 'bsnl_topup': 'BT', 'bsnl-special': 'BR', 'bsnl special': 'BR',
        'dth_tata': 'TTV', 'tata sky': 'TTV', 'tatasky': 'TTV',
        'dth_airtel': 'ATV', 'airtel dth': 'ATV',
        'dth_dish': 'DTV', 'dish tv': 'DTV',
        'sun direct': 'STV', 'dth_sun': 'STV',
        'videocon': 'd2h', 'd2h': 'd2h', 'dth_d2h': 'd2h'
      };
      const mappedCode = legacyMap[slug];
      if (mappedCode) {
        operator = await ProviderOperator.findOne({ code: mappedCode, provider: 'A1Topup' });
      }
    }

    if (!operator && req.body.operatorName) {
      const firstWord = String(req.body.operatorName).trim().split(' ')[0];
      operator = await ProviderOperator.findOne({ name: new RegExp(firstWord, 'i'), provider: 'A1Topup' });
    }

    if (!operator || !operator.status) {
      return await handlePreCheckFailure("Operator Validation", `Invalid or disabled operator ID '${operatorId}'`, 400, { operatorId });
    }

    // Update names now that operator is resolved
    globalTransaction.operatorName = req.body.operatorName || operator.name;
    globalTransaction.description = `Recharge for ${mobileNumber} - ${globalTransaction.operatorName}`;
    await globalTransaction.save();

    // Step 7: AFTER operator lookup
    console.log(`[${new Date().toISOString()}] [7] AFTER operator lookup: PASS`, { name: operator.name, code: operator.code, serviceType: operator.serviceType });

    let circle;
    if (circleId && mongoose.Types.ObjectId.isValid(circleId)) {
      circle = await ProviderCircle.findById(circleId);
    } else {
      circle = await ProviderCircle.findOne({ code: '4', provider: 'A1Topup' });
      if (!circle) circle = await ProviderCircle.findOne({ status: true });
    }

    let operatorCode = operator.code;
    const circleCode = circle ? circle.code : '4';

    const isDthService = (operator.serviceType && operator.serviceType.toUpperCase() === 'DTH') ||
      ['dth_tata', 'dth_airtel', 'dth_dish', 'dth_videocon', 'dth_sun'].includes(String(operatorId).toLowerCase()) ||
      req.body.serviceType === 'dth';

    const transactionService = isDthService ? 'dth' : (req.body.serviceType || 'mobile_recharge');

    if (isDthService) {
      const dthMappingService = require('../services/dthMapping.service');
      try {
        operatorCode = dthMappingService.getA1DthOperatorCode(operator);
      } catch (mapErr) {
        return await handlePreCheckFailure("DTH Operator Mapping", mapErr.message, 400, { operatorId, operatorName: operator.name });
      }
    }

    // Step 8: Centralized Operator & Plan Type Provider Code Resolution
    const providerOperatorCode = resolveProviderOperatorCode({
      operator,
      operatorId,
      operatorName: req.body.operatorName,
      planType,
      selectedCategory,
      planName,
      providerOperatorCode: reqProviderOpCode,
    });

    if (!isDthService) {
      operatorCode = providerOperatorCode;
    }

    // TASK 10 — PREVENT REGRESSION VALIDATION
    const isBsnl = isBsnlOperator(operator?.name, operatorId, operatorCode);
    const normPlanType = String(planType || '').toUpperCase().trim();
    if (isBsnl) {
      if ((normPlanType === 'STV' || reqProviderOpCode === 'BR') && providerOperatorCode !== 'BR') {
        return await handlePreCheckFailure(
          "Operator Code Validation",
          `Invalid provider operator code for BSNL STV. Expected BR but got ${providerOperatorCode}`,
          400,
          { selectedPlanType: planType, providerOperatorCode }
        );
      }
      if ((normPlanType === 'TOPUP' || reqProviderOpCode === 'BT') && providerOperatorCode !== 'BT') {
        return await handlePreCheckFailure(
          "Operator Code Validation",
          `Invalid provider operator code for BSNL TOPUP. Expected BT but got ${providerOperatorCode}`,
          400,
          { selectedPlanType: planType, providerOperatorCode }
        );
      }
    }

    // Server-side calculation of commission and net payable amount
    const payableDetails = await calculateRechargePayableHelper({
      serviceType: transactionService,
      operatorCode,
      operatorName: operator ? operator.name : (req.body.operatorName || ''),
      amount,
      userId,
      planType,
      accountType: req.user?.accountType || 'BUSINESS',
    });

    const grossAmountPaise = payableDetails.grossAmountPaise;
    const commissionAmountPaise = payableDetails.commissionAmountPaise;
    const netPayablePaise = payableDetails.netPayablePaise;

    const commissionAmount = payableDetails.commissionAmount;
    const payableAmount = payableDetails.payableAmount;

    transaction.accountType = payableDetails.accountType;
    transaction.commissionRecordId = payableDetails.commissionRecordId;
    transaction.commissionPercent = payableDetails.commissionPercentage;
    transaction.grossAmountPaise = grossAmountPaise;
    transaction.commissionAmountPaise = commissionAmountPaise;
    transaction.netPayablePaise = netPayablePaise;
    transaction.reservedAmountPaise = netPayablePaise;
    transaction.amount = payableDetails.rechargeAmount;
    transaction.commissionAmount = commissionAmount;
    transaction.payableAmount = payableAmount;
    transaction.reservedAmount = payableAmount;
    await transaction.save();

    if (globalTransaction) {
      globalTransaction.accountType = payableDetails.accountType;
      globalTransaction.commissionRecordId = payableDetails.commissionRecordId;
      globalTransaction.amountPaise = grossAmountPaise;
      globalTransaction.payableAmountPaise = netPayablePaise;
      globalTransaction.commissionEarnedPaise = commissionAmountPaise;
      await globalTransaction.save();
    }

    const isWalletPayment = String(paymentMode || 'wallet').toLowerCase() === 'wallet';

    if (isWalletPayment) {
      amountForRollback = netPayablePaise;
      try {
        await walletService.reserveWalletAmount({
          userId,
          netPayablePaise,
          orderId,
        });
        walletReserved = true;

        notificationService.notifyWalletDebit({
          userId,
          amount,
          payableAmount,
          reason: `Recharge for ${mobileNumber}`,
          referenceId: orderId
        });
      } catch (resErr) {
        return await handlePreCheckFailure("Wallet Reservation", resErr.message, 400, { shortfallPaise: resErr.shortfallPaise });
      }
    } else {
      console.log(`[RECHARGE PAYMENT] paymentMethod=${paymentMode.toUpperCase()} — Skipping wallet balance validation & wallet reservation.`);
    }

    // Step 6: AFTER wallet reservation
    console.log(`[${new Date().toISOString()}] [6] AFTER wallet reservation: PASS (amount=${amount}, payableAmount=${payableAmount})`);
    transaction.operatorCode = operatorCode;
    transaction.circleCode = circleCode;
    transaction.providerOperatorCode = providerOperatorCode;
    transaction.planId = planId || null;
    transaction.planName = planName || null;
    transaction.planType = planType || null;
    transaction.internalOperatorId = operatorId || null;
    transaction.internalOperatorName = operator ? operator.name : (req.body.operatorName || null);
    await transaction.save();

    globalTransaction.status = 'pending';
    globalTransaction.service = transactionService;
    await globalTransaction.save();

    // Call Central Unified A1Topup Execution Engine
    const providerResponse = await dispatchA1TopupRecharge({ transaction, globalTransaction, userId });

    const statusLower = transaction.status.toLowerCase();
    const isSuccess = statusLower === 'success';
    const isProcessing = statusLower === 'processing' || statusLower === 'pending' || statusLower === 'initiated' || statusLower === 'queued';

    return res.status(200).json({
      success: isSuccess || isProcessing,
      message: isSuccess
        ? 'Recharge executed successfully'
        : (isProcessing ? 'Recharge is currently processing' : (transaction.failureReason || 'Recharge failed at operator')),
      data: {
        transactionId: transaction.orderId,
        referenceId: transaction.orderId,
        operatorRef: providerResponse.operatorReference || providerResponse.providerTransactionId || 'N/A',
        status: statusLower,
        amountPaise: Math.round(transaction.amount * 100),
        commissionAmountPaise: Math.round(transaction.commissionAmount * 100),
        payableAmountPaise: Math.round(transaction.payableAmount * 100),
        mobileNumber: transaction.mobileNumber,
        operatorName: transaction.internalOperatorName || 'Operator',
        timestamp: transaction.completedAt || new Date(),
        failureReason: isProcessing ? null : (transaction.failureReason || null),
      },
    });

  } catch (error) {
    console.error("STEP ERROR: Catch Block in executeRecharge", error);
    const errorMsg = error.message || 'Internal server error';

    // GUARD: If transaction is already SUCCESS or PENDING, NEVER mark it as FAILED!
    if (transaction && (transaction.status === 'SUCCESS' || transaction.status === 'PENDING')) {
      console.warn(`[RECHARGE CATCH GUARD] Transaction ${orderId} is already ${transaction.status}. Suppressing failure fallback.`);
      const statusLower = transaction.status.toLowerCase();
      return res.status(200).json({
        success: true,
        message: statusLower === 'success' ? 'Recharge successful' : 'Recharge pending verification',
        data: {
          transactionId: transaction.orderId,
          referenceId: transaction.orderId,
          operatorRef: transaction.operatorReference || transaction.providerTransactionId || 'Processing...',
          status: statusLower,
          amountPaise: (transaction.amount || 0) * 100,
          mobileNumber: transaction.mobileNumber,
          operatorName: String(transaction.internalOperatorName || 'OPERATOR').toUpperCase(),
          timestamp: transaction.createdAt,
        }
      });
    }

    if (transaction && typeof transaction.save === 'function') {
      transaction.status = 'FAILED';
      transaction.failureReason = errorMsg;
      transaction.completedAt = new Date();
      try { await transaction.save(); } catch (e) { console.error(e); }
    }

    if (globalTransaction && typeof globalTransaction.save === 'function') {
      globalTransaction.status = 'failed';
      globalTransaction.failureReason = errorMsg;
      globalTransaction.completedAt = new Date();
      try { await globalTransaction.save(); } catch (e) { console.error(e); }
    }

    if (walletReserved) {
      try { await walletService.releaseReservation(req.user._id, amountForRollback); } catch (e) { console.error(e); }
      walletReserved = false;
    }

    console.log(`[TXN UPDATED FAILED] orderId=${orderId}, failureReason=${errorMsg}`);

    return res.status(400).json({
      success: false,
      code: "RECHARGE_FAILED",
      message: errorMsg,
      error: errorMsg,
      step: "Exception Catch Block",
      details: error.stack,
      data: {
        transactionId: orderId,
        referenceId: orderId,
        operatorRef: 'N/A',
        status: 'failed',
        amountPaise: (amount || 0) * 100,
        mobileNumber: mobileNumber,
        operatorName: 'OPERATOR',
        timestamp: transaction ? transaction.createdAt : new Date(),
        failureReason: errorMsg,
      }
    });
  }
};

// @desc    Check status of a recharge transaction
// @route   GET /api/recharge/status/:orderId
// @access  Private
const checkStatus = async (req, res, next) => {
  try {
    const { orderId } = req.params;
    const userId = req.user._id;

    // Admin can check any status, Retailer can only check their own
    const query = { orderId };
    if (req.user.role !== 'admin') {
      query.userId = userId;
    }

    const transaction = await RechargeTransaction.findOne(query);

    if (!transaction) {
      res.status(404);
      throw new Error('Transaction not found');
    }

    if (!transaction.providerTransactionId && !transaction.orderId) {
      res.status(400);
      throw new Error('No valid transaction ID associated with this order.');
    }

    if (!transaction.providerRequestSent && (transaction.paymentMethod === 'RAZORPAY_UPI' || transaction.paymentMethod === 'RAZORPAY' || transaction.razorpayPaymentId)) {
      console.log(`[STATUS CHECK RECOVERY] Executing missing A1Topup recharge for order ${transaction.orderId}`);
      const providerResp = await dispatchA1TopupRecharge({
        transaction,
        globalTransaction: await Transaction.findOne({ referenceId: orderId }),
        userId: transaction.userId,
      });

      return res.status(200).json({
        success: providerResp.status !== 'FAILED',
        data: {
          status: providerResp.status,
          orderId: transaction.orderId,
          internalOperator: transaction.internalOperatorName || transaction.operatorId,
          providerOperatorCode: transaction.providerOperatorCode || transaction.operatorCode,
          planType: transaction.planType || 'N/A',
          amount: transaction.amount,
          circle: transaction.circleCode,
          providerTransactionId: providerResp.providerTransactionId || transaction.providerTransactionId,
          message: providerResp.message || 'Status retrieved',
        },
      });
    }

    const statusResponse = await a1TopupProvider.status(transaction.orderId);
    const normalized = normalizeStatus(statusResponse.status);

    // If status changed to SUCCESS from a non-terminal status, run commission/ledger & DB sync
    if (normalized.canonical === 'SUCCESS') {
      const now = new Date();
      const updated = await RechargeTransaction.findOneAndUpdate(
        { _id: transaction._id, status: { $in: ['PENDING', 'PROCESSING', 'RECHARGE_PROCESSING', 'INITIATED', 'SUBMITTED', 'PAYMENT_SUCCESS'] } },
        { $set: { status: 'SUCCESS', providerStatus: 'SUCCESS', operatorReference: statusResponse.operatorReference || transaction.operatorReference, providerTransactionId: statusResponse.providerTransactionId || transaction.providerTransactionId, completedAt: now } }
      );
      if (updated) {
        // Deduct Wallet ONLY IF WALLET PAYMENT
        if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
          await walletService.commitReservation(transaction.userId, transaction.payableAmount || transaction.amount).catch(() => {});
          await ledgerService.logTransaction({
            userId: transaction.userId,
            type: 'DEBIT',
            amount: transaction.payableAmount || transaction.amount,
            referenceType: 'RECHARGE',
            referenceId: transaction._id,
            description: `Recharge for ${transaction.mobileNumber} - Order ID: ${transaction.orderId}`,
          }).catch(() => {});
        }

        // Calculate & Credit Commission safely and idempotently
        await processSuccessCommission({
          transaction,
          globalTransaction: null,
          userId: transaction.userId,
          orderId: transaction.orderId,
          mobileNumber: transaction.mobileNumber,
          operator: { name: transaction.internalOperatorName || transaction.operatorName },
          operatorCode: transaction.providerOperatorCode || transaction.operatorCode,
          amount: transaction.amount,
          planType: transaction.planType,
          serviceType: 'mobile',
        });

        // Always update global Transaction model
        await Transaction.updateOne({ referenceId: transaction.orderId }, {
          status: 'success',
          apiReference: statusResponse.providerTransactionId || transaction.providerTransactionId,
          completedAt: now,
        });

        notificationService.sendRechargeSuccess({
          userId: transaction.userId,
          transactionId: statusResponse.providerTransactionId || transaction.orderId,
          orderId: transaction.orderId,
          amount: transaction.amount,
          number: transaction.mobileNumber,
          isUpdateFromPending: true,
        });
      }

    } else if (normalized.canonical === 'FAILED') {
      const now = new Date();
      const updated = await RechargeTransaction.findOneAndUpdate(
        { _id: transaction._id, status: { $in: ['PENDING', 'PROCESSING', 'RECHARGE_PROCESSING', 'INITIATED', 'SUBMITTED'] } },
        { $set: { status: 'FAILED', providerStatus: 'FAILED', failureReason: statusResponse.message, completedAt: now } }
      );
      if (updated) {
        if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
          try {
            await walletService.releaseReservation(transaction.userId, transaction.payableAmount || transaction.amount);
          } catch (walletError) {
            console.error(`[checkStatus] Critical Wallet Error for ${transaction.orderId}:`, walletError.message);
          }
        } else if (transaction.razorpayPaymentId) {
          try {
            const razorpay = getRazorpayInstance();
            const payablePaise = Math.round((transaction.payableAmount || transaction.amount) * 100);
            await razorpay.payments.refund(transaction.razorpayPaymentId, {
              amount: payablePaise,
              notes: { reason: 'Recharge failed at provider (status check)', orderId: transaction.orderId },
            });
          } catch (rfErr) {
            console.error(`[checkStatus Razorpay Refund Error] ${transaction.razorpayPaymentId}:`, rfErr.message);
          }
        }

        await Transaction.updateOne({ referenceId: transaction.orderId }, {
          status: 'failed',
          apiReference: statusResponse.providerTransactionId || transaction.providerTransactionId,
          completedAt: now,
        });

        notificationService.sendRechargeFailed({
          userId: transaction.userId,
          transactionId: statusResponse.providerTransactionId || transaction.orderId,
          orderId: transaction.orderId,
          amount: transaction.amount,
          number: transaction.mobileNumber,
          reason: statusResponse.message || 'Operator rejected the recharge.',
        });
      }
    }

    // Refetch current transaction status to return authoritative state
    const latestTx = await RechargeTransaction.findOne({ orderId: transaction.orderId }).lean();

    res.status(200).json({
      success: true,
      data: {
        ...statusResponse,
        orderId: transaction.orderId,
        internalOperator: transaction.internalOperatorName || transaction.operatorId,
        providerOperatorCode: transaction.providerOperatorCode || transaction.operatorCode,
        planType: transaction.planType || 'N/A',
        amount: transaction.amount,
        circle: transaction.circleCode,
        providerTransactionId: statusResponse.providerTransactionId || transaction.providerTransactionId,
        providerStatus: latestTx ? latestTx.status : statusResponse.status,
        status: latestTx ? latestTx.status : statusResponse.status,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Handle asynchronous callback/webhook from provider
// @route   POST /api/recharge/callback
// @access  Public (Provider)
const providerCallback = async (req, res, next) => {
  try {
    const data = Object.keys(req.body).length > 0 ? req.body : req.query;
    const { txid, txnid, status, opid, message, orderid, client_id } = data;

    const actualTxId = txid || txnid;
    const actualOrderId = orderid || client_id;

    if (!actualTxId && !actualOrderId) {
      return res.status(400).send('Invalid payload');
    }

    const query = {};
    if (actualOrderId) query.orderId = actualOrderId;
    else if (actualTxId) query.providerTransactionId = actualTxId;

    const transaction = await RechargeTransaction.findOne(query);

    if (!transaction) {
      return res.status(404).send('Transaction not found');
    }

    if (transaction.status === 'SUCCESS' || transaction.status === 'FAILED') {
      return res.status(200).send('OK');
    }

    const norm = normalizeStatus(status);

    if (norm.canonical === 'SUCCESS') {
      const updated = await RechargeTransaction.findOneAndUpdate(
        { _id: transaction._id, status: { $in: ['PENDING', 'PROCESSING', 'RECHARGE_PROCESSING', 'INITIATED', 'SUBMITTED'] } },
        { $set: { status: 'SUCCESS', providerStatus: 'SUCCESS', operatorReference: opid || transaction.operatorReference } }
      );
      if (!updated) return res.status(200).send('OK');

      if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
        await walletService.commitReservation(transaction.userId, transaction.payableAmount || transaction.amount).catch(() => {});
        await ledgerService.logTransaction({
          userId: transaction.userId,
          type: 'DEBIT',
          amount: transaction.payableAmount || transaction.amount,
          referenceType: 'RECHARGE',
          referenceId: transaction._id,
          description: `Recharge for ${transaction.mobileNumber} - Order ID: ${transaction.orderId}`,
        }).catch(() => {});
      }

      await processSuccessCommission({
        transaction,
        globalTransaction: null,
        userId: transaction.userId,
        orderId: transaction.orderId,
        mobileNumber: transaction.mobileNumber,
        operator: { name: transaction.internalOperatorName || transaction.operatorName },
        operatorCode: transaction.providerOperatorCode || transaction.operatorCode,
        amount: transaction.amount,
        planType: transaction.planType,
        serviceType: 'mobile',
      });

      await Transaction.updateOne({ referenceId: transaction.orderId }, {
        status: 'success',
        apiReference: actualTxId || transaction.providerTransactionId,
      });

      notificationService.sendRechargeSuccess({
        userId: transaction.userId,
        transactionId: actualTxId || transaction.orderId,
        orderId: transaction.orderId,
        amount: transaction.amount,
        number: transaction.mobileNumber,
        isUpdateFromPending: true,
      });
    } else if (norm.canonical === 'FAILED') {
      const updated = await RechargeTransaction.findOneAndUpdate(
        { _id: transaction._id, status: { $in: ['PENDING', 'PROCESSING', 'RECHARGE_PROCESSING', 'INITIATED', 'SUBMITTED'] } },
        { $set: { status: 'FAILED', providerStatus: 'FAILED', failureReason: message || 'Failed at provider end' } }
      );
      if (!updated) return res.status(200).send('OK');

      if (transaction.paymentMethod === 'WALLET' || transaction.paymentMethod === 'wallet') {
        try {
          await walletService.releaseReservation(transaction.userId, transaction.payableAmount || transaction.amount);
        } catch (walletError) {
          console.error(`[Webhook] Critical Wallet Error for ${transaction.orderId}:`, walletError.message);
        }
      }

      await Transaction.updateOne({ referenceId: transaction.orderId }, {
        status: 'failed',
        apiReference: actualTxId || transaction.providerTransactionId,
      });

      notificationService.sendRechargeFailed({
        userId: transaction.userId,
        transactionId: actualTxId || transaction.orderId,
        orderId: transaction.orderId,
        amount: transaction.amount,
        number: transaction.mobileNumber,
        reason: message || 'Operator rejected the recharge.',
      });
    }
    res.status(200).send('OK');

  } catch (error) {
    console.error('Webhook Error:', error.message);
    res.status(500).send('Internal Server Error');
  }
};

module.exports = {
  checkProviderHealth,
  checkProviderBalance,
  getOperators,
  getPlans,
  calculateRechargePayableHelper,
  calculateRechargePayable,
  processSuccessCommission,
  createRazorpayRechargeOrder,
  verifyRazorpayRechargePayment,
  dispatchA1TopupRecharge,
  executeRecharge,
  checkStatus,
  providerCallback,
};
