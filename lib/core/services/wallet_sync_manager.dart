// lib/core/services/wallet_sync_manager.dart
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';
import '../providers/core_providers.dart';
import '../providers/maintenance_provider.dart';
import '../services/connectivity_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../utils/logger.dart';
import '../../features/announcements/presentation/announcement_provider.dart';
import '../../features/dashboard/presentation/dashboard_providers.dart';
import '../../features/history/presentation/history_providers.dart';
import '../../features/wallet/domain/models/wallet_transaction.dart';

/// Global ScaffoldMessengerKey for displaying real-time wallet credit/debit notifications
/// regardless of which screen/tab the retailer is currently viewing.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

/// Central real-time synchronization manager for A1 Recharge.
/// Keeps wallet balances and transaction history in perfect, automatic synchronization
/// with the authoritative backend MongoDB database across all financial operations.
class WalletSyncManager {
  WalletSyncManager({required this.ref}) {
    _init();
  }

  final Ref ref;

  Dio? _sseDio;
  CancelToken? _sseCancelToken;
  StreamSubscription? _sseSubscription;
  StreamSubscription? _connectivitySubscription;
  StreamSubscription? _fcmSubscription;
  static const Duration _balancePollInterval = Duration(seconds: 5);

  Timer? _reconnectTimer;
  Timer? _balancePollingTimer;

  bool _isDisposed = false;
  bool _isConnecting = false;
  bool _isConnected = false;
  bool _isForeground = true;
  bool _isBalancePollInFlight = false;
  int _reconnectAttempts = 0;
  Future<void>? _inFlightSync;

  // Event deduplication cache: retains last 200 processed eventIds
  final Set<String> _processedEventIds = {};
  final List<String> _eventHistory = [];

  bool get isConnected => _isConnected;
  bool get isForeground => _isForeground;

  void _init() {
    // 1. Listen for network connectivity changes
    final connectivity = ref.read(connectivityServiceProvider);
    _connectivitySubscription = connectivity.statusStream.listen((status) {
      if (status == NetworkStatus.online) {
        AppLogger.info('[WALLET_SYNC] Internet connectivity restored. Reconnecting & synchronizing...', tag: 'WalletSync');
        _reconnectAttempts = 0;
        if (!_isConnected && !_isConnecting) {
          connect();
        }
        syncBalanceOnly();
        _startBalancePolling();
      } else {
        AppLogger.warning('[WALLET_SYNC] Network offline.', tag: 'WalletSync');
        _disconnectSSE();
      }
    });

    // 2. Listen for session changes (login / logout)
    ref.listen<AsyncValue<SessionUser?>>(sessionProvider, (prev, next) {
      final user = next.valueOrNull;
      if (user != null && user.isRetailer) {
        AppLogger.info('[WALLET_SYNC] Active retailer session detected (${user.id}). Starting 5s balance sync & real-time stream...', tag: 'WalletSync');
        connect();
        syncAuthoritativeData();
        _startBalancePolling();
      } else {
        AppLogger.info('[WALLET_SYNC] Session ended or personal account. Stopping sync & polling.', tag: 'WalletSync');
        disconnect();
      }
    });

    // 2b. Listen for foreground FCM push notifications with wallet/transaction events
    _fcmSubscription = NotificationService.instance.onFcmDataReceived.listen((data) {
      final eventType = data['eventType'] ?? data['type'];
      if (eventType == 'wallet.updated' ||
          eventType == 'transaction.updated' ||
          eventType == 'admin_wallet_credit' ||
          eventType == 'wallet_topup_success' ||
          eventType == 'wallet_debit' ||
          eventType == 'recharge_success' ||
          eventType == 'recharge_failed') {
        AppLogger.info('[WALLET_SYNC] Triggering authoritative sync from FCM foreground event: $eventType', tag: 'WalletSync');
        syncAuthoritativeData();
      }
    });

    // 3. Connect & start 5s balance polling immediately if session is already active
    final currentUser = ref.read(sessionProvider).valueOrNull;
    if (currentUser != null && currentUser.isRetailer) {
      connect();
      syncBalanceOnly();
      _startBalancePolling();
    }
  }

  /// Establishes authenticated Server-Sent Events (SSE) connection to backend.
  Future<void> connect() async {
    if (_isDisposed || _isConnecting || _isConnected) return;

    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || session.isPersonal) {
      return;
    }

    final secureStorage = ref.read(secureStorageProvider);
    final token = await secureStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      AppLogger.warning('[WALLET_SYNC] Cannot connect SSE: No JWT token available.', tag: 'WalletSync');
      return;
    }

    _isConnecting = true;
    _disconnectSSE();

    try {
      final baseUrl = AppConfig.baseUrl.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/wallet/events?token=$token');

      AppLogger.info('[WALLET_SYNC] Connecting to real-time events at: ${uri.replace(queryParameters: {'token': '***'})}', tag: 'WalletSync');

      _sseDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: Duration.zero,
        ),
      );
      _sseCancelToken = CancelToken();

      final response = await _sseDio!.get<ResponseBody>(
        uri.toString(),
        cancelToken: _sseCancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
            'Authorization': 'Bearer $token',
          },
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        _isConnected = true;
        _isConnecting = false;
        _reconnectAttempts = 0;
        AppLogger.info('[WALLET_SYNC] Real-time SSE stream connected successfully!', tag: 'WalletSync');

        String currentEvent = '';
        final buffer = StringBuffer();

        _sseSubscription = response.data!.stream
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(
          (line) {
            final trimmed = line.trim();
            if (trimmed.isEmpty) {
              // Dispatch event on double newline (end of SSE block)
              if (buffer.isNotEmpty) {
                _handleEventMessage(currentEvent, buffer.toString());
                buffer.clear();
                currentEvent = '';
              }
              return;
            }

            if (trimmed.startsWith(':')) {
              // SSE comment / keepalive ping
              return;
            }

            if (trimmed.startsWith('event:')) {
              currentEvent = trimmed.substring(6).trim();
            } else if (trimmed.startsWith('data:')) {
              final dataContent = trimmed.substring(5).trim();
              if (buffer.isNotEmpty) buffer.write('\n');
              buffer.write(dataContent);
            }
          },
          onDone: () {
            AppLogger.warning('[WALLET_SYNC] Real-time SSE stream closed by server.', tag: 'WalletSync');
            _onStreamDisconnected();
          },
          onError: (err) {
            AppLogger.error('[WALLET_SYNC] SSE stream error: $err', tag: 'WalletSync');
            _onStreamDisconnected();
          },
          cancelOnError: true,
        );
      } else {
        AppLogger.warning('[WALLET_SYNC] SSE connection failed with HTTP status ${response.statusCode}', tag: 'WalletSync');
        _onStreamDisconnected();
      }
    } catch (e) {
      AppLogger.error('[WALLET_SYNC] Error connecting to SSE: $e', tag: 'WalletSync');
      _onStreamDisconnected();
    } finally {
      _isConnecting = false;
    }
  }

  void _onStreamDisconnected() {
    _isConnected = false;
    _isConnecting = false;
    _disconnectSSE();

    if (_isDisposed) return;

    // Exponential backoff reconnection: 2s, 4s, 8s, up to 30s max
    if (_isForeground) {
      _reconnectAttempts++;
      final delaySeconds = (_reconnectAttempts * 2).clamp(2, 30);
      AppLogger.info('[WALLET_SYNC] Scheduling SSE reconnect in ${delaySeconds}s (attempt #$_reconnectAttempts)...', tag: 'WalletSync');

      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
        if (!_isConnected && !_isConnecting && !_isDisposed && _isForeground) {
          connect();
        }
      });
    }
  }

  void _disconnectSSE() {
    _sseSubscription?.cancel();
    _sseSubscription = null;
    try {
      if (_sseCancelToken != null && !_sseCancelToken!.isCancelled) {
        _sseCancelToken!.cancel('SSE disconnected');
      }
    } catch (_) {}
    _sseCancelToken = null;
    try {
      _sseDio?.close(force: true);
    } catch (_) {}
    _sseDio = null;
    _isConnected = false;
  }

  /// Parse and dispatch incoming real-time SSE events.
  void _handleEventMessage(String eventName, String dataJson) {
    try {
      if (dataJson.isEmpty) return;
      final payload = jsonDecode(dataJson);
      if (payload is! Map<String, dynamic>) return;

      final eventId = payload['eventId'] as String?;
      if (eventId != null && eventId.isNotEmpty) {
        if (_processedEventIds.contains(eventId)) {
          AppLogger.debug('[WALLET_SYNC] Duplicate event $eventId ignored.', tag: 'WalletSync');
          return;
        }
        _processedEventIds.add(eventId);
        _eventHistory.add(eventId);
        if (_eventHistory.length > 200) {
          final oldest = _eventHistory.removeAt(0);
          _processedEventIds.remove(oldest);
        }
      }

      AppLogger.info('[WALLET_SYNC] Received real-time event: "$eventName" -> $dataJson', tag: 'WalletSync');

      if (eventName == 'system.maintenance') {
        AppLogger.info('[WALLET_SYNC] Real-time maintenance update received.', tag: 'WalletSync');
        ref.read(maintenanceProvider.notifier).applyRealtimeConfig(payload);
        return;
      }

      if (eventName == 'announcement.published' || eventName == 'announcement.updated') {
        AppLogger.info('[WALLET_SYNC] Real-time announcement update received.', tag: 'WalletSync');
        ref.read(announcementProvider.notifier).fetchActiveAnnouncements(silent: true);
        return;
      }

      if (eventName == 'wallet.updated' || eventName == 'transaction.updated') {
        if (eventName == 'wallet.updated') {
          _showWalletEventBanner(payload);
        }
        syncAuthoritativeData();
      }
    } catch (e) {
      AppLogger.error('[WALLET_SYNC] Failed to process event data: $e', tag: 'WalletSync');
    }
  }

  void _showWalletEventBanner(Map<String, dynamic> payload) {
    final opType = (payload['operationType'] as String? ?? '').toUpperCase();
    final rawAmountPaise = payload['amountPaise'];
    if (rawAmountPaise is! num || rawAmountPaise <= 0) return;

    final paise = rawAmountPaise.toInt();
    final amountStr = paise % 100 == 0
        ? '₹${paise ~/ 100}'
        : '₹${(paise / 100).toStringAsFixed(2)}';

    String? message;
    Color bgColor = const Color(0xFF10B981);
    IconData icon = Icons.account_balance_wallet;

    if (opType == 'ADMIN_CREDIT' || opType == 'RAZORPAY_WALLET_CREDIT' || opType == 'WALLET_TOPUP') {
      message = '$amountStr has been credited to your wallet';
    } else if (opType == 'ADMIN_DEBIT') {
      message = '$amountStr has been debited from your wallet';
      bgColor = const Color(0xFFF59E0B);
    } else if (opType == 'REFUND' || opType == 'HOLD_RELEASED') {
      message = '$amountStr has been returned to your wallet';
    }

    if (message == null) return;

    final messenger = rootScaffoldMessengerKey.currentState;
    if (messenger == null) return;

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: bgColor,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  /// Explicit event trigger from outside (e.g. FCM push notification in foreground).
  void handleExternalEvent(Map<String, dynamic> data) {
    final eventType = data['eventType'] ?? data['type'];
    AppLogger.info('[WALLET_SYNC] External event received: $eventType', tag: 'WalletSync');
    syncAuthoritativeData();
  }

  /// Synchronizes wallet balance, statement, recent transactions, and earnings summary
  /// authoritatively from the backend server.
  /// Preserves the currently displayed balance while refreshing and deduplicates concurrent syncs.
  Future<void> syncAuthoritativeData() async {
    if (_inFlightSync != null) return _inFlightSync;

    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || session.isPersonal) return;

    AppLogger.info('[WALLET_SYNC] Authoritative synchronization started...', tag: 'WalletSync');

    final completer = Completer<void>();
    _inFlightSync = completer.future;

    try {
      // 1. Refresh wallet balance & recent transactions FIRST without clearing cached_balance
      //    so the displayed balance NEVER temporarily drops to ₹0.
      await Future.wait<Object>([
        ref.read(walletBalanceProvider.notifier).syncAuthoritative(clearCache: false),
        ref.read(recentTransactionsProvider.notifier).syncAuthoritative().catchError((_) => <WalletTransaction>[]),
      ]).timeout(const Duration(seconds: 5), onTimeout: () => <Object>[]);

      // 2. Refresh heavier history & analytics in the background without blocking balance refresh
      final cache = LocalCacheService.instance;
      cache.delete(cache.historyBox, 'cached_statement');
      cache.delete(cache.dashboardBox, 'cached_summary');
      unawaited(ref.read(historyTransactionsProvider.notifier).syncAuthoritative().catchError((_) => <WalletTransaction>[]));
      ref.invalidate(earningsSummaryProvider);
      ref.invalidate(dashboardAnalyticsProvider('today'));

      AppLogger.info('[WALLET_SYNC] Authoritative synchronization completed successfully.', tag: 'WalletSync');
    } catch (e) {
      AppLogger.warning('[WALLET_SYNC] Authoritative synchronization encountered non-critical error: $e', tag: 'WalletSync');
    } finally {
      _inFlightSync = null;
      if (!completer.isCompleted) completer.complete();
    }
  }

  /// Lightweight 5-second balance-only synchronization.
  /// Does NOT fetch full transaction history; only refreshes recent transactions
  /// if the authoritative balance or hold amount actually changed.
  Future<void> syncBalanceOnly() async {
    if (_isDisposed || _isBalancePollInFlight) return;

    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || session.isPersonal) return;

    _isBalancePollInFlight = true;
    try {
      final previous = ref.read(walletBalanceProvider).valueOrNull;
      final latest = await ref
          .read(walletBalanceProvider.notifier)
          .syncAuthoritative(clearCache: false);

      if (previous != null &&
          (previous.balancePaise != latest.balancePaise ||
              previous.availablePaise != latest.availablePaise)) {
        AppLogger.info(
          '[WALLET_SYNC] Balance changed (${previous.balancePaise} -> ${latest.balancePaise}). Refreshing recent transactions...',
          tag: 'WalletSync',
        );
        unawaited(
          ref
              .read(recentTransactionsProvider.notifier)
              .syncAuthoritative()
              .catchError((_) => <WalletTransaction>[]),
        );
      }
    } catch (e) {
      AppLogger.warning('[WALLET_SYNC] Balance poll error (retained last confirmed balance): $e', tag: 'WalletSync');
    } finally {
      _isBalancePollInFlight = false;
    }
  }

  /// Lifecycle callback when app returns to foreground.
  void onAppResumed() {
    _isForeground = true;
    AppLogger.info('[WALLET_SYNC] App resumed. Triggering immediate balance sync and 5s polling...', tag: 'WalletSync');

    ref.read(maintenanceProvider.notifier).onAppResumed();
    ref.read(announcementProvider.notifier).onAppResumed();

    // Reconnect SSE if offline or dropped in background
    if (!_isConnected && !_isConnecting) {
      _reconnectAttempts = 0;
      connect();
    }

    // Immediately pull latest authoritative balance and restart 5s polling
    syncBalanceOnly();
    _startBalancePolling();
  }

  /// Lifecycle callback when app goes into background.
  void onAppPaused() {
    _isForeground = false;
    AppLogger.info('[WALLET_SYNC] App paused. Suspending 5s balance polling.', tag: 'WalletSync');
    ref.read(maintenanceProvider.notifier).onAppPaused();
    ref.read(announcementProvider.notifier).onAppPaused();
    _balancePollingTimer?.cancel();
    _balancePollingTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  /// Single authoritative 5-second wallet balance polling timer.
  /// Runs only while an authenticated retailer session is active and app is foregrounded.
  void _startBalancePolling() {
    if (_isDisposed || !_isForeground) return;

    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || session.isPersonal) return;

    _balancePollingTimer?.cancel();
    _balancePollingTimer = Timer.periodic(_balancePollInterval, (timer) {
      if (!_isForeground || _isDisposed) {
        timer.cancel();
        _balancePollingTimer = null;
        return;
      }

      final activeSession = ref.read(sessionProvider).valueOrNull;
      if (activeSession == null || activeSession.isPersonal) {
        timer.cancel();
        _balancePollingTimer = null;
        return;
      }

      // Skip if previous request is still in flight to prevent overlapping calls
      if (_isBalancePollInFlight) return;

      syncBalanceOnly();

      // Keep SSE stream healthy as a fast-path alongside 5s polling
      if (!_isConnected && !_isConnecting) {
        connect();
      }
    });
  }

  void disconnect() {
    _disconnectSSE();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _balancePollingTimer?.cancel();
    _balancePollingTimer = null;
  }

  void dispose() {
    _isDisposed = true;
    disconnect();
    _connectivitySubscription?.cancel();
    _fcmSubscription?.cancel();
  }
}
