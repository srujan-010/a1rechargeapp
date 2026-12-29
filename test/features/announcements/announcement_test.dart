import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:a1_recharge/core/models/app_exception.dart';
import 'package:a1_recharge/core/providers/core_providers.dart';
import 'package:a1_recharge/core/utils/result.dart';
import 'package:a1_recharge/features/announcements/data/announcement_repository.dart';
import 'package:a1_recharge/features/announcements/domain/models/admin_announcement.dart';
import 'package:a1_recharge/features/announcements/presentation/announcement_provider.dart';
import 'package:a1_recharge/features/announcements/presentation/widgets/announcement_popup_dialog.dart';

class _FakeAnnouncementRepository implements AnnouncementRepository {
  Result<List<AdminAnnouncement>, AppException> activeResult = const Success([]);
  Result<List<AdminAnnouncement>, AppException> historyResult = const Success([]);
  final List<String> readCalls = [];
  final List<String> dismissCalls = [];

  @override
  Future<Result<List<AdminAnnouncement>, AppException>> getActiveAnnouncements() async {
    return activeResult;
  }

  @override
  Future<Result<List<AdminAnnouncement>, AppException>> getAnnouncementHistory() async {
    return historyResult;
  }

  @override
  Future<Result<void, AppException>> markAsRead(String announcementId) async {
    readCalls.add(announcementId);
    return const Success(null);
  }

  @override
  Future<Result<void, AppException>> dismiss(String announcementId) async {
    dismissCalls.add(announcementId);
    return const Success(null);
  }
}

class _InMemoryPrefsStore implements AnnouncementPrefsStore {
  final Map<String, dynamic> _data = <String, dynamic>{};

  @override
  Future<bool> getBool(String key) async => _data[key] == true;

  @override
  Future<String?> getString(String key) async => _data[key]?.toString();

  @override
  Future<void> setBool(String key, bool value) async => _data[key] = value;

  @override
  Future<void> setString(String key, String value) async => _data[key] = value;
}

class _MutableSessionNotifier extends SessionNotifier {
  _MutableSessionNotifier(this._initial);
  final SessionUser? _initial;

  @override
  Future<SessionUser?> build() async => _initial;

  void setUser(SessionUser? user) {
    state = AsyncData(user);
  }
}

SessionUser _makeUser(String id, String phone, String name) {
  return SessionUser(
    id: id,
    phone: phone,
    name: name,
    retailerId: 'RET_$id',
    kycStatus: 'APPROVED',
    hasMpin: true,
    isVerified: true,
    isOnboarded: true,
  );
}

AdminAnnouncement _makeAnnouncement({
  required String id,
  String title = 'Jio Recharge Update',
  String operatorName = 'Jio',
  AnnouncementPriority priority = AnnouncementPriority.high,
  AnnouncementFrequency frequency = AnnouncementFrequency.oncePerSession,
  String imageUrl = '',
  String effectiveStatus = 'ACTIVE',
  bool isBlockingEmergency = false,
  DateTime? expiresAt,
}) {
  return AdminAnnouncement(
    id: id,
    title: title,
    message: 'Jio ₹299 and ₹319 recharge plans are currently unavailable.',
    category: 'Service Unavailable',
    operatorName: operatorName,
    priority: priority,
    imageUrl: imageUrl,
    actionLabel: 'View Plans',
    actionDestination: 'mobile-recharge',
    displayFrequency: frequency,
    isMandatory: false,
    isBlockingEmergency: isBlockingEmergency,
    effectiveStatus: effectiveStatus,
    isRead: false,
    isDismissed: false,
    expiresAt: expiresAt,
    createdAt: DateTime(2026, 12, 30, 10, 0),
  );
}

void main() {
  group('AdminAnnouncement Model', () {
    test('resolves operator logos for Jio and Airtel DTH', () {
      final jio = AdminAnnouncement.fromJson({
        '_id': '1',
        'title': 'Jio Notice',
        'message': 'Test',
        'operator': 'Jio',
        'priority': 'HIGH',
        'displayFrequency': 'ONCE_PER_SESSION',
      });
      expect(jio.operatorLogoKey, 'jio');
      expect(jio.resolvedOperatorLogoUrl, isNotNull);

      final airtelDth = AdminAnnouncement.fromJson({
        '_id': '2',
        'title': 'Airtel DTH Notice',
        'message': 'Test',
        'operator': 'Airtel DTH',
        'priority': 'CRITICAL',
      });
      expect(airtelDth.operatorLogoKey, 'airtel_dth');
      expect(airtelDth.priority, AnnouncementPriority.critical);
    });
  });

  group('AnnouncementNotifier', () {
    test('orders active announcements by priority and prevents session duplicates', () async {
      final fakeRepo = _FakeAnnouncementRepository();
      final prefsStore = _InMemoryPrefsStore();
      fakeRepo.activeResult = Success([
        _makeAnnouncement(id: 'low_1', priority: AnnouncementPriority.low),
        _makeAnnouncement(id: 'crit_1', priority: AnnouncementPriority.critical),
        _makeAnnouncement(
          id: 'expired_1',
          priority: AnnouncementPriority.critical,
          expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      ]);

      final sessionNotifier = _MutableSessionNotifier(_makeUser('retailer_a', '9999999999', 'Retailer A'));

      final container = ProviderContainer(
        overrides: [
          announcementRepositoryProvider.overrideWithValue(fakeRepo),
          announcementPrefsStoreProvider.overrideWithValue(prefsStore),
          sessionProvider.overrideWith(() => sessionNotifier),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sessionProvider.future);
      container.read(announcementProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(announcementProvider);
      expect(state.popupQueue.map((a) => a.id).toList(), ['crit_1', 'low_1']);

      // Dismiss top popup and re-fetch: crit_1 must not reappear in same session
      await container.read(announcementProvider.notifier).dismissAnnouncement(state.popupQueue.first);
      await container.read(announcementProvider.notifier).fetchActiveAnnouncements();

      final afterDismiss = container.read(announcementProvider);
      expect(afterDismiss.popupQueue.map((a) => a.id).toList(), ['low_1']);
      expect(fakeRepo.dismissCalls, contains('crit_1'));
    });

    test('handles ONCE_PER_DAY, UNTIL_DISMISSED, network error, and user switch isolation', () async {
      final fakeRepo = _FakeAnnouncementRepository();
      final prefsStore = _InMemoryPrefsStore();
      fakeRepo.activeResult = Success([
        _makeAnnouncement(
          id: 'daily_1',
          frequency: AnnouncementFrequency.oncePerDay,
        ),
        _makeAnnouncement(
          id: 'until_1',
          frequency: AnnouncementFrequency.untilDismissed,
        ),
      ]);

      final sessionNotifier = _MutableSessionNotifier(_makeUser('retailer_a', '9999999991', 'Retailer A'));

      final container = ProviderContainer(
        overrides: [
          announcementRepositoryProvider.overrideWithValue(fakeRepo),
          announcementPrefsStoreProvider.overrideWithValue(prefsStore),
          sessionProvider.overrideWith(() => sessionNotifier),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sessionProvider.future);
      container.read(announcementProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final notifier = container.read(announcementProvider.notifier);
      final queue = container.read(announcementProvider).popupQueue;
      expect(queue.length, 2);

      await notifier.dismissAnnouncement(queue[0]);
      await notifier.dismissAnnouncement(queue[1]);

      // Network failure should not throw or clear activeAnnouncements
      fakeRepo.activeResult = const Failure(ServerException(message: 'Network unavailable'));
      await notifier.fetchActiveAnnouncements();
      expect(container.read(announcementProvider).error, 'Network unavailable');

      // Switch to retailer_b: retailer_b should still see daily_1 and until_1
      fakeRepo.activeResult = Success([
        _makeAnnouncement(id: 'daily_1', frequency: AnnouncementFrequency.oncePerDay),
        _makeAnnouncement(id: 'until_1', frequency: AnnouncementFrequency.untilDismissed),
      ]);
      sessionNotifier.setUser(_makeUser('retailer_b', '9999999992', 'Retailer B'));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(announcementProvider).popupQueue.length, 2);
    });

    test('tryClaimPopupForPresentation prevents simultaneous and duplicate session popups', () async {
      final fakeRepo = _FakeAnnouncementRepository();
      final prefsStore = _InMemoryPrefsStore();
      fakeRepo.activeResult = Success([
        _makeAnnouncement(id: 'jio_1', priority: AnnouncementPriority.high),
        _makeAnnouncement(id: 'airtel_2', operatorName: 'Airtel', priority: AnnouncementPriority.medium),
      ]);

      final sessionNotifier = _MutableSessionNotifier(_makeUser('retailer_a', '9999999991', 'Retailer A'));

      final container = ProviderContainer(
        overrides: [
          announcementRepositoryProvider.overrideWithValue(fakeRepo),
          announcementPrefsStoreProvider.overrideWithValue(prefsStore),
          sessionProvider.overrideWith(() => sessionNotifier),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sessionProvider.future);
      container.read(announcementProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final notifier = container.read(announcementProvider.notifier);

      // First claim succeeds
      expect(notifier.tryClaimPopupForPresentation('jio_1'), isTrue);
      // Simultaneous claim for same or different ID is blocked while dialog is open
      expect(notifier.tryClaimPopupForPresentation('jio_1'), isFalse);
      expect(notifier.tryClaimPopupForPresentation('airtel_2'), isFalse);

      // Dismiss jio_1 twice -> only 1 backend dismiss call
      final first = container.read(announcementProvider).popupQueue.first;
      await notifier.dismissAnnouncement(first);
      await notifier.dismissAnnouncement(first);
      expect(fakeRepo.dismissCalls.where((id) => id == 'jio_1').length, 1);

      // Re-claim jio_1 in same session -> blocked
      expect(notifier.tryClaimPopupForPresentation('jio_1'), isFalse);

      // Different ID (airtel_2) can still be claimed
      expect(notifier.tryClaimPopupForPresentation('airtel_2'), isTrue);
    });
  });

  group('AnnouncementPopupDialog Widget', () {
    testWidgets('renders title, message, small operator logo, and triggers dismiss', (tester) async {
      var dismissed = false;
      final announcement = _makeAnnouncement(id: 'w_1');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnnouncementPopupDialog(
              announcement: announcement,
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('Jio Recharge Update'), findsOneWidget);
      expect(find.text('Jio'), findsOneWidget);
      expect(find.text('HIGH'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      expect(dismissed, isTrue);
    });

    testWidgets('hides Dismiss button for blocking emergency announcement', (tester) async {
      final announcement = _makeAnnouncement(
        id: 'emerg_1',
        priority: AnnouncementPriority.critical,
        isBlockingEmergency: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnnouncementPopupDialog(
              announcement: announcement,
              onDismiss: () {},
            ),
          ),
        ),
      );

      expect(find.text('Dismiss'), findsNothing);
      expect(find.text('CRITICAL'), findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
    });

    testWidgets('keeps operator logo compact (40x40 BoxFit.contain) even when imageUrl is provided', (tester) async {
      final urls = [
        'https://example.com/landscape-1600x400.png',
        'https://example.com/square-1000x1000.png',
        'https://example.com/portrait-400x1200.png',
        'https://invalid.example.com/broken.png',
      ];

      for (final url in urls) {
        final announcement = _makeAnnouncement(
          id: 'img_$url',
          imageUrl: url,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnnouncementPopupDialog(
                announcement: announcement,
                onDismiss: () {},
              ),
            ),
          ),
        );

        final cachedImages = tester
            .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .toList();
        expect(cachedImages.length, 1);
        expect(cachedImages.first.fit, BoxFit.contain);
        expect(cachedImages.first.width, 40);
        expect(cachedImages.first.height, 40);

        // Verify description and both buttons remain visible
        expect(
          find.text('Jio ₹299 and ₹319 recharge plans are currently unavailable.'),
          findsOneWidget,
        );
        expect(find.text('Dismiss'), findsOneWidget);
        expect(find.text('Got it'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
