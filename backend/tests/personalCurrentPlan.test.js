const RechargeTransaction = require('../models/RechargeTransaction');
const UserPlanCache = require('../models/UserPlanCache');
const planApiService = require('../services/planapi.service');
const { getCurrentPlan } = require('../controllers/personalController');

function makeRes() {
  return {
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
}

describe('Personal getCurrentPlan Controller', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('filters transactions by serviceType mobile and user mobileNumber, and does not hardcode Airtel fallback', async () => {
    const findOneSpy = jest.spyOn(RechargeTransaction, 'findOne').mockImplementation(() => ({
      sort: jest.fn().mockReturnValue({
        lean: jest.fn().mockResolvedValue(null),
      }),
    }));
    jest.spyOn(UserPlanCache, 'findOne').mockResolvedValue(null);
    jest.spyOn(planApiService, 'detectMobileOperator').mockResolvedValue({ success: false, data: {} });

    const req = {
      user: { _id: 'user_1', phone: '9876543210' },
    };
    const res = makeRes();

    await getCurrentPlan(req, res);

    expect(res.statusCode).toBe(200);
    expect(res.body.hasActivePlan).toBe(false);
    expect(res.body.data).toBeNull();

    // Every RechargeTransaction.findOne query must scope to serviceType: 'mobile' and mobileNumber: '9876543210'
    for (const call of findOneSpy.mock.calls) {
      expect(call[0].serviceType).toBe('mobile');
      expect(call[0].mobileNumber).toBe('9876543210');
    }
  });

  test('returns verified mobile plan when user has a valid monthly/yearly mobile recharge on their own number', async () => {
    let callCount = 0;
    jest.spyOn(RechargeTransaction, 'findOne').mockImplementation(() => ({
      sort: jest.fn().mockReturnValue({
        lean: jest.fn().mockImplementation(async () => {
          callCount++;
          if (callCount === 1) return null; // pending
          return {
            mobileNumber: '9876543210',
            internalOperatorName: 'Jio',
            operatorCode: 'RC',
            amount: 299,
            planName: '28 Days Unlimited',
            planType: 'UNLIMITED',
            status: 'SUCCESS',
          };
        }),
      }),
    }));
    jest.spyOn(UserPlanCache, 'findOne').mockResolvedValue(null);
    jest.spyOn(planApiService, 'detectMobileOperator').mockResolvedValue({ success: false, data: {} });

    const req = {
      user: { _id: 'user_1', phone: '9876543210' },
    };
    const res = makeRes();

    await getCurrentPlan(req, res);

    expect(res.statusCode).toBe(200);
    expect(res.body.hasActivePlan).toBe(true);
    expect(res.body.data.operatorName).toBe('Jio');
    expect(res.body.data.amount).toBe(299);
    expect(res.body.data.mobileNumber).toBe('9876543210');
  });
});
