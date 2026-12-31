import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:a1_recharge/core/models/app_exception.dart';
import 'package:a1_recharge/core/providers/core_providers.dart';
import 'package:a1_recharge/core/utils/result.dart';
import 'package:a1_recharge/features/notifications/domain/models/app_notification.dart';
import 'package:a1_recharge/features/notifications/domain/notifications_repository.dart';
import 'package:a1_recharge/features/notifications/presentation/notification_formatter.dart';
import 'package:a1_recharge/features/notifications/presentation/notifications_providers.dart';
import 'package:a1_recharge/features/notifications/presentation/notifications_screen.dart';

class _FakeNotificationsRepository implements NotificationsRepository {
  List<AppNotification> items = [];
  int markReadCalls = 0;
  int markAllReadCalls = 0;

  @override
  Future<Result<List<AppNotification>, AppException>> getNotifications({
    int page = 1,
    int limit = 20,
  }) async {
    return Success(items);
  }

  @override
  Future<Result<void, AppException>> markAsRead(String notificationId) async {
    markReadCalls++;
    return const Success(null);
  }

  @override
  Future<Result<void, AppException>> markAllAsRead() async {
    markAllReadCalls++;
    return const Success(null);
  }

  @override
  Future<Result<void, AppException>> deleteNotification(String notificationId) async {
    return const Success(null);
  }
}

class _FakeSessionNotifier extends SessionNotifier {
  _FakeSessionNotifier(this._accountType);
  final String _accountType;

  @override
  Future<SessionUser?> build() async {
    return SessionUser(
      id: 'user_1',
      phone: '9876543210',
      name: 'Test User',
      retailerId: _accountType == 'PERSONAL' ? '' : 'RET001',
      accountType: _accountType,
      kycStatus: 'APPROVED',
      hasMpin: false,
      isVerified: true,
      isOnboarded: true,
    );
  }
}

AppNotification _makeNotif({
  required String id,
  required String title,
  required String message,
  NotificationCategory category = NotificationCategory.info,
  bool isRead = false,
  DateTime? timestamp,
}) {
  return AppNotification(
    id: id,
    title: title,
    message: message,
    category: category,
    priority: NotificationPriority.normal,
    isRead: isRead,
    timestamp: timestamp ?? DateTime.now(),
  );
}

void main() {
  group('NotificationFormatter', () {
    test('sanitizes technical Dart, IP, and browser strings into clean user copy', () {
      final now = DateTime(2026, 12, 31, 14, 0);

      final dartLogin = _makeNotif(
        id: '1',
        title: 'New Login Detected',
        message: 'Your A1 Recharge account was signed in on a new device (Dart/3.11 (dart:io) / IP: 127.0.0.1).',
        timestamp: now.subtract(const Duration(minutes: 5)),
      );
      final formattedDart = NotificationFormatter.format(dartLogin, now: now);
      expect(formattedDart.message, 'Your account was signed in on a new device.');
      expect(formattedDart.message, isNot(contains('Dart')));
      expect(formattedDart.message, isNot(contains('127.0.0.1')));
      expect(formattedDart.friendlyTime, '5 minutes ago');
      expect(formattedDart.category, DisplayNotificationCategory.security);

      final webLogin = _makeNotif(
        id: '2',
        title: 'New Login',
        message: 'Signed in from Mozilla/5.0 Chrome/120.0 IP: 192.168.1.5',
        timestamp: now.subtract(const Duration(hours: 2)),
      );
      final formattedWeb = NotificationFormatter.format(webLogin, now: now);
      expect(formattedWeb.message, 'Your account was accessed from a new device using a web browser.');
      expect(formattedWeb.friendlyTime, '2 hours ago');
    });

    test('formats recharge, wallet, admin credit, and enforces Personal vs Retailer visibility', () {
      final recSuccess = _makeNotif(
        id: '3',
        title: 'Recharge Successful',
        message: 'Mobile recharge of Rs. 100 succeeded.',
      );
      expect(
        NotificationFormatter.format(recSuccess).message,
        'Your ₹100 recharge was completed successfully.',
      );

      final recFailed = _makeNotif(
        id: '4',
        title: 'Recharge Failed',
        message: 'Recharge of ₹100 failed with code ERR_TIMEOUT.',
      );
      expect(
        NotificationFormatter.format(recFailed).message,
        'Your ₹100 recharge could not be completed. Please check the transaction details.',
      );

      final adminCredit = _makeNotif(
        id: '5',
        title: 'Admin Credit',
        message: 'Credited by admin ₹500 to wallet.',
      );
      expect(
        NotificationFormatter.format(adminCredit).message,
        'Your account received a ₹500 credit from the administrator.',
      );
      expect(NotificationFormatter.isVisibleForAccount(adminCredit, isPersonal: true), isFalse);
      expect(NotificationFormatter.isVisibleForAccount(adminCredit, isPersonal: false), isTrue);
    });
  });

  group('NotificationsScreen', () {
    testWidgets('hides retailer wallet notifications for Personal and supports Mark all read', (tester) async {
      final fakeRepo = _FakeNotificationsRepository()
        ..items = [
          _makeNotif(
            id: 'n1',
            title: 'New Login',
            message: 'Signed in on a new device (Dart/3.11 (dart:io) / IP: 127.0.0.1).',
            timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
          _makeNotif(
            id: 'n2',
            title: 'Admin Credit',
            message: 'Credited by admin ₹500 to wallet.',
            timestamp: DateTime.now().subtract(const Duration(days: 1)),
          ),
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationsRepositoryProvider.overrideWithValue(fakeRepo),
            sessionProvider.overrideWith(() => _FakeSessionNotifier('PERSONAL')),
          ],
          child: const MaterialApp(home: NotificationsScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsWidgets);
      expect(find.text('Announcements'), findsOneWidget);
      expect(find.text('Your account was signed in on a new device.'), findsOneWidget);
      expect(find.text('Admin Credit'), findsNothing);
      expect(find.text('1 unread'), findsOneWidget);

      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      expect(fakeRepo.markAllReadCalls, 1);
      expect(find.text('1 unread'), findsNothing);
    });

    testWidgets('shows wallet & admin credit notifications for Retailer account', (tester) async {
      final fakeRepo = _FakeNotificationsRepository()
        ..items = [
          _makeNotif(
            id: 'n2',
            title: 'Admin Credit',
            message: 'Credited by admin ₹500 to wallet.',
            timestamp: DateTime.now().subtract(const Duration(days: 1)),
          ),
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationsRepositoryProvider.overrideWithValue(fakeRepo),
            sessionProvider.overrideWith(() => _FakeSessionNotifier('BUSINESS')),
          ],
          child: const MaterialApp(home: NotificationsScreen()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Admin Credit'), findsOneWidget);
      expect(find.text('Your account received a ₹500 credit from the administrator.'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
    });
  });
}
