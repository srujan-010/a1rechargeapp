import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/providers/core_providers.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/result.dart';
import '../data/announcement_repository.dart';
import '../domain/models/admin_announcement.dart';

final announcementRepositoryProvider = Provider<AnnouncementRepository>((ref) {
  return AnnouncementRepository(ref.watch(apiClientProvider));
});

abstract class AnnouncementPrefsStore {
  Future<String?> getString(String key);
  Future<void> setString(String key, String value);
  Future<bool> getBool(String key);
  Future<void> setBool(String key, bool value);
}

class HiveAnnouncementPrefsStore implements AnnouncementPrefsStore {
  final Map<String, dynamic> _memoryFallback = <String, dynamic>{};

  Box<dynamic>? _openBoxOrNull() {
    try {
      if (Hive.isBoxOpen('settings_cache')) {
        return Hive.box('settings_cache');
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<String?> getString(String key) async {
    final box = _openBoxOrNull();
    if (box != null) {
      return box.get(key)?.toString();
    }
    return _memoryFallback[key]?.toString();
  }

  @override
  Future<void> setString(String key, String value) async {
    _memoryFallback[key] = value;
    final box = _openBoxOrNull();
    if (box != null) {
      await box.put(key, value);
    }
  }

  @override
  Future<bool> getBool(String key) async {
    final box = _openBoxOrNull();
    if (box != null) {
      return box.get(key) == true;
    }
    return _memoryFallback[key] == true;
  }

  @override
  Future<void> setBool(String key, bool value) async {
    _memoryFallback[key] = value;
    final box = _openBoxOrNull();
    if (box != null) {
      await box.put(key, value);
    }
  }
}

final announcementPrefsStoreProvider = Provider<AnnouncementPrefsStore>((ref) {
  return HiveAnnouncementPrefsStore();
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
  final Set<String> _readSentInSessionIds = <String>{};
  final Set<String> _dismissSentInSessionIds = <String>{};
  Timer? _pollTimer;
  String? _activeUserId;
  bool _isFetchingActive = false;
  bool _isDialogOpen = false;
  String? _activeDialogAnnouncementId;

  @override
  AnnouncementState build() {
    ref.onDispose(_stopPolling);

    ref.listen(sessionProvider, (previous, next) {
      final newUserId = next.valueOrNull?.id;
      _handleUserChanged(newUserId, source: 'session_change');
    });

    final initialUserId = ref.read(sessionProvider).valueOrNull?.id;
    if (initialUserId != null && initialUserId.isNotEmpty) {
      Future.microtask(() => _handleUserChanged(initialUserId, source: 'startup'));
    }

    return const AnnouncementState();
  }

  void _handleUserChanged(String? newUserId, {required String source}) {
    final normalized = (newUserId != null && newUserId.trim().isNotEmpty)
        ? newUserId.trim()
        : null;

    if (_activeUserId == normalized) return;

    _activeUserId = normalized;
    _shownInSessionIds.clear();
    _readSentInSessionIds.clear();
    _dismissSentInSessionIds.clear();
    _isDialogOpen = false;
    _activeDialogAnnouncementId = null;
    _stopPolling();

    if (normalized == null) {
      AppLogger.debug('[Announcement] Session cleared ($source); reset queue.', tag: 'Announcement');
      state = const AnnouncementState();
      return;
    }

    AppLogger.debug('[Announcement] Session active ($source); initializing sync.', tag: 'Announcement');
    state = const AnnouncementState();
    fetchActiveAnnouncements(source: source);
    _startPolling();
  }

  void _startPolling() {
    _stopPolling();
    if (_activeUserId == null) return;
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      fetchActiveAnnouncements(silent: true, source: 'polling');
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
    fetchActiveAnnouncements(silent: true, source: 'app_resume');
    _startPolling();
  }

  Future<void> fetchActiveAnnouncements({
    bool silent = false,
    String source = 'manual',
  }) async {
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

      switch (result) {
        case Success(:final value):
          // Deduplicate by ID and keep only active, non-expired announcements
          final seenIds = <String>{};
          final validActive = <AdminAnnouncement>[];
          for (final item in value) {
            if (item.id.isEmpty || !seenIds.add(item.id)) continue;
            if (item.isActive && !item.isExpired) {
              validActive.add(item);
            }
          }

          validActive.sort((a, b) {
            final diff = b.priority.weight.compareTo(a.priority.weight);
            if (diff != 0) return diff;
            final aTime = a.createdAt ?? a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });

          final prefs = ref.read(announcementPrefsStoreProvider);
          final todayKey = _todayDateKey();
          final eligibleQueue = <AdminAnnouncement>[];

          for (final item in validActive) {
            if (_shownInSessionIds.contains(item.id)) {
              AppLogger.debug(
                '[Announcement] Duplicate prevented (source=$source, id=${item.id}, reason=already_shown_in_session)',
                tag: 'Announcement',
              );
              continue;
            }
            if (_activeDialogAnnouncementId == item.id) {
              AppLogger.debug(
                '[Announcement] Duplicate prevented (source=$source, id=${item.id}, reason=dialog_currently_open)',
                tag: 'Announcement',
              );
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
            } else {
              AppLogger.debug(
                '[Announcement] Skipped by frequency rule (source=$source, id=${item.id}, freq=${item.displayFrequency.name})',
                tag: 'Announcement',
              );
            }
          }

          AppLogger.debug(
            '[Announcement] Fetch complete (source=$source, active=${validActive.length}, queued=${eligibleQueue.length})',
            tag: 'Announcement',
          );

          state = state.copyWith(
            activeAnnouncements: validActive,
            popupQueue: eligibleQueue,
            isLoadingActive: false,
            clearError: true,
          );
        case Failure(:final error):
          AppLogger.debug(
            '[Announcement] Fetch failed (source=$source, error=${error.message})',
            tag: 'Announcement',
          );
          state = state.copyWith(
            isLoadingActive: false,
            error: silent ? null : error.message,
          );
      }
    } catch (e) {
      AppLogger.debug('[Announcement] Fetch exception (source=$source, error=$e)', tag: 'Announcement');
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

      switch (result) {
        case Success(:final value):
          state = state.copyWith(
            historyAnnouncements: value,
            isLoadingHistory: false,
            clearError: true,
          );
        case Failure(:final error):
          state = state.copyWith(
            isLoadingHistory: false,
            error: error.message,
          );
      }
    } catch (e) {
      state = state.copyWith(
        isLoadingHistory: false,
        error: e.toString(),
      );
    }
  }

  /// Synchronously claims a popup for presentation.
  /// Returns false if a dialog is already open or if this ID was already shown this session.
  bool tryClaimPopupForPresentation(String announcementId) {
    if (_isDialogOpen || state.isPopupShowing) {
      AppLogger.debug(
        '[Announcement] Presentation blocked (id=$announcementId, reason=dialog_already_open)',
        tag: 'Announcement',
      );
      return false;
    }
    if (_shownInSessionIds.contains(announcementId)) {
      AppLogger.debug(
        '[Announcement] Presentation blocked (id=$announcementId, reason=already_shown_in_session)',
        tag: 'Announcement',
      );
      return false;
    }

    _isDialogOpen = true;
    _activeDialogAnnouncementId = announcementId;
    _shownInSessionIds.add(announcementId);

    AppLogger.debug(
      '[Announcement] Presentation claimed (id=$announcementId)',
      tag: 'Announcement',
    );

    state = state.copyWith(isPopupShowing: true);
    return true;
  }

  void releasePopupLock() {
    _isDialogOpen = false;
    _activeDialogAnnouncementId = null;
    if (state.isPopupShowing) {
      state = state.copyWith(isPopupShowing: false);
    }
  }

  Future<void> markPopupPresented(AdminAnnouncement announcement) async {
    final userId = _activeUserId;
    if (userId == null) return;

    _shownInSessionIds.add(announcement.id);

    if (announcement.displayFrequency == AnnouncementFrequency.oncePerDay) {
      final prefs = ref.read(announcementPrefsStoreProvider);
      await prefs.setString(_dayPrefKey(userId, announcement.id), _todayDateKey());
    }

    if (!announcement.isRead) {
      await markAsRead(announcement.id);
    }
  }

  Future<void> dismissAnnouncement(
    AdminAnnouncement announcement, {
    String action = 'dismiss',
  }) async {
    final userId = _activeUserId;
    _shownInSessionIds.add(announcement.id);
    _isDialogOpen = false;
    _activeDialogAnnouncementId = null;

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

    if (!_dismissSentInSessionIds.add(announcement.id)) {
      AppLogger.debug(
        '[Announcement] Acknowledgement skipped (id=${announcement.id}, action=$action, reason=already_sent)',
        tag: 'Announcement',
      );
      return;
    }

    if (userId != null) {
      final prefs = ref.read(announcementPrefsStoreProvider);
      if (announcement.displayFrequency == AnnouncementFrequency.oncePerDay) {
        await prefs.setString(_dayPrefKey(userId, announcement.id), _todayDateKey());
      } else if (announcement.displayFrequency == AnnouncementFrequency.untilDismissed) {
        await prefs.setBool(_dismissedPrefKey(userId, announcement.id), true);
      }
    }

    final repo = ref.read(announcementRepositoryProvider);
    final res = await repo.dismiss(announcement.id);
    AppLogger.debug(
      '[Announcement] Acknowledgement complete (id=${announcement.id}, action=$action, success=${res.isSuccess})',
      tag: 'Announcement',
    );
  }

  Future<void> markAsRead(String announcementId) async {
    if (!_readSentInSessionIds.add(announcementId)) return;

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
    required AnnouncementPrefsStore prefs,
  }) async {
    switch (item.displayFrequency) {
      case AnnouncementFrequency.everyAppLaunch:
      case AnnouncementFrequency.oncePerSession:
        return !_shownInSessionIds.contains(item.id);
      case AnnouncementFrequency.oncePerDay:
        final lastShownDay = await prefs.getString(_dayPrefKey(userId, item.id));
        return lastShownDay != todayKey;
      case AnnouncementFrequency.untilDismissed:
        if (item.isDismissed) return false;
        return !(await prefs.getBool(_dismissedPrefKey(userId, item.id)));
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
