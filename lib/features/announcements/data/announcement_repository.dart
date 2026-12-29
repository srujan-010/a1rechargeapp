import '../../../core/models/app_exception.dart';
import '../../../core/services/api_client.dart';
import '../../../core/utils/result.dart';
import '../domain/models/admin_announcement.dart';

class AnnouncementRepository {
  AnnouncementRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<Result<List<AdminAnnouncement>, AppException>> getActiveAnnouncements() async {
    try {
      final response = await _apiClient.get<List<AdminAnnouncement>>(
        '/announcements/active',
        fromJson: (json) {
          if (json == null || json is! List) return <AdminAnnouncement>[];
          return json
              .whereType<Map<String, dynamic>>()
              .map(AdminAnnouncement.fromJson)
              .toList();
        },
      );

      if (response.success && response.data != null) {
        return Success(response.data!);
      }
      return Failure(
        ServerException(
          message: response.message.isNotEmpty
              ? response.message
              : 'Failed to fetch active announcements',
        ),
      );
    } catch (e) {
      return Failure(ServerException(message: e.toString()));
    }
  }

  Future<Result<List<AdminAnnouncement>, AppException>> getAnnouncementHistory() async {
    try {
      final response = await _apiClient.get<List<AdminAnnouncement>>(
        '/announcements/history',
        fromJson: (json) {
          if (json == null || json is! List) return <AdminAnnouncement>[];
          return json
              .whereType<Map<String, dynamic>>()
              .map(AdminAnnouncement.fromJson)
              .toList();
        },
      );

      if (response.success && response.data != null) {
        return Success(response.data!);
      }
      return getActiveAnnouncements();
    } catch (_) {
      return getActiveAnnouncements();
    }
  }

  Future<Result<void, AppException>> markAsRead(String announcementId) async {
    try {
      final response = await _apiClient.post<dynamic>(
        '/announcements/$announcementId/read',
      );
      if (response.success) {
        return const Success(null);
      }
      return Failure(
        ServerException(
          message: response.message.isNotEmpty
              ? response.message
              : 'Failed to mark announcement as read',
        ),
      );
    } catch (e) {
      return Failure(ServerException(message: e.toString()));
    }
  }

  Future<Result<void, AppException>> dismiss(String announcementId) async {
    try {
      final response = await _apiClient.post<dynamic>(
        '/announcements/$announcementId/dismiss',
      );
      if (response.success) {
        return const Success(null);
      }
      return Failure(
        ServerException(
          message: response.message.isNotEmpty
              ? response.message
              : 'Failed to dismiss announcement',
        ),
      );
    } catch (e) {
      return Failure(ServerException(message: e.toString()));
    }
  }
}
