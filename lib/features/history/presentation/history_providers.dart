import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../../core/services/local_cache_service.dart';
import '../../../core/utils/logger.dart';
import '../../wallet/domain/models/wallet_transaction.dart';
import '../../dashboard/presentation/dashboard_providers.dart';

class HistoryPaginationMeta {
  const HistoryPaginationMeta({
    this.currentPage = 1,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.refreshError,
  });

  final int currentPage;
  final bool hasMore;
  final bool isLoadingMore;
  final String? refreshError;

  HistoryPaginationMeta copyWith({
    int? currentPage,
    bool? hasMore,
    bool? isLoadingMore,
    String? refreshError,
    bool clearError = false,
  }) {
    return HistoryPaginationMeta(
      currentPage: currentPage ?? this.currentPage,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      refreshError: clearError ? null : (refreshError ?? this.refreshError),
    );
  }
}

final historyPaginationProvider = StateProvider<HistoryPaginationMeta>((ref) {
  return const HistoryPaginationMeta();
});

class HistoryTransactionsNotifier extends AsyncNotifier<List<WalletTransaction>> {
  static const int _pageSize = 30;
  static const int _maxCachedItems = 100;

  bool _isDisposed = false;
  Future<List<WalletTransaction>>? _inFlightFetch;
  bool _isLoadingMore = false;

  @override
  FutureOr<List<WalletTransaction>> build() async {
    _isDisposed = false;
    ref.onDispose(() {
      _isDisposed = true;
    });

    final cached = _readCachedStatement();
    try {
      final fresh = await _fetchPage(page: 1);
      if (fresh != null) {
        _writeCachedStatement(fresh);
        _updateMeta(currentPage: 1, hasMore: fresh.length >= _pageSize, clearError: true);
        return fresh;
      }
    } catch (e) {
      AppLogger.warning('History statement fetch error: $e', tag: 'HistoryProviders');
      if (cached.isNotEmpty) {
        _updateMeta(
          currentPage: 1,
          hasMore: false,
          refreshError: 'Unable to refresh transactions. Showing saved history.',
        );
        return cached;
      }
      rethrow;
    }

    if (cached.isNotEmpty) {
      _updateMeta(
        currentPage: 1,
        hasMore: false,
        refreshError: 'Unable to refresh transactions. Showing saved history.',
      );
      return cached;
    }

    return <WalletTransaction>[];
  }

  Future<List<WalletTransaction>?> _fetchPage({required int page}) async {
    final repo = ref.read(walletRepositoryProvider);
    final result = await repo
        .getStatement(page: page, pageSize: _pageSize)
        .timeout(const Duration(seconds: 8));

    if (result.isFailure) {
      final err = result.errorOrNull;
      throw Exception(err?.toString() ?? 'Failed to load transactions');
    }

    final freshTxns = result.valueOrNull;
    if (freshTxns == null) return null;
    return _deduplicate(freshTxns);
  }

  List<WalletTransaction> _deduplicate(List<WalletTransaction> items) {
    final seen = <String>{};
    final out = <WalletTransaction>[];
    for (final t in items) {
      final key = t.id.isNotEmpty ? t.id : t.referenceId;
      if (key.isNotEmpty && !seen.add(key)) continue;
      out.add(t);
    }
    return out;
  }

  List<WalletTransaction> _readCachedStatement() {
    try {
      if (!Hive.isBoxOpen('history_cache')) return const [];
      final cache = LocalCacheService.instance;
      final cachedList = cache.get<List<dynamic>>(cache.historyBox, 'cached_statement');
      if (cachedList == null) return const [];

      final parsed = <WalletTransaction>[];
      for (final item in cachedList) {
        try {
          if (item is Map) {
            parsed.add(WalletTransaction.fromJson(Map<String, dynamic>.from(item)));
          }
        } catch (_) {
          // Skip malformed cached entry instead of crashing the entire list
        }
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  void _writeCachedStatement(List<WalletTransaction> items) {
    try {
      if (!Hive.isBoxOpen('history_cache')) return;
      final toStore = items.take(_maxCachedItems).map((t) => t.toJson()).toList();
      LocalCacheService.instance.put(
        LocalCacheService.instance.historyBox,
        'cached_statement',
        toStore,
      );
    } catch (_) {}
  }

  void _updateMeta({
    int? currentPage,
    bool? hasMore,
    bool? isLoadingMore,
    String? refreshError,
    bool clearError = false,
  }) {
    if (_isDisposed) return;
    Future.microtask(() {
      if (_isDisposed) return;
      final current = ref.read(historyPaginationProvider);
      ref.read(historyPaginationProvider.notifier).state = current.copyWith(
        currentPage: currentPage,
        hasMore: hasMore,
        isLoadingMore: isLoadingMore,
        refreshError: refreshError,
        clearError: clearError,
      );
    });
  }

  Future<void> reload() async {
    await syncAuthoritative(clearCache: false);
  }

  /// Authoritatively refreshes page 1 in-place without wiping visible transactions.
  Future<List<WalletTransaction>> syncAuthoritative({bool clearCache = true}) async {
    if (_inFlightFetch != null) return _inFlightFetch!;

    final existing = state.valueOrNull ?? const <WalletTransaction>[];
    if (clearCache) {
      try {
        if (Hive.isBoxOpen('history_cache')) {
          LocalCacheService.instance.delete(
            LocalCacheService.instance.historyBox,
            'cached_statement',
          );
        }
      } catch (_) {}
    }

    final completer = Completer<List<WalletTransaction>>();
    _inFlightFetch = completer.future;

    try {
      final fresh = await _fetchPage(page: 1);
      if (_isDisposed) {
        completer.complete(existing);
        return existing;
      }

      if (fresh != null) {
        _writeCachedStatement(fresh);
        state = AsyncData(fresh);
        _updateMeta(currentPage: 1, hasMore: fresh.length >= _pageSize, clearError: true);
        completer.complete(fresh);
        return fresh;
      }

      completer.complete(existing);
      return existing;
    } catch (e) {
      AppLogger.warning('History sync failed: $e', tag: 'HistoryProviders');
      if (!_isDisposed) {
        if (existing.isNotEmpty) {
          _updateMeta(refreshError: 'Unable to refresh transactions. Please try again.');
        } else {
          state = AsyncError(e, StackTrace.current);
        }
      }
      completer.complete(existing);
      return existing;
    } finally {
      _inFlightFetch = null;
    }
  }

  /// Loads the next page of transactions and appends them without duplicates.
  Future<void> loadMore() async {
    final meta = ref.read(historyPaginationProvider);
    if (_isDisposed || _isLoadingMore || !meta.hasMore || _inFlightFetch != null) {
      return;
    }

    _isLoadingMore = true;
    _updateMeta(isLoadingMore: true, clearError: true);

    try {
      final nextPage = meta.currentPage + 1;
      final nextItems = await _fetchPage(page: nextPage);
      if (_isDisposed) return;

      final current = state.valueOrNull ?? const <WalletTransaction>[];
      if (nextItems == null || nextItems.isEmpty) {
        _updateMeta(hasMore: false, isLoadingMore: false);
        return;
      }

      final merged = _deduplicate([...current, ...nextItems]);
      state = AsyncData(merged);
      _updateMeta(
        currentPage: nextPage,
        hasMore: nextItems.length >= _pageSize,
        isLoadingMore: false,
        clearError: true,
      );
    } catch (e) {
      AppLogger.warning('History loadMore failed: $e', tag: 'HistoryProviders');
      _updateMeta(
        isLoadingMore: false,
        refreshError: 'Could not load older transactions.',
      );
    } finally {
      _isLoadingMore = false;
    }
  }
}

final historyTransactionsProvider = AsyncNotifierProvider<HistoryTransactionsNotifier, List<WalletTransaction>>(
  HistoryTransactionsNotifier.new,
);
