import 'package:flutter_test/flutter_test.dart';
import 'package:a1_recharge/core/utils/plan_description_parser.dart';
import 'package:a1_recharge/core/utils/plan_category_normalizer.dart';
import 'package:a1_recharge/models/mobile_plan.dart';

void main() {
  group('PlanDescriptionParser Tests', () {
    test('Parses Calls, Data, SMS, and Unlimited 5G correctly', () {
      const desc = "Calls : Unlimited | Data : Unlimited 4G + 5G | SMS : 100/day | COMBO : 28 days | Added benefit : Unlimited 4G + 5G data.";
      const validity = "28 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.data, equals('Unlimited 4G + 5G'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.validityDisplay, equals('28 Days'));
      expect(parsed.hasUnlimited5G, isTrue);
      expect(parsed.benefits, contains('Unlimited 5G'));
    });

    test('Parses Local, STD & Roaming calls and standard data', () {
      const desc = "Calls : Unlimited local, STD & Roaming | Data : 2GB | SMS : 100 SMS/day";
      const validity = "28 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.callsDetail, equals('Local • STD • Roaming'));
      expect(parsed.data, equals('2 GB'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.validityDisplay, equals('28 Days'));
    });

    test('Parses Data-only plan "Data: 50GB"', () {
      const desc = "Data: 50GB";
      const validity = "30 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('50 GB'));
      expect(parsed.validityDisplay, equals('30 Days'));
      expect(parsed.calls, isNull);
    });

    test('Parses TopUp plan "TOPUP : Rs 5"', () {
      const desc = "TOPUP : Rs 5";
      const validity = "0";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.topUp, isNotNull);
      expect(parsed.validityDisplay, equals(''));
      expect(parsed.isTopUp, isTrue);
    });

    test('Parses OTT Benefits: Netflix, Zee5, Unlimited 5G with daily data allowance', () {
      const desc = "Calls : Unlimited local STD & Roaming | Data : Unlimited 5G + 2.5GB/day | SMS : 100/Day | TOPUP : Rs 5 | Details : Netflix Basic, Zee5 Premium";
      const validity = "84 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.data, equals('2.5 GB/day'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.validityDisplay, equals('84 Days'));
      expect(parsed.hasUnlimited5G, isTrue);
      expect(parsed.benefits, containsAll(['Netflix', 'ZEE5', 'Unlimited 5G']));
    });

    test('Parses speed restriction summary note and assigns throttled quota to Data', () {
      const desc = "Unlimited data with speed restricted to 40 Kbps after 2GB/day | Calls : Unlimited";
      const validity = "7 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('2 GB/day'));
      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.validityDisplay, equals('7 Days'));
      expect(parsed.summary, contains('Speed reduced to 40 Kbps after 2 GB/day'));
    });

    test('Normalizes various validity strings', () {
      expect(PlanDescriptionParser.normalizeValidity('28 day'), equals('28 Days'));
      expect(PlanDescriptionParser.normalizeValidity('1 Month'), equals('1 Month'));
      expect(PlanDescriptionParser.normalizeValidity('84 day'), equals('84 Days'));
      expect(PlanDescriptionParser.normalizeValidity('365 day'), equals('365 Days'));
      expect(PlanDescriptionParser.normalizeValidity('1 Day'), equals('1 Day'));
      expect(PlanDescriptionParser.normalizeValidity('0'), equals('Top Up'));
    });
  });

  group('Mandatory Parser Tests (TEST 1 to TEST 8)', () {
    test('TEST 1: Throttled data quota "after 5 GB Data" yields "5 GB", NOT "Unlimited"', () {
      const desc = "Unlimited Data with speed reduced to 40 Kbps after 5 GB Data";
      final parsed = PlanDescriptionParser.parse(desc, "24 day");

      expect(parsed.data, equals('5 GB'));
      expect(parsed.data, isNot(equals('Unlimited')));
      expect(parsed.quotaBeforeThrottle, equals('5 GB'));
      expect(parsed.hasSpeedRestriction, isTrue);
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 5 GB'));
    });

    test('TEST 2: Throttled daily data quota "after 2GB/day" yields "2 GB/day"', () {
      const desc = "Unlimited Data with speed reduced to 40 Kbps after 2GB/day";
      final parsed = PlanDescriptionParser.parse(desc, "28 day");

      expect(parsed.data, equals('2 GB/day'));
      expect(parsed.quotaBeforeThrottle, equals('2 GB/day'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 2 GB/day'));
    });

    test('TEST 3: Explicit daily data field "Data : 2GB/day" yields "2 GB/day"', () {
      const desc = "Data : 2GB/day";
      final parsed = PlanDescriptionParser.parse(desc, "28 day");

      expect(parsed.data, equals('2 GB/day'));
    });

    test('TEST 4: Explicit fixed data field "Data : 50GB" yields "50 GB"', () {
      const desc = "Data : 50GB";
      final parsed = PlanDescriptionParser.parse(desc, "30 day");

      expect(parsed.data, equals('50 GB'));
    });

    test('TEST 5: Explicit truly unlimited "Data : Unlimited" with no quota yields "Unlimited"', () {
      const desc = "Data : Unlimited";
      final parsed = PlanDescriptionParser.parse(desc, "28 day");

      expect(parsed.data, equals('Unlimited'));
    });

    test('TEST 6: "Unlimited 5G + 2GB/day" yields data "2 GB/day" and benefit "Unlimited 5G"', () {
      const desc = "Unlimited 5G + 2GB/day";
      final parsed = PlanDescriptionParser.parse(desc, "28 day");

      expect(parsed.data, equals('2 GB/day'));
      expect(parsed.hasUnlimited5G, isTrue);
      expect(parsed.benefits, contains('Unlimited 5G'));
    });

    test('TEST 7: Full combo with throttle extracts Calls, Data, SMS, and Speed', () {
      const desc = "Unlimited voice calls + Unlimited Data with speed reduced to 40 Kbps after 5 GB Data + 100 SMS/day";
      final parsed = PlanDescriptionParser.parse(desc, "24 day");

      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.data, equals('5 GB'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.speedRestriction, equals('40 Kbps'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 5 GB'));
    });

    test('TEST 8: Full combo with Local/STD/Roaming calls and throttle quota extracts correctly', () {
      const desc = "Unlimited voice calls Local/STD/Roaming + Unlimited Data with speed reduced to 40 Kbps after 5 GB Data";
      final parsed = PlanDescriptionParser.parse(desc, "24 day");

      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.callsDetail, equals('Local • STD • Roaming'));
      expect(parsed.data, equals('5 GB'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 5 GB'));
    });
  });

  group('Live BSNL PlanAPI Response Tests', () {
    test('BSNL ₹147: Throttled plan displays 5 GB (NOT Unlimited), 24 Days, and speed note', () {
      const desc = "Unlimited voice calls Local/STD/Roaming+ Unlimited Data with speed reduced to 40 Kbps after 5 GB Data.";
      const validity = "24 day";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('5 GB'));
      expect(parsed.data, isNot(equals('Unlimited')));
      expect(parsed.validityDisplay, equals('24 Days'));
      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.callsDetail, equals('Local • STD • Roaming'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 5 GB'));
    });

    test('BSNL ₹2399: 365 Days annual plan with 2GB/day after throttle', () {
      const desc = "Unlimited voice calls + Unlimited data (speed restricted to 40 kbps after 2GB/day) + 100 SMS/day.";
      const validity = "365 Calendar Days";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('2 GB/day'));
      expect(parsed.validityDisplay, equals('365 Calendar Days'));
      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 2 GB/day'));
    });

    test('BSNL ₹1499: 300 Days plan with 32GB total data allowance', () {
      const desc = "Unlimited Voice calls + 100 SMS/day + Unlimited data with speed reduced to 40 kbps after 32GB data";
      const validity = "300 Calendar Days";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('32 GB'));
      expect(parsed.validityDisplay, equals('300 Calendar Days'));
      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.sms, equals('100 SMS/day'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 32 GB'));
    });

    test('BSNL ₹197: 42 Days plan with 300 min voice and 4 GB data', () {
      const desc = "300 min Voice calls + Unlimited Data(speed restricted to 40 Kbps after 4 GB)+ 100 SMS.";
      const validity = "42 days";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('4 GB'));
      expect(parsed.calls, equals('300 Min'));
      expect(parsed.sms, equals('100 SMS'));
      expect(parsed.validityDisplay, equals('42 Days'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 4 GB'));
    });

    test('BSNL ₹107: 22 Days plan with 200 min voice and 3 GB free data', () {
      const desc = "Unlimited data with speed reduced to 40 kbps after 3GB free data + 200 Min free voice anynet Local/STD/Roaming incl. MTNL network.";
      const validity = "22 days";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('3 GB'));
      expect(parsed.calls, equals('200 Min'));
      expect(parsed.callsDetail, equals('Local • STD • Roaming'));
      expect(parsed.validityDisplay, equals('22 Days'));
      expect(parsed.summary, equals('Speed reduced to 40 Kbps after 3 GB'));
    });

    test('BSNL ₹1859: 365 Days plan with Data 2GB/Day', () {
      const desc = "U/L voice Local/STD calls any net + Data 2GB/Day then charged from main blance with 3ps/10Kb + 100 SMS/Day National Roaming With MTNL.";
      const validity = "365 Calendar Days";

      final parsed = PlanDescriptionParser.parse(desc, validity);

      expect(parsed.data, equals('2 GB/day'));
      expect(parsed.calls, equals('Unlimited Calls'));
      expect(parsed.callsDetail, equals('Local • STD • Roaming'));
      expect(parsed.sms, equals('100 SMS/day'));
    });
  });

  group('PlanCategoryNormalizer Tests', () {
    test('Normalizes API categories to clean user-friendly labels', () {
      expect(PlanCategoryNormalizer.normalize('Truly Unlimited'), equals('Truly Unlimited'));
      expect(PlanCategoryNormalizer.normalize('Top Data Packs'), equals('Data'));
      expect(PlanCategoryNormalizer.normalize('TOPUP (top up voucher)'), equals('Top Up'));
      expect(PlanCategoryNormalizer.normalize('Unlimited 5G Plans'), equals('5G'));
      expect(PlanCategoryNormalizer.normalize('Recommended Packs'), equals('Recommended'));
      expect(PlanCategoryNormalizer.normalize('Romaing'), equals('Roaming'));
      expect(PlanCategoryNormalizer.normalize('Content Packs'), equals('Content Packs'));
    });
  });

  group('MobilePlan Model & Active Filter Tests', () {
    test('Parses planstatus correctly and filters inactive plans', () {
      final activeJson = {
        'id': '101',
        'rs': 399,
        'validity': '28 day',
        'desc': 'Calls : Unlimited | Data : Unlimited 4G + 5G | SMS : 100/day',
        'planstatus': 'Active'
      };

      final inactiveJson = {
        'id': '102',
        'rs': 199,
        'validity': '28 day',
        'desc': 'Calls : Unlimited | Data : 2GB | SMS : 100 SMS/day',
        'planstatus': 'Inactive'
      };

      final activePlan = MobilePlan.fromJson(activeJson);
      final inactivePlan = MobilePlan.fromJson(inactiveJson);

      expect(activePlan.isActive, isTrue);
      expect(inactivePlan.isActive, isFalse);
      expect(activePlan.rs, equals('399'));
      expect(activePlan.parsedDetails.calls, equals('Unlimited Calls'));
    });
  });
}
