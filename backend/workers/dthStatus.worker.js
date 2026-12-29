const RechargeTransaction = require('../models/RechargeTransaction');
const dthStatusService = require('../services/dthStatus.service');
const logger = require('../utils/logger');

let isRunning = false;
let timerId = null;

/**
 * Dedicated Background Worker for DTH Pending Status Sync
 */
class DthStatusWorker {
  /**
   * Processes all pending DTH transactions in MongoDB.
   */
  async processPendingDth() {
    if (isRunning) {
      return;
    }

    isRunning = true;

    try {
      // 1. Query pending DTH transactions
      const pendingTxns = await RechargeTransaction.find({
        serviceType: 'dth',
        status: { $in: ['PENDING', 'PROCESSING', 'RECHARGE_PROCESSING'] }
      }).limit(20);

      if (pendingTxns.length === 0) {
        isRunning = false;
        return;
      }

      for (const txn of pendingTxns) {
        // Reviewer Isolation Double-Lock Guard
        const reviewerService = require('../services/reviewer.service');
        if (txn.providerName === 'TEST_REVIEWER_SANDBOX' || (await reviewerService.isReviewerUserId(txn.userId))) {
          continue;
        }

        try {
          await dthStatusService.checkDthStatus(txn.orderId);
        } catch (err) {
          logger.error('DTH', `Status check failed for order ${txn.orderId}: ${err.message}`);
        }
      }
    } catch (error) {
      logger.error('DTH', `Pending status worker error: ${error.message}`);
    } finally {
      isRunning = false;
    }
  }

  /**
   * Starts the background cron/interval worker.
   * @param {number} intervalMs - Poll interval in milliseconds (default: 30 seconds)
   */
  start(intervalMs = 30000) {
    if (timerId) {
      return;
    }

    // Initial run
    this.processPendingDth();

    timerId = setInterval(() => {
      this.processPendingDth();
    }, intervalMs);
  }

  /**
   * Stops the background worker.
   */
  stop() {
    if (timerId) {
      clearInterval(timerId);
      timerId = null;
    }
  }
}

module.exports = new DthStatusWorker();
