import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:a1_recharge/models/mobile_plan.dart';
import 'package:a1_recharge/models/plan_category.dart';
import 'package:a1_recharge/models/operator_circle_response.dart';
import 'package:a1_recharge/repositories/mobile_plan_repository.dart';
import 'package:a1_recharge/core/models/app_exception.dart';
import 'package:a1_recharge/core/utils/result.dart';
import 'package:a1_recharge/core/utils/plan_description_parser.dart';
import 'package:a1_recharge/features/recharge/domain/models/operator.dart';
import 'package:a1_recharge/features/recharge/domain/models/circle.dart';
import 'package:a1_recharge/features/recharge/presentation/recharge_providers.dart';
import 'package:a1_recharge/features/recharge/presentation/mobile_recharge_screen.dart';
import 'package:a1_recharge/features/dashboard/presentation/dashboard_providers.dart';
import 'package:a1_recharge/features/wallet/domain/models/wallet_balance.dart';

void main() {
  group('Top-Up Plan Parser & Model Tests (Section 18 & 19)', () {
    test('TEST 1: BSNL ₹10 with Topup Talk Value = 7.475 parses to PlanType.topUp and talktime ₹7.48', () {
      final parsed = PlanDescriptionParser.parse(
        'Topup Talk Value = 7.475',
        '0 Day(s)',
        category: 'TOPUP',
        price: '10',
      );

      expect(parsed.planType, equals(PlanType.topUp));
      expect(parsed.isTopUp, isTrue);
      expect(parsed.talktimeRaw, equals('7.475'));
      expect(parsed.talktimeNumeric, equals(7.475));
      expect(parsed.talktimeDisplay, equals('₹7.48'));
      expect(parsed.validityDisplay, equals('')); // zero validity omitted
      expect(parsed.data, isNull);
      expect(parsed.calls, isNull);
    });

    test('TEST 2: BSNL ₹20 with Topup Talk Value = 14.95 parses talktime ₹14.95', () {
      final parsed = PlanDescriptionParser.parse(
        'Topup Talk Value = 14.95',
        '0 Day(s)',
        category: 'TOPUP',
        price: '20',
      );

      expect(parsed.planType, equals(PlanType.topUp));
      expect(parsed.talktimeDisplay, equals('₹14.95'));
      expect(parsed.validityDisplay, equals(''));
    });

    test('TEST 3: BSNL ₹50 with Topup Talk Value = 39.37 parses talktime ₹39.37', () {
      final parsed = PlanDescriptionParser.parse(
        'Topup Talk Value = 39.37',
        '0 Day(s)',
        category: 'TOPUP',
        price: '50',
      );

      expect(parsed.planType, equals(PlanType.topUp));
      expect(parsed.talktimeDisplay, equals('₹39.37'));
    });

    test('TEST 4: BSNL ₹100 with Topup Talk Value = 81.75 parses talktime ₹81.75', () {
      final parsed = PlanDescriptionParser.parse(
        'Topup Talk Value = 81.75',
        '0 Day(s)',
        category: 'TOPUP',
        price: '100',
      );

      expect(parsed.planType, equals(PlanType.topUp));
      expect(parsed.talktimeDisplay, equals('₹81.75'));
    });

    test('TEST 5: BSNL ₹220 with Topup Talk Value = 220 parses talktime ₹220.00', () {
      final parsed = PlanDescriptionParser.parse(
        'Topup Talk Value = 220',
        '0 Day(s)',
        category: 'TOPUP',
        price: '220',
      );

      expect(parsed.planType, equals(PlanType.topUp));
      expect(parsed.talktimeDisplay, equals('₹220.00'));
    });

    test('TEST REGRESSION (Section 19): Non-top-up plans are preserved accurately', () {
      // 1. BSNL ₹147 throttled plan
      final bsnl147 = PlanDescriptionParser.parse(
        'Unlimited voice calls Local/STD/Roaming+ Unlimited Data with speed reduced to 40 Kbps after 5 GB Data.',
        '24 days',
        category: 'Popular',
        price: '147',
      );
      expect(bsnl147.planType, equals(PlanType.combo));
      expect(bsnl147.data, equals('5 GB'));
      expect(bsnl147.validityDisplay, equals('24 Days'));
      expect(bsnl147.calls, equals('Unlimited Calls'));

      // 2. Combo ₹399
      final combo399 = PlanDescriptionParser.parse(
        'Calls : Unlimited | Data : 2GB/day | SMS : 100/day | Details : Netflix, Unlimited 5G',
        '28 day',
        category: 'Popular',
        price: '399',
      );
      expect(combo399.planType, equals(PlanType.combo));
      expect(combo399.data, equals('2 GB/day'));
      expect(combo399.validityDisplay, equals('28 Days'));
      expect(combo399.calls, equals('Unlimited Calls'));
      expect(combo399.sms, equals('100 SMS/day'));

      // 3. 2GB/day plan
      final dailyPlan = PlanDescriptionParser.parse(
        'Data : 2GB/day',
        '30 day',
        category: 'Data',
        price: '299',
      );
      expect(dailyPlan.data, equals('2 GB/day'));

      // 4. Unlimited plan with no quota
      final unlPlan = PlanDescriptionParser.parse(
        'Data : Unlimited',
        '30 day',
        category: 'Data',
        price: '499',
      );
      expect(unlPlan.data, equals('Unlimited'));

      // 5. Unlimited 5G + 2GB/day
      final g5Plan = PlanDescriptionParser.parse(
        'Unlimited 5G + 2GB/day',
        '28 day',
        category: 'Popular',
        price: '349',
      );
      expect(g5Plan.data, equals('2 GB/day'));
      expect(g5Plan.benefits.contains('Unlimited 5G'), isTrue);
    });
  });

  group('Top-Up Plan UI Widget Tests (Sections 1, 2, 7, 8, 10, 11)', () {
    final topUpPlan10 = MobilePlan(
      id: 'bsnl_topup_10',
      rs: '10',
      validity: '0 Day(s)',
      desc: 'Topup Talk Value = 7.475',
      category: 'Top Up',
    );

    final topUpPlan20 = MobilePlan(
      id: 'bsnl_topup_20',
      rs: '20',
      validity: '0 Day(s)',
      desc: 'Topup Talk Value = 14.95',
      category: 'Top Up',
    );

    final topUpPlan50 = MobilePlan(
      id: 'bsnl_topup_50',
      rs: '50',
      validity: '0 Day(s)',
      desc: 'Topup Talk Value = 39.37',
      category: 'Top Up',
    );

    final topUpPlan100 = MobilePlan(
      id: 'bsnl_topup_100',
      rs: '100',
      validity: '0 Day(s)',
      desc: 'Topup Talk Value = 81.75',
      category: 'Top Up',
    );

    final topUpPlan220 = MobilePlan(
      id: 'bsnl_topup_220',
      rs: '220',
      validity: '0 Day(s)',
      desc: 'Topup Talk Value = 220',
      category: 'Top Up',
    );

    final popularPlan147 = MobilePlan(
      id: 'bsnl_pop_147',
      rs: '147',
      validity: '24 days',
      desc: 'Unlimited voice calls Local/STD/Roaming+ Unlimited Data with speed reduced to 40 Kbps after 5 GB Data.',
      category: 'Popular',
    );

    final mockCategories = [
      PlanCategory(
        name: 'Top Up',
        plans: [topUpPlan10, topUpPlan20, topUpPlan50, topUpPlan100, topUpPlan220],
      ),
      PlanCategory(
        name: 'Popular',
        plans: [popularPlan147],
      ),
    ];

    Widget createTestApp() {
      return ProviderScope(
        overrides: [
          mobilePlanRepositoryProvider.overrideWithValue(_FakeMobilePlanRepository()),
          walletBalanceProvider.overrideWith(() => _MockWalletBalanceNotifier()),
          operatorsProvider('mobile').overrideWith((ref) async => [
            const Operator(
              id: '1',
              name: 'BSNL',
              logoUrl: '',
              type: OperatorType.prepaid,
              shortCode: 'BSNL',
              plansApiCode: '1',
            ),
          ]),
          circlesProvider.overrideWith((ref) async => [
            const Circle(
              id: '49',
              state: 'Maharashtra',
              code: '49',
            ),
          ]),
          plansProvider(const (operatorId: 'BSNL', circle: '49', serviceType: 'prepaid')).overrideWith(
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

    testWidgets('TEST UI: Top Up cards render TALKTIME without DATA or VALIDITY 0 Day(s)', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      // Tap 'Top Up' tab
      await tester.tap(find.text('Top Up').first);
      await tester.pumpAndSettle();

      // Verify ₹10 card
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('₹10')), findsOneWidget);
      expect(find.text('TALKTIME'), findsWidgets);
      expect(find.text('₹7.48'), findsOneWidget);

      // Verify ₹20 card
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('₹20')), findsOneWidget);
      expect(find.text('₹14.95'), findsOneWidget);

      // Verify ₹50 card
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('₹50')), findsOneWidget);
      expect(find.text('₹39.37'), findsOneWidget);

      // Verify ₹100 card
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('₹100')), findsOneWidget);
      expect(find.text('₹81.75'), findsOneWidget);

      // Verify ₹220 card
      expect(find.descendant(of: find.byType(MobilePlanCard), matching: find.text('₹220')), findsOneWidget);
      expect(find.text('₹220.00'), findsOneWidget);

      // Absolute negative checks: NO "DATA" or "0 Day(s)" or "0 Days" or "—" on Top Up cards
      expect(find.text('0 Day(s)'), findsNothing);
      expect(find.text('0 Days'), findsNothing);
      expect(find.text('DATA'), findsNothing);
    });

    testWidgets('TEST UI: View Details on Top-Up plan displays Talktime Value and description without Data/Validity', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Top Up').first);
      await tester.pumpAndSettle();

      // Find 'View Details' for ₹100 card
      final card100 = find.ancestor(of: find.text('₹100'), matching: find.byType(MobilePlanCard));
      final viewDetailsButton = find.descendant(of: card100, matching: find.text('View Details'));
      await tester.tap(viewDetailsButton);
      await tester.pumpAndSettle();

      // In bottom sheet:
      expect(find.text('₹81.75'), findsWidgets); // Talktime Value
      expect(find.text('Talktime Value'), findsOneWidget);
      expect(find.text('Original Plan Description'), findsOneWidget);
      expect(find.text('Topup Talk Value = 81.75'), findsOneWidget);
      expect(find.text('BSNL • Maharashtra'), findsWidgets);
      expect(find.text('Recharge Now'), findsOneWidget);

      // Negative check in sheet
      expect(find.text('0 Day(s)'), findsNothing);
      expect(find.text('Data'), findsNothing);
      expect(find.text('Validity'), findsNothing);
    });

    testWidgets('TEST UI: Search 10, talktime, 7.475, and 7.48 finds topup plans cleanly', (tester) async {
      await prepareTester(tester);
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('plans_search_field'));

      // Search '7.475'
      await tester.enterText(searchField, '7.475');
      await tester.pumpAndSettle();
      expect(find.text('₹10'), findsOneWidget);
      expect(find.text('₹7.48'), findsOneWidget);

      // Search '10'
      await tester.enterText(searchField, '10');
      await tester.pumpAndSettle();
      expect(find.text('₹10'), findsOneWidget);

      // Search '7.48'
      await tester.enterText(searchField, '7.48');
      await tester.pumpAndSettle();
      expect(find.text('₹10'), findsOneWidget);
      expect(find.text('₹7.48'), findsOneWidget);
    });
  });
}

class _FakeMobilePlanRepository implements MobilePlanRepository {
  @override
  Future<Result<OperatorCircleResponse, AppException>> detectOperator(String mobile) async {
    return Success(OperatorCircleResponse(
      operatorName: 'BSNL',
      operatorCode: '1',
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
        id: '1',
        name: 'BSNL',
        logoUrl: '',
        type: OperatorType.prepaid,
        shortCode: 'BSNL',
        plansApiCode: '1',
      ),
      autoCircle: Circle(
        id: '49',
        state: 'Maharashtra',
        code: '49',
      ),
      manualOperator: Operator(
        id: '1',
        name: 'BSNL',
        logoUrl: '',
        type: OperatorType.prepaid,
        shortCode: 'BSNL',
        plansApiCode: '1',
      ),
      manualCircle: Circle(
        id: '49',
        state: 'Maharashtra',
        code: '49',
      ),
    );
  }
}
