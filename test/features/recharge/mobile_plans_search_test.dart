import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:a1_recharge/models/mobile_plan.dart';
import 'package:a1_recharge/models/plan_category.dart';
import 'package:a1_recharge/models/operator_circle_response.dart';
import 'package:a1_recharge/repositories/mobile_plan_repository.dart';
import 'package:a1_recharge/core/models/app_exception.dart';
import 'package:a1_recharge/core/utils/result.dart';
import 'package:a1_recharge/features/recharge/domain/models/operator.dart';
import 'package:a1_recharge/features/recharge/domain/models/circle.dart';
import 'package:a1_recharge/features/recharge/presentation/recharge_providers.dart';
import 'package:a1_recharge/features/recharge/presentation/mobile_recharge_screen.dart';
import 'package:a1_recharge/features/dashboard/presentation/dashboard_providers.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_balance.dart';

void main() {
  group('Mobile Plans Global Search Tests (Section 29 Requirements)', () {
    // Setup sample plans across different API categories
    final planPopular16 = MobilePlan(
      id: 'pop_16',
      rs: '16',
      validity: '1 day',
      desc: '1 GB Data + Unlimited Calls',
    );

    final planInternational16 = MobilePlan(
      id: 'intl_16',
      rs: '16',
      validity: '7 days',
      desc: 'International roaming free data 1GB',
    );

    final planData16 = MobilePlan(
      id: 'data_16',
      rs: '16',
      validity: '1 day',
      desc: '1 GB Data Boost Pack',
    );

    final planTopUp16 = MobilePlan(
      id: 'topup_16',
      rs: '16',
      validity: '0',
      desc: 'TOPUP : Talktime Rs 16',
    );

    final planPopular399 = MobilePlan(
      id: 'pop_399',
      rs: '399',
      validity: '28 day',
      desc: 'Calls : Unlimited | Data : 2GB/day | SMS : 100/day | Details : Netflix, Unlimited 5G',
    );

    final planData151 = MobilePlan(
      id: 'data_151',
      rs: '151',
      validity: '30 day',
      desc: 'Data : 2GB | Details : Hotstar',
    );

    // Plan with 16 in description but different price (₹897)
    final planDescWith16 = MobilePlan(
      id: 'desc_897',
      rs: '897',
      validity: '165 days',
      desc: 'Unlimited calls + Freebies validity 16 days for migration',
    );

    // Identical duplicate plan in Popular and Recommended categories
    final duplicateInPopular = MobilePlan(
      id: 'dup_299',
      rs: '299',
      validity: '28 day',
      desc: 'Unlimited calls + 1.5GB/day + 100 SMS/day',
    );

    final duplicateInRecommended = MobilePlan(
      id: 'dup_299',
      rs: '299',
      validity: '28 day',
      desc: 'Unlimited calls + 1.5GB/day + 100 SMS/day',
    );

    final mockCategories = [
      PlanCategory(
        name: 'Popular',
        plans: [planPopular16, planPopular399, duplicateInPopular, planDescWith16],
      ),
      PlanCategory(
        name: 'International',
        plans: [planInternational16],
      ),
      PlanCategory(
        name: 'Data',
        plans: [planData16, planData151],
      ),
      PlanCategory(
        name: 'Top Up',
        plans: [planTopUp16],
      ),
      PlanCategory(
        name: 'Recommended',
        plans: [duplicateInRecommended],
      ),
    ];

    Widget createTestApp() {
      return ProviderScope(
        overrides: [
          mobilePlanRepositoryProvider.overrideWithValue(_FakeMobilePlanRepository()),
          walletBalanceProvider.overrideWith(() => _MockWalletBalanceNotifier()),
          operatorsProvider('mobile').overrideWith((ref) async => [
            const Operator(
              id: '2',
              name: 'Jio',
              logoUrl: '',
              type: OperatorType.prepaid,
              shortCode: 'JIO',
              plansApiCode: '2',
            ),
          ]),
          circlesProvider.overrideWith((ref) async => [
            const Circle(
              id: '49',
              state: 'Maharashtra',
              code: '49',
            ),
          ]),
          plansProvider(const (operatorId: 'JIO', circle: '49', serviceType: 'prepaid')).overrideWith(
            (ref) async => mockCategories,
          ),
          rechargeFlowProvider.overrideWith(
            () => _MockRechargeFlowNotifier(),
          ),
        ],
        child: const MaterialApp(
          home: MobileRechargeScreen(),
        ),
      );
    }

    Future<void> prepareTester(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('TEST 1 & 2: Search "16" searches globally across ALL categories and is independent of selected category', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      // Find the search field by Key
      final searchField = find.byKey(const Key('plans_search_field'));
      expect(searchField, findsOneWidget);
      await tester.enterText(searchField, '16');
      await tester.pumpAndSettle();

      // Verify search results header is displayed
      expect(find.text('Search results for "16"'), findsOneWidget);
      expect(find.textContaining('found across all categories'), findsOneWidget);

      // Verify plans from Popular, International, Data, Top Up are all visible
      expect(find.text('₹16'), findsNWidgets(4));
      expect(find.text('POPULAR'), findsWidgets);
      expect(find.text('INTERNATIONAL'), findsWidgets);
      expect(find.text('DATA'), findsWidgets);
      expect(find.text('TOP UP'), findsWidgets);

      // Section 18: Price prioritization
      // ₹16 plans should appear before ₹897 (which only has 16 in description)
      final allCards = find.byType(MobilePlanCard);
      expect(allCards, findsWidgets);

      // First card must be ₹16, not ₹897
      expect(find.descendant(of: allCards.first, matching: find.text('₹16')), findsOneWidget);
    });

    testWidgets('TEST 3 & 4: Empty search restricts display to the selected category only', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      // By default, first category 'Popular' is selected
      expect(find.text('Popular'), findsWidgets);

      // Popular plans should be visible
      expect(find.text('₹399'), findsOneWidget);

      // Plans exclusive to 'International' (e.g. 7 Days validity for ₹16) must NOT be visible yet
      expect(find.text('7 Days'), findsNothing);

      // Switch to 'International' category
      await tester.tap(find.text('International').first);
      await tester.pumpAndSettle();

      // Now International plan should be visible
      expect(find.text('7 Days'), findsOneWidget);

      // Popular-only plan ₹399 must NOT be visible under International
      expect(find.text('₹399'), findsNothing);
    });

    testWidgets('TEST 5: Search "2GB" matches all 2GB plans across all categories', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, '2GB');
      await tester.pumpAndSettle();

      // Should find ₹399 (2 GB/day) from Popular and ₹151 (2 GB) from Data
      expect(find.text('₹399'), findsOneWidget);
      expect(find.text('₹151'), findsOneWidget);
    });

    testWidgets('TEST 6: Search "Netflix" matches Netflix plan across categories', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, 'Netflix');
      await tester.pumpAndSettle();

      expect(find.text('₹399'), findsOneWidget);
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('Netflix')), findsOneWidget);
    });

    testWidgets('TEST 7: Clearing search restores previously selected category', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      // Switch to 'Data' category
      await tester.tap(find.text('Data').first);
      await tester.pumpAndSettle();
      expect(find.text('₹151'), findsOneWidget);

      // Enter search "399" (which is in Popular)
      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, '399');
      await tester.pumpAndSettle();

      expect(find.text('₹399'), findsOneWidget);

      // Tap clear button in search bar
      final clearButton = find.byIcon(Icons.clear);
      expect(clearButton, findsOneWidget);
      await tester.tap(clearButton);
      await tester.pumpAndSettle();

      // Category selector row is restored, and still on 'Data' category!
      expect(find.text('Search Results'), findsNothing);
      expect(find.text('₹151'), findsOneWidget);
    });

    testWidgets('TEST 8: Nonexistent search query displays clean empty state with clear button', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, '999999');
      await tester.pumpAndSettle();

      expect(find.text('No plans found for "999999"'), findsOneWidget);
      expect(find.text('Try another amount, data allowance, or benefit.'), findsOneWidget);

      // Tap 'Clear Search'
      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();

      // Normal category view restored
      expect(find.text('Popular'), findsWidgets);
    });

    testWidgets('TEST 9: Identical duplicate plan across multiple categories is shown ONCE with all category badges', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, '299');
      await tester.pumpAndSettle();

      // dup_299 was in BOTH 'Popular' and 'Recommended'
      // It should appear ONLY ONCE in the search results
      expect(find.text('₹299'), findsOneWidget);

      // It should show both category badges
      expect(find.text('POPULAR'), findsOneWidget);
      expect(find.text('RECOMMENDED'), findsOneWidget);
    });

    testWidgets('TEST 10: Different plans with the same price (₹16) both remain visible', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));
      await tester.enterText(searchField, '16');
      await tester.pumpAndSettle();

      // All 4 distinct ₹16 plans (Popular, International, Data, Top Up) are distinct and visible
      expect(find.text('₹16'), findsNWidgets(4));
    });
  });
}

class _FakeMobilePlanRepository implements MobilePlanRepository {
  @override
  Future<Result<OperatorCircleResponse, AppException>> detectOperator(String mobile) async {
    return Success(OperatorCircleResponse(
      operatorName: 'Jio',
      operatorCode: '2',
      circleName: 'Maharashtra',
      circleCode: '49',
    ));
  }

  @override
  Future<Result<List<PlanCategory>, AppException>> fetchMobilePlans(String operatorCode, String circleCode) async {
    return Success([]);
  }
}

class _MockWalletBalanceNotifier extends WalletBalanceNotifier {
  @override
  Future<WalletBalance> build() async {
    return WalletBalance(
      availablePaise: 10000,
      ledgerBalancePaise: 10000,
      lastUpdated: DateTime.now(),
      walletId: 'w1',
    );
  }
}

class _MockRechargeFlowNotifier extends RechargeFlowNotifier {
  @override
  RechargeState build() {
    return const RechargeState(
      phoneNumber: '9876543210',
      autoOperator: Operator(
        id: '2',
        name: 'Jio',
        logoUrl: '',
        type: OperatorType.prepaid,
        shortCode: 'JIO',
        plansApiCode: '2',
      ),
      autoCircle: Circle(
        id: '49',
        state: 'Maharashtra',
        code: '49',
      ),
      manualOperator: Operator(
        id: '2',
        name: 'Jio',
        logoUrl: '',
        type: OperatorType.prepaid,
        shortCode: 'JIO',
        plansApiCode: '2',
      ),
      manualCircle: Circle(
        id: '49',
        state: 'Maharashtra',
        code: '49',
      ),
    );
  }
}
