const mongoose = require('mongoose');

const announcementSchema = new mongoose.Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 160 },
    message: { type: String, required: true, trim: true, maxlength: 2000 },
    category: { type: String, required: true, trim: true, default: 'General Announcement', index: true },
    targetAudience: {
      type: String,
      enum: ['ALL_RETAILERS', 'SELECTED_RETAILERS', 'SELECTED_GROUPS'],
      default: 'ALL_RETAILERS',
      index: true,
    },
    targetRetailers: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
    targetGroups: [{ type: String, trim: true }],
    operator: { type: String, trim: true, default: 'All Operators', index: true },
    priority: { type: String, enum: ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'], default: 'MEDIUM', index: true },
    imageUrl: { type: String, trim: true, default: '' },
    actionLabel: { type: String, trim: true, default: '' },
    actionDestination: { type: String, trim: true, default: '' },
    displayFrequency: {
      type: String,
      enum: ['ONCE_PER_SESSION', 'ONCE_PER_DAY', 'EVERY_APP_LAUNCH', 'UNTIL_DISMISSED'],
      default: 'ONCE_PER_DAY',
    },
    isMandatory: { type: Boolean, default: false },
    isBlockingEmergency: { type: Boolean, default: false },
    status: {
      type: String,
      enum: ['DRAFT', 'SCHEDULED', 'ACTIVE', 'INACTIVE', 'EXPIRED'],
      default: 'ACTIVE',
      index: true,
    },
    startAt: { type: Date, default: Date.now, index: true },
    expiresAt: { type: Date, default: null, index: true },
    readBy: [{ userId: { type: mongoose.Schema.Types.ObjectId, ref: 'User' }, readAt: { type: Date, default: Date.now } }],
    dismissedBy: [{ userId: { type: mongoose.Schema.Types.ObjectId, ref: 'User' }, dismissedAt: { type: Date, default: Date.now } }],
  },
  { timestamps: true }
);

announcementSchema.statics.computeEffectiveStatus = function computeEffectiveStatus(doc, now = new Date()) {
  if (!doc) return 'INACTIVE';
  if (doc.status === 'DRAFT') return 'DRAFT';
  if (doc.status === 'INACTIVE') return 'INACTIVE';
  if (doc.expiresAt && new Date(doc.expiresAt) <= now) return 'EXPIRED';
  if (doc.startAt && new Date(doc.startAt) > now) return 'SCHEDULED';
  return 'ACTIVE';
};

module.exports = mongoose.model('Announcement', announcementSchema);
