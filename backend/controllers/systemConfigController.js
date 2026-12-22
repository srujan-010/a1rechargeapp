const AppSettings = require('../models/AppSettings');
const realtimeService = require('../services/realtime.service');

const formatConfigPayload = (doc) => ({
  maintenanceMode: Boolean(doc?.maintenanceMode),
  maintenanceTitle: doc?.maintenanceTitle || "We're Under Maintenance!",
  maintenanceMessage:
    doc?.maintenanceMessage ||
    'A1Recharge is temporarily unavailable while we perform important system improvements. We appreciate your patience.',
  expectedRestorationMessage:
    doc?.expectedRestorationMessage !== undefined && doc?.expectedRestorationMessage !== null
      ? String(doc.expectedRestorationMessage)
      : "We'll be back soon.",
  maintenanceImageUrl: doc?.maintenanceIllustration || doc?.maintenanceImageUrl || '',
  updatedAt: (doc?.maintenanceUpdatedAt || doc?.updatedAt)
    ? new Date(doc.maintenanceUpdatedAt || doc.updatedAt).toISOString()
    : new Date().toISOString(),
});

// @desc    Get global remote system configuration from authoritative AppSettings
// @route   GET /api/system/config
// @access  Public
const getSystemConfig = async (req, res, next) => {
  try {
    const doc = await AppSettings.getAuthoritativeSettings();
    return res.status(200).json({
      success: true,
      data: formatConfigPayload(doc),
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Update global maintenance mode configuration in authoritative AppSettings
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
      maintenanceIllustration,
    } = req.body || {};

    const update = {
      maintenanceUpdatedAt: new Date(),
    };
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
    const img = maintenanceIllustration !== undefined ? maintenanceIllustration : maintenanceImageUrl;
    if (img !== undefined) {
      update.maintenanceIllustration = String(img).trim();
    }

    const existing = await AppSettings.findOne().select('_id').lean();
    let doc;
    if (existing) {
      doc = await AppSettings.findByIdAndUpdate(
        existing._id,
        { $set: update },
        { new: true }
      ).lean();
    } else {
      doc = await AppSettings.create(update);
      doc = doc.toObject();
    }

    const payload = formatConfigPayload(doc);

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
