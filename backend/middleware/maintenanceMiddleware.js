const SystemConfig = require('../models/SystemConfig');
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

    const doc = await SystemConfig.findOne({ key: 'global' }).lean();
    if (doc && doc.maintenanceMode === true) {
      const payload = formatConfigPayload(doc);
      return res.status(503).json({
        success: false,
        code: 'MAINTENANCE_MODE',
        message: payload.maintenanceMessage,
        data: payload,
      });
    }

    return next();
  } catch (err) {
    // Fail open only if config DB read transiently errors; do not crash unrelated routes
    return next();
  }
};

module.exports = { enforceMaintenanceMode };
