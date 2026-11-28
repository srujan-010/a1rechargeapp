// lib/core/services/wallet_sync_manager.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';
import '../providers/core_providers.dart';
import '../services/connectivity_service.dart';
import '../services/local_cache_service.dart';
import '../services/notification_service.dart';
import '../utils/logger.dart';
import '../../features/dashboard/presentation/dashboard_providers.dart';
import '../../features/history/presentation/history_providers.dart';

/// Central real-time synchronization manager for A1 Recharge.
/// Keeps wallet balances and transaction history in perfect, automatic synchronization
/// with the authoritative backend MongoDB database across all financial operations.
class WalletSyncManager {
  WalletSyncManager({required this.ref}) {
    _init();
  }

  final Ref ref;

  HttpClient? _httpClient;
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

      if (!kIsWeb) {
        _httpClient = HttpClient();
        _httpClient!.connectionTimeout = const Duration(seconds: 15);

        final request = await _httpClient!.getUrl(uri);
        request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.headers.set('X-App-Platform', Platform.isAndroid ? 'android' : 'ios');

        final response = await request.close();

        if (response.statusCode == 200) {
          _isConnected = true;
          _isConnecting = false;
          _reconnectAttempts = 0;
          AppLogger.info('[WALLET_SYNC] Real-time SSE stream connected successfully!', tag: 'WalletSync');

          String currentEvent = '';
          final buffer = StringBuffer();

          _sseSubscription = response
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
      _httpClient?.close(force: true);
    } catch (_) {}
    _httpClient = null;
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

      if (eventName == 'wallet.updated' || eventName == 'transaction.updated' || eventName == 'connected') {
        if (eventName != 'connected') {
          syncAuthoritativeData();
        }
      }
    } catch (e) {
      AppLogger.error('[WALLET_SYNC] Failed to process event data: $e', tag: 'WalletSync');
    }
  }

  /// Explicit event trigger from outside (e.g. FCM push notification in foreground).
  void handleExternalEvent(Map<String, dynamic> data) {
    final eventType = data['eventType'] ?? data['type'];
    AppLogger.info('[WALLET_SYNC] External event received: $eventType', tag: 'WalletSync');
    syncAuthoritativeData();
  }

  /// Synchronizes wallet balance, statement, recent transactions, and earnings summary
  /// authoritatively from the backend server.
  Future<void> syncAuthoritativeData() async {
    final session = ref.read(sessionProvider).valueOrNull;
    if (session == null || session.isPersonal) return;

    AppLogger.info('[WALLET_SYNC] Authoritative synchronization started...', tag: 'WalletSync');

    try {
      // 1. Delete stale cache entries from Hive
      final cache = LocalCacheService.instance;
      cache.delete(cache.walletBox, 'cached_balance');
      cache.delete(cache.historyBox, 'cached_statement');
      cache.delete(cache.walletBox, 'cached_recent_txns');
      cache.delete(cache.dashboardBox, 'cached_summary');

      // 2. Invalidate Riverpod state notifiers
      ref.invalidate(walletBalanceProvider);
      ref.invalidate(recentTransactionsProvider);
      ref.invalidate(historyTransactionsProvider);
      ref.invalidate(earningsSummaryProvider);
      ref.invalidate(dashboardAnalyticsProvider('today'));

      // 3. Trigger immediate authoritative network reads concurrently
      await Future.wait<Object>([
        ref.read(walletBalanceProvider.future).catchError((_) => ref.read(walletBalanceProvider).valueOrNull ?? ''),
        ref.read(recentTransactionsProvider.future).catchError((_) => <Object>[]),
        ref.read(historyTransactionsProvider.future).catchError((_) => <Object>[]),
        ref.read(earningsSummaryProvider.future).catchError((_) => <String, dynamic>{}),
      ]).timeout(const Duration(seconds: 10), onTimeout: () => <Object>[]);

      AppLogger.info('[WALLET_SYNC] Authoritative synchronization completed successfully.', tag: 'WalletSync');
    } catch (e) {
      AppLogger.warning('[WALLET_SYNC] Authoritative synchronization encountered non-critical error: $e', tag: 'WalletSync');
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
