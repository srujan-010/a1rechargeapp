import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:a1_recharge/models/mobile_plan.dart';
import 'package:a1_recharge/features/recharge/presentation/mobile_recharge_screen.dart';

void main() {
  Widget buildBottomSheetHost({
    required MobilePlan plan,
    required String operatorName,
    required String circleName,
    required VoidCallback onRecharge,
    Size screenSize = const Size(360, 640),
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: screenSize),
        child: Scaffold(
          body: Builder(
            builder: (context) {
              return Center(
                child: ElevatedButton(
                  key: const Key('open_sheet_btn'),
                  onPressed: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (ctx) => PlanDetailsSheet(
                        plan: plan,
                        operatorName: operatorName,
                        circleName: circleName,
                        onRecharge: onRecharge,
                      ),
                    );
                  },
                  child: const Text('Open Sheet'),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  group('PlanDetailsSheet Zero-Overflow and Responsive Scrolling Tests', () {
    testWidgets('1. Exact long Jio plan from screenshot has ZERO RenderFlex bottom overflow on 360x640 small screen', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final longJioPlan = MobilePlan(
        id: 'jio_200',
        rs: '200',
        validity: '28 day',
        desc: 'Benefits:\n'
            '1) Unlimited 5G data with active base plan validity,\n'
            '2) 30GB 4G/5G data thereafter unlimited at 64Kbps.\n'
            '3) 15 Premium OTTs and Jio apps: YouTube Premium, Amazon PVME, JioHotstar Mobile + Hollywood, & OTTs Via JioTV: SonyLIV, Zee5, LionsGateplay, Discovery+, Sun NXT, FANCODE, Kancha Lakha, Planet Marathi, Chaupal, Hoichoi, Taran Plus, Times Play.\n'
            '4) Premium live TV channels on mobile: JioStar, Sony Entertainment, SUN TV Network, Warner Bros. Discovery, ETV Channels and more.\n'
            '5) Validity - 28 Days\n'
            'T&C Apply',
      );

      bool rechargeTapped = false;

      await tester.pumpWidget(
        buildBottomSheetHost(
          plan: longJioPlan,
          operatorName: 'RELIANCE - JIO',
          circleName: 'Andhra Pradesh',
          onRecharge: () => rechargeTapped = true,
          screenSize: const Size(360, 640),
        ),
      );

      await tester.tap(find.byKey(const Key('open_sheet_btn')));
      await tester.pumpAndSettle();

      // Check for zero Flutter rendering exceptions / overflow assertions
      expect(tester.takeException(), isNull);

      // Verify header content
      expect(find.text('₹200'), findsOneWidget);
      expect(find.text('RELIANCE - JIO • Andhra Pradesh'), findsOneWidget);

      // Verify Recharge button is present and fixed
      final rechargeBtn = find.text('Recharge Now');
      expect(rechargeBtn, findsOneWidget);

      // Verify the content is inside a SingleChildScrollView
      final scrollView = find.byType(SingleChildScrollView);
      expect(scrollView, findsOneWidget);

      // Verify the Recharge Now button is NOT inside the SingleChildScrollView
      expect(
        find.descendant(of: scrollView, matching: rechargeBtn),
        findsNothing,
        reason: 'Recharge Now button must be pinned outside SingleChildScrollView',
      );

      // Tap Recharge Now and verify callback
      await tester.tap(rechargeBtn);
      await tester.pump();
      expect(rechargeTapped, isTrue);

      // Ensure no overflow occurred after tap or during scroll
      expect(tester.takeException(), isNull);
    });

    testWidgets('2. Ultra-long 100-line description scrolls smoothly with ZERO overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final lines = List.generate(100, (i) => 'Clause ${i + 1}: Provider Terms and Conditions specification for network coverage.');
      final ultraLongPlan = MobilePlan(
        id: 'ultra_long',
        rs: '499',
        validity: '84 days',
        desc: 'Calls : Unlimited | Data : 2GB/day | SMS : 100/day\n\n${lines.join('\n')}',
      );

      await tester.pumpWidget(
        buildBottomSheetHost(
          plan: ultraLongPlan,
          operatorName: 'AIRTEL',
          circleName: 'Andhra Pradesh',
          onRecharge: () {},
          screenSize: const Size(360, 640),
        ),
      );

      await tester.tap(find.byKey(const Key('open_sheet_btn')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Drag scroll view up to scroll down through the 100 lines
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pump();

      expect(tester.takeException(), isNull);

      // Recharge button remains visible after scrolling
      expect(find.text('Recharge Now'), findsOneWidget);
    });

    testWidgets('3. Short ₹10 Top-up plan fits naturally without huge empty space', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final shortPlan = MobilePlan(
        id: 'bsnl_10',
        rs: '10',
        validity: '0',
        desc: 'Topup Talk Value = 7.475',
      );

      await tester.pumpWidget(
        buildBottomSheetHost(
          plan: shortPlan,
          operatorName: 'BSNL TOPUP',
          circleName: 'Maharashtra',
          onRecharge: () {},
          screenSize: const Size(375, 812),
        ),
      );

      await tester.tap(find.byKey(const Key('open_sheet_btn')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('₹10'), findsOneWidget);
      expect(find.text('BSNL TOPUP • Maharashtra'), findsOneWidget);
      expect(find.text('Talktime Value'), findsOneWidget);
      expect(find.text('₹7.48'), findsOneWidget);
      expect(find.text('Recharge Now'), findsOneWidget);
    });

    testWidgets('4. 15+ Benefit chips wrap properly with ZERO horizontal overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final benefitsPlan = MobilePlan(
        id: 'benefits_rich',
        rs: '999',
        validity: '84 days',
        desc: 'Details : Unlimited 5G, JioHotstar, ZEE5, SonyLIV, Amazon Prime, YouTube Premium, Netflix, Lionsgate Play, Discovery+, SunNXT, Hoichoi, Chaupal, FanCode, Kanchha Lannka, Planet Marathi',
      );

      await tester.pumpWidget(
        buildBottomSheetHost(
          plan: benefitsPlan,
          operatorName: 'RELIANCE - JIO',
          circleName: 'Delhi NCR',
          onRecharge: () {},
          screenSize: const Size(360, 640),
        ),
      );

      await tester.tap(find.byKey(const Key('open_sheet_btn')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(Wrap), findsWidgets);
      expect(find.text('Unlimited 5G'), findsOneWidget);
      expect(find.text('SonyLIV'), findsOneWidget);
    });

    testWidgets('5. Screen size matrix: 360x800, 375x812, 390x844, 412x915 all have ZERO overflow', (tester) async {
      final testSizes = [
        const Size(360, 800),
        const Size(375, 812),
        const Size(390, 844),
        const Size(412, 915),
      ];

      final samplePlan = MobilePlan(
        id: 'matrix_plan',
        rs: '299',
        validity: '28 day',
        desc: 'Calls : Unlimited | Data : 1.5GB/day | SMS : 100/day | Details : Unlimited 5G, JioHotstar. Additional terms and network conditions apply for roaming users.',
      );

      for (final size in testSizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          buildBottomSheetHost(
            plan: samplePlan,
            operatorName: 'RELIANCE - JIO',
            circleName: 'Andhra Pradesh',
            onRecharge: () {},
            screenSize: size,
          ),
        );

        await tester.tap(find.byKey(const Key('open_sheet_btn')));
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'Failed on screen size ${size.width}x${size.height}',
        );

        // Close sheet before next iteration
        Navigator.pop(tester.element(find.byType(PlanDetailsSheet)));
        await tester.pumpAndSettle();
      }

      tester.view.resetPhysicalSize();
    });
  });
}
