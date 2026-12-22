class MaintenanceConfig {
  const MaintenanceConfig({
    required this.maintenanceMode,
    required this.maintenanceTitle,
    required this.maintenanceMessage,
    required this.expectedRestorationMessage,
    this.maintenanceImageUrl = '',
    this.updatedAt,
  });

  final bool maintenanceMode;
  final String maintenanceTitle;
  final String maintenanceMessage;
  final String expectedRestorationMessage;
  final String maintenanceImageUrl;
  final DateTime? updatedAt;

  factory MaintenanceConfig.fromJson(Map<String, dynamic> rawJson) {
    final map = rawJson['data'] is Map
        ? Map<String, dynamic>.from(rawJson['data'] as Map)
        : rawJson;

    return MaintenanceConfig(
      maintenanceMode: map['maintenanceMode'] == true,
      maintenanceTitle: (map['maintenanceTitle'] as String?)?.trim().isNotEmpty == true
          ? (map['maintenanceTitle'] as String).trim()
          : "We're Under Maintenance!",
      maintenanceMessage: (map['maintenanceMessage'] as String?)?.trim().isNotEmpty == true
          ? (map['maintenanceMessage'] as String).trim()
          : 'A1Recharge is temporarily unavailable while we perform important system improvements. We appreciate your patience.',
      expectedRestorationMessage:
          (map['expectedRestorationMessage'] as String?)?.trim() ?? "We'll be back soon.",
      maintenanceImageUrl: (map['maintenanceImageUrl'] as String?)?.trim().isNotEmpty == true
          ? (map['maintenanceImageUrl'] as String).trim()
          : ((map['maintenanceIllustration'] as String?)?.trim() ?? ''),
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'maintenanceMode': maintenanceMode,
        'maintenanceTitle': maintenanceTitle,
        'maintenanceMessage': maintenanceMessage,
        'expectedRestorationMessage': expectedRestorationMessage,
        'maintenanceImageUrl': maintenanceImageUrl,
        'updatedAt': updatedAt?.toIso8601String(),
      };
}
