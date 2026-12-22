const SystemConfig = require('../models/SystemConfig');
const realtimeService = require('../services/realtime.service');

const formatConfigPayload = (doc) => ({
  maintenanceMode: !!doc?.maintenanceMode,
  maintenanceTitle: doc?.maintenanceTitle || "We're Under Maintenance!",
  maintenanceMessage:
    doc?.maintenanceMessage ||
    'A1Recharge is temporarily unavailable while we perform important system improvements. We appreciate your patience.',
  expectedRestorationMessage:
    doc?.expectedRestorationMessage !== undefined
      ? String(doc.expectedRestorationMessage || '')
      : "We'll be back soon.",
  maintenanceImageUrl: doc?.maintenanceImageUrl || '',
  updatedAt: doc?.updatedAt ? new Date(doc.updatedAt).toISOString() : new Date().toISOString(),
});

// @desc    Get global remote system configuration (including maintenanceMode)
// @route   GET /api/system/config
// @access  Public
const getSystemConfig = async (req, res, next) => {
  try {
    const doc = await SystemConfig.getGlobalConfig();
    return res.status(200).json({
      success: true,
      data: formatConfigPayload(doc),
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Update global maintenance mode configuration (Super Admin)
// @route   PUT /api/system/maintenance
// @access  Private (Admin)
const updateMaintenanceMode = async (req, res, next) => {
  try {
    const {
      maintenanceMode,
      maintenanceTitle,
      maintenanceMessage,
      expectedRestorationMessage,
      maintenanceImageUrl,
    } = req.body || {};

    const update = {};
    if (typeof maintenanceMode === 'boolean') {
      update.maintenanceMode = maintenanceMode;
    }
    if (maintenanceTitle !== undefined) {
      update.maintenanceTitle = String(maintenanceTitle).trim();
    }
    if (maintenanceMessage !== undefined) {
      update.maintenanceMessage = String(maintenanceMessage).trim();
    }
    if (expectedRestorationMessage !== undefined) {
      update.expectedRestorationMessage = String(expectedRestorationMessage).trim();
    }
    if (maintenanceImageUrl !== undefined) {
      update.maintenanceImageUrl = String(maintenanceImageUrl).trim();
    }
    if (req.user?._id) {
      update.updatedBy = req.user._id;
    }

    const doc = await SystemConfig.findOneAndUpdate(
      { key: 'global' },
      { $set: update, $setOnInsert: { key: 'global' } },
      { new: true, upsert: true }
    ).lean();

    const payload = formatConfigPayload(doc);

    // Broadcast real-time SSE update to all connected retailers immediately
    realtimeService.broadcast('system.maintenance', {
      eventId: `EVT_MAINT_${Date.now()}`,
      ...payload,
    });

    return res.status(200).json({
      success: true,
      message: payload.maintenanceMode
        ? 'System maintenance mode enabled.'
        : 'System maintenance mode disabled.',
      data: payload,
    });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  getSystemConfig,
  updateMaintenanceMode,
  formatConfigPayload,
};
