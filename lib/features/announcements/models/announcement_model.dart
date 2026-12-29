class AnnouncementModel {
  const AnnouncementModel({
    required this.id,
    required this.title,
    required this.message,
    required this.category,
    required this.operatorName,
    required this.priority,
    this.imageUrl = '',
    this.actionLabel = '',
    this.actionDestination = '',
    required this.displayFrequency,
    this.isMandatory = false,
    this.isBlockingEmergency = false,
    this.startAt,
    this.expiresAt,
  });

  final String id;
  final String title;
  final String message;
  final String category;
  final String operatorName;
  final String priority;
  final String imageUrl;
  final String actionLabel;
  final String actionDestination;
  final String displayFrequency;
  final bool isMandatory;
  final bool isBlockingEmergency;
  final DateTime? startAt;
  final DateTime? expiresAt;

  factory AnnouncementModel.fromJson(Map<String, dynamic> json) {
    return AnnouncementModel(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      category: (json['category'] ?? 'General Announcement').toString(),
      operatorName: (json['operator'] ?? 'All Operators').toString(),
      priority: (json['priority'] ?? 'MEDIUM').toString().toUpperCase(),
      imageUrl: (json['imageUrl'] ?? '').toString(),
      actionLabel: (json['actionLabel'] ?? '').toString(),
      actionDestination: (json['actionDestination'] ?? '').toString(),
      displayFrequency: (json['displayFrequency'] ?? 'ONCE_PER_DAY').toString().toUpperCase(),
      isMandatory: json['isMandatory'] == true,
      isBlockingEmergency: json['isBlockingEmergency'] == true,
      startAt: json['startAt'] != null ? DateTime.tryParse(json['startAt'].toString()) : null,
      expiresAt: json['expiresAt'] != null ? DateTime.tryParse(json['expiresAt'].toString()) : null,
    );
  }
}
