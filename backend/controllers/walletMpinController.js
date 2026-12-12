const bcrypt = require('bcryptjs');
const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const User = require('../models/User');
const notificationService = require('../services/notification.service');
const Otp = require('../models/Otp');
const fast2smsService = require('../services/fast2sms.service');
const reviewerService = require('../services/reviewer.service');

const BiometricAuthNonce = require('../models/BiometricAuthNonce');

// Helper to validate 4-digit or 6-digit Wallet MPIN rules (preserves leading zeros as strings)
const validateMpinRules = (mpin, expectedLength = null) => {
  if (typeof mpin !== 'string' || !/^\d+$/.test(mpin)) {
    return 'Wallet MPIN must contain digits only.';
  }
  if (expectedLength !== null) {
    if (![4, 6].includes(expectedLength)) {
      return 'Wallet MPIN length must be 4 or 6 digits.';
    }
    if (mpin.length !== expectedLength) {
      return `Wallet MPIN must be exactly ${expectedLength} digits.`;
    }
  } else if (mpin.length !== 4 && mpin.length !== 6) {
    return 'Wallet MPIN must be 4 or 6 digits.';
  }

  const repeatRegex = new RegExp(`^(\\d)\\1{${mpin.length - 1}}$`);
  if (repeatRegex.test(mpin)) {
    return `Wallet MPIN cannot contain all repeated digits (e.g., ${'1'.repeat(mpin.length)}).`;
  }
  // Check sequential (e.g., 1234, 4321, 123456, 654321)
  const isSequential = (str) => {
    let asc = true, desc = true;
    for (let i = 1; i < str.length; i++) {
      if (str.charCodeAt(i) !== str.charCodeAt(i - 1) + 1) asc = false;
      if (str.charCodeAt(i) !== str.charCodeAt(i - 1) - 1) desc = false;
    }
    return asc || desc;
  };
  if (isSequential(mpin)) {
    return 'Wallet MPIN cannot be sequential (e.g., 1234 or 123456).';
  }
  return null;
};

// @desc    Create a new Wallet MPIN (for users who don't have one)
// @route   POST /api/wallet-mpin/create
// @access  Private
const createMpin = async (req, res, next) => {
  try {
    const { mpin, walletMpin, mpinLength } = req.body;
    const rawInput = walletMpin !== undefined ? walletMpin : mpin;
    const inputMpin = rawInput !== undefined && rawInput !== null ? String(rawInput) : '';
    const user = req.user;

    if (user.walletMpinHash || user.mpinHash) {
      res.status(400);
      throw new Error('Wallet MPIN is already configured. Use change Wallet MPIN flow.');
    }

    const expectedLen = mpinLength != null ? Number(mpinLength) : null;
    const validationError = validateMpinRules(inputMpin, expectedLen);
    if (validationError) {
      res.status(400);
      throw new Error(validationError);
    }

    const salt = await bcrypt.genSalt(10);
    const hashedMpin = await bcrypt.hash(inputMpin, salt);

    user.walletMpinHash = hashedMpin;
    user.walletMpinLength = inputMpin.length;
    user.walletMpinCreatedAt = new Date();
    user.walletMpinUpdatedAt = new Date();
    user.failedWalletMpinAttempts = 0;
    user.walletMpinLockUntil = undefined;
    await user.save();

    notificationService.notifyWalletMpinSetSuccess({ userId: user._id });

    res.status(200).json({
      success: true,
      message: 'Wallet MPIN created successfully.',
      data: {
        walletMpinConfigured: true,
        walletMpinLength: user.walletMpinLength,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Verify Wallet MPIN before a transaction
// @route   POST /api/wallet-mpin/verify
// @access  Private
const verifyMpin = async (req, res, next) => {
  try {
    const { mpin, walletMpin } = req.body;
    const rawInput = walletMpin !== undefined ? walletMpin : mpin;
    const inputMpin = rawInput !== undefined && rawInput !== null ? String(rawInput) : '';
    const user = req.user;

    if (!inputMpin) {
      res.status(400);
      throw new Error('Wallet MPIN is required');
    }

    const configuredLength = user.walletMpinLength === 4 ? 4 : 6;
    if (inputMpin.length !== configuredLength || !/^\d+$/.test(inputMpin)) {
      res.status(400);
      throw new Error(`Please enter your ${configuredLength}-digit Wallet MPIN.`);
    }

    const isMatch = await user.matchWalletMpin(inputMpin);

    if (!isMatch) {
      res.status(401);
      const attemptsLeft = 5 - (user.failedWalletMpinAttempts || user.failedMpinAttempts || 0);
      throw new Error(
        attemptsLeft > 0
          ? `Incorrect Wallet MPIN. ${attemptsLeft} attempts remaining.`
          : 'Incorrect Wallet MPIN. Wallet payment locked for 15 minutes.'
      );
    }

    res.status(200).json({
      success: true,
      message: 'Wallet MPIN verified successfully',
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Change Wallet MPIN securely
// @route   POST /api/wallet-mpin/change
// @access  Private
const changeMpin = async (req, res, next) => {
  try {
    const { currentMpin, newMpin, currentWalletMpin, newWalletMpin, newMpinLength } = req.body;
    const rawCurr = currentWalletMpin !== undefined ? currentWalletMpin : currentMpin;
    const rawNew = newWalletMpin !== undefined ? newWalletMpin : newMpin;
    const currentInput = rawCurr !== undefined && rawCurr !== null ? String(rawCurr) : '';
    const newInput = rawNew !== undefined && rawNew !== null ? String(rawNew) : '';
    const user = req.user;

    if (!currentInput || !newInput) {
      res.status(400);
      throw new Error('Both current and new Wallet MPINs are required.');
    }

    const expectedLen = newMpinLength != null ? Number(newMpinLength) : null;
    const validationError = validateMpinRules(newInput, expectedLen);
    if (validationError) {
      res.status(400);
      throw new Error(validationError);
    }

    const isMatch = await user.matchWalletMpin(currentInput);
    if (!isMatch) {
      res.status(401);
      throw new Error('Incorrect current Wallet MPIN.');
    }

    const salt = await bcrypt.genSalt(10);
    const hashedMpin = await bcrypt.hash(newInput, salt);

    user.walletMpinHash = hashedMpin;
    user.walletMpinLength = newInput.length;
    user.walletMpinUpdatedAt = new Date();
    user.failedWalletMpinAttempts = 0;
    user.walletMpinLockUntil = undefined;
    await user.save();

    notificationService.notifyWalletMpinChangedSuccess({ userId: user._id });

    res.status(200).json({
      success: true,
      message: 'Wallet MPIN changed successfully.',
      data: {
        walletMpinLength: user.walletMpinLength,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Send OTP for Forgot Wallet MPIN flow
// @route   POST /api/wallet-mpin/forgot/send-otp
// @access  Private
const sendForgotOtp = async (req, res, next) => {
  try {
    const user = req.user;
    let mobile = user.phone ? String(user.phone).replace(/\D/g, '') : '';
    if (mobile.length > 10 && mobile.startsWith('91')) {
      mobile = mobile.slice(-10);
    }

    if (!mobile || mobile.length !== 10) {
      res.status(400);
      throw new Error('Valid registered mobile number not found on user profile.');
    }

    // Google Play Reviewer Forgot Wallet MPIN Flow (Server-Side Only)
    if (reviewerService.isReviewerPhone(mobile)) {
      return await reviewerService.handleReviewerForgotOtp(res, mobile, 'wallet_pin_reset');
    }

    const otp = crypto.randomInt(100000, 1000000).toString();
    const salt = await bcrypt.genSalt(10);
    const otpHash = await bcrypt.hash(otp, salt);
    const expiresAt = new Date(Date.now() + 10 * 60 * 1000);

    await Otp.deleteMany({ mobile, purpose: 'wallet_pin_reset' });
    await Otp.create({
      mobile,
      purpose: 'wallet_pin_reset',
      otpHash,
      expiresAt,
      attempts: 0,
      resendCount: 0,
      lastSentAt: new Date(),
    });

    await fast2smsService.sendWalletPinResetOtp({ mobile, otp });

    res.status(200).json({
      success: true,
      message: 'OTP sent to your registered mobile number for Wallet MPIN reset.',
      data: { phone: user.phone },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Verify OTP for Forgot Wallet MPIN flow
// @route   POST /api/wallet-mpin/forgot/verify-otp
// @access  Private
const verifyForgotOtp = async (req, res, next) => {
  try {
    const { otp } = req.body;
    const user = req.user;

    let mobile = user.phone ? String(user.phone).replace(/\D/g, '') : '';
    if (mobile.length > 10 && mobile.startsWith('91')) {
      mobile = mobile.slice(-10);
    }

    if (!otp || String(otp).trim().length !== 6) {
      res.status(400);
      throw new Error('Please enter a valid 6-digit OTP.');
    }

    const otpRecord = await Otp.findOne({ mobile, purpose: 'wallet_pin_reset' });

    if (!otpRecord) {
      res.status(400);
      throw new Error('OTP has expired or is invalid. Please request a new OTP.');
    }

    if (otpRecord.expiresAt < new Date()) {
      await Otp.deleteOne({ _id: otpRecord._id });
      res.status(400);
      throw new Error('OTP has expired. Please request a new OTP.');
    }

    if (otpRecord.attempts >= 5) {
      await Otp.deleteOne({ _id: otpRecord._id });
      res.status(400);
      throw new Error('Maximum verification attempts exceeded. Please request a new OTP.');
    }

    const isMatch = await bcrypt.compare(String(otp).trim(), otpRecord.otpHash);

    if (!isMatch) {
      otpRecord.attempts += 1;
      await otpRecord.save();
      const attemptsLeft = 5 - otpRecord.attempts;
      res.status(400);
      throw new Error(`Invalid OTP. ${attemptsLeft} attempt(s) remaining.`);
    }

    await Otp.deleteOne({ _id: otpRecord._id });

    const resetToken = jwt.sign(
      { id: user._id, purpose: 'wallet_mpin_reset' },
      process.env.JWT_SECRET,
      { expiresIn: '15m' }
    );

    res.status(200).json({
      success: true,
      message: 'OTP verified successfully.',
      data: { resetToken },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Reset Wallet MPIN after OTP verification
// @route   POST /api/wallet-mpin/reset
// @access  Private
const resetMpin = async (req, res, next) => {
  try {
    const { resetToken, newMpin, newWalletMpin, newMpinLength } = req.body;
    const rawNew = newWalletMpin !== undefined ? newWalletMpin : newMpin;
    const newInput = rawNew !== undefined && rawNew !== null ? String(rawNew) : '';
    const user = req.user;

    if (!resetToken || !newInput) {
      res.status(400);
      throw new Error('resetToken and newWalletMpin are required.');
    }

    try {
      const decoded = jwt.verify(resetToken, process.env.JWT_SECRET);
      if (decoded.id !== user._id.toString() || (decoded.purpose !== 'wallet_mpin_reset' && decoded.purpose !== 'mpin_reset')) {
        throw new Error('Invalid reset token.');
      }
    } catch (err) {
      res.status(401);
      throw new Error('Invalid or expired reset token. Please verify OTP again.');
    }

    const expectedLen = newMpinLength != null ? Number(newMpinLength) : null;
    const validationError = validateMpinRules(newInput, expectedLen);
    if (validationError) {
      res.status(400);
      throw new Error(validationError);
    }

    const salt = await bcrypt.genSalt(10);
    const hashedMpin = await bcrypt.hash(newInput, salt);

    user.walletMpinHash = hashedMpin;
    user.walletMpinLength = newInput.length;
    user.walletMpinUpdatedAt = new Date();
    user.failedWalletMpinAttempts = 0;
    user.walletMpinLockUntil = undefined;
    await user.save();

    notificationService.notifyWalletMpinResetSuccess({ userId: user._id });

    res.status(200).json({
      success: true,
      message: 'Wallet MPIN reset successfully.',
      data: {
        walletMpinLength: user.walletMpinLength,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Get Wallet MPIN & Biometric Payment Status
// @route   GET /api/wallet-mpin/status
// @access  Private
const getStatus = async (req, res, next) => {
  try {
    const user = req.user;
    const isConfigured = !!(user.walletMpinHash || user.mpinHash);
    const activeLock = user.walletMpinLockUntil || user.lockUntil;
    const isLocked = activeLock && activeLock > Date.now();

    res.status(200).json({
      success: true,
      data: {
        walletMpinConfigured: isConfigured,
        walletMpinLength: user.walletMpinLength || 6,
        walletMpinUpdatedAt: user.walletMpinUpdatedAt || null,
        biometricPaymentEnabled: !!user.biometricPaymentEnabled,
        isLocked,
        lockUntil: activeLock,
        failedAttempts: user.failedWalletMpinAttempts || user.failedMpinAttempts || 0,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Enable Biometric Payment Authentication (bound to device secret in Keystore/Keychain)
// @route   POST /api/wallet-mpin/biometric/enable
// @access  Private
const enableBiometricPayment = async (req, res, next) => {
  try {
    const { deviceId, deviceSecret } = req.body;
    const user = req.user;

    if (!user.walletMpinHash && !user.mpinHash) {
      res.status(400);
      throw new Error('Please configure a Wallet MPIN before enabling biometric payment authentication.');
    }

    if (!deviceId || !deviceSecret || String(deviceSecret).length < 16) {
      res.status(400);
      throw new Error('Valid device cryptographic credentials are required.');
    }

    const salt = await bcrypt.genSalt(10);
    user.biometricSecretHash = await bcrypt.hash(String(deviceSecret), salt);
    user.biometricDeviceId = String(deviceId);
    user.biometricPaymentEnabled = true;
    await user.save();

    res.status(200).json({
      success: true,
      message: 'Biometric payment authentication enabled.',
      data: {
        biometricPaymentEnabled: true,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Disable Biometric Payment Authentication
// @route   POST /api/wallet-mpin/biometric/disable
// @access  Private
const disableBiometricPayment = async (req, res, next) => {
  try {
    const user = req.user;
    user.biometricPaymentEnabled = false;
    user.biometricDeviceId = null;
    user.biometricSecretHash = null;
    await user.save();

    res.status(200).json({
      success: true,
      message: 'Biometric payment authentication disabled.',
      data: {
        biometricPaymentEnabled: false,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Verify device-bound biometric secret & issue single-use short-lived paymentAuthToken
// @route   POST /api/wallet-mpin/biometric/authorize
// @access  Private
const authorizeBiometricPayment = async (req, res, next) => {
  try {
    const { deviceId, deviceSecret } = req.body;
    const user = req.user;

    if (!user.biometricPaymentEnabled || !user.biometricSecretHash || !user.biometricDeviceId) {
      res.status(400);
      throw new Error('Biometric payment authentication is not enabled for this account.');
    }

    if (!deviceId || !deviceSecret || String(deviceId) !== String(user.biometricDeviceId)) {
      res.status(401);
      throw new Error('Biometric device binding mismatch. Please use Wallet MPIN.');
    }

    const isSecretValid = await bcrypt.compare(String(deviceSecret), user.biometricSecretHash);
    if (!isSecretValid) {
      res.status(401);
      throw new Error('Biometric credential verification failed. Please use Wallet MPIN.');
    }

    const jti = crypto.randomUUID();
    const paymentAuthToken = jwt.sign(
      {
        id: user._id.toString(),
        purpose: 'wallet_biometric_auth',
        jti,
      },
      process.env.JWT_SECRET,
      { expiresIn: '2m' }
    );

    res.status(200).json({
      success: true,
      message: 'Biometric payment authorized.',
      data: {
        paymentAuthToken,
        expiresInSeconds: 120,
      },
    });
  } catch (error) {
    next(error);
  }
};

/**
 * Server-side verifier & single-use replay guard for biometric payment tokens.
 */
const verifyBiometricPaymentToken = async ({ token, userId }) => {
  if (!token || !userId) return false;
  try {
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    if (decoded.purpose !== 'wallet_biometric_auth' || decoded.id !== String(userId) || !decoded.jti) {
      return false;
    }

    // Consume nonce atomically (unique index prevents replay attacks)
    try {
      await BiometricAuthNonce.create({
        jti: decoded.jti,
        userId,
      });
    } catch (dupErr) {
      // E11000 duplicate key -> replay attempt!
      return false;
    }

    return true;
  } catch (_) {
    return false;
  }
};

module.exports = {
  createMpin,
  verifyMpin,
  changeMpin,
  sendForgotOtp,
  verifyForgotOtp,
  resetMpin,
  getStatus,
  enableBiometricPayment,
  disableBiometricPayment,
  authorizeBiometricPayment,
  verifyBiometricPaymentToken,
};
