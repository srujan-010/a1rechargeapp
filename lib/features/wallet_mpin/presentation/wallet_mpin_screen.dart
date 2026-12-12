import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_theme.dart';
import '../../../core/utils/app_navigation.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_button.dart';
import '../providers/wallet_mpin_provider.dart';
import 'verify_mpin_dialog.dart';

class WalletMpinScreen extends ConsumerWidget {
  const WalletMpinScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mpinState = ref.watch(walletMpinProvider);
    if (!mpinState.isConfigConfirmed && !mpinState.isConfigLoading && mpinState.error == null) {
      Future.microtask(() => ref.read(walletMpinProvider.notifier).fetchStatus());
    }
    final bool isConfigured = mpinState.walletMpinConfigured ?? false;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Wallet MPIN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => AppNavigation.pop(context, fallbackRoute: RouteNames.profileView),
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.pagePadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Wallet MPIN Status Card
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isConfigured ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isConfigured ? Icons.verified_user_rounded : Icons.payment_outlined,
                        size: 40,
                        color: isConfigured ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      isConfigured ? 'Wallet MPIN Active' : 'Wallet MPIN Not Configured',
                      style: AppTextTheme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      isConfigured
                          ? 'Your ${mpinState.walletMpinLength}-digit Wallet MPIN is active and authorizing your wallet transactions & debits.'
                          : 'Set up a 4-digit or 6-digit Wallet MPIN to securely authorize wallet payments.',
                      textAlign: TextAlign.center,
                      style: AppTextTheme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: isConfigured
                                ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                                : const Color(0xFFD97706).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isConfigured ? '✓ Wallet MPIN Configured' : 'Setup Required',
                            style: TextStyle(
                              color: isConfigured
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFFD97706),
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (isConfigured)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.primaryBlue.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'MPIN Length: ${mpinState.walletMpinLength} Digits',
                              style: const TextStyle(
                                color: AppColors.primaryBlue,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppSpacing.lg),

              // Actions List
              if (isConfigured) ...[
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.lock_reset, color: AppColors.primaryBlue),
                        title: const Text('Change Wallet MPIN', style: TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('Update your ${mpinState.walletMpinLength}-digit payment MPIN (or switch 4/6 digits)'),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => context.push(RouteNames.changeMpin),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore, color: AppColors.primaryBlue),
                        title: const Text('Forgot / Reset Wallet MPIN', style: TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: const Text('Reset your payment MPIN via Mobile OTP'),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => context.push(RouteNames.forgotMpin),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: mpinState.biometricPaymentEnabled
                              ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                              : const Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.fingerprint_rounded,
                          color: mpinState.biometricPaymentEnabled
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF64748B),
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Biometric Payment Auth',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: mpinState.biometricPaymentEnabled
                                        ? const Color(0xFF16A34A).withValues(alpha: 0.12)
                                        : const Color(0xFFE2E8F0),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    mpinState.biometricPaymentEnabled ? 'Enabled' : 'Disabled',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: mpinState.biometricPaymentEnabled
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Use fingerprint or face to authorize wallet payments. Wallet MPIN fallback is always available.',
                              style: AppTextTheme.textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      mpinState.isBiometricProcessing
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            )
                          : Switch.adaptive(
                              value: mpinState.biometricPaymentEnabled,
                              activeThumbColor: const Color(0xFF16A34A),
                              onChanged: (value) async {
                                final notifier = ref.read(walletMpinProvider.notifier);
                                if (value) {
                                  final mpin = await VerifyMpinDialog.show(
                                    context,
                                    amount: '',
                                    title: 'Verify Wallet MPIN',
                                    subtitle:
                                        'Enter your ${mpinState.walletMpinLength}-digit MPIN to enable biometric payment',
                                    verifyWithServer: false,
                                  );
                                  if (mpin == null || !context.mounted) return;
                                  final ok = await notifier.enableBiometricPayment(mpin);
                                  if (!context.mounted) return;
                                  final latest = ref.read(walletMpinProvider);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Biometric payment authentication enabled'
                                            : (latest.error ?? 'Failed to enable biometric payment'),
                                      ),
                                    ),
                                  );
                                } else {
                                  final ok = await notifier.disableBiometricPayment();
                                  if (!context.mounted) return;
                                  final latest = ref.read(walletMpinProvider);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Biometric payment authentication disabled'
                                            : (latest.error ?? 'Failed to disable biometric payment'),
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                    ],
                  ),
                ),
              ] else ...[
                AppButton(
                  label: 'Set Up Wallet MPIN',
                  onPressed: () => context.push(RouteNames.createMpin),
                ),
              ],

              const SizedBox(height: AppSpacing.xl),

              // Advisory Card
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, color: Color(0xFF64748B), size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Security Tip: Wallet MPIN is required ONLY to authorize payments from your A1 Recharge wallet. It cannot unlock the application.',
                        style: AppTextTheme.textTheme.bodySmall?.copyWith(
                          color: const Color(0xFF64748B),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
