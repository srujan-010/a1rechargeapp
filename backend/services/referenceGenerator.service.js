const SequenceCounter = require('../models/SequenceCounter');

/**
 * Maps internal service/transaction types to standardized 3-4 letter prefixes.
 */
const getPrefixForService = (serviceType) => {
  const s = String(serviceType || '').toLowerCase().trim();
  if (s === 'admin_credit' || s === 'admin_wallet_credit' || s === 'manual_credit') return 'ACR';
  if (s === 'admin_debit' || s === 'admin_wallet_debit' || s === 'manual_debit') return 'ADB';
  if (s === 'mobile_recharge' || s === 'mobile' || s === 'postpaid' || s === 'mobile_postpaid') return 'RCH';
  if (s === 'dth') return 'DTH';
  if (s === 'wallet_topup' || s === 'add_money' || s === 'razorpay_wallet_credit') return 'WLT';
  if (s === 'dmt') return 'DMT';
  if (s === 'refund') return 'REF';
  if (s === 'commission') return 'COM';
  if (s === 'bbps' || s === 'electricity' || s === 'water' || s === 'gas' || s === 'fastag' || s === 'broadband') {
    return 'BBPS';
  }
  return 'TXN';
};

/**
 * Formats a Date in IST (UTC+5:30) as YYYYMMDD.
 */
const formatDateYYYYMMDD = (dateInput = new Date()) => {
  const d = dateInput instanceof Date ? dateInput : new Date(dateInput);
  // Shift to IST (+5:30 = 330 minutes)
  const ist = new Date(d.getTime() + 330 * 60 * 1000);
  const yyyy = ist.getUTCFullYear();
  const mm = String(ist.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(ist.getUTCDate()).padStart(2, '0');
  return `${yyyy}${mm}${dd}`;
};

/**
 * Atomically generates a unique, human-readable transaction reference ID:
 * e.g. ACR-20261129-0001, RCH-20261129-0002, DTH-20261129-0003.
 *
 * Uses MongoDB findOneAndUpdate + $inc so concurrent requests never collide.
 */
const generateReadableRef = async (serviceOrPrefix, date = new Date()) => {
  const raw = String(serviceOrPrefix || '').toUpperCase().trim();
  const knownPrefixes = new Set(['ACR', 'ADB', 'RCH', 'DTH', 'WLT', 'BBPS', 'DMT', 'REF', 'COM', 'TXN']);
  const prefix = knownPrefixes.has(raw) ? raw : getPrefixForService(serviceOrPrefix);
  const yyyymmdd = formatDateYYYYMMDD(date);
  const counterKey = `${prefix}-${yyyymmdd}`;

  const counter = await SequenceCounter.findOneAndUpdate(
    { _id: counterKey },
    { $inc: { seq: 1 } },
    { new: true, upsert: true }
  ).lean();

  const seqNum = String(counter.seq).padStart(4, '0');
  return `${prefix}-${yyyymmdd}-${seqNum}`;
};

/**
 * Deterministic, stable fallback readable reference for legacy records created
 * before displayRefId was stored in MongoDB.
 */
const buildFallbackReadableRef = (serviceType, createdAt, objectIdOrRef) => {
  const prefix = getPrefixForService(serviceType);
  const yyyymmdd = formatDateYYYYMMDD(createdAt || new Date());
  const rawId = String(objectIdOrRef || '').replace(/[^a-zA-Z0-9]/g, '').toUpperCase();
  const suffix = rawId.length >= 4 ? rawId.slice(-4) : rawId.padStart(4, '0');
  return `${prefix}-${yyyymmdd}-${suffix}`;
};

module.exports = {
  getPrefixForService,
  formatDateYYYYMMDD,
  generateReadableRef,
  buildFallbackReadableRef,
};

