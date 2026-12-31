import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/route_names.dart';
import '../../../core/constants/transaction_assets.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/transaction_logo_badge.dart';
import '../../history/presentation/history_providers.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../../wallet/domain/models/wallet_transaction.dart';
import 'personal_contacts_provider.dart';
import 'personal_design_system.dart';
import 'personal_providers.dart';
import 'widgets/contact_picker_screen.dart';

class PersonalHomeScreen extends ConsumerWidget {
  const PersonalHomeScreen({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _onRefresh(WidgetRef ref) async {
    ref.invalidate(personalSavingsProvider);
    ref.invalidate(currentPlanProvider);
    ref.invalidate(frequentNumbersProvider);
    await Future.wait([
      ref.read(personalSavingsProvider.future).catchError(
            (_) => PersonalSavings(
              lifetimeSavings: 0,
              monthlySavings: 0,
              previousMonthSavings: 0,
              totalCompletedCount: 0,
            ),
          ),
      ref.read(currentPlanProvider.future).catchError((_) => null),
      ref.read(personalContactsProvider.notifier).refreshContacts(),
      ref.read(historyTransactionsProvider.notifier).syncAuthoritative(clearCache: false),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final userName = (user?.name.trim().isNotEmpty == true) ? user!.name.trim() : 'Friend';
    final unreadCount = ref.watch(unreadNotificationsCountProvider);

    return Scaffold(
      backgroundColor: PersonalTheme.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: PersonalTheme.primary,
          onRefresh: () => _onRefresh(ref),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // A. Responsive Header with 2-line full name support
              SliverToBoxAdapter(
                child: Container(
                  decoration: const BoxDecoration(
                    color: PersonalTheme.surface,
                    border: Border(bottom: BorderSide(color: PersonalTheme.divider)),
                  ),
                  padding: const EdgeInsets.fromLTRB(
                    PersonalTheme.pagePadding,
                    14,
                    10,
                    14,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => context.go(RouteNames.profile),
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: PersonalTheme.primarySoft,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _initials(userName),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: PersonalTheme.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _greeting(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w400,
                                color: PersonalTheme.textSecondary,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              userName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 20.5,
                                fontWeight: FontWeight.w700,
                                color: PersonalTheme.textPrimary,
                                height: 1.22,
                              ),
                            ),
                            const SizedBox(height: 3),
                            const Text(
                              'Personal Account',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: PersonalTheme.primary,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: () => context.push(RouteNames.notifications),
                        tooltip: 'Notifications',
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        icon: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(
                              Icons.notifications_none_rounded,
                              size: 24,
                              color: PersonalTheme.textPrimary,
                            ),
                            if (unreadCount > 0)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    unreadCount > 9 ? '9+' : '$unreadCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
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

              const SliverToBoxAdapter(child: SizedBox(height: PersonalTheme.spaceLg)),

              // B. Primary Actions: Recharge & Pay Bills
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: PersonalTheme.pagePadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PersonalSectionHeader(title: 'Recharge & Pay Bills'),
                      SizedBox(height: PersonalTheme.spaceMd),
                      _PrimaryServicesGrid(),
                    ],
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: PersonalTheme.spaceXl)),

              // C. Current Plan
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: PersonalTheme.pagePadding),
                  child: _CompactCurrentPlanCard(),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: PersonalTheme.spaceXl)),

              // D. Secondary: Frequently Contacted / Recent Contacts
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: PersonalTheme.pagePadding),
                  child: _RecentContactsSection(),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: PersonalTheme.spaceXl)),

              // E. Supporting: My Savings
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: PersonalTheme.pagePadding),
                  child: _CompactSavingsCard(),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: PersonalTheme.spaceXl)),

              // F. Supporting: Recent Transactions
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: PersonalTheme.pagePadding),
                  child: _PersonalRecentTransactions(),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 108)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimaryServicesGrid extends StatelessWidget {
  const _PrimaryServicesGrid();

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        title: 'Mobile Recharge',
        subtitle: 'Prepaid plans',
        icon: Icons.smartphone_rounded,
        color: PersonalTheme.primary,
        bg: PersonalTheme.primarySoft,
        onTap: () => context.push(RouteNames.mobileRecharge),
      ),
      (
        title: 'Postpaid Bill',
        subtitle: 'Monthly bill',
        icon: Icons.receipt_long_rounded,
        color: PersonalTheme.savingsAccent,
        bg: const Color(0xFFF0FDFA),
        onTap: () => context.push('${RouteNames.mobileRecharge}?type=postpaid'),
      ),
      (
        title: 'DTH Recharge',
        subtitle: 'TV & dish',
        icon: Icons.tv_rounded,
        color: const Color(0xFFB45309),
        bg: const Color(0xFFFFFBEB),
        onTap: () => context.push(RouteNames.dthRecharge),
      ),
      (
        title: 'Electricity Bill',
        subtitle: 'Power bill',
        icon: Icons.bolt_rounded,
        color: const Color(0xFF6D28D9),
        bg: const Color(0xFFF5F3FF),
        onTap: () => context.push(
          RouteNames.bbpsStateSelection.replaceAll(':category', 'electricity'),
        ),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.62,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        return Material(
          color: PersonalTheme.surface,
          borderRadius: BorderRadius.circular(PersonalTheme.radiusMd),
          child: InkWell(
            onTap: item.onTap,
            borderRadius: BorderRadius.circular(PersonalTheme.radiusMd),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(PersonalTheme.radiusMd),
                border: Border.all(color: PersonalTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: item.bg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(item.icon, color: item.color, size: 20),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: PersonalTheme.textMuted,
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: PersonalTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PersonalTheme.caption,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RecentContactsSection extends ConsumerWidget {
  const _RecentContactsSection();

  String? _logoUrlFor(String operatorCode, String operatorName) {
    final combined = '${operatorCode.toLowerCase()} ${operatorName.toLowerCase()}';
    if (combined.contains('jio') || combined == 'rc' || combined == 'jo') {
      return TransactionAssets.operatorLogoUrls['jio'];
    }
    if (combined.contains('airtel')) return TransactionAssets.operatorLogoUrls['airtel'];
    if (combined.contains('vi') || combined.contains('vodafone') || combined.contains('idea')) {
      return TransactionAssets.operatorLogoUrls['vi'];
    }
    if (combined.contains('bsnl')) return TransactionAssets.operatorLogoUrls['bsnl'];
    return null;
  }

  void _startRecharge(BuildContext context, PersonalRecentContact item) {
    context.push(
      RouteNames.mobileRecharge,
      extra: {
        'phoneNumber': item.mobileNumber,
        'operatorName': item.operatorName,
        'operatorCode': item.operatorCode,
        'circleCode': item.circleCode,
      },
    );
  }

  Future<void> _openContactSearch(BuildContext context, WidgetRef ref) async {
    final picked = await ensureContactsAccessAndPick(context, ref);
    if (picked == null || !context.mounted) return;
    context.push(
      RouteNames.mobileRecharge,
      extra: {
        'phoneNumber': picked.phoneNumber,
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contactsState = ref.watch(personalContactsProvider);
    final recentContacts = ref.watch(personalRecentContactsProvider);
    final showPermissionPrompt = !contactsState.isGranted &&
        contactsState.permission != ContactPermissionState.unsupported;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Recent Contacts',
                style: PersonalTheme.sectionTitle,
              ),
            ),
            TextButton.icon(
              onPressed: () => _openContactSearch(context, ref),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                foregroundColor: PersonalTheme.primary,
              ),
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text(
                'Search Contacts',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (showPermissionPrompt) ...[
          const SizedBox(height: 6),
          PersonalSurface(
            color: PersonalTheme.primarySoft,
            borderColor: PersonalTheme.primaryBorder,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.contacts_rounded, color: PersonalTheme.primary, size: 22),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Allow contacts to see names and pick numbers without typing.',
                    style: PersonalTheme.itemSubtitle,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => _openContactSearch(context, ref),
                  style: FilledButton.styleFrom(
                    backgroundColor: PersonalTheme.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Allow Contacts',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (recentContacts.isEmpty)
          PersonalSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.history_rounded, color: PersonalTheme.textMuted, size: 20),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Your recently recharged contacts will appear here.',
                    style: PersonalTheme.itemSubtitle,
                  ),
                ),
                TextButton(
                  onPressed: () => _openContactSearch(context, ref),
                  child: const Text('Browse', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          )
        else ...[
          PersonalSurface(
            padding: EdgeInsets.zero,
            child: Column(
              children: List.generate(recentContacts.take(4).length, (index) {
                final visible = recentContacts.take(4).toList();
                final item = visible[index];
                final logoUrl = _logoUrlFor(item.operatorCode, item.operatorName);

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: PersonalTheme.background,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: PersonalTheme.border),
                            ),
                            child: logoUrl != null
                                ? CachedNetworkImage(
                                    imageUrl: logoUrl,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, __, ___) => Center(
                                      child: Text(
                                        item.initials,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: PersonalTheme.primary,
                                        ),
                                      ),
                                    ),
                                  )
                                : Center(
                                    child: Text(
                                      item.initials,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: PersonalTheme.primary,
                                      ),
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PersonalTheme.itemTitle,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.operatorName.isNotEmpty
                                      ? '${item.mobileNumber} • ${item.operatorName}'
                                      : item.mobileNumber,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PersonalTheme.itemSubtitle,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 38,
                            child: FilledButton.tonal(
                              onPressed: () => _startRecharge(context, item),
                              style: FilledButton.styleFrom(
                                backgroundColor: PersonalTheme.primarySoft,
                                foregroundColor: PersonalTheme.primary,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: const Text(
                                'Recharge',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (index < visible.length - 1)
                      const Divider(height: 1, color: PersonalTheme.divider),
                  ],
                );
              }),
            ),
          ),
          if (recentContacts.length > 4 || contactsState.isGranted)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _openContactSearch(context, ref),
                style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
                child: const Text(
                  'View All Contacts →',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _CompactSavingsCard extends ConsumerWidget {
  const _CompactSavingsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savingsAsync = ref.watch(personalSavingsProvider);

    return savingsAsync.when(
      loading: () => const SkeletonBox(width: double.infinity, height: 96, borderRadius: 14),
      error: (_, __) => const SizedBox.shrink(),
      data: (savings) {
        return PersonalSurface(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.savings_outlined, color: PersonalTheme.savingsAccent, size: 20),
                      SizedBox(width: 8),
                      Text('My Savings', style: PersonalTheme.supportingTitle),
                    ],
                  ),
                  TextButton(
                    onPressed: () => context.push(RouteNames.personalBenefits),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'View Savings',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _SavingsMetric(
                      label: 'Total Saved',
                      value: CurrencyFormatter.fromPaise((savings.lifetimeSavings * 100).round()),
                      highlight: true,
                    ),
                  ),
                  Expanded(
                    child: _SavingsMetric(
                      label: 'This Month',
                      value: CurrencyFormatter.fromPaise((savings.monthlySavings * 100).round()),
                    ),
                  ),
                  Expanded(
                    child: _SavingsMetric(
                      label: 'Last Month',
                      value: CurrencyFormatter.fromPaise((savings.previousMonthSavings * 100).round()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Discounts earned on your recharges & bills',
                style: PersonalTheme.caption,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SavingsMetric extends StatelessWidget {
  const _SavingsMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: PersonalTheme.caption),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: highlight ? 16.5 : 15,
            fontWeight: FontWeight.w800,
            color: highlight ? PersonalTheme.savingsAccent : PersonalTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _CompactCurrentPlanCard extends ConsumerWidget {
  const _CompactCurrentPlanCard();

  String? _logoUrlFor(String operatorCode, String operatorName) {
    final combined = '${operatorCode.toLowerCase()} ${operatorName.toLowerCase()}';
    if (combined.contains('jio') || combined == 'rc' || combined == 'jo') {
      return TransactionAssets.operatorLogoUrls['jio'];
    }
    if (combined.contains('airtel')) return TransactionAssets.operatorLogoUrls['airtel'];
    if (combined.contains('vi') || combined.contains('vodafone') || combined.contains('idea')) {
      return TransactionAssets.operatorLogoUrls['vi'];
    }
    if (combined.contains('bsnl')) return TransactionAssets.operatorLogoUrls['bsnl'];
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(currentPlanProvider);

    return planAsync.when(
      loading: () => const SkeletonBox(width: double.infinity, height: 112, borderRadius: 14),
      error: (_, __) => const SizedBox.shrink(),
      data: (plan) {
        final hasPlanData = plan != null &&
            plan.cardType != 'NO_PLAN' &&
            (plan.cardType == 'PLAN_STATUS' ||
                plan.validity != null ||
                plan.expiryDate != null ||
                plan.daysRemaining != null ||
                plan.amount > 0);

        if (!hasPlanData) {
          return PersonalSurface(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: PersonalTheme.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.sim_card_outlined, color: PersonalTheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your Current Plan', style: PersonalTheme.supportingTitle),
                      SizedBox(height: 2),
                      Text(
                        'No active recharge plan found',
                        style: PersonalTheme.itemSubtitle,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => context.push(RouteNames.mobileRecharge),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
                  child: const Text(
                    'View Plans',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          );
        }

        final isExpired = plan.colorState == 'EXPIRED';
        final isRed = plan.colorState == 'RED';
        final isAmber = plan.colorState == 'AMBER';

        final Color statusColor = (isExpired || isRed)
            ? const Color(0xFFDC2626)
            : isAmber
                ? const Color(0xFFB45309)
                : const Color(0xFF15803D);
        final Color statusBg = (isExpired || isRed)
            ? const Color(0xFFFEE2E2)
            : isAmber
                ? const Color(0xFFFEF3C7)
                : const Color(0xFFDCFCE7);
        final String statusLabel = isExpired ? 'Expired' : 'Active Plan';

        final validityParts = <String>[];
        if (plan.validity != null && plan.validity!.trim().isNotEmpty) {
          validityParts.add(plan.validity!.trim());
        } else if (plan.daysRemaining != null) {
          validityParts.add('${plan.daysRemaining} days left');
        }
        if (plan.expiryDate != null && plan.expiryDate!.trim().isNotEmpty) {
          final parsedExp = DateTime.tryParse(plan.expiryDate!.trim());
          final formattedExp = parsedExp != null
              ? DateFormat('dd MMM yyyy').format(parsedExp.toLocal())
              : plan.expiryDate!.trim();
          validityParts.add('Valid till $formattedExp');
        }
        final validityText = validityParts.join(' • ');
        final logoUrl = _logoUrlFor(plan.operatorCode, plan.operatorName);

        return PersonalSurface(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Text('Your Current Plan', style: PersonalTheme.supportingTitle),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              statusLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: () => context.push(RouteNames.mobileRecharge),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'View Details',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: PersonalTheme.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: PersonalTheme.border),
                    ),
                    child: logoUrl != null
                        ? CachedNetworkImage(
                            imageUrl: logoUrl,
                            fit: BoxFit.contain,
                            errorWidget: (_, __, ___) => const Icon(
                              Icons.sim_card_rounded,
                              color: PersonalTheme.primary,
                              size: 20,
                            ),
                          )
                        : const Icon(Icons.sim_card_rounded, color: PersonalTheme.primary, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan.operatorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PersonalTheme.itemTitle,
                        ),
                        if (plan.mobileNumber.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            plan.mobileNumber,
                            style: PersonalTheme.itemSubtitle,
                          ),
                        ],
                        if (validityText.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            validityText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PersonalTheme.caption,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.fromPaise((plan.amount * 100).round()),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: PersonalTheme.textPrimary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PersonalRecentTransactions extends ConsumerWidget {
  const _PersonalRecentTransactions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txnsAsync = ref.watch(historyTransactionsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PersonalSectionHeader(
          title: 'Recent Transactions',
          isSupporting: true,
          actionLabel: 'View All',
          onActionTap: () => context.go(RouteNames.transactionHistory),
        ),
        const SizedBox(height: 6),
        txnsAsync.when(
          loading: () => const SkeletonBox(width: double.infinity, height: 140, borderRadius: 14),
          error: (_, __) => const SizedBox.shrink(),
          data: (list) {
            final recent = list.take(3).toList();
            if (recent.isEmpty) {
              return const PersonalSurface(
                child: Text(
                  'No transactions yet. Your recharges and bill payments will appear here.',
                  style: PersonalTheme.itemSubtitle,
                ),
              );
            }

            return PersonalSurface(
              padding: EdgeInsets.zero,
              child: Column(
                children: List.generate(recent.length, (index) {
                  final txn = recent[index];
                  final status = txn.status;
                  final Color statusColor = status == TransactionStatus.success
                      ? const Color(0xFF15803D)
                      : status == TransactionStatus.pending || status == TransactionStatus.processing
                          ? const Color(0xFFB45309)
                          : const Color(0xFFDC2626);
                  final Color statusBg = status == TransactionStatus.success
                      ? const Color(0xFFDCFCE7)
                      : status == TransactionStatus.pending || status == TransactionStatus.processing
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFFFEE2E2);
                  final IconData statusIcon = status == TransactionStatus.success
                      ? Icons.check_circle_rounded
                      : status == TransactionStatus.pending || status == TransactionStatus.processing
                          ? Icons.schedule_rounded
                          : Icons.cancel_rounded;
                  final String statusLabel = status == TransactionStatus.success
                      ? 'Success'
                      : status == TransactionStatus.pending || status == TransactionStatus.processing
                          ? 'Pending'
                          : 'Failed';

                  return Column(
                    children: [
                      InkWell(
                        onTap: () => context.go(
                          '${RouteNames.transactionHistory}/detail/${txn.id}',
                          extra: txn,
                        ),
                        borderRadius: BorderRadius.circular(PersonalTheme.radiusMd),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              TransactionLogoBadge(transaction: txn, size: 40),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      txn.operatorName.isNotEmpty
                                          ? txn.operatorName
                                          : txn.transactionTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PersonalTheme.itemTitle,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${txn.customerIdentifier} • ${DateFormat('dd MMM, hh:mm a').format(txn.createdAt)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PersonalTheme.caption,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    CurrencyFormatter.fromPaise(txn.amountPaise),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: PersonalTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: statusBg,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(statusIcon, size: 12, color: statusColor),
                                        const SizedBox(width: 3),
                                        Text(
                                          statusLabel,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: statusColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (index < recent.length - 1)
                        const Divider(height: 1, color: PersonalTheme.divider),
                    ],
                  );
                }),
              ),
            );
          },
        ),
      ],
    );
  }
}
