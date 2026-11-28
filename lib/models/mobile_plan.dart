import '../core/utils/plan_description_parser.dart';

class PlanPricing {
  final String amount;
  final String validity;

  PlanPricing({required this.amount, required this.validity});

  factory PlanPricing.fromJson(Map<String, dynamic> json) {
    String amt = json['Amount']?.toString() ?? json['Price']?.toString() ?? '0';
    amt = amt.replaceAll(RegExp(r'[^0-9.]'), '').trim();
    return PlanPricing(
      amount: amt,
      validity: json['Month']?.toString() ?? json['Validity']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'Amount': amount,
      'Validity': validity,
    };
  }
}

class MobilePlan {
  final String id;
  final String? rs; // Amount / Price
  final String? desc; // Benefit / Description
  final String? validity; // Validity
  final String? planstatus; // Active / Inactive
  final String? lastUpdate; // Last update timestamp
  final String? channels; // DTH specific: Channels info
  final String? paidChannels; // DTH specific: Paid Channels info
  final String? hdChannels; // DTH specific: HD Channels info
  final String? language; // DTH specific: Language
  final List<PlanPricing>? pricingOptions; // DTH specific: multiple prices
  final String? category;

  ParsedPlanDetails? _parsedDetails;

  MobilePlan({
    required this.id,
    this.rs,
    this.desc,
    this.validity,
    this.planstatus,
    this.lastUpdate,
    this.channels,
    this.paidChannels,
    this.hdChannels,
    this.language,
    this.pricingOptions,
    this.category,
  });

  bool get isActive {
    if (planstatus == null || planstatus!.trim().isEmpty) return true;
    return planstatus!.trim().toLowerCase() == 'active';
  }

  ParsedPlanDetails get parsedDetails {
    _parsedDetails ??= PlanDescriptionParser.parse(desc, validity, category: category, price: rs);
    return _parsedDetails!;
  }

  MobilePlan copyWithCategory(String cat) {
    return MobilePlan(
      id: id,
      rs: rs,
      desc: desc,
      validity: validity,
      planstatus: planstatus,
      lastUpdate: lastUpdate,
      channels: channels,
      paidChannels: paidChannels,
      hdChannels: hdChannels,
      language: language,
      pricingOptions: pricingOptions,
      category: cat,
    );
  }

  factory MobilePlan.fromJson(Map<String, dynamic> json, {String? category}) {
    return MobilePlan(
      id: json['id']?.toString() ?? json['ID']?.toString() ?? '',
      rs: json['rs']?.toString() ?? json['RS']?.toString() ?? json['amount']?.toString(),
      desc: json['desc']?.toString() ?? json['DESC']?.toString() ?? json['benefit']?.toString(),
      validity: json['validity']?.toString() ?? json['VALIDITY']?.toString(),
      planstatus: json['planstatus']?.toString() ?? json['PLANSTATUS']?.toString() ?? json['status']?.toString() ?? 'Active',
      lastUpdate: json['last_update']?.toString() ?? json['LAST_UPDATE']?.toString(),
      channels: json['channels']?.toString() ?? json['Channels']?.toString(),
      paidChannels: json['paidChannels']?.toString() ?? json['PaidChannels']?.toString(),
      hdChannels: json['hdChannels']?.toString() ?? json['HdChannels']?.toString(),
      language: json['language']?.toString() ?? json['Language']?.toString(),
      category: category ?? json['category']?.toString() ?? json['CATEGORY']?.toString(),
      pricingOptions: json['PricingList'] != null 
          ? (json['PricingList'] as List).map((p) => PlanPricing.fromJson(Map<String, dynamic>.from(p as Map))).toList()
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'rs': rs,
      'desc': desc,
      'validity': validity,
      'planstatus': planstatus,
      'last_update': lastUpdate,
      'channels': channels,
      'paidChannels': paidChannels,
      'hdChannels': hdChannels,
      'language': language,
      'category': category,
      'PricingList': pricingOptions?.map((p) => p.toJson()).toList(),
    };
  }
}
