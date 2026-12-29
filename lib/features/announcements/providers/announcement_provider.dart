import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/services/local_cache_service.dart';
import '../../../core/utils/logger.dart';
import '../models/announcement_model.dart';

class AnnouncementState {
  const AnnouncementState({
    this.activeQueue = const [],
    this.isFetching = false,
  });

  final List<AnnouncementModel> activeQueue;
  final bool isFetching;

  AnnouncementModel? get current => activeQueue.isNotEmpty ? activeQueue.first : null;

  AnnouncementState copyWith({
    List<AnnouncementModel>? activeQueue,
    bool? isFetching,
  }) {
    return AnnouncementState(
      activeQueue: activeQueue ?? this.activeQueue,
      isFetching: isFetching ?? this.isFetching,
    );
  }
}

final announcementProvider =
    StateNotifierProvider<AnnouncementNotifier, AnnouncementState>((ref) {
  return AnnouncementNotifier(ref);
});

class AnnouncementNotifier extends StateNotifier<AnnouncementState> {
  AnnouncementNotifier(this._ref) : super(const AnnouncementState());

  final Ref _ref;
  final Set<String> _shownThisSession = {};
  bool _hasFetchedThisLaunch = false;

  static const String _dayPrefix = 'ann_day_';
  static const String _dismissedPrefix = 'ann_dismissed_';

  Future<void> fetchActiveAnnouncements({bool force = false}) async {
    if (state.isFetching) return;
    final user = _ref.read(sessionProvider).valueOrNull;
    if (user == null) return;

    state = state.copyWith(isFetching: true);
    try {
      final apiClient = _ref.read(apiClientProvider);
      final res = await apiClient.get<List<dynamic>>(
        '/announcements/active',
        fromJson: (json) => json is List ? List<dynamic>.from(json) : <dynamic>[],
      );

      if (res.success && res.data != null) {
        final now = DateTime.now();
        final all = res.data!
            .whereType<Map>()
            .map((e) => AnnouncementModel.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => a.id.isNotEmpty && _shouldDisplay(a, now, force: force))
            .toList();

        state = state.copyWith(activeQueue: all, isFetching: false);
      } else {
        state = state.copyWith(isFetching: false);
      }
    } catch (e) {
      AppLogger.warning('[ANNOUNCEMENTS] Failed to fetch active announcements: $e', tag: 'Announcements');
      state = state.copyWith(isFetching: false);
    } finally {
      _hasFetchedThisLaunch = true;
    }
  }

  bool _shouldDisplay(AnnouncementModel ann, DateTime now, {bool force = false}) {
    if (ann.expiresAt != null && ann.expiresAt!.isBefore(now)) return false;
    if (ann.startAt != null && ann.startAt!.isAfter(now)) return false;
    if (ann.isMandatory || ann.isBlockingEmergency) return true;

    final cache = LocalCacheService.instance;
    if (ann.displayFrequency == 'UNTIL_DISMISSED') {
      final dismissed = cache.get<bool>(cache.dashboardBox, '$_dismissedPrefix${ann.id}') ?? false;
      return !dismissed;
    }

    if (ann.displayFrequency == 'ONCE_PER_SESSION') {
      return !_shownThisSession.contains(ann.id);
    }

    if (ann.displayFrequency == 'ONCE_PER_DAY') {
      final todayKey = '${now.year}-${now.month}-${now.day}';
      final lastDay = cache.get<String>(cache.dashboardBox, '$_dayPrefix${ann.id}');
      return lastDay != todayKey;
    }

    // EVERY_APP_LAUNCH
    if (!force && _hasFetchedThisLaunch && _shownThisSession.contains(ann.id)) {
      return false;
    }
    return true;
  }

  Future<void> markShown(AnnouncementModel ann) async {
    _shownThisSession.add(ann.id);
    final now = DateTime.now();
    final cache = LocalCacheService.instance;
    await cache.put(cache.dashboardBox, '$_dayPrefix${ann.id}', '${now.year}-${now.month}-${now.day}');

    try {
      await _ref.read(apiClientProvider).post('/announcements/${ann.id}/read');
    } catch (_) {}
  }

  Future<void> dismissAnnouncement(AnnouncementModel ann) async {
    _shownThisSession.add(ann.id);
    final now = DateTime.now();
    final cache = LocalCacheService.instance;
    await cache.put(cache.dashboardBox, '$_dayPrefix${ann.id}', '${now.year}-${now.month}-${now.day}');

    if (ann.displayFrequency == 'UNTIL_DISMISSED' || ann.isMandatory) {
      await cache.put(cache.dashboardBox, '$_dismissedPrefix${ann.id}', true);
      try {
        await _ref.read(apiClientProvider).post('/announcements/${ann.id}/dismiss');
      } catch (_) {}
    }

    final remaining = state.activeQueue.where((item) => item.id != ann.id).toList();
    state = state.copyWith(activeQueue: remaining);
  }
}
