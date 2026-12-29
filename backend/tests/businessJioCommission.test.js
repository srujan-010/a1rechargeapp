jest.mock('../controllers/commissionController', () => {
  const actual = jest.requireActual('../controllers/commissionController');
  return {
    ...actual,
    getCommissionForOperatorAndService: jest.fn(async () => null),
  };
});

const OperatorCommission = require('../models/OperatorCommission');
const commissionService = require('../services/commission/commission.service');

describe('BUSINESS + Jio (RC) Commission Configuration Tests', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('BUSINESS + Jio RC resolves active JO slab and computes integer paise for ₹10', async () => {
    const jioBusinessSlab = {
      _id: '6a6099fc563faa67383d124c',
      accountType: 'BUSINESS',
      operatorCode: 'JO',
      operatorName: 'RELIANCE - JIO',
      serviceType: 'mobile',
      commissionType: 'percentage',
      providerCommission: 1.5,
      retailerCommission: 0.5,
      companyCommission: 1.0,
      status: 'ACTIVE',
    };

    jest.spyOn(OperatorCommission, 'findOne').mockImplementation((query) => ({
      lean: jest.fn().mockImplementation(async () => {
        if (query.status !== 'ACTIVE') return null;
        if (query.accountType === 'BUSINESS' && query.$or) {
          return jioBusinessSlab;
        }
        return null;
      }),
    }));

    const result = await commissionService.calculateCommission('RC', 10, 'RELIANCE - JIO', 'mobile', {
      accountType: 'BUSINESS',
    });

    expect(result.accountType).toBe('BUSINESS');
    expect(result.grossAmountPaise).toBe(1000);
    expect(result.retailerCommissionPercentage).toBe(0.5);
    expect(result.retailerCommissionAmountPaise).toBe(5);
    expect(result.netPayablePaise).toBe(995);
  });

  test('PERSONAL + Jio RC uses PERSONAL slab independently', async () => {
    const jioPersonalSlab = {
      _id: '6a8dd26905bccbe6d1376440',
      accountType: 'PERSONAL',
      operatorCode: 'JO',
      operatorName: 'RELIANCE - JIO',
      serviceType: 'mobile',
      commissionType: 'percentage',
      providerCommission: 0.6,
      retailerCommission: 0.3,
      personalCommission: 0.3,
      companyCommission: 0.3,
      status: 'ACTIVE',
    };

    jest.spyOn(OperatorCommission, 'findOne').mockImplementation((query) => ({
      lean: jest.fn().mockImplementation(async () => {
        if (query.status === 'ACTIVE' && query.accountType === 'PERSONAL' && query.$or) {
          return jioPersonalSlab;
        }
        return null;
      }),
    }));

    const result = await commissionService.calculateCommission('RC', 10, 'RELIANCE - JIO', 'mobile', {
      accountType: 'PERSONAL',
    });

    expect(result.accountType).toBe('PERSONAL');
    expect(result.grossAmountPaise).toBe(1000);
    expect(result.retailerCommissionAmountPaise).toBe(3);
    expect(result.netPayablePaise).toBe(997);
  });

  test('supports flat commissionType in paise', async () => {
    jest.spyOn(OperatorCommission, 'findOne').mockImplementation((query) => ({
      lean: jest.fn().mockImplementation(async () => {
        if (query.status === 'ACTIVE' && query.accountType === 'BUSINESS') {
          return {
            _id: 'flat_1',
            accountType: 'BUSINESS',
            operatorCode: 'AT',
            operatorName: 'Airtel',
            serviceType: 'mobile',
            commissionType: 'flat',
            providerCommission: 2.0,
            retailerCommission: 1.5,
            companyCommission: 0.5,
            status: 'ACTIVE',
          };
        }
        return null;
      }),
    }));

    const result = await commissionService.calculateCommission('AT', 100, 'Airtel', 'mobile', {
      accountType: 'BUSINESS',
    });

    expect(result.grossAmountPaise).toBe(10000);
    expect(result.retailerCommissionAmountPaise).toBe(150);
    expect(result.netPayablePaise).toBe(9850);
  });

  test('throws COMMISSION_CONFIGURATION_NOT_FOUND when slab is INACTIVE or missing', async () => {
    jest.spyOn(OperatorCommission, 'countDocuments').mockResolvedValue(20);
    jest.spyOn(OperatorCommission, 'findOne').mockImplementation((query) => ({
      lean: jest.fn().mockImplementation(async () => {
        if (query.status === 'INACTIVE') {
          return { _id: 'inactive_1', accountType: 'BUSINESS', operatorCode: 'JO', status: 'INACTIVE' };
        }
        return null;
      }),
    }));

    await expect(
      commissionService.calculateCommission('RC', 10, 'RELIANCE - JIO', 'mobile', {
        accountType: 'BUSINESS',
      })
    ).rejects.toMatchObject({
      code: 'COMMISSION_CONFIGURATION_NOT_FOUND',
      message: expect.stringContaining('INACTIVE'),
    });

    jest.spyOn(OperatorCommission, 'findOne').mockImplementation(() => ({
      lean: jest.fn().mockResolvedValue(null),
    }));

    await expect(
      commissionService.calculateCommission('RC', 10, 'RELIANCE - JIO', 'mobile', {
        accountType: 'BUSINESS',
      })
    ).rejects.toMatchObject({
      code: 'COMMISSION_CONFIGURATION_NOT_FOUND',
      message: expect.stringContaining('No active commission slab configured'),
    });
  });
});
