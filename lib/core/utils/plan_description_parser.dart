enum PlanType {
  combo,
  data,
  voice,
  topUp,
  international,
  other,
}

class ParsedPlanDetails {
  final PlanType planType;
  final String? calls;
  final String? callsDetail;
  final String? data;
  final String? sms;
  final String? topUp;
  final double? talktimeNumeric;
  final String? talktimeRaw;
  final String? talktimeDisplay;
  final String? summary;
  final String validityDisplay;
  final List<String> benefits;
  final bool hasUnlimited5G;
  final String? speedRestriction;
  final String? quotaBeforeThrottle;
  final bool hasSpeedRestriction;

  const ParsedPlanDetails({
    this.planType = PlanType.other,
    this.calls,
    this.callsDetail,
    this.data,
    this.sms,
    this.topUp,
    this.talktimeNumeric,
    this.talktimeRaw,
    this.talktimeDisplay,
    this.summary,
    required this.validityDisplay,
    this.benefits = const [],
    this.hasUnlimited5G = false,
    this.speedRestriction,
    this.quotaBeforeThrottle,
    this.hasSpeedRestriction = false,
  });

  bool get isTopUp => planType == PlanType.topUp || topUp != null;
}

class PlanDescriptionParser {
  static ParsedPlanDetails parse(
    String? rawDesc,
    String? rawValidity, {
    String? category,
    String? price,
  }) {
    final desc = rawDesc?.trim() ?? '';
    final defaultValidityDisplay = normalizeValidity(rawValidity);

    if (desc.isEmpty) {
      final isZero = rawValidity == null || rawValidity.trim() == '0' || rawValidity.trim().isEmpty;
      final isTopUpCat = category?.toLowerCase().contains('topup') == true || category?.toLowerCase().contains('top up') == true;
      return ParsedPlanDetails(
        planType: isTopUpCat ? PlanType.topUp : PlanType.other,
        validityDisplay: (isTopUpCat && isZero) ? '' : defaultValidityDisplay,
      );
    }

    String? explicitCallsValue;
    String? explicitDataValue;
    String? explicitSmsValue;
    String? explicitTopUpValue;
    bool hasUnlimited5G = false;
    final Set<String> benefits = {};

    final lowerDesc = desc.toLowerCase();

    // 1. Detect Unlimited 5G
    if (lowerDesc.contains('5g') && 
        (lowerDesc.contains('unlimited 5g') || 
         lowerDesc.contains('unlimited 4g + 5g') || 
         lowerDesc.contains('5g data') ||
         lowerDesc.contains('true 5g'))) {
      hasUnlimited5G = true;
      benefits.add('Unlimited 5G');
    }

    // 2. Detect OTT and special benefits
    if (lowerDesc.contains('netflix')) benefits.add('Netflix');
    if (lowerDesc.contains('prime')) benefits.add('Amazon Prime');
    if (lowerDesc.contains('hotstar') || lowerDesc.contains('jiohotstar')) benefits.add('JioHotstar');
    if (lowerDesc.contains('zee5')) benefits.add('ZEE5');
    if (lowerDesc.contains('xstream')) benefits.add('Airtel Xstream');
    if (lowerDesc.contains('google one')) benefits.add('Google One');
    if (lowerDesc.contains('apple music')) benefits.add('Apple Music');
    if (lowerDesc.contains('sonyliv')) benefits.add('SonyLIV');
    if (lowerDesc.contains('jiocinema') || lowerDesc.contains('jio cinema')) benefits.add('JioCinema');

    // 3. Extract key-value segments if delimited by '|', '\n', ';'
    final segments = desc.split(RegExp(r'[|\n;]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

    for (final seg in segments) {
      final colonIndex = seg.indexOf(':');
      if (colonIndex != -1) {
        final key = seg.substring(0, colonIndex).trim().toLowerCase();
        final value = seg.substring(colonIndex + 1).trim();

        if (key == 'calls' || key == 'call' || key == 'voice') {
          explicitCallsValue = value;
        } else if (key == 'data') {
          explicitDataValue = value;
        } else if (key == 'sms') {
          explicitSmsValue = value;
        } else if (key == 'topup' || key == 'top up' || key == 'talktime') {
          explicitTopUpValue = value;
        } else if (key == 'added benefit' || key == 'benefits' || key == 'benefit' || key == 'details') {
          if (value.toLowerCase().contains('unlimited 5g') || value.toLowerCase().contains('unlimited 4g + 5g')) {
            hasUnlimited5G = true;
            benefits.add('Unlimited 5G');
          }
        }
      }
    }

    // 4. SPEED RESTRICTION & THROTTLING DETECTION (Fair-Usage Limit)
    String? speedRestriction;
    String? quotaBeforeThrottle;
    bool hasSpeedRestriction = false;

    // Pattern: "after 5 GB Data", "after 5GB", "after 2GB/day", "after 1.5 GB/day", "after 32GB data", "after 3GB free data"
    final throttleMatch = RegExp(
      r'(?:after|beyond)\s*(\d+(?:\.\d+)?)\s*(gb|mb)(?:\s*(?:free\s*)?data)?(\s*(?:\/|per\s*)day)?',
      caseSensitive: false,
    ).firstMatch(desc);

    if (throttleMatch != null) {
      final amount = throttleMatch.group(1)!;
      final unit = throttleMatch.group(2)!.toUpperCase();
      final isDaily = throttleMatch.group(3) != null && throttleMatch.group(3)!.trim().isNotEmpty;
      quotaBeforeThrottle = isDaily ? '$amount $unit/day' : '$amount $unit';
    }

    // Pattern: "speed reduced to 40 Kbps", "speed restricted to 40 kbps", "reduced to 64 Kbps"
    final speedMatch = RegExp(
      r'(?:speed\s+)?(?:reduced|restricted)\s+to\s+(\d+\s*(?:kbps|mbps))',
      caseSensitive: false,
    ).firstMatch(desc);

    if (speedMatch != null) {
      hasSpeedRestriction = true;
      speedRestriction = speedMatch.group(1)!.trim();
      speedRestriction = speedRestriction
          .replaceAll(RegExp(r'kbps', caseSensitive: false), 'Kbps')
          .replaceAll(RegExp(r'mbps', caseSensitive: false), 'Mbps');
    }

    // 5. SUMMARY / SECONDARY NOTE
    String? summary;
    if (speedRestriction != null && quotaBeforeThrottle != null) {
      summary = 'Speed reduced to $speedRestriction after $quotaBeforeThrottle';
    } else if (speedRestriction != null) {
      summary = 'Speed reduced to $speedRestriction';
    } else {
      final rawSpeedMatch = RegExp(
        r'((?:speed\s+)?(?:reduced|restricted)\s+to\s+\d+\s*(?:kbps|mbps)[^)+|\n;]*)',
        caseSensitive: false,
      ).firstMatch(desc);
      if (rawSpeedMatch != null) {
        var s = rawSpeedMatch.group(1)!.trim();
        s = s.replaceAll(RegExp(r'\s+data\.?$', caseSensitive: false), '').trim();
        if (s.isNotEmpty) {
          summary = s[0].toUpperCase() + s.substring(1);
        }
      } else {
        final thereafterMatch = RegExp(r'(\[(?:thereafter|after)[^\]]+\])', caseSensitive: false).firstMatch(desc);
        if (thereafterMatch != null) {
          final s = thereafterMatch.group(1)!.replaceAll('[', '').replaceAll(']', '').trim();
          if (s.isNotEmpty) {
            summary = s[0].toUpperCase() + s.substring(1);
          }
        }
      }
    }

    // 6. DATA PARSING (Priority-Based)
    String? data;

    // PRIORITY 1: Explicit high-speed allowance before speed reduction
    if (quotaBeforeThrottle != null) {
      data = quotaBeforeThrottle;
    }
    // PRIORITY 2: Explicit daily quota anywhere in description or explicit Data field (e.g. 2GB/day, 2.5 GB/day)
    else {
      final dailyMatch = RegExp(
        r'(\d+(?:\.\d+)?)\s*(gb|mb)\s*(?:\/|per\s*)day',
        caseSensitive: false,
      ).firstMatch(explicitDataValue ?? desc);

      if (dailyMatch != null) {
        final amount = dailyMatch.group(1)!;
        final unit = dailyMatch.group(2)!.toUpperCase();
        data = '$amount $unit/day';
      }
      // PRIORITY 2 (cont.): Explicit fixed data quota (e.g. Data : 50GB, Data : 2GB, 12GB)
      else if (explicitDataValue != null && explicitDataValue.isNotEmpty) {
        final fixedMatch = RegExp(r'(\d+(?:\.\d+)?)\s*(gb|mb)', caseSensitive: false).firstMatch(explicitDataValue);
        if (fixedMatch != null) {
          final amount = fixedMatch.group(1)!;
          final unit = fixedMatch.group(2)!.toUpperCase();
          data = '$amount $unit';
        } else if (explicitDataValue.toLowerCase().contains('unlimited 4g + 5g')) {
          data = 'Unlimited 4G + 5G';
        } else if (explicitDataValue.toLowerCase().contains('unlimited 5g')) {
          data = 'Unlimited 5G';
        } else if (explicitDataValue.toLowerCase().contains('unlimited')) {
          data = 'Unlimited';
        } else {
          data = explicitDataValue;
        }
      } else {
        // Check for fixed quota in desc: e.g. "50GB", "2GB data", "Free data 200MB", "24GB"
        final fixedMatch = RegExp(
          r'(?:^|[\s+|,;:(\[])(?:free\s+data\s+)?(\d+(?:\.\d+)?)\s*(gb|mb)(?:\s+(?:free\s+)?data)?',
          caseSensitive: false,
        ).firstMatch(desc);

        if (fixedMatch != null) {
          final amount = fixedMatch.group(1)!;
          final unit = fixedMatch.group(2)!.toUpperCase();
          data = '$amount $unit';
        }
        // PRIORITY 3: Explicit unlimited data ONLY when no quota is specified
        else if (lowerDesc.contains('unlimited 4g + 5g')) {
          data = 'Unlimited 4G + 5G';
        } else if (lowerDesc.contains('unlimited 5g') && !lowerDesc.contains('+')) {
          data = 'Unlimited 5G';
        } else if (lowerDesc.contains('unlimited data') || 
                   lowerDesc.contains('truly unlimited data') || 
                   lowerDesc.contains('u/l data')) {
          data = 'Unlimited';
        }
      }
    }

    // 7. CALLS PARSING
    String? calls;
    String? callsDetail;

    if (explicitCallsValue != null) {
      final valLower = explicitCallsValue.toLowerCase();
      if (valLower.contains('unlimited')) {
        calls = 'Unlimited Calls';
      } else {
        calls = explicitCallsValue;
      }
    } else {
      if (lowerDesc.contains('unlimited calls') ||
          lowerDesc.contains('unlimited voice') ||
          lowerDesc.contains('truly unlimited voice') ||
          lowerDesc.contains('u/l voice') ||
          lowerDesc.contains('unlimited local') ||
          lowerDesc.contains('truly unlimited calls')) {
        calls = 'Unlimited Calls';
      } else {
        final minMatch = RegExp(r'(\d+)\s*(?:mins?|minutes?)\s*(?:free\s*)?(?:voice|calls?)', caseSensitive: false).firstMatch(desc);
        if (minMatch != null) {
          calls = '${minMatch.group(1)} Min';
        }
      }
    }

    // Detect Calls details: Local • STD • Roaming
    final List<String> detailsParts = [];
    if (lowerDesc.contains('local')) detailsParts.add('Local');
    if (lowerDesc.contains('std')) detailsParts.add('STD');
    if (lowerDesc.contains('roaming')) detailsParts.add('Roaming');
    if (detailsParts.length >= 2) {
      callsDetail = detailsParts.join(' • ');
    }

    // 8. SMS PARSING
    String? sms;
    if (explicitSmsValue != null) {
      sms = _formatSmsValue(explicitSmsValue);
    } else {
      final smsMatch = RegExp(r'(?:free\s*)?(\d+)\s*(?:SMS)?\s*\/\s*day', caseSensitive: false).firstMatch(desc);
      if (smsMatch != null) {
        sms = '${smsMatch.group(1)} SMS/day';
      } else {
        final smsMatch2 = RegExp(r'(?:free\s*)?(\d+)\s*SMS', caseSensitive: false).firstMatch(desc);
        if (smsMatch2 != null) {
          sms = '${smsMatch2.group(1)} SMS';
        }
      }
    }

    // 9. TOPUP & TALKTIME PARSING
    double? talktimeNumeric;
    String? talktimeRaw;
    String? talktimeDisplay;

    // Matches: "Topup Talk Value = 7.475", "Top Up Talk Value: 39.37", "Talk Value = 81.75", "Talktime = 220", "TOPUP : Talktime Rs 16", "Talktime : Rs 100", "Talk Value: Rs 81.75", "Talktime: 7.475", "Rs 50 Talktime"
    final talkMatch = RegExp(
      r'(?:top\s*up\s*)?talk\s*(?:time\s*)?value\s*[:=]\s*(?:rs\.?\s*)?([0-9.]+)|(?:top\s*up|talktime)\s*:\s*(?:talktime\s*)?(?:rs\.?\s*)?([0-9.]+)|talk(?:time|\s*value)\s*[:=]\s*(?:rs\.?\s*)?([0-9.]+)|(?:rs\.?\s*)?([0-9.]+)\s*talk\s*(?:time|value)|talktime\s*(?:is\s*)?(?:rs\.?\s*)?([0-9.]+)',
      caseSensitive: false,
    ).firstMatch(desc);

    if (talkMatch != null) {
      talktimeRaw = talkMatch.group(1) ??
          talkMatch.group(2) ??
          talkMatch.group(3) ??
          talkMatch.group(4) ??
          talkMatch.group(5);
    } else if (explicitTopUpValue != null) {
      final numMatch = RegExp(r'([0-9.]+)').firstMatch(explicitTopUpValue);
      if (numMatch != null) {
        talktimeRaw = numMatch.group(1);
      }
    }

    if (talktimeRaw != null) {
      final parsedDouble = double.tryParse(talktimeRaw);
      if (parsedDouble != null) {
        talktimeNumeric = parsedDouble;
        final rounded = ((parsedDouble + 0.0000001) * 100).round() / 100;
        talktimeDisplay = '₹${rounded.toStringAsFixed(2)}';
      } else {
        talktimeDisplay = talktimeRaw.startsWith('₹') ? talktimeRaw : '₹$talktimeRaw';
      }
    }

    String? topUp = explicitTopUpValue;
    if (topUp == null && talktimeDisplay != null) {
      topUp = talktimeDisplay;
    }

    // 10. PLAN TYPE CLASSIFICATION
    final catLower = category?.toLowerCase().trim() ?? '';
    final isTopUpCategory = catLower.contains('topup') ||
        catLower.contains('top up') ||
        catLower.contains('talktime') ||
        catLower.contains('fulltt');

    final isTopUpDesc = talktimeRaw != null ||
        lowerDesc.contains('topup talk value') ||
        lowerDesc.contains('talk value') ||
        lowerDesc.startsWith('topup') ||
        lowerDesc.startsWith('top up') ||
        (lowerDesc.contains('talktime') && !lowerDesc.contains('unlimited'));

    final isZeroValidity = rawValidity == null ||
        rawValidity.trim().isEmpty ||
        rawValidity.trim() == '0' ||
        rawValidity.trim() == '0 Day(s)' ||
        rawValidity.trim() == '0 Days' ||
        rawValidity.trim() == '0 day';

    PlanType planType;
    if (isTopUpCategory || isTopUpDesc || (isZeroValidity && data == null && calls == null)) {
      planType = PlanType.topUp;
      // If no explicit talk value was extracted but it's a full talktime plan
      if (talktimeDisplay == null && price != null) {
        final priceNum = double.tryParse(price.replaceAll(RegExp(r'[^0-9.]'), ''));
        if (priceNum != null && (lowerDesc.contains('full talk') || lowerDesc.contains('full tt'))) {
          talktimeNumeric = priceNum;
          talktimeDisplay = '₹${priceNum.toStringAsFixed(2)}';
          topUp = talktimeDisplay;
        }
      }
    } else if (catLower.contains('data') || (data != null && calls == null)) {
      planType = PlanType.data;
    } else if (catLower.contains('voice') || (calls != null && data == null)) {
      planType = PlanType.voice;
    } else if (catLower.contains('international') || catLower.contains('isd') || lowerDesc.contains('international')) {
      planType = PlanType.international;
    } else if (data != null && calls != null) {
      planType = PlanType.combo;
    } else {
      planType = PlanType.other;
    }

    // 11. VALIDITY DISPLAY POLICY
    // For TOP_UP plans, zero / empty validity is not applicable and MUST NOT be displayed.
    final String validityDisplay;
    if (planType == PlanType.topUp) {
      validityDisplay = isZeroValidity ? '' : normalizeValidity(rawValidity);
    } else {
      validityDisplay = normalizeValidity(rawValidity);
    }

    return ParsedPlanDetails(
      planType: planType,
      calls: calls,
      callsDetail: callsDetail,
      data: data,
      sms: sms,
      topUp: topUp,
      talktimeNumeric: talktimeNumeric,
      talktimeRaw: talktimeRaw,
      talktimeDisplay: talktimeDisplay,
      summary: summary,
      validityDisplay: validityDisplay,
      benefits: benefits.toList(),
      hasUnlimited5G: hasUnlimited5G,
      speedRestriction: speedRestriction,
      quotaBeforeThrottle: quotaBeforeThrottle,
      hasSpeedRestriction: hasSpeedRestriction,
    );
  }

  static String normalizeValidity(String? rawValidity) {
    if (rawValidity == null) return '';
    final trimmed = rawValidity.trim();
    if (trimmed.isEmpty || trimmed == '0') return 'Top Up';

    final lower = trimmed.toLowerCase();
    
    final match = RegExp(r'^(\d+)\s*(day|days|d|month|months|m|year|years|y)?$', caseSensitive: false).firstMatch(trimmed);
    if (match != null) {
      final num = int.tryParse(match.group(1)!);
      final unit = match.group(2)?.toLowerCase() ?? 'day';

      if (num != null) {
        if (unit.startsWith('m')) {
          return num == 1 ? '1 Month' : '$num Months';
        }
        if (unit.startsWith('y')) {
          return num == 1 ? '1 Year' : '$num Years';
        }
        return num == 1 ? '1 Day' : '$num Days';
      }
    }

    if (lower == '1 month' || lower == '1month') return '1 Month';
    if (lower == '1 day' || lower == '1day') return '1 Day';

    return trimmed.split(' ').map((w) {
      if (w.isEmpty) return w;
      return w[0].toUpperCase() + w.substring(1).toLowerCase();
    }).join(' ');
  }

  static String _formatSmsValue(String val) {
    final clean = val.trim();
    if (clean.toLowerCase().contains('/day') || clean.toLowerCase().contains('per day')) {
      final digits = RegExp(r'(\d+)').firstMatch(clean)?.group(1);
      if (digits != null) return '$digits SMS/day';
    }
    
    final digits = RegExp(r'(\d+)').firstMatch(clean)?.group(1);
    if (digits != null && !clean.toLowerCase().contains('sms')) {
      return '$digits SMS';
    }

    return clean;
  }
}
