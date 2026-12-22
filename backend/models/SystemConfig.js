const mongoose = require('mongoose');

const systemConfigSchema = new mongoose.Schema(
  {
    key: {
      type: String,
      required: true,
      unique: true,
      default: 'global',
    },
    maintenanceMode: {
      type: Boolean,
      default: false,
    },
    maintenanceTitle: {
      type: String,
      default: "We're Under Maintenance!",
    },
    maintenanceMessage: {
      type: String,
      default:
        'A1Recharge is temporarily unavailable while we perform important system improvements. We appreciate your patience.',
    },
    expectedRestorationMessage: {
      type: String,
      default: "We'll be back soon.",
    },
    maintenanceImageUrl: {
      type: String,
      default: '',
    },
    updatedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      default: null,
    },
  },
  { timestamps: true }
);

systemConfigSchema.statics.getGlobalConfig = async function getGlobalConfig() {
  let doc = await this.findOne({ key: 'global' }).lean();
  if (!doc) {
    doc = await this.create({ key: 'global' });
    doc = doc.toObject();
  }
  return doc;
};

module.exports = mongoose.model('SystemConfig', systemConfigSchema);
