import 'package:flutter/material.dart';

import '../../domain/models/app_notification.dart';
import '../notification_formatter.dart';

/// Refined fintech icon badge for notification cards.
///
/// Renders a bespoke hand-crafted vector glyph for New Login notifications
/// and clean, balanced icon containers for all other categories.
class NotificationCategoryBadge extends StatelessWidget {
  const NotificationCategoryBadge({
    super.key,
    required this.notif,
    required this.category,
  });

  final AppNotification notif;
  final DisplayNotificationCategory category;

  @override
  Widget build(BuildContext context) {
    final isLogin = NotificationFormatter.isNewLogin(notif);

    if (isLogin) {
      final bgColor = notif.isRead ? const Color(0xFFF1F5F9) : const Color(0xFFEFF6FF);
      final borderColor = notif.isRead ? const Color(0xFFE2E8F0) : const Color(0xFFDBEAFE);

      return Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Center(
          child: CustomPaint(
            size: const Size(22, 22),
            painter: _NewLoginIconPainter(
              badgeCutoutColor: bgColor,
            ),
          ),
        ),
      );
    }

    final catColor = NotificationFormatter.categoryColor(category);
    final catIcon = NotificationFormatter.categoryIcon(category);

    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: catColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: catColor.withValues(alpha: 0.14),
          width: 1,
        ),
      ),
      child: Icon(catIcon, color: catColor, size: 20),
    );
  }
}

/// Custom vector painter: minimalist smartphone/device outline with a subtle
/// duotone screen fill and an anchored royal-blue verified sign-in badge.
class _NewLoginIconPainter extends CustomPainter {
  const _NewLoginIconPainter({required this.badgeCutoutColor});

  final Color badgeCutoutColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Subtle duotone screen tint inside the device body
    final deviceRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.20, h * 0.09, w * 0.52, h * 0.80),
      Radius.circular(w * 0.11),
    );

    final screenFillPaint = Paint()
      ..color = const Color(0xFFDBEAFE)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, h * 0.21, w * 0.44, h * 0.56),
        Radius.circular(w * 0.05),
      ),
      screenFillPaint,
    );

    // 2. Crisp dark-slate device outline
    final strokePaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(deviceRect, strokePaint);

    // 3. Minimalist speaker / notch bar at top of device
    canvas.drawLine(
      Offset(w * 0.39, h * 0.17),
      Offset(w * 0.53, h * 0.17),
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );

    // 4. Subtle incoming sign-in arrow inside the screen
    final arrowPaint = Paint()
      ..color = const Color(0xFF1D4ED8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final arrowY = h * 0.49;
    canvas.drawLine(
      Offset(w * 0.34, arrowY),
      Offset(w * 0.54, arrowY),
      arrowPaint,
    );
    final arrowHead = Path()
      ..moveTo(w * 0.47, arrowY - h * 0.09)
      ..lineTo(w * 0.55, arrowY)
      ..lineTo(w * 0.47, arrowY + h * 0.09);
    canvas.drawPath(arrowHead, arrowPaint);

    // 5. Anchored bottom-right security badge with clean cutout ring
    final badgeCenter = Offset(w * 0.74, h * 0.73);
    final badgeRadius = w * 0.21;

    canvas.drawCircle(
      badgeCenter,
      badgeRadius + 1.8,
      Paint()
        ..color = badgeCutoutColor
        ..style = PaintingStyle.fill,
    );

    canvas.drawCircle(
      badgeCenter,
      badgeRadius,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.fill,
    );

    // 6. Crisp white checkmark inside the badge
    final checkPath = Path()
      ..moveTo(badgeCenter.dx - badgeRadius * 0.44, badgeCenter.dy + badgeRadius * 0.03)
      ..lineTo(badgeCenter.dx - badgeRadius * 0.10, badgeCenter.dy + badgeRadius * 0.36)
      ..lineTo(badgeCenter.dx + badgeRadius * 0.46, badgeCenter.dy - badgeRadius * 0.30);

    canvas.drawPath(
      checkPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _NewLoginIconPainter oldDelegate) {
    return oldDelegate.badgeCutoutColor != badgeCutoutColor;
  }
}
