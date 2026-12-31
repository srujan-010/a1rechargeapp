import 'package:flutter/material.dart';

/// Consistent design tokens for the Personal Account experience.
abstract final class PersonalTheme {
  // Colors
  static const Color primary = Color(0xFF1565C0);
  static const Color primarySoft = Color(0xFFEFF6FF);
  static const Color primaryBorder = Color(0xFFBFDBFE);
  static const Color savingsAccent = Color(0xFF0F766E);
  static const Color background = Color(0xFFF8FAFC);
  static const Color surface = Colors.white;
  static const Color border = Color(0xFFE2E8F0);
  static const Color divider = Color(0xFFF1F5F9);
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

  // Spacing
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 24;
  static const double pagePadding = 16;

  // Radii
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 16;

  // Sizes
  static const double buttonHeight = 48;
  static const double iconSm = 18;
  static const double iconMd = 22;

  // Typography
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 16.5,
    fontWeight: FontWeight.w800,
    color: textPrimary,
    letterSpacing: -0.2,
  );

  static const TextStyle supportingTitle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: textPrimary,
  );

  static const TextStyle itemTitle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: textPrimary,
  );

  static const TextStyle itemSubtitle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: textSecondary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: textMuted,
  );
}

/// Clean flat surface container with restrained 1px border (no heavy shadows).
class PersonalSurface extends StatelessWidget {
  const PersonalSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PersonalTheme.spaceLg),
    this.color = PersonalTheme.surface,
    this.borderColor = PersonalTheme.border,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(PersonalTheme.radiusMd),
        border: Border.all(color: borderColor),
      ),
      child: child,
    );
  }
}

/// Consistent section header with optional trailing action.
class PersonalSectionHeader extends StatelessWidget {
  const PersonalSectionHeader({
    super.key,
    required this.title,
    this.isSupporting = false,
    this.actionLabel,
    this.onActionTap,
  });

  final String title;
  final bool isSupporting;
  final String? actionLabel;
  final VoidCallback? onActionTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: isSupporting ? PersonalTheme.supportingTitle : PersonalTheme.sectionTitle,
        ),
        if (actionLabel != null && onActionTap != null)
          TextButton(
            onPressed: onActionTap,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 40),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              foregroundColor: PersonalTheme.primary,
            ),
            child: Text(
              actionLabel!,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}
