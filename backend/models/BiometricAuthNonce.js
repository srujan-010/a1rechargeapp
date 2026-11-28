const mongoose = require('mongoose');

/**
 * Stores single-use biometric payment authorization JTI nonces
 * to strictly prevent replay attacks. Auto-expires after 5 minutes.
 */
const biometricAuthNonceSchema = new mongoose.Schema({
  jti: {
    type: String,
    required: true,
    unique: true,
  },
  userId: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    required: true,
  },
  createdAt: {
    type: Date,
    default: Date.now,
    expires: 300, // 5 minutes TTL
  },
});

const BiometricAuthNonce = mongoose.model('BiometricAuthNonce', biometricAuthNonceSchema);
module.exports = BiometricAuthNonce;

