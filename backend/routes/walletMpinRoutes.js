const express = require('express');
const router = express.Router();
const {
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
} = require('../controllers/walletMpinController');
const { protect } = require('../middleware/authMiddleware');

router.post('/create', protect, createMpin);
router.post('/verify', protect, verifyMpin);
router.post('/change', protect, changeMpin);
router.post('/forgot/send-otp', protect, sendForgotOtp);
router.post('/forgot/verify-otp', protect, verifyForgotOtp);
router.post('/reset', protect, resetMpin);
router.get('/status', protect, getStatus);

// Biometric Payment Authorization (strictly scoped to wallet payments, NOT app lock)
router.post('/biometric/enable', protect, enableBiometricPayment);
router.post('/biometric/disable', protect, disableBiometricPayment);
router.post('/biometric/authorize', protect, authorizeBiometricPayment);

module.exports = router;
