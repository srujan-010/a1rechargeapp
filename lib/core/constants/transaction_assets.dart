// lib/core/constants/transaction_assets.dart
import 'package:flutter/material.dart';
import '../../features/wallet/domain/models/wallet_transaction.dart';

/// Visual asset descriptor for a transaction operator or service.
class TransactionAssetConfig {
  const TransactionAssetConfig({
    this.assetPath,
    this.logoUrl,
    this.logoScale = 1.0,
    required this.fallbackIcon,
    required this.accentColor,
    required this.label,
  });

  /// Bundled Flutter asset path (used for cross-platform Admin Credit/Debit illustrations).
  final String? assetPath;

  /// Cloudinary URL (or null/empty if not yet configured, triggering fallbackIcon).
  final String? logoUrl;
  final double logoScale;
  final IconData fallbackIcon;
  final Color accentColor;
  final String label;
}

/// Centralized operator & service logo mapping for A1 Recharge.
///
/// To integrate or update Cloudinary assets, simply paste the Cloudinary URL
/// into the corresponding constant below. No UI widget changes are required.
class TransactionAssets {
  TransactionAssets._();

  // ─── Operator Cloudinary URLs (Paste Cloudinary URLs here) ─────────────────
  static const Map<String, String> operatorLogoUrls = {
    // Mobile Operators
    'airtel': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887698/airtellogo_zkdtst.jpg',
    'jio': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/jiologo_zjyrmz.jpg',
    'vi': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/vilogo_xljxmw.jpg',
    'bsnl': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795888563/bsnllogo_bsyasg.jpg',

    // DTH Operators
    'airtel_dth': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887698/airtellogo_zkdtst.jpg',
    'tata_play': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795892080/Tata_Sky_Satellite_Logo_rap0sk.png',
    'dish_tv': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/dishtvlogojpg_knnvbu.jpg',
    'sun_direct': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/sundirectlogo_pprjm3.jpg',
    'd2h': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795887697/videoconlogojpg_c0yjws.jpg',
  };

  // ─── Bundled Cross-Platform Illustrations ──────────────────────────────────
  static const Map<String, String> serviceAssetPaths = {
    'admin_debit': 'assets/images/admin_debit.png',
  };

  // ─── Service Cloudinary URLs (Paste Cloudinary URLs here) ──────────────────
  static const Map<String, String> serviceLogoUrls = {
    'mobile_prepaid': '',
    'mobile_postpaid': '',
    'dth': '',
    'electricity': '',
    'water': '',
    'gas': '',
    'fastag': '',
    'broadband': '',
    'bbps': '',
    'wallet_topup': '',
    'admin_credit': 'https://res.cloudinary.com/dixbhnqnf/image/upload/v1795897436/admincredit_fyxdgm.png',
    'admin_debit': '',
    'dmt': '',
    'commission': '',
    'refund': '',
    'aeps': '',
  };

  /// Resolves the visual asset configuration for a [WalletTransaction]
  /// strictly from its authoritative `operatorName`, `operatorId`, and `serviceType`.
  static TransactionAssetConfig resolve(WalletTransaction txn) {
    final serviceKey = _normalizeServiceKey(txn.serviceType, txn.transactionTitle);

    // 0. Admin Credit / Debit always resolve to their dedicated illustrations
    if (serviceKey == 'admin_credit' || serviceKey == 'admin_debit') {
      final sMeta = _serviceMeta(serviceKey, txn.isCredit);
      final sUrl = serviceLogoUrls[serviceKey];
      return TransactionAssetConfig(
        assetPath: serviceAssetPaths[serviceKey],
        logoUrl: (sUrl != null && sUrl.isNotEmpty) ? sUrl : null,
        fallbackIcon: sMeta.icon,
        accentColor: sMeta.color,
        label: sMeta.label,
      );
    }

    final opKey = _normalizeOperatorKey(txn.operatorName, txn.serviceType);

    // 1. Operator-specific resolution (Airtel, Jio, Vi, BSNL, DTH operators)
    if (opKey != null) {
      final url = operatorLogoUrls[opKey];
      final meta = _operatorMeta(opKey);
      return TransactionAssetConfig(
        assetPath: serviceAssetPaths[serviceKey],
        logoUrl: (url != null && url.isNotEmpty) ? url : _fallbackServiceUrl(serviceKey),
        fallbackIcon: meta.icon,
        accentColor: meta.color,
        label: txn.operatorName.isNotEmpty ? txn.operatorName : meta.label,
      );
    }

    // 2. Service-specific resolution (Electricity, Water, Gas, BBPS, Wallet, DMT, etc.)
    final sUrl = serviceLogoUrls[serviceKey];
    final sMeta = _serviceMeta(serviceKey, txn.isCredit);
    return TransactionAssetConfig(
      assetPath: serviceAssetPaths[serviceKey],
      logoUrl: (sUrl != null && sUrl.isNotEmpty) ? sUrl : null,
      fallbackIcon: sMeta.icon,
      accentColor: sMeta.color,
      label: sMeta.label,
    );
  }

  static String? _fallbackServiceUrl(String serviceKey) {
    final url = serviceLogoUrls[serviceKey];
    return (url != null && url.isNotEmpty) ? url : null;
  }

  static String? _normalizeOperatorKey(String operatorName, String serviceType) {
    final op = operatorName.trim().toLowerCase();
    final svc = serviceType.trim().toLowerCase();

    if (op.isEmpty || op == 'system' || op == 'admin' || op == 'upi' || op == 'operator' || op == 'mobile operator') {
      return null;
    }

    if (op.contains('airtel')) {
      return svc == 'dth' || op.contains('dth') || op.contains('digital tv')
          ? 'airtel_dth'
          : 'airtel';
    }
    if (op.contains('jio') || op == 'rjio') return 'jio';
    if (op == 'vi' || op.contains('vodafone') || op.contains('idea')) return 'vi';
    if (op.contains('bsnl')) return 'bsnl';
    if (op.contains('tata play') || op.contains('tata sky') || op.contains('tataplay')) return 'tata_play';
    if (op.contains('dish')) return 'dish_tv';
    if (op.contains('sun direct') || op.contains('sundirect')) return 'sun_direct';
    if (op.contains('d2h') || op.contains('videocon')) return 'd2h';

    return null;
  }

  static String _normalizeServiceKey(String serviceType, String title) {
    final s = serviceType.trim().toLowerCase();
    final t = title.trim().toLowerCase();

    if (s == 'admin_credit') return 'admin_credit';
    if (s == 'admin_debit') return 'admin_debit';
    if (s == 'wallet_topup' || s == 'add_money') return 'wallet_topup';
    if (s == 'commission') return 'commission';
    if (s == 'refund') return 'refund';
    if (s == 'dmt' || t.contains('money transfer')) return 'dmt';
    if (s == 'aeps') return 'aeps';
    if (s == 'dth' || t.contains('dth')) return 'dth';
    if (s == 'postpaid' || s == 'mobile_postpaid' || t.contains('postpaid')) return 'mobile_postpaid';
    if (s == 'electricity' || t.contains('electricity')) return 'electricity';
    if (s == 'water' || t.contains('water')) return 'water';
    if (s == 'gas' || t.contains('gas')) return 'gas';
    if (s == 'fastag' || t.contains('fastag')) return 'fastag';
    if (s == 'broadband' || t.contains('broadband')) return 'broadband';
    if (s == 'bbps') return 'bbps';
    if (s == 'mobile_recharge' || s == 'mobile' || t.contains('mobile')) return 'mobile_prepaid';

    return 'bbps';
  }

  static ({IconData icon, Color color, String label}) _operatorMeta(String opKey) {
    return switch (opKey) {
      'airtel' || 'airtel_dth' => (
          icon: opKey == 'airtel_dth' ? Icons.tv_rounded : Icons.cell_tower_rounded,
          color: const Color(0xFFE11D48),
          label: 'Airtel',
        ),
      'jio' => (
          icon: Icons.signal_cellular_alt_rounded,
          color: const Color(0xFF1D4ED8),
          label: 'Jio',
        ),
      'vi' => (
          icon: Icons.sim_card_rounded,
          color: const Color(0xFFEA580C),
          label: 'Vi',
        ),
      'bsnl' => (
          icon: Icons.settings_input_antenna_rounded,
          color: const Color(0xFF0284C7),
          label: 'BSNL',
        ),
      'tata_play' => (
          icon: Icons.live_tv_rounded,
          color: const Color(0xFF9333EA),
          label: 'Tata Play',
        ),
      'dish_tv' => (
          icon: Icons.tv_rounded,
          color: const Color(0xFFF97316),
          label: 'Dish TV',
        ),
      'sun_direct' => (
          icon: Icons.wb_sunny_rounded,
          color: const Color(0xFFD97706),
          label: 'Sun Direct',
        ),
      'd2h' => (
          icon: Icons.connected_tv_rounded,
          color: const Color(0xFF7C3AED),
          label: 'd2h',
        ),
      _ => (
          icon: Icons.phone_android_rounded,
          color: const Color(0xFF2563EB),
          label: 'Operator',
        ),
    };
  }

  static ({IconData icon, Color color, String label}) _serviceMeta(String serviceKey, bool isCredit) {
    return switch (serviceKey) {
      'mobile_prepaid' => (icon: Icons.phone_android_rounded, color: const Color(0xFF2563EB), label: 'Mobile Prepaid'),
      'mobile_postpaid' => (icon: Icons.phone_in_talk_rounded, color: const Color(0xFF4F46E5), label: 'Mobile Postpaid'),
      'dth' => (icon: Icons.tv_rounded, color: const Color(0xFF9333EA), label: 'DTH Recharge'),
      'electricity' => (icon: Icons.bolt_rounded, color: const Color(0xFFEAB308), label: 'Electricity Bill'),
      'water' => (icon: Icons.water_drop_rounded, color: const Color(0xFF0EA5E9), label: 'Water Bill'),
      'gas' => (icon: Icons.local_fire_department_rounded, color: const Color(0xFFF97316), label: 'Gas Bill'),
      'fastag' => (icon: Icons.directions_car_rounded, color: const Color(0xFF0D9488), label: 'FASTag'),
      'broadband' => (icon: Icons.wifi_rounded, color: const Color(0xFF0284C7), label: 'Broadband'),
      'bbps' => (icon: Icons.receipt_long_rounded, color: const Color(0xFF3B82F6), label: 'BBPS Bill'),
      'wallet_topup' => (icon: Icons.account_balance_wallet_rounded, color: const Color(0xFF10B981), label: 'Wallet Top-up'),
      'admin_credit' => (icon: Icons.admin_panel_settings_rounded, color: const Color(0xFF16A34A), label: 'Admin Credit'),
      'admin_debit' => (icon: Icons.admin_panel_settings_rounded, color: const Color(0xFFDC2626), label: 'Admin Debit'),
      'dmt' => (icon: Icons.swap_horiz_rounded, color: const Color(0xFF6366F1), label: 'Money Transfer'),
      'commission' => (icon: Icons.stars_rounded, color: const Color(0xFF10B981), label: 'Commission'),
      'refund' => (icon: Icons.replay_rounded, color: const Color(0xFF059669), label: 'Refund'),
      'aeps' => (icon: Icons.fingerprint_rounded, color: const Color(0xFF0F766E), label: 'AePS'),
      _ => (
          icon: isCredit ? Icons.arrow_downward_rounded : Icons.receipt_long_rounded,
          color: isCredit ? const Color(0xFF10B981) : const Color(0xFF2563EB),
          label: 'Transaction',
        ),
    };
  }
}

