import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:a1_recharge/models/mobile_plan.dart';
import 'package:a1_recharge/features/recharge/presentation/mobile_recharge_screen.dart';

void main() {
  Widget buildTestCard({
    required MobilePlan plan,
    required double width,
    bool isSelected = false,
    VoidCallback? onTap,
    VoidCallback? onDetailsTap,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: MobilePlanCard(
                plan: plan,
                isSelected: isSelected,
                onTap: onTap ?? () {},
                onDetailsTap: onDetailsTap ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('PremiumPlanCard Hierarchy & Zero-Overflow Tests', () {
    final standardPlan = MobilePlan(
      id: '1',
      rs: '399',
      validity: '28 day',
      desc: 'Calls : Unlimited | Data : 2GB/day | SMS : 100/day | Details : Unlimited 5G, JioHotstar',
    );

    final throttledPlan = MobilePlan(
      id: '2',
      rs: '58',
      validity: '7 day',
      desc: 'Unlimited data with speed restricted to 40 Kbps after 8GB',
    );

    final trulyUnlimitedPlan = MobilePlan(
      id: '2b',
      rs: '299',
      validity: '28 day',
      desc: 'Calls : Unlimited | Data : Unlimited | SMS : 100/day',
    );

    final dataOnlyPlan = MobilePlan(
      id: '3',
      rs: '161',
      validity: '30 day',
      desc: 'Data : 12GB',
    );

    final topUpPlan = MobilePlan(
      id: '4',
      rs: '50',
      validity: '0',
      desc: 'TOPUP : Rs 50 Talktime',
    );

    testWidgets('Renders ₹399 plan with DATA (2 GB/day) and VALIDITY (28 Days) hierarchy', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: standardPlan, width: 375));

      // 1. Price
      expect(find.text('₹399'), findsOneWidget);

      // 2. Primary columns
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('2 GB/day'), findsOneWidget);
      expect(find.text('VALIDITY'), findsOneWidget);
      expect(find.text('28 Days'), findsOneWidget);

      // 3. Secondary info
      expect(find.text('Unlimited Calls  •  100 SMS/day'), findsOneWidget);

      // 4. Benefit chips
      expect(find.text('Unlimited 5G'), findsOneWidget);
      expect(find.text('JioHotstar'), findsOneWidget);

      // 5. Actions
      expect(find.text('View Details'), findsOneWidget);
      expect(find.text('Recharge'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders cleanly on small 320px screen with zero overflow', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: standardPlan, width: 320));
      await tester.pumpAndSettle();

      expect(find.text('₹399'), findsOneWidget);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('VALIDITY'), findsOneWidget);
      expect(find.text('Recharge'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders cleanly across 360px, 390px, and 412px screens', (tester) async {
      for (final width in [360.0, 390.0, 412.0]) {
        await tester.pumpWidget(buildTestCard(plan: standardPlan, width: width));
        await tester.pumpAndSettle();

        expect(find.text('₹399'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Adapts to Throttled Plan (₹58, DATA: 8 GB [NOT Unlimited], VALIDITY: 7 Days, Summary)', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: throttledPlan, width: 375));

      expect(find.text('₹58'), findsOneWidget);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('8 GB'), findsOneWidget);
      expect(find.text('Unlimited'), findsNothing);
      expect(find.text('VALIDITY'), findsOneWidget);
      expect(find.text('7 Days'), findsOneWidget);
      expect(find.textContaining('Speed reduced to 40 Kbps after 8 GB'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Adapts to Truly Unlimited Plan (₹299, DATA: Unlimited, VALIDITY: 28 Days)', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: trulyUnlimitedPlan, width: 375));

      expect(find.text('₹299'), findsOneWidget);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('Unlimited'), findsOneWidget);
      expect(find.text('VALIDITY'), findsOneWidget);
      expect(find.text('28 Days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Adapts to Data-only Plan (₹161, DATA: 12 GB, VALIDITY: 30 Days)', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: dataOnlyPlan, width: 375));

      expect(find.text('₹161'), findsOneWidget);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('12 GB'), findsOneWidget);
      expect(find.text('VALIDITY'), findsOneWidget);
      expect(find.text('30 Days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Adapts to Top Up Plan (₹50, TALKTIME: ₹50.00, no DATA or VALIDITY)', (tester) async {
      await tester.pumpWidget(buildTestCard(plan: topUpPlan, width: 375));

      expect(find.text('₹50'), findsOneWidget);
      expect(find.text('TALKTIME'), findsOneWidget);
      expect(find.text('₹50.00'), findsOneWidget);
      expect(find.text('DATA'), findsNothing);
      expect(find.text('VALIDITY'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
