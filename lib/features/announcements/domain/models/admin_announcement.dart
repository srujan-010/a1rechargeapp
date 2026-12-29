import '../../../../core/constants/transaction_assets.dart';

enum AnnouncementPriority {
  low,
  medium,
  high,
  critical;

  static AnnouncementPriority fromString(String? value) {
    switch ((value ?? '').trim().toUpperCase()) {
      case 'CRITICAL':
        return AnnouncementPriority.critical;
      case 'HIGH':
        return AnnouncementPriority.high;
      case 'LOW':
        return AnnouncementPriority.low;
      case 'MEDIUM':
      default:
        return AnnouncementPriority.medium;
    }
  }

  int get weight {
    switch (this) {
      case AnnouncementPriority.critical:
        return 4;
      case AnnouncementPriority.high:
        return 3;
      case AnnouncementPriority.medium:
        return 2;
      case AnnouncementPriority.low:
        return 1;
    }
  }

  String get label {
    switch (this) {
      case AnnouncementPriority.critical:
        return 'CRITICAL';
      case AnnouncementPriority.high:
        return 'HIGH';
      case AnnouncementPriority.medium:
        return 'MEDIUM';
      case AnnouncementPriority.low:
        return 'LOW';
    }
  }
}

enum AnnouncementFrequency {
  oncePerSession,
  oncePerDay,
  everyAppLaunch,
  untilDismissed;

  static AnnouncementFrequency fromString(String? value) {
    switch ((value ?? '').trim().toUpperCase()) {
      case 'ONCE_PER_SESSION':
        return AnnouncementFrequency.oncePerSession;
      case 'EVERY_APP_LAUNCH':
        return AnnouncementFrequency.everyAppLaunch;
      case 'UNTIL_DISMISSED':
        return AnnouncementFrequency.untilDismissed;
      case 'ONCE_PER_DAY':
      default:
        return AnnouncementFrequency.oncePerDay;
    }
  }
}

class AdminAnnouncement {
  const AdminAnnouncement({
    required this.id,
    required this.title,
    required this.message,
    required this.category,
    required this.operatorName,
    required this.priority,
    required this.imageUrl,
    required this.actionLabel,
    required this.actionDestination,
    required this.displayFrequency,
    required this.isMandatory,
    required this.isBlockingEmergency,
    required this.effectiveStatus,
    required this.isRead,
    required this.isDismissed,
    this.startAt,
    this.expiresAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String message;
  final String category;
  final String operatorName;
  final AnnouncementPriority priority;
  final String imageUrl;
  final String actionLabel;
  final String actionDestination;
  final AnnouncementFrequency displayFrequency;
  final bool isMandatory;
  final bool isBlockingEmergency;
  final String effectiveStatus;
  final bool isRead;
  final bool isDismissed;
  final DateTime? startAt;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isActive => effectiveStatus.toUpperCase() == 'ACTIVE';

  bool get isExpired {
    if (effectiveStatus.toUpperCase() == 'EXPIRED') return true;
    if (expiresAt != null && !expiresAt!.isAfter(DateTime.now())) return true;
    return false;
  }

  bool get hasSpecificOperator {
    final op = operatorName.trim().toLowerCase();
    return op.isNotEmpty && op != 'all' && op != 'all operators';
  }

  String? get operatorLogoKey {
    final op = operatorName.trim().toLowerCase();
    if (op.isEmpty || op == 'all' || op == 'all operators') return null;
    if (op.contains('airtel') && op.contains('dth')) return 'airtel_dth';
    if (op.contains('airtel')) return 'airtel';
    if (op.contains('jio')) return 'jio';
    if (op == 'vi' || op.contains('vodafone') || op.contains('idea')) return 'vi';
    if (op.contains('bsnl')) return 'bsnl';
    if (op.contains('tata')) return 'tata_play';
    if (op.contains('dish')) return 'dish_tv';
    if (op.contains('sun')) return 'sun_direct';
    if (op.contains('d2h') || op.contains('videocon')) return 'd2h';
    return null;
  }

  String? get resolvedOperatorLogoUrl {
    final key = operatorLogoKey;
    if (key == null) return null;
    return TransactionAssets.operatorLogoUrls[key];
  }

  AdminAnnouncement copyWith({
    bool? isRead,
    bool? isDismissed,
  }) {
    return AdminAnnouncement(
      id: id,
      title: title,
      message: message,
      category: category,
      operatorName: operatorName,
      priority: priority,
      imageUrl: imageUrl,
      actionLabel: actionLabel,
      actionDestination: actionDestination,
      displayFrequency: displayFrequency,
      isMandatory: isMandatory,
      isBlockingEmergency: isBlockingEmergency,
      effectiveStatus: effectiveStatus,
      isRead: isRead ?? this.isRead,
      isDismissed: isDismissed ?? this.isDismissed,
      startAt: startAt,
      expiresAt: expiresAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  factory AdminAnnouncement.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic v) {
      if (v == null) return null;
      return DateTime.tryParse(v.toString())?.toLocal();
    }

    return AdminAnnouncement(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      category: (json['category'] ?? 'General Information').toString(),
      operatorName: (json['operator'] ?? 'All Operators').toString(),
      priority: AnnouncementPriority.fromString(json['priority']?.toString()),
      imageUrl: (json['imageUrl'] ?? '').toString().trim(),
      actionLabel: (json['actionLabel'] ?? '').toString().trim(),
      actionDestination: (json['actionDestination'] ?? '').toString().trim(),
      displayFrequency: AnnouncementFrequency.fromString(json['displayFrequency']?.toString()),
      isMandatory: json['isMandatory'] == true,
      isBlockingEmergency: json['isBlockingEmergency'] == true,
      effectiveStatus: (json['effectiveStatus'] ?? json['status'] ?? 'ACTIVE').toString(),
      isRead: json['isRead'] == true,
      isDismissed: json['isDismissed'] == true,
      startAt: parseDate(json['startAt']),
      expiresAt: parseDate(json['expiresAt']),
      createdAt: parseDate(json['createdAt']),
      updatedAt: parseDate(json['updatedAt']),
    );
  }
}
