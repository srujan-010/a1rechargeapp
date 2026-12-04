describe('A1Topup Token Authentication Migration Tests', () => {
  const originalToken = process.env.A1TOPUP_API_TOKEN;
  let a1TopupProvider;
  let currentBillPaymentService;
  let ProviderWallet;
  let checkProviderBalance;

  beforeEach(() => {
    jest.resetModules();
    process.env.A1TOPUP_API_TOKEN = 'test_secret_token_xyz_999';
    a1TopupProvider = require('../services/providers/a1topup/provider.service');
    currentBillPaymentService = require('../services/currentBillPayment.service');
    ProviderWallet = require('../models/ProviderWallet');
    ({ checkProviderBalance } = require('../controllers/recharge.controller'));
  });

  afterEach(() => {
    jest.restoreAllMocks();
    if (originalToken === undefined) {
      delete process.env.A1TOPUP_API_TOKEN;
    } else {
      process.env.A1TOPUP_API_TOKEN = originalToken;
    }
  });

  test('1. Mobile recharge authenticates using token (no username/pwd) and preserves A1Topup reference', async () => {
    const logSpy = jest.spyOn(console, 'log').mockImplementation(() => {});
    const getSpy = jest.spyOn(a1TopupProvider.client, 'get').mockResolvedValue({
      status: 200,
      data: {
        status: 'SUCCESS',
        txid: 'A1TXN123456',
        opid: 'A1R1795793652198131',
        orderid: 'ORD_MOB_01',
      },
    });

    const result = await a1TopupProvider.recharge({
      orderId: 'ORD_MOB_01',
      mobileNumber: '9876543210',
      amount: 299,
      operatorCode: 'AT',
      circleCode: '4',
      serviceType: 'mobile',
    });

    expect(getSpy).toHaveBeenCalledTimes(1);
    const [url, reqConfig] = getSpy.mock.calls[0];
    expect(url).toBe('/recharge/api');
    expect(reqConfig.params.token).toBe('test_secret_token_xyz_999');
    expect(reqConfig.params.username).toBeUndefined();
    expect(reqConfig.params.pwd).toBeUndefined();

    expect(result.success).toBe(true);
    expect(result.status).toBe('SUCCESS');
    expect(result.operatorReference).toBe('A1R1795793652198131');
    expect(result.providerTransactionId).toBe('A1TXN123456');

    const allLogs = logSpy.mock.calls.flat().join(' ');
    expect(allLogs).not.toContain('test_secret_token_xyz_999');
  });

  test('2. DTH recharge authenticates using token without username/password', async () => {
    jest.spyOn(console, 'log').mockImplementation(() => {});
    const getSpy = jest.spyOn(a1TopupProvider.client, 'get').mockResolvedValue({
      status: 200,
      data: {
        status: 'SUCCESS',
        txid: 'DTH_TXN_99',
        opid: 'DTH_OP_8899',
        orderid: 'ORD_DTH_01',
      },
    });

    const result = await a1TopupProvider.recharge({
      orderId: 'ORD_DTH_01',
      mobileNumber: '3012345678',
      amount: 350,
      operatorCode: 'TS',
      circleCode: '4',
      serviceType: 'dth',
    });

    const [, reqConfig] = getSpy.mock.calls[0];
    expect(reqConfig.params.token).toBe('test_secret_token_xyz_999');
    expect(reqConfig.params.username).toBeUndefined();
    expect(reqConfig.params.pwd).toBeUndefined();
    expect(result.success).toBe(true);
    expect(result.operatorReference).toBe('DTH_OP_8899');
  });

  test('3. Provider balance fetches via token and rejects unparseable balance instead of returning 0', async () => {
    const getSpy = jest.spyOn(a1TopupProvider.client, 'get').mockResolvedValueOnce({
      status: 200,
      data: { status: 'SUCCESS', balance: '14250.75' },
    });

    const res = await a1TopupProvider.balance();
    expect(getSpy.mock.calls[0][1].params.token).toBe('test_secret_token_xyz_999');
    expect(getSpy.mock.calls[0][1].params.username).toBeUndefined();
    expect(getSpy.mock.calls[0][1].params.pwd).toBeUndefined();
    expect(res).toEqual({ success: true, balance: 14250.75, currency: 'INR' });

    // Unparseable / missing balance must throw PROVIDER_BALANCE_PARSE_ERROR, never 0
    getSpy.mockResolvedValueOnce({
      status: 200,
      data: { status: 'SUCCESS', balance: 'not_a_number' },
    });
    await expect(a1TopupProvider.balance()).rejects.toMatchObject({
      code: 'PROVIDER_BALANCE_PARSE_ERROR',
      statusCode: 502,
    });
  });

  test('4. Recharge status check and CurrentBillPaymentService use token authentication', async () => {
    const logSpy = jest.spyOn(console, 'log').mockImplementation(() => {});
    const statusSpy = jest.spyOn(a1TopupProvider.client, 'get').mockResolvedValue({
      status: 200,
      data: { status: 'SUCCESS', opid: 'OP_ST_1', txid: 'TX_ST_1', orderid: 'ORD_ST_1' },
    });

    const statusRes = await a1TopupProvider.status('ORD_ST_1');
    expect(statusSpy.mock.calls[0][1].params.token).toBe('test_secret_token_xyz_999');
    expect(statusSpy.mock.calls[0][1].params.username).toBeUndefined();
    expect(statusSpy.mock.calls[0][1].params.pwd).toBeUndefined();
    expect(statusRes.status).toBe('SUCCESS');

    const billSpy = jest.spyOn(currentBillPaymentService.client, 'get').mockResolvedValue({
      status: 200,
      data: { status: 'SUCCESS', opid: 'BILL_OP_1', txid: 'BILL_TX_1', orderid: 'CB_1' },
    });
    const billRes = await currentBillPaymentService.payBill({
      orderId: 'CB_1',
      consumerIdentifier: 'CONS12345',
      amount: 500,
      operatorCode: 'ELEC',
      serviceType: 'electricity',
    });
    expect(billSpy.mock.calls[0][1].params.token).toBe('test_secret_token_xyz_999');
    expect(billSpy.mock.calls[0][1].params.username).toBeUndefined();
    expect(billSpy.mock.calls[0][1].params.pwd).toBeUndefined();
    expect(billRes.success).toBe(true);

    const allLogs = logSpy.mock.calls.flat().join(' ');
    expect(allLogs).not.toContain('test_secret_token_xyz_999');
  });

  test('5. Invalid token handling classifies PROVIDER_AUTH_FAILED and retains lastKnownBalance', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {});
    jest.spyOn(a1TopupProvider.client, 'get').mockResolvedValue({
      status: 200,
      data: { status: 'ERROR', message: 'Invalid API token' },
    });

    jest.spyOn(ProviderWallet, 'findOne').mockReturnValue({
      lean: jest.fn().mockResolvedValue({
        providerName: 'A1Topup',
        balance: 9850.5,
        currency: 'INR',
        lastCheckedAt: new Date('2026-12-04T00:00:00Z'),
      }),
    });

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

    await checkProviderBalance({}, res, jest.fn());
    expect(res.statusCode).toBe(401);
    expect(res.body.success).toBe(false);
    expect(res.body.code).toBe('PROVIDER_AUTH_FAILED');
    expect(res.body.retryable).toBe(true);
    expect(res.body.data.balance).toBe(9850.5);
    expect(res.body.data.isCachedFallback).toBe(true);
  });

  test('6. Network failure handling maps PROVIDER_NETWORK_ERROR on balance and PROVIDER_TIMEOUT on recharge', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {});
    jest.spyOn(console, 'log').mockImplementation(() => {});

    const timeoutErr = new Error('timeout of 10000ms exceeded');
    timeoutErr.code = 'ECONNABORTED';
    jest.spyOn(a1TopupProvider.client, 'get').mockRejectedValue(timeoutErr);

    await expect(a1TopupProvider.balance()).rejects.toMatchObject({
      code: 'PROVIDER_NETWORK_ERROR',
      statusCode: 503,
    });

    const rechargeRes = await a1TopupProvider.recharge({
      orderId: 'ORD_TIMEOUT_1',
      mobileNumber: '9876543210',
      amount: 199,
      operatorCode: 'RC',
      circleCode: '4',
    });
    expect(rechargeRes.success).toBe(false);
    expect(rechargeRes.status).toBe('PROVIDER_TIMEOUT');
  });
});
