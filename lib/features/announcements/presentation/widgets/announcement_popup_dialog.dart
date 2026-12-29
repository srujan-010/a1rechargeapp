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
    final accent = _priorityAccentColor(announcement.priority);
    final badgeBg = _priorityBadgeBg(announcement.priority);
    final categoryIcon = _categoryIcon(announcement.category);
    final logoUrl = announcement.resolvedOperatorLogoUrl ??
        (announcement.imageUrl.isNotEmpty ? announcement.imageUrl : null);
    final timestamp = announcement.updatedAt ?? announcement.createdAt ?? announcement.startAt;
    final screenSize = MediaQuery.sizeOf(context);
    final dialogWidth = (screenSize.width * 0.88).clamp(280.0, 400.0);

    final hasCustomAction = announcement.actionLabel.isNotEmpty &&
        announcement.actionDestination.isNotEmpty &&
        onActionTap != null;

    return PopScope(
      canPop: !announcement.isBlockingEmergency,
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: dialogWidth,
            maxHeight: screenSize.height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Thin top accent bar
              Container(height: 5, color: accent),

              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Priority & Category badges row
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              announcement.priority.label,
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  announcement.category,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF475569),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Small operator logo (44x44) + Operator name & Title beside it
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _SmallOperatorLogo(
                            logoUrl: logoUrl,
                            fallbackIcon: categoryIcon,
                            accentColor: accent,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (announcement.hasSpecificOperator) ...[
                                  Text(
                                    announcement.operatorName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                ],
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
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Description
                      Text(
                        announcement.message,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.48,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w500,
                        ),
                      ),

                      if (timestamp != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(Icons.schedule_rounded, size: 13, color: Colors.grey.shade500),
                            const SizedBox(width: 4),
                            Text(
                              DateFormat('dd MMM yyyy, hh:mm a').format(timestamp),
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade500,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 18),

                      // Bottom Action Buttons: Dismiss (outlined) + Got it (filled orange)
                      Row(
                        children: [
                          if (!announcement.isBlockingEmergency) ...[
                            Expanded(
                              child: OutlinedButton(
                                onPressed: onDismiss,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF1D4ED8),
                                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Dismiss',
                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: ElevatedButton(
                              onPressed: hasCustomAction ? onActionTap : onDismiss,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFF97316),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                hasCustomAction ? announcement.actionLabel : 'Got it',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _priorityAccentColor(AnnouncementPriority priority) {
    switch (priority) {
      case AnnouncementPriority.critical:
        return const Color(0xFFDC2626);
      case AnnouncementPriority.high:
        return const Color(0xFFF97316);
      case AnnouncementPriority.medium:
        return const Color(0xFF1565C0);
      case AnnouncementPriority.low:
        return const Color(0xFF0F766E);
    }
  }

  static Color _priorityBadgeBg(AnnouncementPriority priority) {
    switch (priority) {
      case AnnouncementPriority.critical:
        return const Color(0xFFFEF2F2);
      case AnnouncementPriority.high:
        return const Color(0xFFFFF7ED);
      case AnnouncementPriority.medium:
        return const Color(0xFFEFF6FF);
      case AnnouncementPriority.low:
        return const Color(0xFFF0FDFA);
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

class _SmallOperatorLogo extends StatelessWidget {
  const _SmallOperatorLogo({
    required this.logoUrl,
    required this.fallbackIcon,
    required this.accentColor,
  });

  final String? logoUrl;
  final IconData fallbackIcon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    if (logoUrl == null || logoUrl!.isEmpty) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(fallbackIcon, color: accentColor, size: 22),
      );
    }

    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: ClipOval(
        child: CachedNetworkImage(
          imageUrl: logoUrl!,
          width: 40,
          height: 40,
          fit: BoxFit.contain,
          placeholder: (_, __) => Container(
            color: const Color(0xFFF8FAFC),
            child: const Center(
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              ),
            ),
          ),
          errorWidget: (_, __, ___) => Icon(fallbackIcon, color: accentColor, size: 22),
        ),
      ),
    );
  }
}
