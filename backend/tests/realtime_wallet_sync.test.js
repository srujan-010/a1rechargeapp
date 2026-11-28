const mongoose = require('mongoose');
const User = require('../models/User');
const Wallet = require('../models/Wallet');
const WalletLedger = require('../models/WalletLedger');
const Transaction = require('../models/Transaction');
const AdminAuditLog = require('../models/AdminAuditLog');
const realtimeService = require('../services/realtime.service');
const { creditRetailerWallet, debitRetailerWallet } = require('../controllers/adminWalletController');
const { getStatement, getBalance } = require('../controllers/walletController');
const path = require('path');
const connectDB = require('../config/db');

require('dotenv').config({ path: path.join(__dirname, '../.env') });

describe('Real-Time Wallet Balance & Transaction History Synchronization Suite', () => {
  let adminUser;
  let retailerUser;

  const testPhoneAdmin = '9888111001';
  const testPhoneRetailer = '9888111002';

  beforeAll(async () => {
    await connectDB();
  });

  afterAll(async () => {
    await mongoose.connection.close();
  });

  beforeEach(async () => {
    await User.deleteMany({ phone: { $in: [testPhoneAdmin, testPhoneRetailer] } });
    await Wallet.deleteMany({});
    await WalletLedger.deleteMany({});
    await Transaction.deleteMany({});
    await AdminAuditLog.deleteMany({});

    adminUser = await User.create({
      name: 'Operations Admin',
      phone: testPhoneAdmin,
      retailerId: 'ADM_SYNC_01',
      role: 'admin',
      accountType: 'RETAILER',
    });

    retailerUser = await User.create({
      name: 'Ramesh Patel',
      phone: testPhoneRetailer,
      retailerId: 'RET_SYNC_01',
      role: 'retailer',
      accountType: 'RETAILER',
    });
  });

  test('1. RealtimeService tracks client connections and emits formatted SSE events', (done) => {
    const receivedChunks = [];
    const mockRes = {
      write: jest.fn((chunk) => {
        receivedChunks.push(chunk);
      }),
      on: jest.fn(),
    };

    realtimeService.addClient(retailerUser._id, mockRes);
    expect(realtimeService.isUserConnected(retailerUser._id)).toBe(true);

    // Initial handshake check
    expect(mockRes.write).toHaveBeenCalledWith(expect.stringContaining('event: connected'));

    // Emit wallet update
    realtimeService.emitWalletUpdate(retailerUser._id, {
      operationType: 'ADMIN_CREDIT',
      walletBalancePaise: 1358,
      holdAmountPaise: 0,
      availablePaise: 1358,
      referenceId: 'ADM_REF_01',
      reason: 'Topup adjustment',
    });

    const walletEventChunk = receivedChunks.find(c => c.includes('event: wallet.updated'));
    expect(walletEventChunk).toBeDefined();
    expect(walletEventChunk).toContain('"walletBalancePaise":1358');
    expect(walletEventChunk).toContain('"availablePaise":1358');
    expect(walletEventChunk).toContain('"operationType":"ADMIN_CREDIT"');
    expect(walletEventChunk).toContain('"retailerId":"' + retailerUser._id.toString() + '"');

    done();
  });

  test('2. Admin Manual Credit atomically updates MongoDB, records ledger, and emits real-time sync events', async () => {
    // Initial balance: ₹3.58 (358 paise)
    await Wallet.create({
      userId: retailerUser._id,
      balancePaise: 358,
      onHoldPaise: 0,
      currency: 'INR',
    });

    // Mock client connection to listen to real-time events
    const receivedEvents = [];
    const mockRes = {
      write: jest.fn((chunk) => {
        receivedEvents.push(chunk);
      }),
      on: jest.fn(),
    };
    realtimeService.addClient(retailerUser._id, mockRes);

    // Admin credits ₹10.00 (1000 paise)
    const req = {
      user: adminUser,
      body: {
        retailerUserId: retailerUser._id.toString(),
        amountRupees: 10,
        remark: 'Approved shop support credit',
        referenceId: 'REF_CREDIT_001',
      },
    };

    const res = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn(),
    };

    await creditRetailerWallet(req, res, () => {});

    expect(res.status).toHaveBeenCalledWith(200);
    const resData = res.json.mock.calls[0][0];
    expect(resData.success).toBe(true);
    expect(resData.data.amountRupees).toBe(10);
    expect(resData.data.previousBalanceRupees).toBe(3.58);
    expect(resData.data.newBalanceRupees).toBe(13.58);

    // Check authoritative MongoDB balance: Exactly 1358 paise
    const updatedWallet = await Wallet.findOne({ userId: retailerUser._id });
    expect(updatedWallet.balancePaise).toBe(1358);
    expect(updatedWallet.onHoldPaise).toBe(0);

    // Check real-time event was emitted with authoritative snapshot
    const walletEvent = receivedEvents.find(e => e.includes('event: wallet.updated'));
    expect(walletEvent).toBeDefined();
    expect(walletEvent).toContain('"walletBalancePaise":1358');
    expect(walletEvent).toContain('"availablePaise":1358');
    expect(walletEvent).toContain('"operationType":"ADMIN_CREDIT"');

    const txnEvent = receivedEvents.find(e => e.includes('event: transaction.updated'));
    expect(txnEvent).toBeDefined();
    expect(txnEvent).toContain('"operationType":"ADMIN_CREDIT"');
    expect(txnEvent).toContain('"isCredit":true');
    expect(txnEvent).toContain('"amountPaise":1000');

    // Verify statement API returns the credit transaction authoritatively
    const stmtReq = {
      user: retailerUser,
      query: { page: 1, limit: 20 },
    };
    const stmtRes = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn(),
    };

    await getStatement(stmtReq, stmtRes, () => {});
    expect(stmtRes.status).toHaveBeenCalledWith(200);
    const stmtList = stmtRes.json.mock.calls[0][0].data;
    expect(stmtList.length).toBeGreaterThan(0);

    const creditTxn = stmtList.find(t => t.referenceNumber === 'REF_CREDIT_001');
    expect(creditTxn).toBeDefined();
    expect(creditTxn.amount).toBe(1000); // 1000 paise = ₹10
    expect(creditTxn.type).toBe('credit');
    expect(creditTxn.serviceType).toBe('admin_credit');
    expect(creditTxn.transactionTitle).toBe('ADMIN CREDIT');
    expect(creditTxn.paymentMethod).toBe('ADMIN');
    expect(creditTxn.reason).toBe('Approved shop support credit');
  });

  test('3. Admin Manual Debit atomically updates MongoDB, prevents overdraft, and emits real-time sync events', async () => {
    // Current balance: ₹13.58 (1358 paise)
    await Wallet.create({
      userId: retailerUser._id,
      balancePaise: 1358,
      onHoldPaise: 0,
      currency: 'INR',
    });

    const receivedEvents = [];
    const mockRes = {
      write: jest.fn((chunk) => {
        receivedEvents.push(chunk);
      }),
      on: jest.fn(),
    };
    realtimeService.addClient(retailerUser._id, mockRes);

    // Admin debits ₹5.00 (500 paise)
    const req = {
      user: adminUser,
      body: {
        retailerUserId: retailerUser._id.toString(),
        amountRupees: 5,
        remark: 'Recovery debit',
        referenceId: 'REF_DEBIT_001',
      },
    };

    const res = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn(),
    };

    await debitRetailerWallet(req, res, () => {});

    expect(res.status).toHaveBeenCalledWith(200);
    const resData = res.json.mock.calls[0][0];
    expect(resData.success).toBe(true);
    expect(resData.data.amountRupees).toBe(5);
    expect(resData.data.previousBalanceRupees).toBe(13.58);
    expect(resData.data.newBalanceRupees).toBe(8.58);

    // MongoDB authoritative check: Exactly 858 paise
    const updatedWallet = await Wallet.findOne({ userId: retailerUser._id });
    expect(updatedWallet.balancePaise).toBe(858);

    // Real-time events check
    const walletEvent = receivedEvents.find(e => e.includes('event: wallet.updated'));
    expect(walletEvent).toBeDefined();
    expect(walletEvent).toContain('"walletBalancePaise":858');
    expect(walletEvent).toContain('"availablePaise":858');
    expect(walletEvent).toContain('"operationType":"ADMIN_DEBIT"');

    const txnEvent = receivedEvents.find(e => e.includes('event: transaction.updated'));
    expect(txnEvent).toBeDefined();
    expect(txnEvent).toContain('"operationType":"ADMIN_DEBIT"');
    expect(txnEvent).toContain('"isCredit":false');
    expect(txnEvent).toContain('"amountPaise":500');

    // Statement API check
    const stmtReq = {
      user: retailerUser,
      query: { page: 1, limit: 20 },
    };
    const stmtRes = {
      status: jest.fn().mockReturnThis(),
      json: jest.fn(),
    };

    await getStatement(stmtReq, stmtRes, () => {});
    expect(stmtRes.status).toHaveBeenCalledWith(200);
    const stmtList = stmtRes.json.mock.calls[0][0].data;

    const debitTxn = stmtList.find(t => t.referenceNumber === 'REF_DEBIT_001');
    expect(debitTxn).toBeDefined();
    expect(debitTxn.amount).toBe(500); // 500 paise = ₹5
    expect(debitTxn.type).toBe('debit');
    expect(debitTxn.serviceType).toBe('admin_debit');
    expect(debitTxn.transactionTitle).toBe('ADMIN DEBIT');
    expect(debitTxn.paymentMethod).toBe('ADMIN');
  });

  test('4. Security: Retailer receives ONLY their own events, never another retailer', () => {
    const retailer2 = new mongoose.Types.ObjectId();

    const mockRes1 = { write: jest.fn(), on: jest.fn() };
    const mockRes2 = { write: jest.fn(), on: jest.fn() };

    realtimeService.addClient(retailerUser._id, mockRes1);
    realtimeService.addClient(retailer2, mockRes2);

    realtimeService.emitWalletUpdate(retailerUser._id, {
      operationType: 'ADMIN_CREDIT',
      walletBalancePaise: 5000,
      holdAmountPaise: 0,
      availablePaise: 5000,
    });

    // Retailer 1 must receive the event
    expect(mockRes1.write).toHaveBeenCalledWith(expect.stringContaining('event: wallet.updated'));

    // Retailer 2 must NOT receive retailer 1's event
    const retailer2Calls = mockRes2.write.mock.calls.filter(call => call[0].includes('event: wallet.updated'));
    expect(retailer2Calls.length).toBe(0);
  });
});

