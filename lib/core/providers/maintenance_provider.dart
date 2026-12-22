import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/maintenance_config.dart';
import '../providers/core_providers.dart';
import '../services/connectivity_service.dart';
import '../services/local_cache_service.dart';
import '../utils/logger.dart';

class MaintenanceState {
  const MaintenanceState({
    this.config,
    this.isLoading = false,
    this.error,
  });

  final MaintenanceConfig? config;
  final bool isLoading;
  final String? error;

  bool get isConfirmed => config != null;
  bool get isMaintenanceActive => config?.maintenanceMode == true;

  MaintenanceState copyWith({
    MaintenanceConfig? config,
    bool? isLoading,
    String? error,
  }) {
    return MaintenanceState(
      config: config ?? this.config,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

final maintenanceProvider =
    StateNotifierProvider<MaintenanceNotifier, MaintenanceState>((ref) {
  return MaintenanceNotifier(ref);
});

class MaintenanceNotifier extends StateNotifier<MaintenanceState> {
  MaintenanceNotifier(this._ref) : super(const MaintenanceState()) {
    _init();
  }

  static const String _cacheKey = 'cached_maintenance_config';
  static const Duration _pollInterval = Duration(seconds: 20);

  final Ref _ref;
  Timer? _pollTimer;
  StreamSubscription<NetworkStatus>? _connectivitySub;
  Future<void>? _inFlightFetch;
  bool _isForeground = true;
  bool _isDisposed = false;

  void _init() {
    _hydrateFromCache();

    _connectivitySub =
        _ref.read(connectivityServiceProvider).statusStream.listen((status) {
      if (status == NetworkStatus.online && !_isDisposed) {
        fetchConfig();
      }
    });

    _startPolling();

    // Immediately fetch authoritative maintenance state on startup
    Future.microtask(() {
      if (!_isDisposed) {
        fetchConfig();
      }
    });
  }

  void _hydrateFromCache() {
    try {
      final raw = LocalCacheService.instance.get<Map<dynamic, dynamic>>(
        LocalCacheService.instance.dashboardBox,
        _cacheKey,
      );
      if (raw != null) {
        final cached =
            MaintenanceConfig.fromJson(Map<String, dynamic>.from(raw));
        state = state.copyWith(config: cached);
      }
    } catch (e) {
      AppLogger.warning('Failed to read cached maintenance config: $e',
          tag: 'Maintenance');
    }
  }

  void _persistCache(MaintenanceConfig config) {
    try {
      LocalCacheService.instance.put(
        LocalCacheService.instance.dashboardBox,
        _cacheKey,
        config.toJson(),
      );
    } catch (_) {}
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      if (!_isForeground || _isDisposed) return;
      fetchConfig();
    });
  }

  void onAppResumed() {
    _isForeground = true;
    fetchConfig();
    _startPolling();

    // Immediately fetch authoritative maintenance state on startup
    Future.microtask(() {
      if (!_isDisposed) {
        fetchConfig();
      }
    });
  }

  void onAppPaused() {
    _isForeground = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> fetchConfig() {
    if (_inFlightFetch != null) return _inFlightFetch!;

    final completer = Completer<void>();
    _inFlightFetch = completer.future;

    () async {
      state = state.copyWith(isLoading: true, error: null);
      try {
        AppLogger.info('[MAINTENANCE] Fetching remote configuration', tag: 'Maintenance');
        final apiClient = _ref.read(apiClientProvider);
        final response = await apiClient
            .get<Map<String, dynamic>>(
              '/system/config',
              fromJson: (json) => json is Map
                  ? Map<String, dynamic>.from(json)
                  : <String, dynamic>{},
            )
            .timeout(const Duration(seconds: 5));

        if (response.success && response.data != null) {
          AppLogger.info('[MAINTENANCE] API response received', tag: 'Maintenance');
          final nextConfig = MaintenanceConfig.fromJson(response.data!);
          AppLogger.info('[MAINTENANCE] Parsed maintenanceMode: ${nextConfig.maintenanceMode}', tag: 'Maintenance');
          _applyConfig(nextConfig);
        } else {
          state = state.copyWith(
            isLoading: false,
            error: response.message.isNotEmpty
                ? response.message
                : 'Unable to check system status.',
          );
        }
      } catch (e) {
        AppLogger.warning('Maintenance config check failed: $e',
            tag: 'Maintenance');
        state = state.copyWith(
          isLoading: false,
          error: 'Unable to verify service status. Please check your connection.',
        );
      } finally {
        _inFlightFetch = null;
        if (!completer.isCompleted) completer.complete();
      }
    }();

    return completer.future;
  }

  /// Applies a real-time SSE or 503 MAINTENANCE_MODE config update immediately.
  void applyRealtimeConfig(Map<String, dynamic> payload) {
    try {
      final nextConfig = MaintenanceConfig.fromJson(payload);
      _applyConfig(nextConfig);
    } catch (e) {
      AppLogger.warning('Failed to parse realtime maintenance payload: $e',
          tag: 'Maintenance');
    }
  }

  void _applyConfig(MaintenanceConfig nextConfig) {
    final wasMaintenance = state.isMaintenanceActive;
    _persistCache(nextConfig);
    state = state.copyWith(
      config: nextConfig,
      isLoading: false,
      error: null,
    );
    AppLogger.info('[MAINTENANCE] Provider state updated (maintenanceMode=${nextConfig.maintenanceMode})', tag: 'Maintenance');

    // Automatic restoration: refresh authoritative wallet balance & dashboard
    if (wasMaintenance && !nextConfig.maintenanceMode) {
      AppLogger.info(
        'Maintenance ended. Restoring authoritative wallet & dashboard data...',
        tag: 'Maintenance',
      );
      final user = _ref.read(sessionProvider).valueOrNull;
      if (user != null) {
        _ref.read(walletSyncManagerProvider).syncAuthoritativeData();
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _pollTimer?.cancel();
    _connectivitySub?.cancel();
    super.dispose();
  }
}
