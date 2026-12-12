const mongoose = require('mongoose');
const bcrypt = require('bcryptjs');
const User = require('../models/User');

describe('Security PIN vs Wallet MPIN Architecture Tests', () => {
  let testUser;

  beforeEach(() => {
    testUser = new User({
      retailerId: 'RET_TEST_99',
      name: 'Test Retailer',
      phone: '9876543210',
      role: 'retailer',
    });
    testUser.save = jest.fn().mockResolvedValue(testUser);
  });

  // TEST 1: Set Security PIN = 123456
  test('TEST 1: Setting Security PIN configures Security PIN ONLY, leaving Wallet MPIN unconfigured', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('123456', salt);

    const safeJson = testUser.toSafeJSON();

    expect(safeJson.hasSecurityPin).toBe(true);
    expect(safeJson.securityPinConfigured).toBe(true);

    expect(safeJson.hasWalletMpin).toBe(false);
    expect(safeJson.walletMpinConfigured).toBe(false);
  });

  // TEST 2: Set Wallet MPIN = 654321
  test('TEST 2: Setting Wallet MPIN maintains independent status for both credentials', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('123456', salt);
    testUser.walletMpinHash = await bcrypt.hash('654321', salt);

    const safeJson = testUser.toSafeJSON();

    expect(safeJson.hasSecurityPin).toBe(true);
    expect(safeJson.hasWalletMpin).toBe(true);
  });

  // TEST 3: App Lock requires Security PIN
  test('TEST 3: App lock accepts Security PIN (123456) and rejects Wallet MPIN (654321)', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('123456', salt);
    testUser.walletMpinHash = await bcrypt.hash('654321', salt);

    // 123456 -> app opens (matchSecurityPin returns true)
    const validAppUnlock = await testUser.matchSecurityPin('123456');
    expect(validAppUnlock).toBe(true);

    // 654321 -> rejected for app access
    const invalidAppUnlock = await testUser.matchSecurityPin('654321');
    expect(invalidAppUnlock).toBe(false);
  });

  // TEST 4: Wallet transaction requires Wallet MPIN
  test('TEST 4: Wallet transaction accepts Wallet MPIN (654321) and rejects Security PIN (123456)', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('123456', salt);
    testUser.walletMpinHash = await bcrypt.hash('654321', salt);

    // 654321 -> accepted for wallet debit
    const validPayment = await testUser.matchWalletMpin('654321');
    expect(validPayment).toBe(true);

    // 123456 -> rejected for wallet payment
    const invalidPayment = await testUser.matchWalletMpin('123456');
    expect(invalidPayment).toBe(false);
  });

  // TEST 5: Change Security PIN
  test('TEST 5: Changing Security PIN (123456 -> 111111) leaves Wallet MPIN unchanged (654321)', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('123456', salt);
    testUser.walletMpinHash = await bcrypt.hash('654321', salt);

    // Change Security PIN
    testUser.securityPinHash = await bcrypt.hash('111111', salt);

    expect(await testUser.matchSecurityPin('111111')).toBe(true);
    expect(await testUser.matchSecurityPin('123456')).toBe(false);

    // Wallet MPIN must remain 654321
    expect(await testUser.matchWalletMpin('654321')).toBe(true);
  });

  // TEST 6: Change Wallet MPIN
  test('TEST 6: Changing Wallet MPIN (654321 -> 222222) leaves Security PIN unchanged (111111)', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('111111', salt);
    testUser.walletMpinHash = await bcrypt.hash('654321', salt);

    // Change Wallet MPIN
    testUser.walletMpinHash = await bcrypt.hash('222222', salt);

    expect(await testUser.matchWalletMpin('222222')).toBe(true);
    expect(await testUser.matchWalletMpin('654321')).toBe(false);

    // Security PIN must remain 111111
    expect(await testUser.matchSecurityPin('111111')).toBe(true);
  });

  // TEST 7: Reset Security PIN
  test('TEST 7: Resetting Security PIN leaves Wallet MPIN unchanged', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('111111', salt);
    testUser.walletMpinHash = await bcrypt.hash('222222', salt);

    // Reset Security PIN to 333333
    testUser.securityPinHash = await bcrypt.hash('333333', salt);

    expect(await testUser.matchSecurityPin('333333')).toBe(true);
    expect(await testUser.matchWalletMpin('222222')).toBe(true);
  });

  // TEST 8: Reset Wallet MPIN
  test('TEST 8: Resetting Wallet MPIN leaves Security PIN unchanged', async () => {
    const salt = await bcrypt.genSalt(10);
    testUser.securityPinHash = await bcrypt.hash('333333', salt);
    testUser.walletMpinHash = await bcrypt.hash('222222', salt);

    // Reset Wallet MPIN to 444444
    testUser.walletMpinHash = await bcrypt.hash('444444', salt);

    expect(await testUser.matchWalletMpin('444444')).toBe(true);
    expect(await testUser.matchSecurityPin('333333')).toBe(true);
  });
});

describe('Customizable 4/6-Digit Wallet MPIN & Biometric Payment Auth Tests', () => {
  const walletMpinController = require('../controllers/walletMpinController');
  const BiometricAuthNonce = require('../models/BiometricAuthNonce');
  const jwt = require('jsonwebtoken');

  function makeRes() {
    const res = {
      statusCode: 200,
      body: null,
      status(code) {
        this.statusCode = code;
        return this;
      },
      json(payload) {
        this.body = payload;
        return this;
      },
    };
    return res;
  }

  function makeNext(res) {
    return (err) => {
      if (err) {
        if (res.statusCode === 200) res.statusCode = 500;
        res.body = { success: false, message: err.message };
      }
    };
  }

  let currentUser;
  let storedNonces;

  beforeEach(() => {
    process.env.JWT_SECRET = process.env.JWT_SECRET || 'test_jwt_secret_for_mpin';
    storedNonces = new Set();

    currentUser = new User({
      retailerId: 'RET_BIO_01',
      name: 'Biometric Tester',
      phone: '9998887776',
      role: 'retailer',
    });
    currentUser.save = jest.fn().mockResolvedValue(currentUser);

    jest.spyOn(BiometricAuthNonce, 'create').mockImplementation(async ({ jti }) => {
      if (storedNonces.has(jti)) {
        const dupErr = new Error('E11000 duplicate key error');
        dupErr.code = 11000;
        throw dupErr;
      }
      storedNonces.add(jti);
      return { jti };
    });
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('Backward compatibility: existing 6-digit user defaults to walletMpinLength 6', async () => {
    const salt = await bcrypt.genSalt(10);
    currentUser.walletMpinHash = await bcrypt.hash('654321', salt);

    const res = makeRes();
    await walletMpinController.getStatus({ user: currentUser }, res, makeNext(res));

    expect(res.statusCode).toBe(200);
    expect(res.body.data.walletMpinConfigured).toBe(true);
    expect(res.body.data.walletMpinLength).toBe(6);
    expect(res.body.data.biometricPaymentEnabled).toBe(false);
  });

  test('Setup 4-digit MPIN with leading zero ("0129") and reject 5-digit MPIN', async () => {
    const badRes = makeRes();
    await walletMpinController.createMpin(
      { user: currentUser, body: { mpin: '12345', mpinLength: 5 } },
      badRes,
      makeNext(badRes),
    );
    expect(badRes.statusCode).toBe(400);

    const okRes = makeRes();
    await walletMpinController.createMpin(
      { user: currentUser, body: { mpin: '0129', mpinLength: 4 } },
      okRes,
      makeNext(okRes),
    );
    expect(okRes.statusCode).toBe(200);
    expect(currentUser.walletMpinLength).toBe(4);
    expect(await currentUser.matchWalletMpin('0129')).toBe(true);
    expect(await currentUser.matchWalletMpin('129')).toBe(false);
  });

  test('Change MPIN from 4 digits ("0129") to 6 digits ("007419") and back to 4 digits ("0492")', async () => {
    const salt = await bcrypt.genSalt(10);
    currentUser.walletMpinHash = await bcrypt.hash('0129', salt);
    currentUser.walletMpinLength = 4;

    const toSixRes = makeRes();
    await walletMpinController.changeMpin(
      {
        user: currentUser,
        body: { currentMpin: '0129', newMpin: '007419', newMpinLength: 6 },
      },
      toSixRes,
      makeNext(toSixRes),
    );
    expect(toSixRes.statusCode).toBe(200);
    expect(currentUser.walletMpinLength).toBe(6);
    expect(await currentUser.matchWalletMpin('007419')).toBe(true);

    const toFourRes = makeRes();
    await walletMpinController.changeMpin(
      {
        user: currentUser,
        body: { currentMpin: '007419', newMpin: '0492', newMpinLength: 4 },
      },
      toFourRes,
      makeNext(toFourRes),
    );
    expect(toFourRes.statusCode).toBe(200);
    expect(currentUser.walletMpinLength).toBe(4);
    expect(await currentUser.matchWalletMpin('0492')).toBe(true);
  });

  test('OTP Reset MPIN supports switching length to 4-digit MPIN', async () => {
    const resetToken = jwt.sign(
      { id: currentUser._id.toString(), purpose: 'mpin_reset' },
      process.env.JWT_SECRET,
      { expiresIn: '10m' },
    );
    const res = makeRes();
    await walletMpinController.resetMpin(
      {
        user: currentUser,
        body: { resetToken, newMpin: '0831', newMpinLength: 4 },
      },
      res,
      makeNext(res),
    );
    expect(res.statusCode).toBe(200);
    expect(currentUser.walletMpinLength).toBe(4);
    expect(await currentUser.matchWalletMpin('0831')).toBe(true);
  });

  test('Biometric payment enable, single-use token authorize, replay rejection, and disable', async () => {
    const salt = await bcrypt.genSalt(10);
    currentUser.walletMpinHash = await bcrypt.hash('0831', salt);
    currentUser.walletMpinLength = 4;

    const enableRes = makeRes();
    await walletMpinController.enableBiometricPayment(
      {
        user: currentUser,
        body: {
          mpin: '0831',
          deviceId: 'dev_test_device_1234',
          deviceSecret: 'secret_value_at_least_16_chars',
        },
      },
      enableRes,
      makeNext(enableRes),
    );
    expect(enableRes.statusCode).toBe(200);
    expect(currentUser.biometricPaymentEnabled).toBe(true);

    // Wrong secret rejected
    const badAuthRes = makeRes();
    await walletMpinController.authorizeBiometricPayment(
      {
        user: currentUser,
        body: {
          deviceId: 'dev_test_device_1234',
          deviceSecret: 'wrong_secret_value_1234',
        },
      },
      badAuthRes,
      makeNext(badAuthRes),
    );
    expect(badAuthRes.statusCode).toBe(401);

    // Valid biometric authorize returns short-lived token
    const authRes = makeRes();
    await walletMpinController.authorizeBiometricPayment(
      {
        user: currentUser,
        body: {
          deviceId: 'dev_test_device_1234',
          deviceSecret: 'secret_value_at_least_16_chars',
        },
      },
      authRes,
      makeNext(authRes),
    );
    expect(authRes.statusCode).toBe(200);
    const paymentAuthToken = authRes.body.data.paymentAuthToken;
    expect(typeof paymentAuthToken).toBe('string');

    // First verification succeeds
    const firstCheck = await walletMpinController.verifyBiometricPaymentToken({
      token: paymentAuthToken,
      userId: currentUser._id,
    });
    expect(firstCheck).toBe(true);

    // Replay of same token fails
    const replayCheck = await walletMpinController.verifyBiometricPaymentToken({
      token: paymentAuthToken,
      userId: currentUser._id,
    });
    expect(replayCheck).toBe(false);

    // Disable biometric payment
    const disableRes = makeRes();
    await walletMpinController.disableBiometricPayment(
      { user: currentUser, body: {} },
      disableRes,
      makeNext(disableRes),
    );
    expect(disableRes.statusCode).toBe(200);
    expect(currentUser.biometricPaymentEnabled).toBe(false);
  });

  test('verifyMpin enforces configured length (4 vs 6) and toSafeJSON preserves independent retailer lengths', async () => {
    const salt = await bcrypt.genSalt(10);
    currentUser.walletMpinHash = await bcrypt.hash('0129', salt);
    currentUser.walletMpinLength = 4;

    const retailerB = new User({
      retailerId: 'RET_BIO_02',
      name: 'Six Digit Retailer',
      phone: '9998887775',
      role: 'retailer',
      walletMpinHash: await bcrypt.hash('654321', salt),
      walletMpinLength: 6,
    });

    expect(currentUser.toSafeJSON().walletMpinLength).toBe(4);
    expect(retailerB.toSafeJSON().walletMpinLength).toBe(6);

    // 4-digit retailer rejects 6-digit input
    const wrongLenRes = makeRes();
    await walletMpinController.verifyMpin(
      { user: currentUser, body: { mpin: '012900' } },
      wrongLenRes,
      makeNext(wrongLenRes),
    );
    expect(wrongLenRes.statusCode).toBe(400);

    // 4-digit retailer accepts exact 4-digit input with leading zero
    const okRes = makeRes();
    await walletMpinController.verifyMpin(
      { user: currentUser, body: { mpin: '0129' } },
      okRes,
      makeNext(okRes),
    );
    expect(okRes.statusCode).toBe(200);
  });
});
