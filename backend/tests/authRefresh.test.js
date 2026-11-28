const jwt = require('jsonwebtoken');
const User = require('../models/User');
const { refreshAccessToken } = require('../controllers/authController');

describe('Auth Refresh Token Endpoint Tests', () => {
  let testUser;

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

  beforeEach(() => {
    process.env.JWT_SECRET = process.env.JWT_SECRET || 'test_jwt_secret_refresh';
    testUser = new User({
      retailerId: 'RET_REFRESH_01',
      name: 'Refresh Tester',
      phone: '9876501234',
      role: 'retailer',
    });
    jest.spyOn(User, 'findById').mockResolvedValue(testUser);
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('Returns 401 when refreshToken is missing', async () => {
    const res = makeRes();
    await refreshAccessToken({ body: {} }, res, jest.fn());
    expect(res.statusCode).toBe(401);
    expect(res.body.success).toBe(false);
  });

  test('Returns 401 when refreshToken is invalid or expired', async () => {
    const res = makeRes();
    await refreshAccessToken({ body: { refreshToken: 'invalid.jwt.token' } }, res, jest.fn());
    expect(res.statusCode).toBe(401);
    expect(res.body.success).toBe(false);
  });

  test('Issues fresh accessToken and refreshToken for valid refreshToken', async () => {
    const validRefresh = jwt.sign(
      { id: testUser._id.toString(), type: 'refresh' },
      process.env.JWT_REFRESH_SECRET || process.env.JWT_SECRET,
      { expiresIn: '365d' },
    );
    const res = makeRes();
    await refreshAccessToken({ body: { refreshToken: validRefresh } }, res, jest.fn());

    expect(res.statusCode).toBe(200);
    expect(res.body.success).toBe(true);
    expect(typeof res.body.data.accessToken).toBe('string');
    expect(typeof res.body.data.refreshToken).toBe('string');

    const decoded = jwt.verify(res.body.data.accessToken, process.env.JWT_SECRET);
    expect(decoded.id).toBe(testUser._id.toString());
  });
});

