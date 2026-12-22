const express = require('express');
const router = express.Router();
const { getSystemConfig, updateMaintenanceMode } = require('../controllers/systemConfigController');
const { protect, admin } = require('../middleware/authMiddleware');

router.get('/config', getSystemConfig);
router.put('/maintenance', protect, admin, updateMaintenanceMode);
router.post('/maintenance', protect, admin, updateMaintenanceMode);

module.exports = router;
