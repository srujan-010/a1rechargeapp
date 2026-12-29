jest.mock('../middleware/authMiddleware', () => ({
  protect: (req, _res, next) => {
    if (!req.user) {
      req.user = { _id: 'retailer_1', accountType: 'RETAILER', role: 'retailer' };
    }
    next();
  },
}));

const Announcement = require('../models/Announcement');
const announcementRouter = require('../routes/announcementRoutes');

function findRouteHandler(method, path) {
  const layer = announcementRouter.stack.find(
    (entry) => entry.route && entry.route.path === path && entry.route.methods[method]
  );
  if (!layer) {
    throw new Error(`Route ${method.toUpperCase()} ${path} not found`);
  }
  return layer.route.stack[layer.route.stack.length - 1].handle;
}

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

describe('Admin-Controlled Announcements Backend Tests', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('GET /active filters expired/inactive, enforces targeting, and sorts by priority', async () => {
    const now = Date.now();
    const docs = [
      {
        _id: 'ann_low',
        title: 'General Info',
        message: 'Low priority update',
        category: 'General Information',
        operator: 'All Operators',
        priority: 'LOW',
        displayFrequency: 'ONCE_PER_DAY',
        status: 'ACTIVE',
        targetAudience: 'ALL_RETAILERS',
        startAt: new Date(now - 60000),
        expiresAt: null,
        createdAt: new Date(now - 10000),
        readBy: [],
        dismissedBy: [],
      },
      {
        _id: 'ann_jio',
        title: 'Jio Recharge Update',
        message: 'Jio ₹299 and ₹319 plans unavailable.',
        category: 'Service Unavailable',
        operator: 'Jio',
        priority: 'HIGH',
        displayFrequency: 'ONCE_PER_SESSION',
        status: 'ACTIVE',
        targetAudience: 'SELECTED_RETAILERS',
        targetRetailers: ['retailer_1'],
        startAt: new Date(now - 60000),
        expiresAt: new Date(now + 3600000),
        createdAt: new Date(now - 5000),
        readBy: [],
        dismissedBy: [],
      },
      {
        _id: 'ann_airtel_other',
        title: 'Airtel VIP Notice',
        message: 'Only for retailer_2',
        category: 'Recharge Plan Update',
        operator: 'Airtel',
        priority: 'CRITICAL',
        displayFrequency: 'ONCE_PER_DAY',
        status: 'ACTIVE',
        targetAudience: 'SELECTED_RETAILERS',
        targetRetailers: ['retailer_2'],
        startAt: new Date(now - 60000),
        expiresAt: null,
        createdAt: new Date(now - 2000),
        readBy: [],
        dismissedBy: [],
      },
      {
        _id: 'ann_expired',
        title: 'Expired Notice',
        message: 'Already expired',
        category: 'General Information',
        operator: 'All Operators',
        priority: 'CRITICAL',
        displayFrequency: 'ONCE_PER_DAY',
        status: 'ACTIVE',
        targetAudience: 'ALL_RETAILERS',
        startAt: new Date(now - 120000),
        expiresAt: new Date(now - 1000),
        createdAt: new Date(now - 1000),
        readBy: [],
        dismissedBy: [],
      },
      {
        _id: 'ann_dismissed',
        title: 'Dismissed Until Dismissed',
        message: 'Should stay hidden for retailer_1',
        category: 'Important Announcement',
        operator: 'All Operators',
        priority: 'CRITICAL',
        displayFrequency: 'UNTIL_DISMISSED',
        status: 'ACTIVE',
        targetAudience: 'ALL_RETAILERS',
        startAt: new Date(now - 60000),
        expiresAt: null,
        createdAt: new Date(now - 1000),
        readBy: [],
        dismissedBy: [{ userId: 'retailer_1', dismissedAt: new Date() }],
      },
    ];

    jest.spyOn(Announcement, 'find').mockReturnValue({
      sort: jest.fn().mockReturnValue({
        lean: jest.fn().mockResolvedValue(docs),
      }),
    });

    const handler = findRouteHandler('get', '/active');
    const req = { user: { _id: 'retailer_1', accountType: 'RETAILER', role: 'retailer' } };
    const res = makeRes();

    await handler(req, res, jest.fn());

    expect(res.statusCode).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body.data.map((d) => d._id)).toEqual(['ann_jio', 'ann_low']);
    expect(res.body.data[0].operator).toBe('Jio');
  });

  test('GET /history returns active and expired announcements targeted to retailer', async () => {
    const now = Date.now();
    const docs = [
      {
        _id: 'ann_active',
        title: 'Active Notice',
        message: 'Still active',
        category: 'General Information',
        operator: 'All Operators',
        priority: 'MEDIUM',
        displayFrequency: 'ONCE_PER_DAY',
        status: 'ACTIVE',
        targetAudience: 'ALL_RETAILERS',
        startAt: new Date(now - 60000),
        expiresAt: null,
        createdAt: new Date(now - 5000),
        readBy: [{ userId: 'retailer_1' }],
        dismissedBy: [],
      },
      {
        _id: 'ann_expired',
        title: 'Old Notice',
        message: 'Expired',
        category: 'Maintenance Notice',
        operator: 'All Operators',
        priority: 'HIGH',
        displayFrequency: 'ONCE_PER_DAY',
        status: 'ACTIVE',
        targetAudience: 'ALL_RETAILERS',
        startAt: new Date(now - 120000),
        expiresAt: new Date(now - 1000),
        createdAt: new Date(now - 10000),
        readBy: [],
        dismissedBy: [],
      },
    ];

    jest.spyOn(Announcement, 'find').mockReturnValue({
      sort: jest.fn().mockReturnValue({
        limit: jest.fn().mockReturnValue({
          lean: jest.fn().mockResolvedValue(docs),
        }),
      }),
    });

    const handler = findRouteHandler('get', '/history');
    const req = { user: { _id: 'retailer_1', accountType: 'RETAILER', role: 'retailer' } };
    const res = makeRes();

    await handler(req, res, jest.fn());

    expect(res.statusCode).toBe(200);
    expect(res.body.data).toHaveLength(2);
    expect(res.body.data[0].isRead).toBe(true);
    expect(res.body.data[1].effectiveStatus).toBe('EXPIRED');
    expect(res.body.data[1].isRead).toBe(false);
  });

  test('POST /:id/read and POST /:id/dismiss record user state', async () => {
    const spy = jest.spyOn(Announcement, 'findOneAndUpdate').mockReturnValue({
      lean: jest.fn().mockResolvedValue({ _id: 'ann_1' }),
    });

    const readHandler = findRouteHandler('post', '/:id/read');
    const dismissHandler = findRouteHandler('post', '/:id/dismiss');
    const req = { params: { id: 'ann_1' }, user: { _id: 'retailer_1' } };

    const readRes = makeRes();
    await readHandler(req, readRes, jest.fn());
    expect(readRes.statusCode).toBe(200);
    expect(readRes.body.success).toBe(true);

    const dismissRes = makeRes();
    await dismissHandler(req, dismissRes, jest.fn());
    expect(dismissRes.statusCode).toBe(200);
    expect(dismissRes.body.success).toBe(true);
    expect(spy).toHaveBeenCalledTimes(2);
  });
});
