import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:a1_recharge/core/models/app_exception.dart';
import 'package:a1_recharge/core/providers/core_providers.dart';
import 'package:a1_recharge/core/utils/result.dart';
import 'package:a1_recharge/features/dashboard/presentation/dashboard_providers.dart';
import 'package:a1_recharge/features/history/presentation/history_providers.dart';
import 'package:a1_recharge/features/history/presentation/history_screen.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_transaction.dart';
import 'package:a1_recharge/features/wallet/domain/wallet_repository.dart';

class _FakeWalletRepository implements WalletRepository {
  int statementCalls = 0;
  bool shouldFailNext = false;
  List<WalletTransaction> page1Items = [];
  List<WalletTransaction> page2Items = [];

  @override
  Future<Result<List<WalletTransaction>, AppException>> getStatement({
    int page = 1,
    int pageSize = 20,
    String? type,
    int? days,
    DateTime? from,
    DateTime? to,
  }) async {
    statementCalls++;
    if (shouldFailNext) {
      return const Failure(ServerException(message: 'Network error'));
    }
    if (page == 1) return Success(page1Items);
    if (page == 2) return Success(page2Items);
    return const Success([]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

WalletTransaction _makeTxn(int i, {String? idOverride, String? refOverride}) {
  return WalletTransaction(
    id: idOverride ?? 'tx_$i',
    type: 'debit',
    serviceType: i.isEven ? 'mobile' : 'dth',
    transactionTitle: 'Recharge #$i',
    operatorName: i.isEven ? 'Jio' : 'Tata Play',
    customerIdentifier: '987654321$i',
    amountPaise: 29900,
    commissionEarnedPaise: 150,
    status: i % 3 == 0 ? TransactionStatus.success : (i % 3 == 1 ? TransactionStatus.pending : TransactionStatus.failed),
    createdAt: DateTime(2026, 12, 31, 10, 0).subtract(Duration(minutes: i)),
    completedAt: DateTime(2026, 12, 31, 10, 0).subtract(Duration(minutes: i)),
    paymentMethod: 'WALLET',
    referenceId: refOverride ?? 'REF_$i',
  );
}

void main() {
  test('HistoryTransactionsNotifier deduplicates concurrent syncs, paginates, and retains data on error', () async {
    final fakeRepo = _FakeWalletRepository();
    fakeRepo.page1Items = List.generate(30, (i) => _makeTxn(i));
    fakeRepo.page2Items = List.generate(10, (i) => _makeTxn(30 + i));

    final container = ProviderContainer(
      overrides: [
        walletRepositoryProvider.overrideWithValue(fakeRepo),
        sessionProvider.overrideWith(() => _FakeSessionNotifier('BUSINESS')),
      ],
    );
    addTearDown(container.dispose);

    final initial = await container.read(historyTransactionsProvider.future);
    expect(initial.length, 30);
    expect(fakeRepo.statementCalls, 1);

    // Concurrent syncAuthoritative calls should deduplicate into 1 network request
    await Future.wait([
      container.read(historyTransactionsProvider.notifier).syncAuthoritative(clearCache: false),
      container.read(historyTransactionsProvider.notifier).syncAuthoritative(clearCache: false),
    ]);
    expect(fakeRepo.statementCalls, 2);

    // Pagination loads page 2
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await container.read(historyTransactionsProvider.notifier).loadMore();
    expect(container.read(historyTransactionsProvider).valueOrNull?.length, 40);

    // Refresh failure preserves existing 40 items and sets refreshError
    fakeRepo.shouldFailNext = true;
    await container.read(historyTransactionsProvider.notifier).syncAuthoritative(clearCache: false);
    expect(container.read(historyTransactionsProvider).valueOrNull?.length, 40);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(historyPaginationProvider).refreshError, isNotNull);
  });

  testWidgets('HistoryScreen renders 120 items including duplicate/empty IDs without Hero or Sliver crash', (tester) async {
    final fakeRepo = _FakeWalletRepository();
    fakeRepo.page1Items = [
      _makeTxn(0, idOverride: '', refOverride: ''),
      _makeTxn(1, idOverride: '', refOverride: ''),
      ...List.generate(118, (i) => _makeTxn(i + 2)),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletRepositoryProvider.overrideWithValue(fakeRepo),
          sessionProvider.overrideWith(() => _FakeSessionNotifier('PERSONAL')),
        ],
        child: const MaterialApp(
          home: HistoryScreen(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Transaction History'), findsOneWidget);
    expect(find.text('Wallet'), findsNothing);
    expect(find.text('Commission'), findsNothing);

    // Simulate failed refresh: retains existing items and shows non-blocking error banner
    final container = ProviderScope.containerOf(tester.element(find.byType(HistoryScreen)));
    fakeRepo.shouldFailNext = true;
    await container.read(historyTransactionsProvider.notifier).syncAuthoritative(clearCache: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Unable to refresh transactions. Please try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
