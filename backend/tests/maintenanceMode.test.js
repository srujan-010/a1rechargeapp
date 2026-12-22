const AppSettings = require('../models/AppSettings');
const realtimeService = require('../services/realtime.service');
const { getSystemConfig, updateMaintenanceMode } = require('../controllers/systemConfigController');
const { enforceMaintenanceMode } = require('../middleware/maintenanceMiddleware');

describe('Global Maintenance Mode Backend Tests (AppSettings)', () => {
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

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('GET /api/system/config reads authoritative AppSettings', async () => {
    jest.spyOn(AppSettings, 'getAuthoritativeSettings').mockResolvedValue({
      maintenanceMode: true,
      maintenanceTitle: "We're Under Maintenance!",
      maintenanceMessage: 'Scheduled upgrade in progress.',
      expectedRestorationMessage: 'Back at 2:00 PM IST.',
      maintenanceIllustration: 'https://example.com/maint.png',
      maintenanceUpdatedAt: new Date('2026-12-22T08:00:00Z'),
    });

    const res = makeRes();
    await getSystemConfig({}, res, jest.fn());

    expect(res.statusCode).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.maintenanceMode).toBe(true);
    expect(res.body.data.maintenanceTitle).toBe("We're Under Maintenance!");
    expect(res.body.data.expectedRestorationMessage).toBe('Back at 2:00 PM IST.');
    expect(res.body.data.maintenanceImageUrl).toBe('https://example.com/maint.png');
  });

  test('PUT /api/system/maintenance updates AppSettings and broadcasts SSE system.maintenance', async () => {
    const updatedDoc = {
      maintenanceMode: true,
      maintenanceTitle: 'Emergency Maintenance',
      maintenanceMessage: 'Upgrading payment rails.',
      expectedRestorationMessage: 'Back in 30 minutes.',
      maintenanceIllustration: 'https://example.com/maint.png',
      maintenanceUpdatedAt: new Date('2026-12-22T08:10:00Z'),
    };

    jest.spyOn(AppSettings, 'findOne').mockReturnValue({
      select: jest.fn().mockReturnValue({
        lean: jest.fn().mockResolvedValue({ _id: 'settings_1' }),
      }),
    });
    jest.spyOn(AppSettings, 'findByIdAndUpdate').mockReturnValue({
      lean: jest.fn().mockResolvedValue(updatedDoc),
    });
    const broadcastSpy = jest.spyOn(realtimeService, 'broadcast').mockImplementation(() => {});

    const res = makeRes();
    await updateMaintenanceMode(
      {
        user: { _id: 'admin_1', role: 'admin' },
        body: {
          maintenanceMode: true,
          maintenanceTitle: 'Emergency Maintenance',
          maintenanceMessage: 'Upgrading payment rails.',
          expectedRestorationMessage: 'Back in 30 minutes.',
          maintenanceIllustration: 'https://example.com/maint.png',
        },
      },
      res,
      jest.fn()
    );

    expect(res.statusCode).toBe(200);
    expect(res.body.data.maintenanceMode).toBe(true);
    expect(broadcastSpy).toHaveBeenCalledWith(
      'system.maintenance',
      expect.objectContaining({
        maintenanceMode: true,
        maintenanceTitle: 'Emergency Maintenance',
      })
    );
  });

  test('enforceMaintenanceMode blocks retailer requests with 503 MAINTENANCE_MODE_ACTIVE while allowing admin and SSE', async () => {
    jest.spyOn(AppSettings, 'getAuthoritativeSettings').mockResolvedValue({
      maintenanceMode: true,
      maintenanceTitle: "We're Under Maintenance!",
      maintenanceMessage: 'Temporarily down.',
      expectedRestorationMessage: 'Soon.',
    });

    // Retailer blocked with 503
    const retailerRes = makeRes();
    const retailerNext = jest.fn();
    await enforceMaintenanceMode(
      { path: '/recharge/initiate', originalUrl: '/api/services/recharge/initiate', user: { role: 'retailer' } },
      retailerRes,
      retailerNext
    );
    expect(retailerRes.statusCode).toBe(503);
    expect(retailerRes.body.code).toBe('MAINTENANCE_MODE_ACTIVE');
    expect(retailerRes.body.message).toBe('A1Recharge is temporarily under maintenance.');
    expect(retailerNext).not.toHaveBeenCalled();

    // Admin allowed
    const adminNext = jest.fn();
    await enforceMaintenanceMode(
      { path: '/admin/credit', originalUrl: '/api/admin/credit', user: { role: 'admin' } },
      makeRes(),
      adminNext
    );
    expect(adminNext).toHaveBeenCalled();

    // SSE stream allowed for real-time restoration
    const sseNext = jest.fn();
    await enforceMaintenanceMode(
      { path: '/events', originalUrl: '/api/wallet/events', user: { role: 'retailer' } },
      makeRes(),
      sseNext
    );
    expect(sseNext).toHaveBeenCalled();
  });
});
