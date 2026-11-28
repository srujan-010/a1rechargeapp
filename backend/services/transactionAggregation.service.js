const Transaction = require('../models/Transaction');
const RechargeTransaction = require('../models/RechargeTransaction');
const WalletLedger = require('../models/WalletLedger');
const { buildFallbackReadableRef } = require('./referenceGenerator.service');

/**
 * Normalizes title for transaction based on service and operator
 */
const getTransactionTitle = (serviceType, operatorName) => {
  const s = String(serviceType || '').toLowerCase();
  if (s === 'mobile_recharge' || s === 'mobile') return 'Mobile Recharge';
  if (s === 'dth') return 'DTH Recharge';
  if (s === 'wallet_topup') return 'Wallet Top-up';
  if (s === 'admin_credit') return 'Admin Credit';
  if (s === 'admin_debit') return 'Admin Debit';
  if (s === 'commission') return 'Commission Credit';
  if (s === 'refund') return 'Refund';
  if (s === 'dmt') return 'Money Transfer (DMT)';
  if (s === 'bbps' || s === 'electricity') return 'Electricity Bill';
  if (s === 'water') return 'Water Bill';
  if (s === 'gas') return 'Gas Bill';
  if (s === 'fastag') return 'FASTag Recharge';
  return operatorName ? `${operatorName} Service` : 'Transaction';
};

/**
 * Aggregates and correlates transactions from RechargeTransaction, Transaction, and WalletLedger
 * into a single canonical customer-facing transaction list.
 *
 * Rules:
 * 1. Exactly ONE card for each customer recharge.
 * 2. Associated internal WalletLedger settlement entries (referenceType: 'RECHARGE' or 'HOLD_RELEASE')
 *    are linked to the canonical recharge to provide exact historical opening/closing balances
 *    and net debit amounts, and are NEVER emitted as separate cards.
 * 3. Wallet-funded recharges display the NET WALLET DEBIT (e.g. ₹184.07) as their amount,
 *    not the gross recharge amount (e.g. ₹185.00).
 * 4. Gross amount and retailer commission remain available for receipt calculations.
 * 5. Independent transactions (UPI top-ups, admin credits, admin debits, refunds, DMT, BBPS)
 *    remain independently visible with their respective before/after balances.
 * 6. Internal ledger entries and MongoDB records are completely preserved for accounting and audit.
 */
const aggregateCustomerFacingTransactions = async ({ userId, type, days, page = 1, limit = 20 }) => {
  const userIds = [userId];
  if (userId && typeof userId.toString === 'function') {
    userIds.push(userId.toString());
  }

  const baseQuery = { userId: { $in: userIds } };

  if (days && !isNaN(Number(days))) {
    const daysNum = Number(days);
    const startDate = new Date();
    startDate.setDate(startDate.getDate() - daysNum);
    baseQuery.createdAt = { $gte: startDate };
  }

  const txQuery = { ...baseQuery };

  // 1. Fetch from all three data sources concurrently
  const [globalTxns, rechargeTxns, ledgerEntries] = await Promise.all([
    Transaction.find(txQuery).sort({ createdAt: -1 }).lean().maxTimeMS(4000),
    RechargeTransaction.find(baseQuery).sort({ createdAt: -1 }).lean().maxTimeMS(4000),
    WalletLedger.find(baseQuery).sort({ createdAt: -1 }).lean().maxTimeMS(4000),
  ]);

  // 2. Build correlation lookup maps
  const ledgersById = new Map();
  const ledgersByRefId = new Map();
  const rechargeSettlementLedgers = [];
  const holdReleaseLedgers = [];

  for (const l of ledgerEntries) {
    const lId = String(l._id);
    ledgersById.set(lId, l);

    if (l.referenceId != null) {
      const refStr = String(l.referenceId);
      if (!ledgersByRefId.has(refStr)) {
        ledgersByRefId.set(refStr, []);
      }
      ledgersByRefId.get(refStr).push(l);
    }

    if (l.referenceType === 'RECHARGE') {
      rechargeSettlementLedgers.push(l);
    } else if (l.referenceType === 'HOLD_RELEASE') {
      holdReleaseLedgers.push(l);
    }
  }

  const globalTxnsByOrderId = new Map();
  for (const gt of globalTxns) {
    const ref = gt.referenceId || gt.referenceNumber || gt.orderId;
    if (ref) {
      globalTxnsByOrderId.set(String(ref), gt);
    }
  }

  const rechargesByOrderId = new Map();
  for (const rt of rechargeTxns) {
    if (rt.orderId) {
      rechargesByOrderId.set(String(rt.orderId), rt);
    }
  }

  // Sets to track consumed records to prevent duplicate presentation
  const consumedLedgerIds = new Set();
  const consumedGlobalTxIds = new Set();
  const consumedOrderIds = new Set();

  const aggregated = [];

  // Helper to find the linked WalletLedger settlement entry for a recharge
  const findLinkedSettlementLedger = (orderId, rechargeDoc) => {
    // Strategy A: Direct link via walletDebitLedgerId on RechargeTransaction
    if (rechargeDoc && rechargeDoc.walletDebitLedgerId) {
      const l = ledgersById.get(String(rechargeDoc.walletDebitLedgerId));
      if (l) return l;
    }

    // Strategy B: Match by RechargeTransaction MongoDB _id in ledgersByRefId
    if (rechargeDoc && rechargeDoc._id) {
      const matches = ledgersByRefId.get(String(rechargeDoc._id)) || [];
      const settlement = matches.find(m => m.referenceType === 'RECHARGE' && m.transactionType === 'DEBIT');
      if (settlement) return settlement;
    }

    // Strategy C: Match by canonical orderId in ledgersByRefId
    if (orderId) {
      const matches = ledgersByRefId.get(String(orderId)) || [];
      const settlement = matches.find(m => m.referenceType === 'RECHARGE' && m.transactionType === 'DEBIT');
      if (settlement) return settlement;
    }

    // Strategy D: Match in rechargeSettlementLedgers by description or remark containing orderId
    if (orderId) {
      const settlement = rechargeSettlementLedgers.find(l => {
        const desc = String(l.description || '') + String(l.remark || '');
        return desc.includes(orderId);
      });
      if (settlement) return settlement;
    }

    return null;
  };

  // Helper to mark any hold release ledgers associated with this recharge as consumed
  const consumeLinkedHoldRelease = (orderId, rechargeDoc) => {
    for (const hl of holdReleaseLedgers) {
      const refStr = String(hl.referenceId || '');
      const desc = String(hl.description || '') + String(hl.remark || '');
      const matchesId = rechargeDoc && rechargeDoc._id && refStr === String(rechargeDoc._id);
      const matchesOrder = orderId && (refStr === String(orderId) || desc.includes(orderId));
      if (matchesId || matchesOrder) {
        consumedLedgerIds.add(String(hl._id));
      }
    }
  };

  // 3. Process All Canonical Recharges
  // Combine all distinct orderIds from RechargeTransaction and Transaction (where service is recharge)
  const allRechargeOrderIds = new Set();
  for (const rt of rechargeTxns) {
    if (rt.orderId) allRechargeOrderIds.add(String(rt.orderId));
  }
  for (const gt of globalTxns) {
    const s = String(gt.service || '').toLowerCase();
    const isRechargeService = s === 'mobile_recharge' || s === 'mobile' || s === 'dth';
    const ref = gt.referenceId || gt.referenceNumber || gt.orderId;
    if (isRechargeService && ref) {
      allRechargeOrderIds.add(String(ref));
    }
  }

  for (const orderId of allRechargeOrderIds) {
    if (consumedOrderIds.has(orderId)) continue;

    const r = rechargesByOrderId.get(orderId);
    const t = globalTxnsByOrderId.get(orderId);

    if (t) consumedGlobalTxIds.add(String(t._id));
    consumedOrderIds.add(orderId);

    // Find linked settlement ledger
    const linkedLedger = findLinkedSettlementLedger(orderId, r);
    if (linkedLedger) {
      consumedLedgerIds.add(String(linkedLedger._id));
    }
    consumeLinkedHoldRelease(orderId, r);

    // Determine payment method: WALLET vs UPI
    const rawMethod = String(r?.paymentMethod || t?.paymentMethod || 'WALLET').toUpperCase();
    const isWallet = rawMethod === 'WALLET';
    const paymentMethodDisplay = isWallet ? 'WALLET' : (rawMethod.includes('UPI') || rawMethod.includes('RAZORPAY') ? 'RAZORPAY_UPI' : rawMethod);

    // Monetary values in integer paise
    const grossPaise = Math.round(
      r?.grossAmountPaise ||
      (r?.amount != null ? r.amount * 100 : 0) ||
      t?.amountPaise ||
      (t?.amount != null ? t.amount * 100 : 0) ||
      0
    );

    const commissionPaise = Math.round(
      r?.commissionAmountPaise ||
      (r?.commissionAmount != null ? r.commissionAmount * 100 : 0) ||
      t?.commissionEarnedPaise ||
      (t?.commission != null ? t.commission * 100 : 0) ||
      0
    );

    let netDebitPaise;
    if (isWallet) {
      if (linkedLedger && linkedLedger.amountPaise != null) {
        netDebitPaise = Math.round(linkedLedger.amountPaise);
      } else if (r?.netPayablePaise != null && r.netPayablePaise > 0) {
        netDebitPaise = Math.round(r.netPayablePaise);
      } else if (r?.payableAmount != null && r.payableAmount > 0) {
        netDebitPaise = Math.round(r.payableAmount * 100);
      } else if (t?.payableAmountPaise != null && t.payableAmountPaise > 0) {
        netDebitPaise = Math.round(t.payableAmountPaise);
      } else {
        netDebitPaise = Math.max(0, grossPaise - commissionPaise);
      }
    } else {
      // Non-wallet (UPI): no wallet debit
      netDebitPaise = grossPaise;
    }

    // Customer-facing display amount:
    // For wallet recharges, this is the NET WALLET DEBIT (e.g. 18407 paise = ₹184.07).
    // For UPI recharges, this is the amount paid via UPI (grossPaise).
    const displayAmountPaise = isWallet ? netDebitPaise : grossPaise;

    // Authoritative historical wallet balances
    let balanceAfterPaise = null;
    let balanceBeforePaise = null;
    if (isWallet && linkedLedger) {
      if (linkedLedger.balanceAfterPaise != null) {
        balanceAfterPaise = Math.round(linkedLedger.balanceAfterPaise);
      }
      if (linkedLedger.previousBalancePaise != null) {
        balanceBeforePaise = Math.round(linkedLedger.previousBalancePaise);
      }
    } else if (isWallet && t?.closingBalancePaise != null) {
      balanceAfterPaise = Math.round(t.closingBalancePaise);
    }

    // Authoritative Status
    const rawStatus = String(r?.status || t?.status || 'pending').toLowerCase();
    let normalizedStatus = 'pending';
    if (rawStatus === 'success' || rawStatus === 'completed') {
      normalizedStatus = 'success';
    } else if (rawStatus === 'failed') {
      normalizedStatus = 'failed';
    } else if (rawStatus === 'reversed' || rawStatus === 'refunded') {
      normalizedStatus = 'reversed';
    } else if (rawStatus === 'processing' || rawStatus === 'recharge_processing' || rawStatus === 'initiated' || rawStatus === 'payment_pending') {
      normalizedStatus = 'processing';
    }

    const serviceType = (r?.serviceType === 'dth' || t?.service === 'dth') ? 'dth' : 'mobile_recharge';
    const operatorName = r?.internalOperatorName || r?.operatorCode || t?.operatorName || 'Operator';
    const mobileNumber = r?.mobileNumber || t?.mobileNumber || t?.customerIdentifier || t?.recipientName || '';
    const title = serviceType === 'dth' ? 'DTH Recharge' : 'Mobile Recharge';

    const createdAt = r?.createdAt || t?.createdAt || (linkedLedger ? linkedLedger.createdAt : new Date());
    const completedAt = r?.completedAt || r?.updatedAt || t?.completedAt || t?.updatedAt || createdAt;

    const providerRef = r?.providerTransactionId || r?.operatorReference || t?.providerTransactionId || t?.apiReference || null;

    aggregated.push({
      id: String(r?._id || t?._id || `RCH_${orderId}`),
      type: 'debit',
      serviceType,
      operatorName,
      operatorId: r?.operatorCode || t?.operatorId || null,
      transactionTitle: title,
      customerIdentifier: mobileNumber,
      // Main customer-facing amount (Net Wallet Debit for wallet recharges)
      amount: displayAmountPaise,
      amountPaise: displayAmountPaise,
      // Transparent calculation breakdown
      grossAmountPaise: grossPaise,
      grossAmount: grossPaise,
      netDebitPaise: netDebitPaise,
      commission: commissionPaise,
      commissionEarnedPaise: commissionPaise,
      // Authoritative historical balance snapshots
      closingBalancePaise: balanceAfterPaise,
      balanceAfterPaise: balanceAfterPaise,
      openingBalancePaise: balanceBeforePaise,
      previousBalancePaise: balanceBeforePaise,
      status: normalizedStatus,
      createdAt: (createdAt instanceof Date ? createdAt : new Date(createdAt)).toISOString(),
      completedAt: (completedAt instanceof Date ? completedAt : new Date(completedAt)).toISOString(),
      updatedAt: (completedAt instanceof Date ? completedAt : new Date(completedAt)).toISOString(),
      paymentMethod: paymentMethodDisplay,
      referenceNumber: orderId,
      referenceId: orderId,
      clientOrderId: orderId,
      apiReference: providerRef || '',
      providerTransactionId: providerRef,
      failureReason: r?.failureReason || t?.failureReason || null,
      providerMessage: r?.providerMessage || t?.providerMessage || null,
      description: `Recharge for ${mobileNumber} - ${operatorName}`,
      walletLedgerEntryId: linkedLedger ? String(linkedLedger._id) : null,
      rechargeTransactionId: r ? String(r._id) : null,
    });
  }

  // 4. Process Non-Recharge Global Transactions (DMT, BBPS, manual admin operations, legacy entries)
  for (const t of globalTxns) {
    const tId = String(t._id);
    if (consumedGlobalTxIds.has(tId)) continue;

    const refNo = String(t.referenceNumber || t.referenceId || t.orderId || '');
    if (refNo && consumedOrderIds.has(refNo)) continue;

    consumedGlobalTxIds.add(tId);
    if (refNo) consumedOrderIds.add(refNo);

    // Check if there is a linked WalletLedger entry
    let linkedLedger = null;
    if (refNo) {
      const matches = ledgersByRefId.get(refNo) || [];
      if (matches.length > 0) linkedLedger = matches[0];
    }
    if (!linkedLedger) {
      const matches = ledgersByRefId.get(tId) || [];
      if (matches.length > 0) linkedLedger = matches[0];
    }
    if (linkedLedger) {
      consumedLedgerIds.add(String(linkedLedger._id));
    }

    const rawService = String(t.serviceType || t.service || 'unknown').toLowerCase().trim();
    const isCred = t.type === 'credit' || rawService === 'wallet_topup' || rawService === 'commission' || rawService === 'admin_credit';
    const ledgerRefType = linkedLedger ? String(linkedLedger.referenceType || '').toUpperCase() : '';
    const isAdminByMetadata =
      rawService === 'admin_credit' ||
      rawService === 'admin_debit' ||
      rawService === 'admin_wallet_credit' ||
      rawService === 'admin_wallet_debit' ||
      rawService === 'manual_credit' ||
      rawService === 'manual_debit' ||
      t.adminId != null ||
      String(t.paymentMethod || '').toUpperCase() === 'ADMIN' ||
      ledgerRefType === 'ADMIN_CREDIT' ||
      ledgerRefType === 'ADMIN_DEBIT' ||
      ledgerRefType === 'MANUAL';

    const sType = isAdminByMetadata
      ? (isCred ? 'admin_credit' : 'admin_debit')
      : rawService;
    const isAdminTx = sType === 'admin_credit' || sType === 'admin_debit';

    const opName = isAdminTx
      ? (sType === 'admin_credit' ? 'Wallet Top-up' : 'Wallet Adjustment')
      : (t.operatorName || (t.operatorId ? t.operatorId : 'Operator'));
    const title = sType === 'admin_debit'
      ? 'Admin Debit'
      : (sType === 'admin_credit' ? 'Admin Credit' : getTransactionTitle(sType, opName));
    const payMethod = isAdminTx ? 'ADMIN' : (t.paymentMethod || 'wallet');
    const displayRefId = isAdminTx
      ? (t.displayRefId || linkedLedger?.displayRefId || buildFallbackReadableRef(sType, t.createdAt, t._id))
      : null;

    const amountPaise = t.amountPaise || Math.round((t.amount || 0) * 100);
    const commissionPaise = t.commissionEarnedPaise || Math.round((t.commission || 0) * 100);
    const closingBal = linkedLedger?.balanceAfterPaise != null ? linkedLedger.balanceAfterPaise : (t.closingBalancePaise != null ? t.closingBalancePaise : null);
    const openingBal = linkedLedger?.previousBalancePaise != null ? linkedLedger.previousBalancePaise : null;

    aggregated.push({
      id: tId,
      type: t.type ? t.type.toLowerCase() : (isCred ? 'credit' : 'debit'),
      serviceType: sType,
      operatorName: opName,
      operatorId: t.operatorId || null,
      transactionTitle: title,
      customerIdentifier: t.mobileNumber || t.customerIdentifier || t.recipientName || '',
      amount: amountPaise,
      amountPaise,
      grossAmountPaise: amountPaise,
      netDebitPaise: isCred ? 0 : amountPaise,
      commission: commissionPaise,
      commissionEarnedPaise: commissionPaise,
      closingBalancePaise: closingBal,
      balanceAfterPaise: closingBal,
      openingBalancePaise: openingBal,
      previousBalancePaise: openingBal,
      status: String(t.status || 'pending').toLowerCase(),
      createdAt: (t.createdAt instanceof Date ? t.createdAt : new Date(t.createdAt)).toISOString(),
      completedAt: ((t.updatedAt || t.createdAt) instanceof Date ? (t.updatedAt || t.createdAt) : new Date(t.updatedAt || t.createdAt)).toISOString(),
      updatedAt: (t.updatedAt instanceof Date ? t.updatedAt : new Date(t.updatedAt || t.createdAt)).toISOString(),
      paymentMethod: payMethod,
      displayRefId,
      referenceNumber: refNo,
      referenceId: refNo,
      clientOrderId: refNo,
      apiReference: t.apiReference || t.providerTransactionId || '',
      providerTransactionId: t.providerTransactionId || t.apiReference || null,
      failureReason: t.failureReason || null,
      providerMessage: t.providerMessage || null,
      description: isAdminTx
        ? (t.description || t.reason || (sType === 'admin_credit' ? 'Credited by Admin' : 'Debited by Admin'))
        : (t.description || t.reason || 'Transaction'),
      reason: t.reason || t.description || (isAdminTx ? (sType === 'admin_credit' ? 'Credited by Admin' : 'Debited by Admin') : null),
      adminId: t.adminId || null,
      adminName: t.adminName || (isAdminTx ? 'System Admin' : null),
      performedBy: t.adminName || (isAdminTx ? 'System Admin' : null),
    });
  }

  // 5. Process Remaining Independent Ledger Entries (Admin Credits, Admin Debits, UPI Top-ups, Refunds, Commissions)
  for (const l of ledgerEntries) {
    const lId = String(l._id);
    if (consumedLedgerIds.has(lId)) continue;

    // Never emit internal recharge settlements or hold releases as separate customer cards
    if (l.referenceType === 'RECHARGE' || l.referenceType === 'HOLD_RELEASE') {
      consumedLedgerIds.add(lId);
      continue;
    }

    consumedLedgerIds.add(lId);

    const isCred = l.transactionType === 'CREDIT';
    let serviceType = 'wallet_topup';
    if (l.referenceType === 'ADMIN_CREDIT') {
      serviceType = 'admin_credit';
    } else if (l.referenceType === 'ADMIN_DEBIT') {
      serviceType = 'admin_debit';
    } else if (l.referenceType === 'MANUAL') {
      serviceType = isCred ? 'admin_credit' : 'admin_debit';
    } else if (l.referenceType === 'REFUND') {
      serviceType = 'refund';
    } else if (l.referenceType === 'COMMISSION') {
      serviceType = 'commission';
    } else if (l.referenceType === 'RAZORPAY_WALLET_CREDIT' || l.referenceType === 'ADD_MONEY') {
      serviceType = 'wallet_topup';
    }

    const refStr = String(l.referenceId || '');
    const isAdminTx = serviceType === 'admin_credit' || serviceType === 'admin_debit';
    const title = serviceType === 'admin_debit' ? 'Admin Debit' : (serviceType === 'admin_credit' ? 'Admin Credit' : getTransactionTitle(serviceType, 'System'));
    const opName = isAdminTx
      ? (serviceType === 'admin_credit' ? 'Wallet Top-up' : 'Wallet Adjustment')
      : (serviceType === 'wallet_topup' ? 'UPI' : 'System');
    const payMethod = isAdminTx ? 'ADMIN' : (l.referenceType === 'RAZORPAY_WALLET_CREDIT' ? 'razorpay' : 'wallet');
    const displayRefId = isAdminTx
      ? (l.displayRefId || buildFallbackReadableRef(serviceType, l.createdAt, l._id))
      : null;

    const amountPaise = l.amountPaise != null ? Math.round(l.amountPaise) : Math.round((l.amount || 0) * 100);
    const closingBal = l.balanceAfterPaise != null ? Math.round(l.balanceAfterPaise) : null;
    const openingBal = l.previousBalancePaise != null ? Math.round(l.previousBalancePaise) : null;

    aggregated.push({
      id: lId,
      type: isCred ? 'credit' : 'debit',
      serviceType,
      operatorName: opName,
      operatorId: null,
      transactionTitle: title,
      customerIdentifier: '',
      amount: amountPaise,
      amountPaise,
      grossAmountPaise: amountPaise,
      netDebitPaise: isCred ? 0 : amountPaise,
      commission: 0,
      commissionEarnedPaise: 0,
      closingBalancePaise: closingBal,
      balanceAfterPaise: closingBal,
      openingBalancePaise: openingBal,
      previousBalancePaise: openingBal,
      status: 'success',
      createdAt: (l.createdAt instanceof Date ? l.createdAt : new Date(l.createdAt)).toISOString(),
      completedAt: (l.createdAt instanceof Date ? l.createdAt : new Date(l.createdAt)).toISOString(),
      updatedAt: (l.updatedAt instanceof Date ? l.updatedAt : new Date(l.updatedAt || l.createdAt)).toISOString(),
      paymentMethod: payMethod,
      displayRefId,
      referenceNumber: refStr,
      referenceId: refStr,
      clientOrderId: refStr,
      apiReference: refStr,
      providerTransactionId: refStr,
      failureReason: null,
      providerMessage: null,
      description: l.description || l.remark || (isAdminTx ? (serviceType === 'admin_credit' ? 'Credited by Admin' : 'Debited by Admin') : 'Wallet Transaction'),
      reason: l.remark || l.description || (isAdminTx ? (serviceType === 'admin_credit' ? 'Credited by Admin' : 'Debited by Admin') : null),
      adminId: l.adminId || null,
      adminName: isAdminTx ? 'System Admin' : null,
      performedBy: isAdminTx ? 'System Admin' : null,
    });
  }

  // 6. Filter by Type if query parameter specified
  let filtered = aggregated;
  if (type === 'credits' || type === 'credit') {
    filtered = aggregated.filter(t => t.type === 'credit');
  } else if (type === 'debits' || type === 'debit') {
    filtered = aggregated.filter(t => t.type === 'debit');
  }

  // 7. Sort by createdAt descending
  filtered.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());

  // 8. Paginate
  const pageNum = Number(page) || 1;
  const limitNum = Number(limit) || 20;
  const startIndex = (pageNum - 1) * limitNum;
  const paginated = filtered.slice(startIndex, startIndex + limitNum);

  return {
    data: paginated,
    totalCount: filtered.length,
    page: pageNum,
    limit: limitNum,
  };
};

module.exports = {
  aggregateCustomerFacingTransactions,
  getTransactionTitle,
};

