const mongoose = require('mongoose');

// Matches the authoritative Admin Portal `appsettings` collection in MongoDB.
const appSettingsSchema = new mongoose.Schema(
  {
    maintenanceMode: { type: Boolean, default: false },
    maintenanceTitle: { type: String, default: "We're Under Maintenance!" },
    maintenanceMessage: {
      type: String,
      default:
        'A1Recharge is temporarily unavailable while we perform important system improvements. We appreciate your patience.',
    },
    expectedRestorationMessage: { type: String, default: "We'll be back soon." },
    maintenanceIllustration: { type: String, default: '' },
    maintenanceUpdatedAt: { type: Date, default: null },
  },
  {
    collection: 'appsettings',
    timestamps: true,
    strict: false,
  }
);

appSettingsSchema.statics.getAuthoritativeSettings = async function getAuthoritativeSettings() {
  const doc = await this.findOne().lean();
  return doc || null;
};

module.exports = mongoose.model('AppSettings', appSettingsSchema);
