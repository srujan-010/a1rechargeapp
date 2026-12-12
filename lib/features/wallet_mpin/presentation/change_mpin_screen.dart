import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pinput/pinput.dart';
import '../../../core/theme/app_colors.dart';
import '../providers/wallet_mpin_provider.dart';
import '../widgets/mpin_length_selector.dart';

class ChangeMpinScreen extends ConsumerStatefulWidget {
  const ChangeMpinScreen({super.key});

  @override
  ConsumerState<ChangeMpinScreen> createState() => _ChangeMpinScreenState();
}

class _ChangeMpinScreenState extends ConsumerState<ChangeMpinScreen> {
  final _currentPinController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  late int _newMpinLength;
  String? _currentPinError;
  String? _newPinError;
  String? _confirmPinError;

  @override
  void initState() {
    super.initState();
    _newMpinLength = ref.read(walletMpinProvider).walletMpinLength;
  }

  @override
  void dispose() {
    _currentPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  void _onNewLengthChanged(int length) {
    if (_newMpinLength == length) return;
    setState(() {
      _newMpinLength = length;
      _newPinError = null;
      _confirmPinError = null;
      _newPinController.clear();
      _confirmPinController.clear();
    });
  }

  void _submit() async {
    final currentLength = ref.read(walletMpinProvider).walletMpinLength;
    setState(() {
      _currentPinError = _currentPinController.text.length != currentLength
          ? 'Enter your $currentLength-digit current MPIN'
          : null;
      _newPinError = validateWalletMpin(_newPinController.text, _newMpinLength);
      _confirmPinError = _newPinController.text != _confirmPinController.text
          ? 'MPINs do not match'
          : null;
    });

    if (_currentPinError != null ||
        _newPinError != null ||
        _confirmPinError != null) {
      return;
    }

    final success = await ref.read(walletMpinProvider.notifier).changeMpin(
          _currentPinController.text,
          _newPinController.text,
          newMpinLength: _newMpinLength,
        );

    if (success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wallet MPIN changed successfully!')),
      );
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(walletMpinProvider);
    if (!state.isConfigConfirmed) {
      if (!state.isConfigLoading && state.error == null) {
        Future.microtask(() => ref.read(walletMpinProvider.notifier).fetchStatus());
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Change MPIN')),
        body: Center(
          child: state.isConfigLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to load Wallet MPIN configuration.'),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => ref.read(walletMpinProvider.notifier).fetchStatus(),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
        ),
      );
    }
    final currentLength = state.confirmedMpinLength!;

    final defaultPinTheme = PinTheme(
      width: 45,
      height: 55,
      textStyle: const TextStyle(fontSize: 20, color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.divider),
        borderRadius: BorderRadius.circular(8),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Change MPIN'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Current MPIN ($currentLength-Digit)',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Pinput(
                key: ValueKey('current_mpin_$currentLength'),
                length: currentLength,
                controller: _currentPinController,
                defaultPinTheme: defaultPinTheme,
                obscureText: true,
                obscuringCharacter: '●',
                errorText: _currentPinError,
                forceErrorState: _currentPinError != null,
                onChanged: (_) {
                  if (_currentPinError != null) {
                    setState(() => _currentPinError = null);
                  }
                },
              ),
              const SizedBox(height: 28),

              MpinLengthSelector(
                title: 'New Wallet MPIN Length',
                selectedLength: _newMpinLength,
                onChanged: _onNewLengthChanged,
              ),
              const SizedBox(height: 24),

              Text(
                'New MPIN ($_newMpinLength-Digit)',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Pinput(
                key: ValueKey('new_mpin_$_newMpinLength'),
                length: _newMpinLength,
                controller: _newPinController,
                defaultPinTheme: defaultPinTheme,
                obscureText: true,
                obscuringCharacter: '●',
                errorText: _newPinError,
                forceErrorState: _newPinError != null,
                onChanged: (v) {
                  if (_newPinError != null) setState(() => _newPinError = null);
                },
              ),
              const SizedBox(height: 28),

              const Text('Confirm New MPIN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 12),
              Pinput(
                key: ValueKey('confirm_mpin_$_newMpinLength'),
                length: _newMpinLength,
                controller: _confirmPinController,
                defaultPinTheme: defaultPinTheme,
                obscureText: true,
                obscuringCharacter: '●',
                errorText: _confirmPinError,
                forceErrorState: _confirmPinError != null,
                onChanged: (v) {
                  if (_confirmPinError != null) setState(() => _confirmPinError = null);
                },
              ),
              
              if (state.error != null) ...[
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: AppColors.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.error!,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              
              const SizedBox(height: 48),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: state.isLoading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryBlue,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: state.isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text('Change MPIN', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
