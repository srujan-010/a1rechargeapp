const fs = require('fs');
const path = require('path');
const logger = require('../utils/logger');
const ProviderOperator = require('../models/ProviderOperator');
const planApiService = require('../services/planapi.service');
const { fetchMobilePlans, fetchDthPlans } = require('../controllers/planapi.controller');

describe('Backend Logging Cleanup & DTH Reconciliation Removal', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('DTH reconciliation service is removed and not referenced in server.js', () => {
    const servicePath = path.join(__dirname, '../services/reconcileDthTransactions.service.js');
    expect(fs.existsSync(servicePath)).toBe(false);

    const serverSource = fs.readFileSync(path.join(__dirname, '../server.js'), 'utf8');
    expect(serverSource).not.toMatch(/reconcileDthTransactions/i);
    expect(serverSource).not.toMatch(/DTH RECONCILIATION/i);
  });

  test('logger masks sensitive tokens, headers, and phone numbers', () => {
    const logSpy = jest.spyOn(console, 'log').mockImplementation(() => {});
    expect(logger.maskPhone('9876543210')).toBe('******3210');
    expect(logger.maskToken('abcdef123456')).toBe('abc***456');

    logger.info('Auth', 'Header Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig&token=secret123');
    expect(logSpy).toHaveBeenCalledTimes(1);
    const printed = logSpy.mock.calls[0][0];
    expect(printed).not.toContain('eyJhbGciOiJIUzI1NiJ9');
    expect(printed).not.toContain('secret123');
    expect(printed).toContain('[REDACTED]');
  });

  test('plan fetching emits exactly one concise success log and one concise failure log', async () => {
    const logSpy = jest.spyOn(console, 'log').mockImplementation(() => {});
    const errSpy = jest.spyOn(console, 'error').mockImplementation(() => {});

    jest.spyOn(ProviderOperator, 'findOne').mockResolvedValue(null);
    jest.spyOn(planApiService, 'fetchMobilePlans').mockResolvedValue({
      success: true,
      data: { ERROR: '0', STATUS: '1', RDATA: [{ rs: 299 }] },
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

    await fetchMobilePlans({ query: { operatorcode: 'JIO', circle: '10' } }, res, jest.fn());
    expect(res.statusCode).toBe(200);
    expect(logSpy).toHaveBeenCalledTimes(1);
    expect(logSpy.mock.calls[0][0]).toBe('[Plans] Plans fetched successfully');

    jest.spyOn(planApiService, 'fetchDthPlans').mockRejectedValue(new Error('Upstream timeout'));
    await fetchDthPlans({ query: { operatorcode: '24' } }, res, jest.fn());
    expect(res.statusCode).toBe(500);
    expect(errSpy).toHaveBeenCalledTimes(1);
    expect(errSpy.mock.calls[0][0]).toBe('[Plans] ERROR: Failed to fetch plans: Upstream timeout');
  });
});
