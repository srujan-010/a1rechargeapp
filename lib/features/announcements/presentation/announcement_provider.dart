import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/utils/logger.dart';
import '../data/announcement_repository.dart';
import '../domain/models/admin_announcement.dart';

final announcementRepositoryProvider = Provider<AnnouncementRepository>((ref) {
  return AnnouncementRepository(ref.watch(apiClientProvider));
});

class AnnouncementState {
  const AnnouncementState({
    this.activeAnnouncements = const [],
    this.historyAnnouncements = const [],
    this.popupQueue = const [],
    this.isLoadingActive = false,
    this.isLoadingHistory = false,
    this.isPopupShowing = false,
    this.error,
  });

  final List<AdminAnnouncement> activeAnnouncements;
  final List<AdminAnnouncement> historyAnnouncements;
  final List<AdminAnnouncement> popupQueue;
  final bool isLoadingActive;
  final bool isLoadingHistory;
  final bool isPopupShowing;
  final String? error;

  AdminAnnouncement? get currentPopup => popupQueue.isNotEmpty ? popupQueue.first : null;

  int get unreadHistoryCount => historyAnnouncements.where((a) => !a.isRead).length;

  AnnouncementState copyWith({
    List<AdminAnnouncement>? activeAnnouncements,
    List<AdminAnnouncement>? historyAnnouncements,
    List<AdminAnnouncement>? popupQueue,
    bool? isLoadingActive,
    bool? isLoadingHistory,
    bool? isPopupShowing,
    String? error,
    bool clearError = false,
  }) {
    return AnnouncementState(
      activeAnnouncements: activeAnnouncements ?? this.activeAnnouncements,
      historyAnnouncements: historyAnnouncements ?? this.historyAnnouncements,
      popupQueue: popupQueue ?? this.popupQueue,
      isLoadingActive: isLoadingActive ?? this.isLoadingActive,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      isPopupShowing: isPopupShowing ?? this.isPopupShowing,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AnnouncementNotifier extends Notifier<AnnouncementState> {
  static const Duration _pollInterval = Duration(seconds: 45);

  final Set<String> _shownInSessionIds = <String>{};
  Timer? _pollTimer;
  String? _activeUserId;
  bool _isFetchingActive = false;

  @override
  AnnouncementState build() {
    ref.onDispose(_stopPolling);

    ref.listen(sessionProvider, (previous, next) {
      final newUserId = next.valueOrNull?.id;
      _handleUserChanged(newUserId);
    });

    final initialUserId = ref.read(sessionProvider).valueOrNull?.id;
    if (initialUserId != null && initialUserId.isNotEmpty) {
      Future.microtask(() => _handleUserChanged(initialUserId));
    }

    return const AnnouncementState();
  }

  void _handleUserChanged(String? newUserId) {
    final normalized = (newUserId != null && newUserId.trim().isNotEmpty)
        ? newUserId.trim()
        : null;

    if (_activeUserId == normalized) return;

    _activeUserId = normalized;
    _shownInSessionIds.clear();
    _stopPolling();

    if (normalized == null) {
      state = const AnnouncementState();
      return;
    }

    state = const AnnouncementState();
    fetchActiveAnnouncements();
    _startPolling();
  }

  void _startPolling() {
    _stopPolling();
    if (_activeUserId == null) return;
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      fetchActiveAnnouncements(silent: true);
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void onAppPaused() {
    _stopPolling();
  }

  void onAppResumed() {
    if (_activeUserId == null) return;
    fetchActiveAnnouncements(silent: true);
    _startPolling();
  }

  Future<void> fetchActiveAnnouncements({bool silent = false}) async {
    final userId = _activeUserId;
    if (userId == null || _isFetchingActive) return;

    _isFetchingActive = true;
    if (!silent) {
      state = state.copyWith(isLoadingActive: true, clearError: true);
    }

    try {
      final repo = ref.read(announcementRepositoryProvider);
      final result = await repo.getActiveAnnouncements();

      if (_activeUserId != userId) return;

      await result.when(
        success: (items) async {
          final validActive = items.where((a) => a.isActive && !a.isExpired).toList()
            ..sort((a, b) {
              final diff = b.priority.weight.compareTo(a.priority.weight);
              if (diff != 0) return diff;
              final aTime = a.createdAt ?? a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
              final bTime = b.createdAt ?? b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
              return bTime.compareTo(aTime);
            });

          final prefs = await SharedPreferences.getInstance();
          final todayKey = _todayDateKey();
          final eligibleQueue = <AdminAnnouncement>[];

          for (final item in validActive) {
            if (_shownInSessionIds.contains(item.id)) continue;
            if (state.popupQueue.any((queued) => queued.id == item.id)) {
              eligibleQueue.add(item);
              continue;
            }

            final shouldShow = await _shouldShowForFrequency(
              item: item,
              userId: userId,
              todayKey: todayKey,
              prefs: prefs,
            );
            if (shouldShow) {
              eligibleQueue.add(item);
            }
          }

          state = state.copyWith(
            activeAnnouncements: validActive,
            popupQueue: eligibleQueue,
            isLoadingActive: false,
            clearError: true,
          );
        },
        failure: (err) async {
          AppLogger.debug('Announcement fetch skipped/failed: ${err.message}');
          state = state.copyWith(
            isLoadingActive: false,
            error: silent ? null : err.message,
          );
        },
      );
    } catch (e) {
      AppLogger.debug('Announcement fetch exception: $e');
      state = state.copyWith(isLoadingActive: false);
    } finally {
      _isFetchingActive = false;
    }
  }

  Future<void> fetchHistory() async {
    final userId = _activeUserId;
    if (userId == null) return;

    state = state.copyWith(isLoadingHistory: true, clearError: true);
    try {
      final repo = ref.read(announcementRepositoryProvider);
      final result = await repo.getAnnouncementHistory();

      if (_activeUserId != userId) return;

      result.when(
        success: (items) {
          state = state.copyWith(
            historyAnnouncements: items,
            isLoadingHistory: false,
            clearError: true,
          );
        },
        failure: (err) {
          state = state.copyWith(
            isLoadingHistory: false,
            error: err.message,
          );
        },
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingHistory: false,
        error: e.toString(),
      );
    }
  }

  void setPopupShowing(bool showing) {
    if (state.isPopupShowing == showing) return;
    state = state.copyWith(isPopupShowing: showing);
  }

  Future<void> markPopupPresented(AdminAnnouncement announcement) async {
    final userId = _activeUserId;
    if (userId == null) return;

    _shownInSessionIds.add(announcement.id);

    if (announcement.displayFrequency == AnnouncementFrequency.oncePerDay) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dayPrefKey(userId, announcement.id), _todayDateKey());
    }

    if (!announcement.isRead) {
      await markAsRead(announcement.id);
    }
  }

  Future<void> dismissAnnouncement(AdminAnnouncement announcement) async {
    final userId = _activeUserId;
    _shownInSessionIds.add(announcement.id);

    final updatedQueue = state.popupQueue.where((a) => a.id != announcement.id).toList();
    final updatedActive = announcement.displayFrequency == AnnouncementFrequency.untilDismissed
        ? state.activeAnnouncements.where((a) => a.id != announcement.id).toList()
        : state.activeAnnouncements;
    final updatedHistory = state.historyAnnouncements
        .map((a) => a.id == announcement.id ? a.copyWith(isDismissed: true, isRead: true) : a)
        .toList();

    state = state.copyWith(
      popupQueue: updatedQueue,
      activeAnnouncements: updatedActive,
      historyAnnouncements: updatedHistory,
      isPopupShowing: false,
    );

    if (userId != null) {
      final prefs = await SharedPreferences.getInstance();
      if (announcement.displayFrequency == AnnouncementFrequency.oncePerDay) {
        await prefs.setString(_dayPrefKey(userId, announcement.id), _todayDateKey());
      } else if (announcement.displayFrequency == AnnouncementFrequency.untilDismissed) {
        await prefs.setBool(_dismissedPrefKey(userId, announcement.id), true);
      }
    }

    final repo = ref.read(announcementRepositoryProvider);
    await repo.dismiss(announcement.id);
  }

  Future<void> markAsRead(String announcementId) async {
    final updatedHistory = state.historyAnnouncements
        .map((a) => a.id == announcementId ? a.copyWith(isRead: true) : a)
        .toList();
    final updatedActive = state.activeAnnouncements
        .map((a) => a.id == announcementId ? a.copyWith(isRead: true) : a)
        .toList();

    state = state.copyWith(
      historyAnnouncements: updatedHistory,
      activeAnnouncements: updatedActive,
    );

    final repo = ref.read(announcementRepositoryProvider);
    await repo.markAsRead(announcementId);
  }

  Future<bool> _shouldShowForFrequency({
    required AdminAnnouncement item,
    required String userId,
    required String todayKey,
    required SharedPreferences prefs,
  }) async {
    switch (item.displayFrequency) {
      case AnnouncementFrequency.everyAppLaunch:
      case AnnouncementFrequency.oncePerSession:
        return !_shownInSessionIds.contains(item.id);
      case AnnouncementFrequency.oncePerDay:
        final lastShownDay = prefs.getString(_dayPrefKey(userId, item.id));
        return lastShownDay != todayKey;
      case AnnouncementFrequency.untilDismissed:
        if (item.isDismissed) return false;
        final localDismissed = prefs.getBool(_dismissedPrefKey(userId, item.id)) ?? false;
        return !localDismissed;
    }
  }

  String _todayDateKey() {
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    final dd = now.day.toString().padLeft(2, '0');
    return '${now.year}-$mm-$dd';
  }

  String _dayPrefKey(String userId, String announcementId) =>
      'a1_ann_day_${userId}_$announcementId';

  String _dismissedPrefKey(String userId, String announcementId) =>
      'a1_ann_dismissed_${userId}_$announcementId';
}

final announcementProvider = NotifierProvider<AnnouncementNotifier, AnnouncementState>(
  AnnouncementNotifier.new,
);
