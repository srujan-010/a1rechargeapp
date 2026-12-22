// backend/services/realtime.service.js
/**
 * Real-time Server-Sent Events (SSE) dispatch service for A1 Recharge.
 * Delivers instant wallet balance and transaction history updates to authenticated retailers.
 */
class RealtimeService {
  constructor() {
    // Map of userId (string) -> Set of active Express Response objects
    this.clients = new Map();
    this._startHeartbeat();
  }

  /**
   * Heartbeat keepalive ping to prevent proxy/NAT/mobile network timeouts.
   * Runs every 20 seconds.
   */
  _startHeartbeat() {
    this.heartbeatInterval = setInterval(() => {
      for (const [userId, clientSet] of this.clients.entries()) {
        for (const res of clientSet) {
          try {
            res.write(': keepalive\n\n');
          } catch (err) {
            clientSet.delete(res);
          }
        }
        if (clientSet.size === 0) {
          this.clients.delete(userId);
        }
      }
    }, 20000);

    // Don't keep Node process alive just for the heartbeat in tests
    if (this.heartbeatInterval.unref) {
      this.heartbeatInterval.unref();
    }
  }

  /**
   * Register a new SSE connection for a verified user.
   */
  addClient(userId, res) {
    if (!userId) return;
    const uId = String(userId);

    if (!this.clients.has(uId)) {
      this.clients.set(uId, new Set());
    }
    const clientSet = this.clients.get(uId);
    clientSet.add(res);

    console.log(`[REALTIME SSE] Client connected for user ${uId}. Active connections: ${clientSet.size}`);

    // Send initial connected handshake event
    const handshake = {
      connected: true,
      userId: uId,
      serverTime: new Date().toISOString(),
    };
    try {
      res.write(`event: connected\ndata: ${JSON.stringify(handshake)}\n\n`);
    } catch (e) {
      console.warn(`[REALTIME SSE] Handshake write failed for user ${uId}:`, e.message);
    }

    res.on('close', () => {
      clientSet.delete(res);
      if (clientSet.size === 0) {
        this.clients.delete(uId);
      }
      console.log(`[REALTIME SSE] Client disconnected for user ${uId}. Remaining: ${clientSet.size}`);
    });
  }

  /**
   * Returns whether a user currently has an active SSE connection.
   */
  isUserConnected(userId) {
    if (!userId) return false;
    const clientSet = this.clients.get(String(userId));
    return !!(clientSet && clientSet.size > 0);
  }

  /**
   * Low-level emit method sending named SSE event and JSON payload.
   */
  emitToUser(userId, eventName, payload) {
    if (!userId) return;
    const uId = String(userId);
    const clientSet = this.clients.get(uId);

    if (!clientSet || clientSet.size === 0) {
      return;
    }

    const eventString = `event: ${eventName}\ndata: ${JSON.stringify(payload)}\n\n`;
    console.log(`[REALTIME SSE] Emitting "${eventName}" to user ${uId} (${clientSet.size} conn)`);

    for (const res of clientSet) {
      try {
        res.write(eventString);
      } catch (err) {
        console.error(`[REALTIME SSE] Failed to write event to user ${uId}:`, err.message);
        clientSet.delete(res);
      }
    }
    if (clientSet.size === 0) {
      this.clients.delete(uId);
    }
  }

  /**
   * Broadcast a named SSE event to all currently connected clients.
   */
  broadcast(eventName, payload) {
    const eventString = `event: ${eventName}\ndata: ${JSON.stringify(payload)}\n\n`;
    for (const [userId, clientSet] of this.clients.entries()) {
      for (const res of clientSet) {
        try {
          res.write(eventString);
        } catch (err) {
          clientSet.delete(res);
        }
      }
      if (clientSet.size === 0) {
        this.clients.delete(userId);
      }
    }
  }

  /**
   * Authoritative wallet update event emitter.
   * Emitted after any balance or hold mutation commits to MongoDB.
   */
  emitWalletUpdate(userId, options = {}) {
    if (!userId) return;
    const {
      operationType = 'WALLET_UPDATED',
      walletBalancePaise,
      holdAmountPaise = 0,
      availablePaise,
      amountPaise = null,
      transactionId = null,
      referenceId = null,
      reason = null,
    } = options;

    const eventId = `EVT_W_${Date.now()}_${Math.floor(Math.random() * 1000000)}`;
    const bal = Math.round(walletBalancePaise || 0);
    const hold = Math.round(holdAmountPaise || 0);
    const avail = Math.round(availablePaise != null ? availablePaise : Math.max(0, bal - hold));

    const payload = {
      eventId,
      retailerId: String(userId),
      operationType,
      walletBalancePaise: bal,
      holdAmountPaise: hold,
      availablePaise: avail,
      amountPaise: amountPaise != null ? Math.round(amountPaise) : null,
      transactionId: transactionId ? String(transactionId) : null,
      referenceId: referenceId ? String(referenceId) : null,
      reason: reason || null,
      updatedAt: new Date().toISOString(),
    };

    this.emitToUser(userId, 'wallet.updated', payload);
  }

  /**
   * Authoritative transaction update event emitter.
   * Emitted after any new transaction or status transition commits to MongoDB.
   */
  emitTransactionUpdate(userId, options = {}) {
    if (!userId) return;
    const {
      operationType = 'TRANSACTION_UPDATED',
      transactionId = null,
      referenceId = null,
      status = 'success',
      serviceType = null,
      amountPaise = null,
      isCredit = null,
    } = options;

    const eventId = `EVT_T_${Date.now()}_${Math.floor(Math.random() * 1000000)}`;
    const payload = {
      eventId,
      retailerId: String(userId),
      operationType,
      transactionId: transactionId ? String(transactionId) : null,
      referenceId: referenceId ? String(referenceId) : null,
      status: String(status || 'success').toLowerCase(),
      serviceType: serviceType || null,
      amountPaise: amountPaise != null ? Math.round(amountPaise) : null,
      isCredit: isCredit != null ? Boolean(isCredit) : null,
      updatedAt: new Date().toISOString(),
    };

    this.emitToUser(userId, 'transaction.updated', payload);
  }
}

module.exports = new RealtimeService();

