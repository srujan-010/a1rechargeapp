import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_theme.dart';
import '../../../core/widgets/empty_state_widget.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../models/mobile_plan.dart';
import 'recharge_providers.dart';

import '../../../core/constants/route_names.dart';
import '../../../core/utils/app_navigation.dart';

class PlanSelectionScreen extends ConsumerStatefulWidget {
  const PlanSelectionScreen({super.key});

  @override
  ConsumerState<PlanSelectionScreen> createState() => _PlanSelectionScreenState();
}

class _PlanSelectionScreenState extends ConsumerState<PlanSelectionScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rechargeFlowProvider);
    
    if (state.operator == null || state.circle == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Select Plan'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => AppNavigation.pop(context, fallbackRoute: RouteNames.mobileRecharge),
          ),
        ),
        body: const Center(child: Text('Operator and Circle not selected.')),
      );
    }

    final opCode = (state.operator!.shortCode != null && state.operator!.shortCode!.isNotEmpty) ? state.operator!.shortCode! : state.operator!.id;
    final circleCode = state.circle!.code.isNotEmpty ? state.circle!.code : state.circle!.id;
    final providerParam = (operatorId: opCode, circle: circleCode, serviceType: state.operator!.type.name);
    final plansAsync = ref.watch(plansProvider(providerParam));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Select Plan'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => AppNavigation.pop(context, fallbackRoute: RouteNames.mobileRecharge),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(90),
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.pagePadding, vertical: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined, size: 16, color: AppColors.primaryBlue),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      '${state.operator!.name} - ${state.circle!.state}',
                      style: AppTextTheme.textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search ₹399, 2GB/day, Hotstar...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty ? IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    ) : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.all(AppSpacing.sm),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val.toLowerCase().trim();
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      body: plansAsync.when(
        loading: () => const ListSkeleton(count: 8),
        error: (e, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Could not load plans: $e', textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton(
                onPressed: () => ref.refresh(plansProvider(providerParam)),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (categories) {
          final allPlans = categories.expand((c) => c.plans).where((p) => p.isActive).toList();
          
          final filteredPlans = allPlans.where((p) {
            if (_searchQuery.isEmpty) return true;
            final parsed = p.parsedDetails;
            return (p.desc ?? '').toLowerCase().contains(_searchQuery) ||
                   (p.rs ?? '').contains(_searchQuery) ||
                   (p.validity ?? '').toLowerCase().contains(_searchQuery) ||
                   (parsed.calls ?? '').toLowerCase().contains(_searchQuery) ||
                   (parsed.data ?? '').toLowerCase().contains(_searchQuery) ||
                   (parsed.sms ?? '').toLowerCase().contains(_searchQuery);
          }).toList();

          if (filteredPlans.isEmpty) {
            return const EmptyStateWidget(
              title: 'No plans found',
              description: 'Try adjusting your search criteria.',
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              return ref.refresh(plansProvider(providerParam));
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(AppSpacing.sm),
              itemCount: filteredPlans.length,
              itemBuilder: (context, index) {
                return _PlanTile(plan: filteredPlans[index]);
              },
            ),
          );
        },
      ),
    );
  }
}

class _PlanTile extends ConsumerWidget {
  const _PlanTile({required this.plan});
  final MobilePlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = plan.parsedDetails;

    String col1Label = 'DATA';
    String col1Value = parsed.data ?? '—';

    if (parsed.isTopUp && parsed.topUp != null) {
      col1Label = 'TOP UP';
      col1Value = parsed.topUp!.startsWith('Rs') || parsed.topUp!.startsWith('₹')
          ? parsed.topUp!
          : '₹${parsed.topUp}';
    } else if (parsed.data == null && parsed.calls != null) {
      col1Label = 'CALLS';
      col1Value = parsed.calls!;
    }

    final col2Value = parsed.validityDisplay.isNotEmpty ? parsed.validityDisplay : '—';

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () {
          ref.read(rechargeFlowProvider.notifier).setPlan(plan);
          Navigator.pop(context);
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Price and arrow
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '₹${plan.rs ?? "0"}',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 14,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (parsed.isTopUp) ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TALKTIME',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      parsed.talktimeDisplay ?? (parsed.topUp ?? '—'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ] else ...[
                // DATA & VALIDITY Columns
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            col1Label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            col1Value,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 28,
                      width: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      color: const Color(0xFFE2E8F0),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'VALIDITY',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            col2Value,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // Secondary: Calls & SMS
                if (parsed.calls != null || parsed.sms != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (parsed.calls != null) parsed.calls!,
                      if (parsed.sms != null) parsed.sms!,
                    ].join('  •  '),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF475569),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],

              // Benefits
              if (parsed.benefits.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: parsed.benefits.take(3).map((b) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFF3E8FF), borderRadius: BorderRadius.circular(4)),
                    child: Text(b, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE))),
                  )).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
