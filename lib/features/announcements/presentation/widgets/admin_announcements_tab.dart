import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/route_resolver.dart';
import '../../../notifications/presentation/notification_formatter.dart';
import '../../domain/models/admin_announcement.dart';
import '../announcement_provider.dart';
import 'announcement_popup_dialog.dart';

class AdminAnnouncementsTab extends ConsumerStatefulWidget {
  const AdminAnnouncementsTab({super.key});

  @override
  ConsumerState<AdminAnnouncementsTab> createState() => _AdminAnnouncementsTabState();
}

class _AdminAnnouncementsTabState extends ConsumerState<AdminAnnouncementsTab> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(announcementProvider.notifier).fetchHistory());
  }

  Future<void> _onRefresh() async {
    await Future.wait([
      ref.read(announcementProvider.notifier).fetchHistory(),
      ref.read(announcementProvider.notifier).fetchActiveAnnouncements(silent: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(announcementProvider);
    final items = state.historyAnnouncements;

    if (state.isLoadingHistory && items.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF2563EB)),
      );
    }

    if (state.error != null && items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded, size: 48, color: Color(0xFFEF4444)),
              const SizedBox(height: 12),
              const Text(
                'Failed to load announcements',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _onRefresh,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _onRefresh,
        color: const Color(0xFF2563EB),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEFF6FF),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.campaign_outlined,
                          size: 42,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'No announcements yet',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Important service updates, plan notices, and admin announcements will appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: const Color(0xFF2563EB),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          return _AnnouncementHistoryCard(
            announcement: item,
            onTap: () => _openAnnouncement(item),
          );
        },
      ),
    );
  }

  void _openAnnouncement(AdminAnnouncement item) {
    if (!item.isRead) {
      ref.read(announcementProvider.notifier).markAsRead(item.id);
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AnnouncementPopupDialog(
          announcement: item,
          onDismiss: () => Navigator.of(dialogContext).pop(),
          onActionTap: item.actionLabel.isNotEmpty && item.actionDestination.isNotEmpty
              ? () {
                  Navigator.of(dialogContext).pop();
                  if (mounted) {
                    context.go(RouteResolver.resolve(item.actionDestination));
                  }
                }
              : null,
        );
      },
    );
  }
}

class _AnnouncementHistoryCard extends StatelessWidget {
  const _AnnouncementHistoryCard({
    required this.announcement,
    required this.onTap,
  });

  final AdminAnnouncement announcement;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final priorityColor = _priorityColor(announcement.priority);
    final operatorLogoUrl = announcement.resolvedOperatorLogoUrl;
    final date = announcement.updatedAt ?? announcement.createdAt ?? announcement.startAt;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: announcement.isRead ? Colors.white : const Color(0xFFF0F7FF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: announcement.isRead ? const Color(0xFFE2E8F0) : const Color(0xFFBFDBFE),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: priorityColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: operatorLogoUrl != null && operatorLogoUrl.isNotEmpty
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: operatorLogoUrl,
                        fit: BoxFit.contain,
                        errorWidget: (_, __, ___) => Icon(
                          Icons.campaign_rounded,
                          color: priorityColor,
                        ),
                      ),
                    )
                  : Icon(Icons.campaign_rounded, color: priorityColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: priorityColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          announcement.priority.label,
                          style: TextStyle(
                            color: priorityColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: announcement.isActive
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          announcement.isActive ? 'ACTIVE' : announcement.effectiveStatus.toUpperCase(),
                          style: TextStyle(
                            color: announcement.isActive
                                ? const Color(0xFF15803D)
                                : const Color(0xFF64748B),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (!announcement.isRead)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF2563EB),
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    announcement.title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: announcement.isRead ? FontWeight.w600 : FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    announcement.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF475569),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          announcement.hasSpecificOperator
                              ? '${announcement.category} • ${announcement.operatorName}'
                              : announcement.category,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (date != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          NotificationFormatter.formatTimestamp(date),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Color _priorityColor(AnnouncementPriority priority) {
    switch (priority) {
      case AnnouncementPriority.critical:
        return const Color(0xFFDC2626);
      case AnnouncementPriority.high:
        return const Color(0xFFD97706);
      case AnnouncementPriority.medium:
        return const Color(0xFF1565C0);
      case AnnouncementPriority.low:
        return const Color(0xFF0F766E);
    }
  }
}
