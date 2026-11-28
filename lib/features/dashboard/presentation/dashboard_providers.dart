import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_config.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/local_cache_service.dart';
import '../../../core/utils/logger.dart';
import '../../../features/wallet/data/wallet_repository_mock.dart';
import '../../../features/wallet/data/wallet_repository_impl.dart';
import '../../../features/wallet/domain/wallet_repository.dart';
import '../../../features/wallet/domain/models/wallet_balance.dart';
import '../../../features/wallet/domain/models/wallet_transaction.dart';

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  if (AppConfig.useMockApi) {
    return WalletRepositoryMock();
  } else {
    return WalletRepositoryImpl(apiClient: ref.watch(apiClientProvider));
  }
});

/// Indicates whether a wallet balance refresh is currently in flight.
final walletBalanceRefreshingProvider = StateProvider<bool>((ref) => false);

/// Holds a subtle error message if the most recent balance refresh failed
/// while preserving the last confirmed balance on screen.
final walletBalanceErrorProvider = StateProvider<String?>((ref) => null);

/// Non-Blocking Stale-While-Revalidate Wallet Balance Provider
/// Never resets displayed balance to ₹0 during refresh; retains last confirmed
/// balance on failure and deduplicates concurrent balance API requests.
class WalletBalanceNotifier extends AsyncNotifier<WalletBalance> {
  Future<WalletBalance?>? _inFlightFetch;
  int _requestSeq = 0;

  @override
  FutureOr<WalletBalance> build() async {
    final userSession = ref.watch(sessionProvider).valueOrNull;
    if (userSession?.isPersonal ?? false) {
      return WalletBalance.zero();
    }

    final cache = LocalCacheService.instance;
    final cachedMap = cache.get<Map<dynamic, dynamic>>(cache.walletBox, 'cached_balance');
    WalletBalance? cachedBalance;
    if (cachedMap != null) {
      try {
        cachedBalance = WalletBalance.fromJson(Map<String, dynamic>.from(cachedMap));
      } catch (e) {
        AppLogger.warning('Failed to parse cached wallet balance', tag: 'Cache');
      }
    }

    if (cachedBalance != null) {
      // Immediately show last confirmed balance and refresh silently in background
      unawaited(_fetchAuthoritativeBalance(updateLoadingFlag: false));
      return cachedBalance;
    }

    // First-time launch with no cached balance: await authoritative fetch so UI shows skeleton
    // instead of flashing ₹0.00 before the real balance arrives.
    final fresh = await _fetchAuthoritativeBalance(updateLoadingFlag: false);
    if (fresh != null) return fresh;
    throw Exception('Unable to load wallet balance');
  }

  Future<WalletBalance?> _fetchAuthoritativeBalance({bool updateLoadingFlag = true}) async {
    if (_inFlightFetch != null) {
      return _inFlightFetch;
    }

    final userSession = ref.read(sessionProvider).valueOrNull;
    if (userSession?.isPersonal ?? false) {
      return WalletBalance.zero();
    }

    final int seq = ++_requestSeq;
    if (updateLoadingFlag) {
      ref.read(walletBalanceRefreshingProvider.notifier).state = true;
    }

    final completer = Completer<WalletBalance?>();
    _inFlightFetch = completer.future;

    try {
      final repo = ref.read(walletRepositoryProvider);
      final result = await repo.getBalance().timeout(const Duration(seconds: 6));
      final freshBalance = result.valueOrNull;

      if (freshBalance != null) {
        // Stale-response protection: only apply if this is still the latest request
        if (seq == _requestSeq) {
          LocalCacheService.instance.put(
            LocalCacheService.instance.walletBox,
            'cached_balance',
            freshBalance.toJson(),
          );
          ref.read(walletBalanceErrorProvider.notifier).state = null;
          state = AsyncData(freshBalance);
        }
        completer.complete(freshBalance);
        return freshBalance;
      } else {
        if (seq == _requestSeq) {
          ref.read(walletBalanceErrorProvider.notifier).state =
              'Unable to refresh balance. Please try again.';
        }
        completer.complete(null);
        return null;
      }
    } catch (e) {
      AppLogger.warning('Wallet balance refresh error: $e', tag: 'DashboardProviders');
      if (seq == _requestSeq) {
        ref.read(walletBalanceErrorProvider.notifier).state =
            'Unable to refresh balance. Please try again.';
      }
      completer.complete(null);
      return null;
    } finally {
      _inFlightFetch = null;
      if (updateLoadingFlag) {
        ref.read(walletBalanceRefreshingProvider.notifier).state = false;
      }
    }
  }

  /// Authoritatively refreshes wallet balance directly from backend database
  /// WITHOUT clearing or resetting the currently displayed balance.
  Future<WalletBalance> syncAuthoritative({bool clearCache = false}) async {
    final userSession = ref.read(sessionProvider).valueOrNull;
    if (userSession?.isPersonal ?? false) {
      state = AsyncData(WalletBalance.zero());
      return WalletBalance.zero();
    }

    final fresh = await _fetchAuthoritativeBalance(updateLoadingFlag: true);
    if (fresh != null) return fresh;
    return state.valueOrNull ?? WalletBalance.zero();
  }
}

final walletBalanceProvider = AsyncNotifierProvider<WalletBalanceNotifier, WalletBalance>(
  WalletBalanceNotifier.new,
);

/// Non-Blocking Stale-While-Revalidate Recent Transactions Provider
class RecentTransactionsNotifier extends AsyncNotifier<List<WalletTransaction>> {
  @override
  FutureOr<List<WalletTransaction>> build() {
    final cache = LocalCacheService.instance;
    final cachedList = cache.get<List<dynamic>>(cache.walletBox, 'cached_recent_txns');
    List<WalletTransaction>? cachedTxns;
    if (cachedList != null) {
      try {
        cachedTxns = cachedList
            .map((item) => WalletTransaction.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
      } catch (e) {
        AppLogger.warning('Failed to parse cached recent transactions', tag: 'Cache');
      }
    }

    _refreshInBackground();

    return cachedTxns ?? <WalletTransaction>[];
  }

  Future<void> _refreshInBackground() async {
    try {
      final repo = ref.read(walletRepositoryProvider);
      final result = await repo.getRecentTransactions(limit: 5).timeout(const Duration(seconds: 10));
      final freshTxns = result.valueOrNull;
      if (freshTxns != null) {
        LocalCacheService.instance.put(
          LocalCacheService.instance.walletBox,
          'cached_recent_txns',
          freshTxns.map((t) => t.toJson()).toList(),
        );
        state = AsyncData(freshTxns);
      }
    } catch (e) {
      AppLogger.warning('Recent txns background refresh error: $e', tag: 'DashboardProviders');
    }
  }

  /// Authoritatively refreshes recent transactions directly from backend database.
  Future<List<WalletTransaction>> syncAuthoritative({bool clearCache = true}) async {
    if (clearCache) {
      LocalCacheService.instance.delete(
        LocalCacheService.instance.walletBox,
        'cached_recent_txns',
      );
    }

    try {
      final repo = ref.read(walletRepositoryProvider);
      final result = await repo.getRecentTransactions(limit: 5).timeout(const Duration(seconds: 10));
      final freshTxns = result.valueOrNull;
      if (freshTxns != null) {
        LocalCacheService.instance.put(
          LocalCacheService.instance.walletBox,
          'cached_recent_txns',
          freshTxns.map((t) => t.toJson()).toList(),
        );
        state = AsyncData(freshTxns);
        return freshTxns;
      }
    } catch (e) {
      AppLogger.warning('syncAuthoritative error: $e', tag: 'DashboardProviders');
    }

    return state.valueOrNull ?? <WalletTransaction>[];
  }
}

final recentTransactionsProvider = AsyncNotifierProvider<RecentTransactionsNotifier, List<WalletTransaction>>(
  RecentTransactionsNotifier.new,
);

/// Async Earnings Summary Provider
class EarningsSummaryNotifier extends AsyncNotifier<Map<String, dynamic>> {
  @override
  Future<Map<String, dynamic>> build() async {
    return await _fetchSummary();
  }

  Future<Map<String, dynamic>> _fetchSummary() async {
    try {
      final repo = ref.read(walletRepositoryProvider);
      final result = await repo.getEarningsSummary().timeout(const Duration(seconds: 10));
      final freshSummary = result.valueOrNull;
      if (freshSummary != null) {
        debugPrint('\n====================================================');
        debugPrint('[SUMMARY-11] state recharge: ${freshSummary['todayRechargeAmountPaise']} paise');
        debugPrint('[SUMMARY-12] state commission: ${freshSummary['todayCommissionPaise']} paise');
        debugPrint('[SUMMARY-13] state transaction count: ${freshSummary['todayTransactions']}');
        debugPrint('====================================================\n');

        LocalCacheService.instance.put(
          LocalCacheService.instance.dashboardBox,
          'cached_summary',
          freshSummary,
        );
        return freshSummary;
      }
    } catch (e) {
      AppLogger.warning('Earnings summary background fetch error: $e', tag: 'DashboardProviders');
    }

    final cache = LocalCacheService.instance;
    final cachedMap = cache.get<Map<dynamic, dynamic>>(cache.dashboardBox, 'cached_summary');
    if (cachedMap != null) {
      try {
        return Map<String, dynamic>.from(cachedMap);
      } catch (_) {}
    }

    return {
      'todayRechargeAmountPaise': 0,
      'todayTransactions': 0,
      'todayCommissionPaise': 0,
      'successfulTransactions': 0,
      'failedTransactions': 0,
      'pendingTransactions': 0,
    };
  }
}

final earningsSummaryProvider = AsyncNotifierProvider<EarningsSummaryNotifier, Map<String, dynamic>>(
  EarningsSummaryNotifier.new,
);

final dashboardAnalyticsProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, period) async {
  final repo = ref.watch(walletRepositoryProvider);
  final result = await repo.getDashboardAnalytics(period).timeout(const Duration(seconds: 3));
  return result.getOrElseCompute((e) => throw e);
});

// Dashboard refresh — pull-to-refresh triggers this
class DashboardRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void refresh() {
    state++;
  }
}

final dashboardRefreshProvider = NotifierProvider<DashboardRefreshNotifier, int>(
  DashboardRefreshNotifier.new,
);
