const AppSettings = require('../models/AppSettings');
const { formatConfigPayload } = require('../controllers/systemConfigController');

/**
 * Enforces System Maintenance Mode on retailer transaction & protected endpoints.
 * Admin users, /api/system/config, /api/health, and SSE /api/wallet/events remain accessible.
 */
const enforceMaintenanceMode = async (req, res, next) => {
  try {
    // Allow SSE stream endpoint so clients can receive real-time restoration events
    if (req.path === '/events' || req.originalUrl?.includes('/api/wallet/events')) {
      return next();
    }

    // Allow authenticated admins to manage system even during maintenance
    if (req.user && req.user.role === 'admin') {
      return next();
    }

    const doc = await AppSettings.getAuthoritativeSettings();
    if (doc && doc.maintenanceMode === true) {
      const payload = formatConfigPayload(doc);
      return res.status(503).json({
        success: false,
        code: 'MAINTENANCE_MODE_ACTIVE',
        message: 'A1Recharge is temporarily under maintenance.',
        data: payload,
      });
    }

    return next();
  } catch (err) {
    return next();
  }
};

module.exports = { enforceMaintenanceMode };
