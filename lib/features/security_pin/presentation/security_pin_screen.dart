import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_theme.dart';
import '../../../core/utils/app_navigation.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_button.dart';
import '../providers/security_pin_provider.dart';

class SecurityPinScreen extends ConsumerWidget {
  const SecurityPinScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinState = ref.watch(securityPinProvider);
    final bool isConfigured = pinState.securityPinConfigured ?? false;
    final bool isEnabled = isConfigured && (pinState.securityPinEnabled ?? true);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Security PIN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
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
              // Security Status Card
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: !isConfigured
                            ? const Color(0xFFFEF3C7)
                            : (isEnabled ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9)),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        !isConfigured
                            ? Icons.shield_outlined
                            : (isEnabled ? Icons.verified_user_rounded : Icons.lock_open_rounded),
                        size: 40,
                        color: !isConfigured
                            ? const Color(0xFFD97706)
                            : (isEnabled ? const Color(0xFF16A34A) : const Color(0xFF64748B)),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      !isConfigured
                          ? 'Security PIN Not Configured'
                          : (isEnabled ? 'Security PIN Enabled' : 'Security PIN Disabled'),
                      style: AppTextTheme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      !isConfigured
                          ? 'Set up a 6-digit Security PIN to protect access to your A1 Recharge account.'
                          : (isEnabled
                              ? 'Your 6-digit Security PIN protects access to your A1 Recharge account.'
                              : 'Security PIN protection is currently turned off. Your saved PIN is preserved.'),
                      textAlign: TextAlign.center,
                      style: AppTextTheme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: !isConfigured
                            ? const Color(0xFFD97706).withValues(alpha: 0.1)
                            : (isEnabled
                                ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                                : const Color(0xFF64748B).withValues(alpha: 0.1)),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        !isConfigured
                            ? 'Setup Required'
                            : (isEnabled ? 'Status: Enabled' : 'Status: Disabled'),
                        style: TextStyle(
                          color: !isConfigured
                              ? const Color(0xFFD97706)
                              : (isEnabled ? const Color(0xFF16A34A) : const Color(0xFF64748B)),
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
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
                      SwitchListTile(
                        secondary: Icon(
                          isEnabled ? Icons.security : Icons.gpp_maybe_outlined,
                          color: isEnabled ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                        ),
                        title: const Text(
                          'Security PIN Protection',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          isEnabled
                              ? 'Require 6-digit PIN when opening app'
                              : 'Turn ON to require PIN on app startup',
                        ),
                        value: isEnabled,
                        activeColor: const Color(0xFF16A34A),
                        onChanged: pinState.isLoading
                            ? null
                            : (bool turnOn) async {
                                if (turnOn) {
                                  final ok = await ref
                                      .read(securityPinProvider.notifier)
                                      .toggleSecurityPin(enabled: true);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          ok
                                              ? 'Security PIN protection enabled'
                                              : (ref.read(securityPinProvider).errorMessage ??
                                                  'Failed to enable Security PIN'),
                                        ),
                                        backgroundColor: ok ? const Color(0xFF16A34A) : AppColors.error,
                                      ),
                                    );
                                  }
                                } else {
                                  // Require existing 6-digit PIN verification to turn OFF
                                  final disabled = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => const _DisableSecurityPinDialog(),
                                  );
                                  if (disabled == true && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Security PIN protection disabled'),
                                        backgroundColor: Color(0xFF475569),
                                      ),
                                    );
                                  }
                                }
                              },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.lock_reset, color: AppColors.primaryBlue),
                        title: const Text('Change Security PIN', style: TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: const Text('Update your existing 6-digit PIN'),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => context.push(RouteNames.changeSecurityPin),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore, color: AppColors.primaryBlue),
                        title: const Text('Forgot / Reset Security PIN', style: TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: const Text('Reset your Security PIN via Mobile OTP'),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => context.push(RouteNames.forgotSecurityPin),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                AppButton(
                  label: 'Set Up Security PIN',
                  onPressed: () => context.push(RouteNames.createSecurityPin),
                ),
              ],

              const SizedBox(height: AppSpacing.xl),

              // Security Advisory Card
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
                        'Security Tip: Never share your Security PIN or Wallet MPIN with anyone, including A1 Recharge support representatives.',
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

class _DisableSecurityPinDialog extends ConsumerStatefulWidget {
  const _DisableSecurityPinDialog();

  @override
  ConsumerState<_DisableSecurityPinDialog> createState() => _DisableSecurityPinDialogState();
}

class _DisableSecurityPinDialogState extends ConsumerState<_DisableSecurityPinDialog> {
  final _pinController = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinController.text.trim();
    if (pin.length != 6) {
      setState(() => _error = 'Please enter your 6-digit Security PIN.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final ok = await ref
        .read(securityPinProvider.notifier)
        .toggleSecurityPin(enabled: false, pin: pin);

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = ref.read(securityPinProvider).errorMessage ?? 'Incorrect Security PIN.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'Disable Security PIN',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Enter your existing 6-digit Security PIN to disable Security PIN protection. Your saved PIN will be preserved.',
            style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            autofocus: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Current 6-digit Security PIN',
              counterText: '',
              errorText: _error,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onSubmitted: (_) => _submitting ? null : _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Verify & Disable'),
        ),
      ],
    );
  }
}
