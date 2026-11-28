// lib/core/widgets/transaction_logo_badge.dart
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../features/wallet/domain/models/wallet_transaction.dart';
import '../constants/transaction_assets.dart';

/// Fintech-style operator/service logo badge with cached Cloudinary image loading
/// and graceful fallback icon rendering when a logo URL is absent or fails to load.
class TransactionLogoBadge extends StatelessWidget {
  const TransactionLogoBadge({
    super.key,
    required this.transaction,
    this.size = 46,
    this.borderRadius = 14,
  });

  final WalletTransaction transaction;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final asset = TransactionAssets.resolve(transaction);

    Color statusTint = asset.accentColor;
    if (transaction.status == TransactionStatus.failed ||
        transaction.status == TransactionStatus.reversed) {
      statusTint = const Color(0xFFDC2626);
    } else if (transaction.status == TransactionStatus.pending ||
        transaction.status == TransactionStatus.processing) {
      statusTint = const Color(0xFFF59E0B);
    }

    final fallback = _FallbackIcon(
      icon: asset.fallbackIcon,
      color: statusTint,
      size: size * 0.48,
    );

    final hasUrl = asset.logoUrl != null && asset.logoUrl!.isNotEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: hasUrl ? Colors.white : statusTint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: hasUrl
              ? const Color(0xFFE2E8F0)
              : statusTint.withValues(alpha: 0.18),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? Padding(
              padding: EdgeInsets.all(asset.logoScale > 1.0 ? 0 : size * 0.14),
              child: Transform.scale(
                scale: asset.logoScale,
                child: CachedNetworkImage(
                  imageUrl: asset.logoUrl!,
                  fit: BoxFit.contain,
                  placeholder: (_, __) => fallback,
                  errorWidget: (_, __, ___) => fallback,
                ),
              ),
            )
          : Center(child: fallback),
    );
  }
}

class _FallbackIcon extends StatelessWidget {
  const _FallbackIcon({
    required this.icon,
    required this.color,
    required this.size,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(icon, color: color, size: size);
  }
}

