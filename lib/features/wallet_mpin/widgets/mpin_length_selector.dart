import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// Validates a Wallet MPIN string against [expectedLength] (4 or 6).
/// Preserves leading zeros and never converts to an integer.
String? validateWalletMpin(String mpin, int expectedLength) {
  if (expectedLength != 4 && expectedLength != 6) {
    return 'MPIN length must be 4 or 6 digits';
  }
  if (mpin.length != expectedLength || !RegExp(r'^\d+$').hasMatch(mpin)) {
    return 'Enter exactly $expectedLength digits';
  }
  if (RegExp('^(\\d)\\1{${expectedLength - 1}}\$').hasMatch(mpin)) {
    final sample = '1' * expectedLength;
    return 'Avoid repeated digits (e.g. $sample)';
  }

  var asc = true;
  var desc = true;
  for (var i = 1; i < mpin.length; i++) {
    final curr = int.parse(mpin[i]);
    final prev = int.parse(mpin[i - 1]);
    if (curr != prev + 1) asc = false;
    if (curr != prev - 1) desc = false;
  }
  if (asc || desc) {
    final sample = expectedLength == 4 ? '1234' : '123456';
    return 'Avoid sequential digits (e.g. $sample)';
  }
  return null;
}

class MpinLengthSelector extends StatelessWidget {
  const MpinLengthSelector({
    super.key,
    required this.selectedLength,
    required this.onChanged,
    this.title = 'Choose Your Wallet MPIN Length',
  });

  final int selectedLength;
  final ValueChanged<int> onChanged;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _LengthOptionChip(
                label: '4-Digit MPIN',
                subtitle: 'Quick & secure',
                selected: selectedLength == 4,
                onTap: () => onChanged(4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LengthOptionChip(
                label: '6-Digit MPIN',
                subtitle: 'Extra security',
                selected: selectedLength == 6,
                onTap: () => onChanged(6),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LengthOptionChip extends StatelessWidget {
  const _LengthOptionChip({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryBlue.withValues(alpha: 0.08)
              : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primaryBlue : AppColors.divider,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppColors.primaryBlue : AppColors.textSecondary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? AppColors.primaryBlue
                          : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

