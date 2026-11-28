const express = require('express');
const router = express.Router();
const { getBalance, getStatement, topupWallet, getDashboardSummary, getDashboardAnalytics } = require('../controllers/walletController');
const { protect, requireRetailer } = require('../middleware/authMiddleware');

router.use(protect);

// Real-time Server-Sent Events (SSE) stream for instant wallet & transaction synchronization
router.get('/events', (req, res) => {
  res.writeHead(200, {
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache, no-transform',
    'Connection': 'keep-alive',
    'X-Accel-Buffering': 'no',
    'Access-Control-Allow-Origin': req.headers.origin || '*',
    'Access-Control-Allow-Credentials': 'true',
  });
  if (typeof res.flushHeaders === 'function') {
    res.flushHeaders();
  }

  const realtimeService = require('../services/realtime.service');
  realtimeService.addClient(req.user._id, res);
});

// Statement is the universal transaction history endpoint for ALL accounts (Personal and Retailer)
router.get('/statement', getStatement);

// Retailer-only wallet operations
router.get('/balance', requireRetailer, getBalance);
router.post('/topup', requireRetailer, topupWallet);
router.get('/summary', requireRetailer, getDashboardSummary);
router.get('/analytics', requireRetailer, getDashboardAnalytics);

module.exports = router;
