import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../domain/models/admin_announcement.dart';

class AnnouncementPopupDialog extends StatelessWidget {
  const AnnouncementPopupDialog({
    super.key,
    required this.announcement,
    required this.onDismiss,
    this.onActionTap,
  });

  final AdminAnnouncement announcement;
  final VoidCallback onDismiss;
  final VoidCallback? onActionTap;

  @override
  Widget build(BuildContext context) {
    final accent = _priorityColor(announcement.priority);
    final categoryIcon = _categoryIcon(announcement.category);
    final operatorLogoUrl = announcement.resolvedOperatorLogoUrl;
    final timestamp = announcement.updatedAt ?? announcement.createdAt ?? announcement.startAt;

    return PopScope(
      canPop: !announcement.isBlockingEmergency,
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Banner
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      accent.withValues(alpha: 0.14),
                      accent.withValues(alpha: 0.04),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border(
                    bottom: BorderSide(color: accent.withValues(alpha: 0.18)),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(categoryIcon, color: accent, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  announcement.priority.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              Text(
                                announcement.category,
                                style: TextStyle(
                                  color: Colors.grey.shade700,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            announcement.title,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!announcement.isBlockingEmergency)
                      IconButton(
                        onPressed: onDismiss,
                        icon: const Icon(Icons.close_rounded, size: 20),
                        color: Colors.grey.shade600,
                        tooltip: 'Dismiss',
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),

              // Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (announcement.hasSpecificOperator) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (operatorLogoUrl != null && operatorLogoUrl.isNotEmpty) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: CachedNetworkImage(
                                    imageUrl: operatorLogoUrl,
                                    width: 22,
                                    height: 22,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, __, ___) => const Icon(
                                      Icons.sim_card_rounded,
                                      size: 18,
                                      color: Color(0xFF1565C0),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ] else ...[
                                const Icon(
                                  Icons.sim_card_rounded,
                                  size: 16,
                                  color: Color(0xFF1565C0),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                'Operator: ${announcement.operatorName}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (announcement.imageUrl.isNotEmpty) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: CachedNetworkImage(
                            imageUrl: announcement.imageUrl,
                            width: double.infinity,
                            height: 150,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                              height: 150,
                              color: const Color(0xFFF1F5F9),
                              child: const Center(
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                            errorWidget: (_, __, ___) => const SizedBox.shrink(),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      Text(
                        announcement.message,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: Color(0xFF334155),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (timestamp != null) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 14, color: Colors.grey.shade500),
                            const SizedBox(width: 5),
                            Text(
                              DateFormat('dd MMM yyyy, hh:mm a').format(timestamp),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.grey.shade600,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Actions
              Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!announcement.isBlockingEmergency)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onDismiss,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF334155),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Dismiss',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    if (announcement.actionLabel.isNotEmpty &&
                        announcement.actionDestination.isNotEmpty &&
                        onActionTap != null) ...[
                      if (!announcement.isBlockingEmergency) const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: onActionTap,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1565C0),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            announcement.actionLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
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

  static IconData _categoryIcon(String category) {
    final c = category.trim().toLowerCase();
    if (c.contains('emergency')) return Icons.warning_amber_rounded;
    if (c.contains('unavailable') || c.contains('service alert')) {
      return Icons.error_outline_rounded;
    }
    if (c.contains('plan')) return Icons.phonelink_setup_rounded;
    if (c.contains('maintenance')) return Icons.build_circle_outlined;
    if (c.contains('payment')) return Icons.account_balance_wallet_outlined;
    if (c.contains('important')) return Icons.campaign_rounded;
    return Icons.info_outline_rounded;
  }
}
