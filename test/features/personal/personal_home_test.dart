import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:a1_recharge/core/providers/core_providers.dart';
import 'package:a1_recharge/features/history/presentation/history_providers.dart';
import 'package:a1_recharge/features/notifications/presentation/notifications_providers.dart';
import 'package:a1_recharge/features/personal/presentation/personal_contacts_provider.dart';
import 'package:a1_recharge/features/personal/presentation/personal_home_screen.dart';
import 'package:a1_recharge/features/personal/presentation/personal_providers.dart';
import 'package:a1_recharge/features/personal/presentation/widgets/contact_picker_screen.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_transaction.dart';

class _FakeSessionNotifier extends SessionNotifier {
  @override
  Future<SessionUser?> build() async {
    return SessionUser(
      id: 'personal_1',
      phone: '9876543210',
      name: 'Ramesh Kumar',
      retailerId: '',
      accountType: 'PERSONAL',
      kycStatus: 'NONE',
      hasMpin: false,
      isVerified: true,
      isOnboarded: true,
    );
  }
}

class _FakeHistoryTransactionsNotifier extends HistoryTransactionsNotifier {
  _FakeHistoryTransactionsNotifier(this._items);
  final List<WalletTransaction> _items;

  @override
  Future<List<WalletTransaction>> build() async => _items;
}

class _FakeContactsDataSource implements ContactsDataSource {
  ContactPermissionState status = ContactPermissionState.notGranted;
  ContactPermissionState requestResult = ContactPermissionState.granted;
  List<DeviceContact> mockContacts = const [
    DeviceContact(id: '1', displayName: 'Brother', phoneNumber: '9123456789'),
    DeviceContact(id: '2', displayName: 'Mother', phoneNumber: '9876543210'),
  ];
  bool openedSettings = false;

  @override
  Future<ContactPermissionState> checkPermission() async => status;

  @override
  Future<ContactPermissionState> requestPermission() async {
    status = requestResult;
    return requestResult;
  }

  @override
  Future<List<DeviceContact>> loadContacts() async => mockContacts;

  @override
  Future<bool> openSettings() async {
    openedSettings = true;
    return true;
  }
}

void main() {
  test('normalizeIndianMobile handles +91, 0 prefix, spaces, and rejects invalid', () {
    expect(normalizeIndianMobile('+91 98765 43210'), '9876543210');
    expect(normalizeIndianMobile('09876543210'), '9876543210');
    expect(normalizeIndianMobile('98765-43210'), '9876543210');
    expect(normalizeIndianMobile('12345'), isNull);
  });

  test('LastRecharge.fromJson infers PLAN_STATUS from unwrapped /personal/current-plan payload', () {
    final parsed = LastRecharge.fromJson({
      'title': 'Your Current Plan',
      'mobileNumber': '9876543210',
      'operatorName': 'RELIANCE - JIO',
      'operatorCode': 'RC',
      'amount': 299,
      'validity': '28 Days',
      'expiryDate': '2027-01-25T00:00:00.000Z',
      'daysRemaining': 25,
      'colorState': 'GREEN',
    });

    expect(parsed.cardType, 'PLAN_STATUS');
    expect(parsed.amount, 299);
    expect(parsed.validity, '28 Days');
  });

  test('PersonalContactsNotifier handles permission grant, deny, permanently denied, and search', () async {
    final source = _FakeContactsDataSource();
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(() => _FakeSessionNotifier()),
        contactsDataSourceProvider.overrideWithValue(source),
      ],
    );
    addTearDown(container.dispose);

    await container.read(sessionProvider.future);
    container.read(personalContactsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(container.read(personalContactsProvider).permission, ContactPermissionState.notGranted);

    // Grant permission
    final granted = await container.read(personalContactsProvider.notifier).requestPermissionAndLoad();
    expect(granted, ContactPermissionState.granted);
    expect(container.read(personalContactsProvider).contacts.length, 2);

    // Search by partial name & mobile number
    expect(container.read(personalContactsProvider.notifier).search('moth').length, 1);
    expect(container.read(personalContactsProvider.notifier).search('9123').length, 1);

    // Revoked from settings
    source.status = ContactPermissionState.permanentlyDenied;
    await container.read(personalContactsProvider.notifier).refreshContacts();
    expect(container.read(personalContactsProvider).contacts, isEmpty);
    await container.read(personalContactsProvider.notifier).openDeviceSettings();
    expect(source.openedSettings, isTrue);
  });

  testWidgets('PersonalHomeScreen renders Current Plan, matched Recent Contacts, and zero wallet UI', (tester) async {
    final source = _FakeContactsDataSource()..status = ContactPermissionState.granted;
    final sampleTxns = [
      WalletTransaction(
        id: 'tx_1',
        type: 'debit',
        serviceType: 'mobile',
        transactionTitle: 'Jio Prepaid',
        operatorName: 'Jio',
        customerIdentifier: '9876543210',
        amountPaise: 29900,
        commissionEarnedPaise: 0,
        status: TransactionStatus.success,
        createdAt: DateTime(2026, 12, 31, 10, 0),
        completedAt: DateTime(2026, 12, 31, 10, 1),
        paymentMethod: 'UPI',
        referenceId: 'A1R1',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => _FakeSessionNotifier()),
          contactsDataSourceProvider.overrideWithValue(source),
          unreadNotificationsCountProvider.overrideWithValue(2),
          personalSavingsProvider.overrideWith(
            (ref) async => PersonalSavings(
              lifetimeSavings: 245.50,
              monthlySavings: 42.00,
              previousMonthSavings: 68.00,
              totalCompletedCount: 12,
            ),
          ),
          currentPlanProvider.overrideWith(
            (ref) async => LastRecharge(
              cardType: 'PLAN_STATUS',
              title: 'Your Current Plan',
              id: 'p_1',
              orderId: 'ORD_1',
              mobileNumber: '9876543210',
              operatorName: 'Jio',
              operatorCode: 'RC',
              amount: 299,
              payableAmount: 298,
              savingsAmount: 1,
              status: 'SUCCESS',
              daysRemaining: 18,
              createdAt: '2026-12-20T10:00:00Z',
            ),
          ),
          frequentNumbersProvider.overrideWith((ref) async => const []),
          historyTransactionsProvider.overrideWith(() => _FakeHistoryTransactionsNotifier(sampleTxns)),
        ],
        child: const MaterialApp(
          home: PersonalHomeScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Ramesh Kumar'), findsOneWidget);
    expect(find.text('Personal Account'), findsOneWidget);
    expect(find.text('Recharge & Pay Bills'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Your Current Plan'), 200, scrollable: mainScrollable);
    expect(find.text('Your Current Plan'), findsOneWidget);
    expect(find.text('Active Plan'), findsOneWidget);

    // Recent Contacts matched with phone contact "Mother"
    await tester.scrollUntilVisible(find.text('Recent Contacts'), 200, scrollable: mainScrollable);
    expect(find.text('Recent Contacts'), findsOneWidget);
    expect(find.text('Mother'), findsOneWidget);
    expect(find.text('Search Contacts'), findsOneWidget);
    expect(find.text('Recharge'), findsOneWidget);

    expect(find.textContaining('Wallet Balance'), findsNothing);
    expect(find.textContaining('Add Money'), findsNothing);
  });

  testWidgets('ContactPickerScreen filters alphabetically by name and number', (tester) async {
    final source = _FakeContactsDataSource()..status = ContactPermissionState.granted;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => _FakeSessionNotifier()),
          contactsDataSourceProvider.overrideWithValue(source),
        ],
        child: const MaterialApp(
          home: ContactPickerScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Brother'), findsOneWidget);
    expect(find.text('Mother'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Mother');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(ListTile), matching: find.text('Mother')),
      findsOneWidget,
    );
    expect(find.text('Brother'), findsNothing);
  });
}
