// lib/core/services/wallet_sync_manager.dart
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';
import '../providers/core_providers.dart';
import '../services/connectivity_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../utils/logger.dart';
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
  Timer? _reconnectTimer;
  Timer? _fallbackPollingTimer;

  bool _isDisposed = false;
  bool _isConnecting = false;
  bool _isConnected = false;
  bool _isForeground = true;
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
        syncAuthoritativeData();
      } else {
        AppLogger.warning('[WALLET_SYNC] Network offline.', tag: 'WalletSync');
        _disconnectSSE();
      }
    });

    // 2. Listen for session changes (login / logout)
    ref.listen<AsyncValue<SessionUser?>>(sessionProvider, (prev, next) {
      final user = next.valueOrNull;
      if (user != null && user.isRetailer) {
        AppLogger.info('[WALLET_SYNC] Active retailer session detected (${user.id}). Connecting real-time stream...', tag: 'WalletSync');
        connect();
        syncAuthoritativeData();
      } else {
        AppLogger.info('[WALLET_SYNC] Session ended or personal account. Disconnecting sync stream.', tag: 'WalletSync');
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

    // 3. Connect immediately if session is already active
    final currentUser = ref.read(sessionProvider).valueOrNull;
    if (currentUser != null && currentUser.isRetailer) {
      connect();
    }

    // 4. Start fallback periodic polling (active only if SSE is disconnected and app is foregrounded)
    _startFallbackPolling();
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

  /// Lifecycle callback when app returns to foreground.
  void onAppResumed() {
    _isForeground = true;
    AppLogger.info('[WALLET_SYNC] App resumed. Triggering immediate authoritative sync and connection check...', tag: 'WalletSync');

    // Reconnect SSE if offline or dropped in background
    if (!_isConnected && !_isConnecting) {
      _reconnectAttempts = 0;
      connect();
    }

    // Immediately pull latest authoritative financial data
    syncAuthoritativeData();

    // Ensure fallback polling is running
    _startFallbackPolling();
  }

  /// Lifecycle callback when app goes into background.
  void onAppPaused() {
    _isForeground = false;
    AppLogger.info('[WALLET_SYNC] App paused. Suspending fallback polling.', tag: 'WalletSync');
    _fallbackPollingTimer?.cancel();
    _fallbackPollingTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  /// Fallback periodic polling every 35 seconds.
  /// Runs ONLY if app is foregrounded and SSE stream is not currently connected.
  void _startFallbackPolling() {
    _fallbackPollingTimer?.cancel();
    _fallbackPollingTimer = Timer.periodic(const Duration(seconds: 35), (timer) {
      if (!_isForeground || _isDisposed) {
        timer.cancel();
        return;
      }

      // If SSE is connected, fallback polling is NOT needed (0 extra requests!)
      if (_isConnected) {
        return;
      }

      final session = ref.read(sessionProvider).valueOrNull;
      if (session == null || session.isPersonal) return;

      AppLogger.info('[WALLET_SYNC] Fallback polling triggered (SSE not connected).', tag: 'WalletSync');
      syncAuthoritativeData();

      // Attempt to re-establish SSE connection while polling
      if (!_isConnecting) {
        connect();
      }
    });
  }

  void disconnect() {
    _disconnectSSE();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _fallbackPollingTimer?.cancel();
    _fallbackPollingTimer = null;
  }

  void dispose() {
    _isDisposed = true;
    disconnect();
    _connectivitySubscription?.cancel();
    _fcmSubscription?.cancel();
  }
}
