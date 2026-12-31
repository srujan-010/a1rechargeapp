import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../domain/models/app_notification.dart';

enum DisplayNotificationCategory {
  recharge,
  payments,
  security,
  wallet,
  systemUpdates,
  general,
}

enum NotificationDateGroup {
  today,
  yesterday,
  thisWeek,
  earlier,
}

class FormattedNotification {
  const FormattedNotification({
    required this.title,
    required this.message,
    required this.category,
    required this.friendlyTime,
  });

  final String title;
  final String message;
  final DisplayNotificationCategory category;
  final String friendlyTime;
}

abstract final class NotificationFormatter {
  static bool isVisibleForAccount(
    AppNotification notif, {
    required bool isPersonal,
  }) {
    if (!isPersonal) return true;
    final category = classifyCategory(notif);
    if (category == DisplayNotificationCategory.wallet) return false;

    final combined = '${notif.title} ${notif.message}'.toLowerCase();
    if (combined.contains('admin credit') ||
        combined.contains('admin debit') ||
        combined.contains('commission') ||
        combined.contains('wallet top-up') ||
        combined.contains('added to your wallet')) {
      return false;
    }
    return true;
  }

  static bool isNewLogin(AppNotification notif) {
    final text = '${notif.title} ${notif.message}'.toLowerCase();
    return text.contains('signed in') ||
        text.contains('new login') ||
        text.contains('new device') ||
        text.contains('accessed from') ||
        text.contains('dart/') ||
        text.contains('mozilla/');
  }

  static DisplayNotificationCategory classifyCategory(AppNotification notif) {
    final text = '${notif.title} ${notif.message} ${notif.action ?? ''}'.toLowerCase();

    if (text.contains('login') ||
        text.contains('signed in') ||
        text.contains('security') ||
        text.contains('mpin') ||
        text.contains('password') ||
        text.contains('otp') ||
        text.contains('biometric') ||
        text.contains('new device')) {
      return DisplayNotificationCategory.security;
    }

    if (text.contains('wallet') ||
        text.contains('admin credit') ||
        text.contains('admin debit') ||
        text.contains('credited by admin') ||
        text.contains('debited by admin') ||
        text.contains('commission')) {
      return DisplayNotificationCategory.wallet;
    }

    if (text.contains('recharge') ||
        text.contains('dth') ||
        text.contains('prepaid') ||
        text.contains('postpaid') ||
        text.contains('jio') ||
        text.contains('airtel') ||
        text.contains('bsnl')) {
      return DisplayNotificationCategory.recharge;
    }

    if (text.contains('bill') ||
        text.contains('electricity') ||
        text.contains('gas') ||
        text.contains('fastag') ||
        text.contains('payment') ||
        text.contains('upi')) {
      return DisplayNotificationCategory.payments;
    }

    if (notif.category == NotificationCategory.system ||
        text.contains('maintenance') ||
        text.contains('system') ||
        text.contains('update')) {
      return DisplayNotificationCategory.systemUpdates;
    }

    return DisplayNotificationCategory.general;
  }

  static String categoryLabel(DisplayNotificationCategory category) {
    switch (category) {
      case DisplayNotificationCategory.recharge:
        return 'Recharge';
      case DisplayNotificationCategory.payments:
        return 'Payments';
      case DisplayNotificationCategory.security:
        return 'Account Security';
      case DisplayNotificationCategory.wallet:
        return 'Wallet';
      case DisplayNotificationCategory.systemUpdates:
        return 'System Updates';
      case DisplayNotificationCategory.general:
        return 'General';
    }
  }

  static IconData categoryIcon(DisplayNotificationCategory category) {
    switch (category) {
      case DisplayNotificationCategory.recharge:
        return Icons.smartphone_rounded;
      case DisplayNotificationCategory.payments:
        return Icons.receipt_long_rounded;
      case DisplayNotificationCategory.security:
        return Icons.shield_outlined;
      case DisplayNotificationCategory.wallet:
        return Icons.account_balance_wallet_outlined;
      case DisplayNotificationCategory.systemUpdates:
        return Icons.system_update_outlined;
      case DisplayNotificationCategory.general:
        return Icons.notifications_none_rounded;
    }
  }

  static Color categoryColor(DisplayNotificationCategory category) {
    switch (category) {
      case DisplayNotificationCategory.recharge:
        return const Color(0xFF1565C0);
      case DisplayNotificationCategory.payments:
        return const Color(0xFF0F766E);
      case DisplayNotificationCategory.security:
        return const Color(0xFFB45309);
      case DisplayNotificationCategory.wallet:
        return const Color(0xFF15803D);
      case DisplayNotificationCategory.systemUpdates:
        return const Color(0xFF475569);
      case DisplayNotificationCategory.general:
        return const Color(0xFF1565C0);
    }
  }

  static FormattedNotification format(
    AppNotification notif, {
    DateTime? now,
  }) {
    final category = classifyCategory(notif);
    final cleanTitle = _cleanTitle(notif.title, category);
    final cleanMessage = _formatMessage(notif.title, notif.message, category);
    final friendlyTime = formatTimestamp(notif.timestamp, now: now);

    return FormattedNotification(
      title: cleanTitle,
      message: cleanMessage,
      category: category,
      friendlyTime: friendlyTime,
    );
  }

  static String _cleanTitle(String rawTitle, DisplayNotificationCategory category) {
    final stripped = _stripTechnicalStrings(rawTitle).trim();
    if (stripped.isNotEmpty) return stripped;
    switch (category) {
      case DisplayNotificationCategory.recharge:
        return 'Recharge Update';
      case DisplayNotificationCategory.payments:
        return 'Payment Update';
      case DisplayNotificationCategory.security:
        return 'Security Alert';
      case DisplayNotificationCategory.wallet:
        return 'Wallet Update';
      case DisplayNotificationCategory.systemUpdates:
        return 'System Update';
      case DisplayNotificationCategory.general:
        return 'Notification';
    }
  }

  static String _formatMessage(
    String rawTitle,
    String rawMessage,
    DisplayNotificationCategory category,
  ) {
    final combined = '$rawTitle $rawMessage'.toLowerCase();
    final amountMatch = RegExp(r'(?:₹|rs\.?\s*)(\d+(?:\.\d{1,2})?)', caseSensitive: false)
        .firstMatch(rawMessage);
    final amountStr = amountMatch != null ? '₹${amountMatch.group(1)}' : null;

    // 1. Login / New Device notifications
    if (combined.contains('signed in') ||
        combined.contains('new login') ||
        combined.contains('new device') ||
        combined.contains('dart/') ||
        combined.contains('mozilla/')) {
      final isWeb = combined.contains('mozilla') ||
          combined.contains('chrome') ||
          combined.contains('safari') ||
          combined.contains('firefox') ||
          combined.contains('edge') ||
          combined.contains('browser') ||
          combined.contains('web');
      if (isWeb) {
        return 'Your account was accessed from a new device using a web browser.';
      }
      if (combined.contains('security alert') || combined.contains("wasn't you")) {
        return "We noticed a new login to your account. If this wasn't you, please secure your account.";
      }
      return 'Your account was signed in on a new device.';
    }

    // 2. Recharge notifications
    if (category == DisplayNotificationCategory.recharge) {
      if (combined.contains('failed') || combined.contains('could not be completed')) {
        return amountStr != null
            ? 'Your $amountStr recharge could not be completed. Please check the transaction details.'
            : 'Your recharge could not be completed. Please check the transaction details.';
      }
      if (combined.contains('success') || combined.contains('completed')) {
        return amountStr != null
            ? 'Your $amountStr recharge was completed successfully.'
            : 'Your recharge was completed successfully.';
      }
    }

    // 3. Wallet & Admin Credit notifications
    if (category == DisplayNotificationCategory.wallet) {
      if (combined.contains('admin') && combined.contains('credit')) {
        return amountStr != null
            ? 'Your account received a $amountStr credit from the administrator.'
            : 'Your account received a credit from the administrator.';
      }
      if (combined.contains('added') || combined.contains('top-up') || combined.contains('topup')) {
        return amountStr != null
            ? '$amountStr has been successfully added to your wallet.'
            : 'Funds have been successfully added to your wallet.';
      }
    }

    final sanitized = _stripTechnicalStrings(rawMessage);
    if (sanitized.isEmpty) {
      return 'Tap to view more details.';
    }
    return sanitized;
  }

  static String _stripTechnicalStrings(String input) {
    var out = input;
    // Remove parenthetical technical metadata like (Dart/3.11 (dart:io) / IP: 127.0.0.1)
    out = out.replaceAll(RegExp(r'\([^)]*(?:Dart/|Flutter/|dart:io|IP:|Mozilla/|User-Agent)[^)]*\)', caseSensitive: false), '');
    // Remove standalone IP addresses
    out = out.replaceAll(RegExp(r'\b(?:IP[:\s]*)?\d{1,3}(?:\.\d{1,3}){3}\b', caseSensitive: false), '');
    // Remove Dart/Flutter version strings & user agents
    out = out.replaceAll(RegExp(r'\b(?:Dart|Flutter)/[\d.]+(?:\s*\([^)]*\))?', caseSensitive: false), '');
    out = out.replaceAll(RegExp(r'Mozilla/\d+\.\d+\s*\([^)]*\).*', caseSensitive: false), '');
    // Remove 24-char MongoDB ObjectIds and internal bracketed codes
    out = out.replaceAll(RegExp(r'\b[0-9a-fA-F]{24}\b'), '');
    out = out.replaceAll(RegExp(r'\[[A-Z0-9_]{3,}\]'), '');
    // Clean punctuation/whitespace leftovers
    out = out.replaceAll(RegExp(r'\s{2,}'), ' ').replaceAll(RegExp(r'\s+([.,])'), r'$1').trim();
    if (out.endsWith('()')) {
      out = out.substring(0, out.length - 2).trim();
    }
    return out;
  }

  static NotificationDateGroup dateGroupFor(DateTime timestamp, {DateTime? now}) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final local = timestamp.toLocal();
    final today = DateTime(refNow.year, refNow.month, refNow.day);
    final target = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(target).inDays;

    if (diffDays <= 0) return NotificationDateGroup.today;
    if (diffDays == 1) return NotificationDateGroup.yesterday;
    if (diffDays < 7) return NotificationDateGroup.thisWeek;
    return NotificationDateGroup.earlier;
  }

  static String dateGroupLabel(NotificationDateGroup group) {
    switch (group) {
      case NotificationDateGroup.today:
        return 'Today';
      case NotificationDateGroup.yesterday:
        return 'Yesterday';
      case NotificationDateGroup.thisWeek:
        return 'This Week';
      case NotificationDateGroup.earlier:
        return 'Earlier';
    }
  }

  static String formatTimestamp(DateTime timestamp, {DateTime? now}) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final local = timestamp.toLocal();
    final diff = refNow.difference(local);
    final group = dateGroupFor(local, now: refNow);

    if (group == NotificationDateGroup.today) {
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inMinutes < 60) {
        final m = diff.inMinutes;
        return m == 1 ? '1 minute ago' : '$m minutes ago';
      }
      final h = diff.inHours;
      return h == 1 ? '1 hour ago' : '$h hours ago';
    }

    if (group == NotificationDateGroup.yesterday) {
      return 'Yesterday, ${DateFormat('h:mm a').format(local)}';
    }

    return DateFormat('dd MMMM yyyy').format(local);
  }
}
