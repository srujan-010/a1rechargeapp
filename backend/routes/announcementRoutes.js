const express = require('express');
const router = express.Router();
const { protect } = require('../middleware/authMiddleware');
const Announcement = require('../models/Announcement');

const PRIORITY_WEIGHT = {
  CRITICAL: 4,
  HIGH: 3,
  MEDIUM: 2,
  LOW: 1,
};

router.use(protect);

function isTargetedToRetailer(doc, userId, userAccountType, userRole) {
  if (doc.targetAudience === 'SELECTED_RETAILERS') {
    const allowedIds = (doc.targetRetailers || []).map((id) => String(id));
    return Boolean(userId && allowedIds.includes(String(userId)));
  }
  if (doc.targetAudience === 'SELECTED_GROUPS') {
    const allowedGroups = (doc.targetGroups || []).map((g) => String(g).toUpperCase());
    return allowedGroups.includes(userAccountType) || allowedGroups.includes(userRole);
  }
  return true;
}

function mapAnnouncementForRetailer(doc, userId, now) {
  const uid = userId ? String(userId) : '';
  const isRead = uid
    ? (doc.readBy || []).some((entry) => String(entry.userId) === uid)
    : false;
  const isDismissed = uid
    ? (doc.dismissedBy || []).some((entry) => String(entry.userId) === uid)
    : false;

  return {
    _id: doc._id,
    title: doc.title,
    message: doc.message,
    category: doc.category,
    operator: doc.operator,
    priority: doc.priority,
    imageUrl: doc.imageUrl || '',
    actionLabel: doc.actionLabel || '',
    actionDestination: doc.actionDestination || '',
    displayFrequency: doc.displayFrequency,
    isMandatory: Boolean(doc.isMandatory),
    isBlockingEmergency: Boolean(doc.isBlockingEmergency),
    effectiveStatus: Announcement.computeEffectiveStatus(doc, now),
    isRead,
    isDismissed,
    startAt: doc.startAt,
    expiresAt: doc.expiresAt,
    createdAt: doc.createdAt,
    updatedAt: doc.updatedAt,
  };
}

// @desc    Fetch Active Announcements for Authenticated Retailer
// @route   GET /api/announcements/active
router.get('/active', async (req, res, next) => {
  try {
    const now = new Date();
    const userId = req.user?._id;
    const userAccountType = String(req.user?.accountType || 'PERSONAL').toUpperCase();
    const userRole = String(req.user?.role || 'retailer').toUpperCase();

    const candidates = await Announcement.find({
      status: { $in: ['ACTIVE', 'SCHEDULED'] },
      startAt: { $lte: now },
      $or: [{ expiresAt: null }, { expiresAt: { $gt: now } }],
    })
      .sort({ createdAt: -1 })
      .lean();

    const activeForRetailer = candidates
      .filter((doc) => {
        if (Announcement.computeEffectiveStatus(doc, now) !== 'ACTIVE') return false;
        if (!isTargetedToRetailer(doc, userId, userAccountType, userRole)) return false;

        if (doc.displayFrequency === 'UNTIL_DISMISSED' && userId) {
          const isDismissed = (doc.dismissedBy || []).some(
            (entry) => String(entry.userId) === String(userId)
          );
          if (isDismissed) return false;
        }

        return true;
      })
      .sort((a, b) => {
        const diff = (PRIORITY_WEIGHT[b.priority] || 0) - (PRIORITY_WEIGHT[a.priority] || 0);
        if (diff !== 0) return diff;
        return new Date(b.createdAt) - new Date(a.createdAt);
      })
      .map((doc) => mapAnnouncementForRetailer(doc, userId, now));

    res.status(200).json({ success: true, data: activeForRetailer });
  } catch (error) {
    next(error);
  }
});

// @desc    Fetch Announcement History (Active + Previously Received) for Notification Centre
// @route   GET /api/announcements/history
router.get('/history', async (req, res, next) => {
  try {
    const now = new Date();
    const userId = req.user?._id;
    const userAccountType = String(req.user?.accountType || 'PERSONAL').toUpperCase();
    const userRole = String(req.user?.role || 'retailer').toUpperCase();

    const candidates = await Announcement.find({
      status: { $ne: 'DRAFT' },
      startAt: { $lte: now },
    })
      .sort({ createdAt: -1 })
      .limit(50)
      .lean();

    const history = candidates
      .filter((doc) => {
        const effective = Announcement.computeEffectiveStatus(doc, now);
        if (effective === 'DRAFT' || effective === 'SCHEDULED') return false;
        return isTargetedToRetailer(doc, userId, userAccountType, userRole);
      })
      .map((doc) => mapAnnouncementForRetailer(doc, userId, now));

    res.status(200).json({ success: true, data: history });
  } catch (error) {
    next(error);
  }
});

// @desc    Mark Announcement as Read
// @route   POST /api/announcements/:id/read
router.post('/:id/read', async (req, res, next) => {
  try {
    const userId = req.user._id;
    const updated = await Announcement.findOneAndUpdate(
      { _id: req.params.id, 'readBy.userId': { $ne: userId } },
      { $push: { readBy: { userId, readAt: new Date() } } },
      { new: true }
    ).lean();

    res.status(200).json({
      success: true,
      message: 'Announcement marked as read.',
      data: { announcementId: req.params.id, alreadyRecorded: !updated },
    });
  } catch (error) {
    next(error);
  }
});

// @desc    Dismiss Announcement
// @route   POST /api/announcements/:id/dismiss
router.post('/:id/dismiss', async (req, res, next) => {
  try {
    const userId = req.user._id;
    await Announcement.findOneAndUpdate(
      { _id: req.params.id, 'dismissedBy.userId': { $ne: userId } },
      { $push: { dismissedBy: { userId, dismissedAt: new Date() } } },
      { new: true }
    ).lean();

    res.status(200).json({
      success: true,
      message: 'Announcement dismissed.',
      data: { announcementId: req.params.id },
    });
  } catch (error) {
    next(error);
  }
});

module.exports = router;
