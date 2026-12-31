import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/services/recharge_session_manager.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_theme.dart';
import '../../../core/utils/app_navigation.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../dashboard/presentation/dashboard_providers.dart';
import 'recharge_providers.dart';
import '../../../models/mobile_plan.dart';
import '../domain/models/operator.dart';

import '../domain/models/circle.dart';
import '../../../core/utils/operator_normalizer.dart';
import '../../../core/utils/plan_category_normalizer.dart';
import '../../../core/utils/plan_description_parser.dart';
import 'widgets/recent_contacts_list.dart';
import '../../../core/providers/core_providers.dart';
import '../../personal/presentation/personal_contacts_provider.dart';
import '../../personal/presentation/personal_design_system.dart';
import '../../personal/presentation/widgets/contact_picker_screen.dart';

class MobileRechargeScreen extends ConsumerStatefulWidget {
  const MobileRechargeScreen({super.key});

  @override
  ConsumerState<MobileRechargeScreen> createState() => _MobileRechargeScreenState();
}

class _MobileRechargeScreenState extends ConsumerState<MobileRechargeScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final FocusNode _phoneFocusNode = FocusNode();


  String _selectedCategory = '';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();


  @override
  void initState() {
    super.initState();
    _checkPermissionStatus();
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      String? passedPhone;
      String? passedOpName;
      String? passedOpCode;
      String? passedCircle;

      try {
        final extra = GoRouterState.of(context).extra;
        if (extra is Map<String, dynamic>) {
          passedPhone = extra['phoneNumber'] as String?;
          passedOpName = extra['operatorName'] as String?;
          passedOpCode = extra['operatorCode'] as String?;
          passedCircle = extra['circleCode'] as String? ?? extra['circle'] as String?;
        }
      } catch (_) {}

      final state = ref.read(rechargeFlowProvider);
      final phoneToUse = passedPhone ?? state.phoneNumber;

      if (phoneToUse != null && phoneToUse.trim().isNotEmpty) {
        ref.read(rechargeSessionProvider.notifier).startNewSession('PREPAID');
        final cleanPhone = phoneToUse.replaceAll(RegExp(r'\D'), '');
        final last10 = cleanPhone.length >= 10 ? cleanPhone.substring(cleanPhone.length - 10) : cleanPhone;
        _phoneController.text = last10;
        _searchController.clear();

        _initOperatorAndCircle(last10, opName: passedOpName, opCode: passedOpCode, circle: passedCircle);
      } else {
        final session = ref.read(rechargeSessionProvider);
        if (session.sessionId == null || session.serviceType != 'PREPAID') {
          ref.read(rechargeSessionProvider.notifier).startNewSession('PREPAID');
          _phoneController.clear();
          _searchController.clear();
          _phoneFocusNode.requestFocus();
        } else if (state.phoneNumber != null) {
          _phoneController.text = state.phoneNumber!;
        } else {
          _phoneFocusNode.requestFocus();
        }
      }
    });
  }

  Future<void> _checkPermissionStatus() async {
    if (kIsWeb) {
      return;
    }
    
    await Permission.contacts.status;
  }

  Future<void> _requestContactPermission() async {
    if (kIsWeb) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contacts access is not supported on web.')),
        );
      }
      return;
    }

    try {
      await Permission.contacts.request();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contacts permission is not supported on this platform.')),
        );
      }
      // Ignore gracefully
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _phoneFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onPhoneChanged(String value) {
    debugPrint('[FLOW] Mobile entered: $value');
    
    // Auto-resolve operator when 10 digits are entered
    if (value.length >= 10) {
      final last10 = value.replaceAll(RegExp(r'\D'), '');
      final cleanPhone = last10.length >= 10 ? last10.substring(last10.length - 10) : last10;
      final token = ref.read(rechargeFlowProvider.notifier).startDetection(cleanPhone);
      _resolveOperator(cleanPhone, token);
      _phoneFocusNode.unfocus();
    } else {
      ref.read(rechargeFlowProvider.notifier).setPhoneNumber(value);
    }
  }

  Future<void> _resolveOperator(String phone, int requestToken) async {
    final sessionManager = ref.read(rechargeSessionProvider.notifier);
    final requestSessionId = ref.read(rechargeSessionProvider).sessionId;

    debugPrint('\n====================================================');
    debugPrint('[OPERATOR DETECTION START]');
    debugPrint('mobile=$phone');
    debugPrint('requestToken=$requestToken');
    debugPrint('sessionId=$requestSessionId');
    debugPrint('====================================================\n');

    try {
      final repo = ref.read(mobilePlanRepositoryProvider);
      final result = await repo.detectOperator(phone);

      result
        ..onSuccess((res) async {
          debugPrint('\n====================================================');
          debugPrint('[OPERATOR DETECTION RESPONSE]');
          debugPrint('mobile=$phone');
          debugPrint('rawOperator=${res.operatorName}');
          debugPrint('rawOpCode=${res.operatorCode}');
          debugPrint('rawCircle=${res.circleName}');
          debugPrint('rawCircleCode=${res.circleCode}');
          debugPrint('====================================================\n');

          if (!mounted) return;

          // Guard against stale async responses or changed numbers
          if (!sessionManager.validateSession(requestSessionId) ||
              !ref.read(rechargeFlowProvider.notifier).isLatestRequest(requestToken, phone)) {
            debugPrint('[OPERATOR DETECTION] STALE RESPONSE DISCARDED for $phone (token: $requestToken)');
            return;
          }

          final norm = OperatorNormalizer.normalize(
            rawOperator: res.operatorName,
            rawOpCode: res.operatorCode,
            rawCircle: res.circleName,
            rawCircleCode: res.circleCode,
          );

          if (norm == null) {
            debugPrint('[OPERATOR DETECTION] COULD NOT NORMALIZE OPERATOR: ${res.operatorName}');
            if (ref.read(rechargeFlowProvider.notifier).isLatestRequest(requestToken, phone)) {
              ref.read(rechargeFlowProvider.notifier).setDetectionFailed();
            }
            return;
          }

          debugPrint('\n====================================================');
          debugPrint('[NORMALIZED OPERATOR]');
          debugPrint('operatorName=${norm.operatorName}');
          debugPrint('operatorCode=${norm.providerOperatorCode}');
          debugPrint('circle=${norm.circleName}');
          debugPrint('circleCode=${norm.circleCode}');
          debugPrint('====================================================\n');

          // Match operator against Master Operator database or construct clean Operator
          final operators = await ref.read(operatorsProvider('mobile').future);
          final opResult = operators.where((op) {
            final opNameLower = op.name.toLowerCase();
            final normNameLower = norm.operatorName.toLowerCase();
            return op.plansApiCode == norm.providerOperatorCode ||
                   op.shortCode?.toUpperCase() == norm.a1TopupCode ||
                   op.a1TopupCode?.toUpperCase() == norm.a1TopupCode ||
                   opNameLower == normNameLower ||
                   opNameLower.contains(normNameLower) ||
                   normNameLower.contains(opNameLower);
          }).firstOrNull ?? Operator(
            id: norm.providerOperatorCode,
            name: norm.operatorName,
            logoUrl: '',
            type: OperatorType.prepaid,
            shortCode: norm.a1TopupCode,
            a1TopupCode: norm.a1TopupCode,
            plansApiCode: norm.providerOperatorCode,
          );

          final circles = await ref.read(circlesProvider.future);
          final circleResult = circles.firstWhere(
            (c) => c.code == norm.circleCode || c.state.toLowerCase() == norm.circleName.toLowerCase(),
            orElse: () => Circle(id: norm.circleCode, state: norm.circleName, code: norm.circleCode),
          );

          if (!sessionManager.validateSession(requestSessionId) ||
              !ref.read(rechargeFlowProvider.notifier).isLatestRequest(requestToken, phone)) {
            debugPrint('[OPERATOR DETECTION] SECONDARY TOKEN CHECK DISCARDED for $phone');
            return;
          }

          ref.read(rechargeFlowProvider.notifier).setAutoDetection(opResult, circleResult);
          debugPrint('[OPERATOR DETECTION SUCCESS] Applied Operator: ${opResult.name} (${opResult.plansApiCode ?? opResult.code}), Circle: ${circleResult.state} (${circleResult.code})');
        })
        ..onFailure((err) {
          debugPrint('[OPERATOR DETECTION FAILED] $err');
          if (ref.read(rechargeFlowProvider.notifier).isLatestRequest(requestToken, phone)) {
            ref.read(rechargeFlowProvider.notifier).setDetectionFailed();
          }
        });
    } catch (e, st) {
      debugPrint('[OPERATOR DETECTION EXCEPTION] $e');
      debugPrintStack(stackTrace: st);
      if (ref.read(rechargeFlowProvider.notifier).isLatestRequest(requestToken, phone)) {
        ref.read(rechargeFlowProvider.notifier).setDetectionFailed();
      }
    }
  }

  Future<void> _initOperatorAndCircle(String phone, {String? opName, String? opCode, String? circle}) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final last10 = cleanPhone.length >= 10 ? cleanPhone.substring(cleanPhone.length - 10) : cleanPhone;

    ref.read(rechargeFlowProvider.notifier).setPhoneNumber(last10);

    if (opName != null || opCode != null) {
      try {
        final operators = await ref.read(operatorsProvider('mobile').future);
        final searchOp = (opName ?? opCode ?? '').toLowerCase();
        final opResult = operators.where((o) =>
          o.id == opCode ||
          o.shortCode?.toLowerCase() == searchOp ||
          o.plansApiCode?.toLowerCase() == searchOp ||
          o.name.toLowerCase() == searchOp ||
          o.name.toLowerCase().contains(searchOp)
        ).firstOrNull ?? Operator(
          id: opCode ?? '2',
          name: opName ?? 'Airtel',
          logoUrl: '',
          type: OperatorType.prepaid,
          shortCode: opCode ?? '2',
          a1TopupCode: opCode ?? 'AT',
          plansApiCode: '2',
        );

        final circles = await ref.read(circlesProvider.future);
        final searchCircle = (circle ?? '').toLowerCase();
        final circleResult = circles.where((c) =>
          c.code == circle ||
          c.id == circle ||
          c.state.toLowerCase() == searchCircle ||
          searchCircle.contains(c.state.toLowerCase())
        ).firstOrNull ?? const Circle(id: '90', state: 'Maharashtra', code: '90');

        ref.read(rechargeFlowProvider.notifier).setAutoDetection(opResult, circleResult);
        return;
      } catch (e) {
        debugPrint('[FLOW] _initOperatorAndCircle error: $e');
      }
    }

    // Fallback to API operator detection
    final token = ref.read(rechargeFlowProvider.notifier).startDetection(last10);
    await _resolveOperator(last10, token);
  }

  void _onRecentTap(String phone) {
    // Strip everything except numbers
    String cleanNumber = phone.replaceAll(RegExp(r'[^\d]'), '');
    if (cleanNumber.length > 10) {
      cleanNumber = cleanNumber.substring(cleanNumber.length - 10);
    }
    _phoneController.text = cleanNumber;
    _onPhoneChanged(cleanNumber);
  }

  void _selectOperator() {
    try {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
        ),
        builder: (context) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: DefaultTabController(
            length: 2,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text('Select Operator', style: AppTextTheme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                ),
                const TabBar(
                  labelColor: AppColors.primaryBlue,
                  unselectedLabelColor: AppColors.textSecondary,
                  indicatorColor: AppColors.primaryBlue,
                  tabs: [
                    Tab(text: 'Prepaid'),
                    Tab(text: 'Postpaid'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildOperatorList('mobile'),
                      _buildOperatorList('postpaid'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e, st) {
      debugPrint('Change Operator Error: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  Widget _buildOperatorList(String serviceType) {
    return Consumer(
      builder: (context, ref, child) {
        final opsAsync = ref.watch(operatorsProvider(serviceType));
        final state = ref.watch(rechargeFlowProvider);
        
        return opsAsync.when(
          loading: () => ListView.builder(
            itemCount: 5,
            itemBuilder: (_, __) => const ListTile(
              leading: SkeletonBox(width: 40, height: 40, borderRadius: 20),
              title: SkeletonBox(width: 100, height: 16),
            ),
          ),
          error: (e, _) => Center(child: Text('Error: $e')),
          data: (ops) {
            debugPrint('==========================');
            debugPrint('STEP 5 - UI');
            debugPrint('==========================');
            debugPrint('operators.length = ${ops.length}');
            if (ops.isEmpty) {
              return const Center(child: Text('No operators found'));
            }
            return ListView.separated(
              itemCount: ops.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, i) {
                final op = ops[i];
                final isSelected = state.operator?.id == op.id;
                
                Color opColor = AppColors.primaryBlue;
                String opInitials = op.name.isNotEmpty ? op.name.substring(0, 1).toUpperCase() : 'O';
              
              final nameLower = op.name.toLowerCase();
              if (nameLower.contains('airtel')) {
                opColor = Colors.red;
                opInitials = 'A';
              } else if (nameLower.contains('jio')) {
                opColor = Colors.blue;
                opInitials = 'J';
              } else if (nameLower.contains('vi') || nameLower.contains('vodafone') || nameLower.contains('idea')) {
                opColor = Colors.redAccent;
                opInitials = 'V';
              } else if (nameLower.contains('bsnl') || nameLower.contains('mtnl')) {
                opColor = Colors.orange;
                opInitials = 'B';
              }

              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 4),
                tileColor: isSelected ? AppColors.primaryBlue.withValues(alpha: 0.05) : null,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: opColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      opInitials,
                      style: TextStyle(color: opColor, fontWeight: FontWeight.bold, fontSize: 18),
                    )
                  ),
                ),
                title: Text(
                  op.name, 
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    color: isSelected ? AppColors.primaryBlue : AppColors.textPrimary,
                  )
                ),
                trailing: isSelected ? const Icon(Icons.check_circle, color: AppColors.primaryBlue) : null,
                onTap: () {
                  final prevOp = state.operator;
                  debugPrint('\n====================================================');
                  debugPrint('[MANUAL OPERATOR CHANGE]');
                  debugPrint('====================================================');
                  debugPrint('previousOperator: ${prevOp?.name ?? "None"}');
                  debugPrint('previousOperatorId: ${prevOp?.id ?? "None"}');
                  debugPrint('');
                  debugPrint('newOperator: ${op.name}');
                  debugPrint('newOperatorId: ${op.id}');
                  debugPrint('');
                  debugPrint('serviceType: ${op.type.name}');
                  debugPrint('');
                  debugPrint('PlansAPI operator code: ${op.plansApiCode ?? op.code}');
                  debugPrint('A1Topup operator code: ${op.a1TopupCode ?? op.code}');
                  debugPrint('====================================================\n');

                  ref.read(rechargeFlowProvider.notifier).setOperator(op);
                  Navigator.pop(context);
                },
              );
            },
          );
          },
        );
      },
    );
  }

  void _selectCircle() {
    try {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.white,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
        ),
        builder: (context) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Consumer(
            builder: (context, ref, child) {
              final circlesAsync = ref.watch(circlesProvider);
              
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text('Select Circle', style: AppTextTheme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  ),
                  Expanded(
                    child: circlesAsync.when(
                      loading: () => ListView.builder(
                        itemCount: 5,
                        itemBuilder: (_, __) => const ListTile(
                          leading: SkeletonBox(width: 40, height: 40, borderRadius: 20),
                          title: SkeletonBox(width: 100, height: 16),
                        ),
                      ),
                      error: (e, _) => Center(child: Text('Error: $e')),
                      data: (circles) {
                        if (circles.isEmpty) return const Center(child: Text('No circles found'));
                        return ListView.separated(
                          itemCount: circles.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                          itemBuilder: (context, i) {
                            final circle = circles[i];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 4),
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Colors.orange.withValues(alpha: 0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.location_on, color: Colors.orange, size: 20),
                              ),
                              title: Text(circle.state, style: const TextStyle(fontWeight: FontWeight.w600)),
                              onTap: () {
                                ref.read(rechargeFlowProvider.notifier).setCircle(circle);
                                Navigator.pop(context);
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    } catch (e, st) {
      debugPrint('Change Circle Error: $e');
      debugPrintStack(stackTrace: st);
    }
  }
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rechargeFlowProvider);
    final walletBalanceAsync = ref.watch(walletBalanceProvider);
    final isPersonal = ref.watch(sessionProvider).valueOrNull?.isPersonal ?? false;
    
    final bool hasOperator = state.operator != null && state.circle != null;
    final bool hasPlan = state.customAmountPaise != null && state.customAmountPaise! > 0;
    
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          ref.read(rechargeSessionProvider.notifier).endSession();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Mobile Recharge', style: TextStyle(fontWeight: FontWeight.bold)),
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => AppNavigation.pop(context),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  // ── Wallet Balance Header (Retailer Only) ──
                  if (!isPersonal)
                    SliverToBoxAdapter(
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.account_balance_wallet, color: AppColors.textSecondary, size: 20),
                                const SizedBox(width: 8),
                                const Text('Wallet Balance: ', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                                walletBalanceAsync.when(
                                  data: (b) => Text(CurrencyFormatter.fromPaiseNoDecimal(b.availablePaise), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  loading: () => const SkeletonBox(width: 50, height: 14),
                                  error: (_, __) => const Text('Error', style: TextStyle(color: AppColors.error, fontSize: 12)),
                                ),
                              ],
                            ),
                            InkWell(
                              onTap: () => context.push(RouteNames.walletTopup),
                              child: const Text('+ Add Money', style: TextStyle(color: AppColors.primaryBlue, fontWeight: FontWeight.bold, fontSize: 13)),
                            )
                          ],
                        ),
                      ),
                    ),

                  if (state.isDetecting)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    )
                  else if (hasOperator)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
                        child: Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            border: Border.all(color: AppColors.border.withValues(alpha: 0.3)),
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, 2))],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: AppColors.primaryBlueLight.withValues(alpha: 0.2),
                                        radius: 14,
                                        child: const Icon(Icons.phone_android, color: AppColors.primaryBlue, size: 14),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Text(_phoneController.text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: () {
                                      ref.read(rechargeFlowProvider.notifier).clearOperator();
                                      _phoneController.clear();
                                      _phoneFocusNode.requestFocus();
                                    },
                                    child: const Text('EDIT NUMBER', style: TextStyle(color: AppColors.primaryBlue, fontWeight: FontWeight.bold, fontSize: 11)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.sm),
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(AppRadius.md),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (state.isAutoDetected && !state.hasManualSelection)
                                      const Padding(
                                        padding: EdgeInsets.only(bottom: 4),
                                        child: Text('Detected:', style: TextStyle(color: AppColors.textSecondary, fontSize: 11, fontWeight: FontWeight.w600)),
                                      ),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text('${state.operator?.name ?? 'Unknown'} • ${state.circle?.state ?? 'Unknown'}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                        ),
                                        Row(
                                          children: [
                                            InkWell(
                                              onTap: _selectOperator,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(color: AppColors.primaryBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                                                child: const Text('Change Operator', style: TextStyle(color: AppColors.primaryBlue, fontWeight: FontWeight.bold, fontSize: 10)),
                                              )
                                            ),
                                            const SizedBox(width: 8),
                                            InkWell(
                                              onTap: _selectCircle,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(color: AppColors.primaryBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                                                child: const Text('Change Circle', style: TextStyle(color: AppColors.primaryBlue, fontWeight: FontWeight.bold, fontSize: 10)),
                                              )
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (state.isAutoDetected && !state.hasManualSelection)
                                const Padding(
                                  padding: EdgeInsets.only(top: 8),
                                  child: Text('Detection may be inaccurate for ported numbers. You can change the operator or circle manually.', style: TextStyle(color: AppColors.textHint, fontSize: 10, fontStyle: FontStyle.italic)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverToBoxAdapter(
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
                        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Mobile Number', style: AppTextTheme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: AppSpacing.md),
                            SizedBox(
                              height: 60,
                              child: TextFormField(
                                controller: _phoneController,
                                focusNode: _phoneFocusNode,
                                keyboardType: TextInputType.phone,
                                maxLength: 10,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: _onPhoneChanged,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: 1),
                                textAlignVertical: TextAlignVertical.center,
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: 'Enter 10-digit mobile number',
                                  hintStyle: TextStyle(color: AppColors.textHint.withValues(alpha: 0.6), fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 0),
                                  prefixIcon: const Padding(
                                    padding: EdgeInsets.only(left: 12.0, right: 8.0),
                                    child: Icon(Icons.phone_android, size: 24, color: AppColors.textSecondary),
                                  ),
                                  prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                                  suffixIcon: Padding(
                                    padding: const EdgeInsets.only(right: 6.0),
                                    child: IconButton(
                                      icon: Container(
                                        width: 44,
                                        height: 44,
                                        decoration: const BoxDecoration(color: AppColors.primaryBlue, shape: BoxShape.circle),
                                        child: const Icon(Icons.contacts, color: Colors.white, size: 20),
                                      ),
                                      padding: EdgeInsets.zero,
                                      splashRadius: 24,
                                      onPressed: () async {
                                        if (isPersonal) {
                                          final picked = await ensureContactsAccessAndPick(context, ref);
                                          if (picked != null && mounted) {
                                            _phoneController.text = picked.phoneNumber;
                                            _phoneController.selection = TextSelection.fromPosition(
                                              TextPosition(offset: picked.phoneNumber.length),
                                            );
                                            _onPhoneChanged(picked.phoneNumber);
                                          }
                                        } else {
                                          await _requestContactPermission();
                                        }
                                      },
                                    ),
                                  ),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.border.withValues(alpha: 0.5), width: 1.5)),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppColors.border.withValues(alpha: 0.5), width: 1.5)),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.primaryBlue, width: 2)),
                                  filled: true,
                                  fillColor: AppColors.background,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // ── Recent Contacts ──
                  if (!hasOperator && !state.isDetecting)
                    SliverToBoxAdapter(
                      child: isPersonal
                          ? _PersonalMobileRecentContacts(
                              onSelectNumber: (mobile) {
                                _phoneController.text = mobile;
                                _phoneController.selection = TextSelection.fromPosition(
                                  TextPosition(offset: mobile.length),
                                );
                                _onPhoneChanged(mobile);
                              },
                              onViewAllContacts: () async {
                                final picked = await ensureContactsAccessAndPick(context, ref);
                                if (picked != null && mounted) {
                                  _phoneController.text = picked.phoneNumber;
                                  _phoneController.selection = TextSelection.fromPosition(
                                    TextPosition(offset: picked.phoneNumber.length),
                                  );
                                  _onPhoneChanged(picked.phoneNumber);
                                }
                              },
                            )
                          : RecentContactsList(
                              onContactSelected: _onRecentTap,
                            ),
                    ),

                  // ── Premium Category Selector & Plans ──
                  if (hasOperator) ...[
                    // Search & Filter Bar
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('plans_search_field'),
                                controller: _searchController,
                                decoration: InputDecoration(
                                  hintText: 'Search ₹399, 2GB/day, Hotstar...',
                                  hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 14),
                                  prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary),
                                  suffixIcon: _searchQuery.isNotEmpty 
                                    ? IconButton(
                                        icon: const Icon(Icons.clear, size: 18), 
                                        onPressed: () => setState(() { _searchController.clear(); _searchQuery = ''; }),
                                      )
                                    : null,
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.lg), borderSide: BorderSide(color: AppColors.border.withValues(alpha: 0.3))),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.lg), borderSide: BorderSide(color: AppColors.border.withValues(alpha: 0.3))),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.lg), borderSide: const BorderSide(color: AppColors.primaryBlue)),
                                ),
                                onChanged: (val) => setState(() => _searchQuery = val.toLowerCase().trim()),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    Consumer(
                      builder: (context, ref, child) {
                        final operator = state.operator;
                        final circle = state.circle;
                        if (operator == null || circle == null) {
                          return const SliverToBoxAdapter(child: SizedBox());
                        }
                        
                        final operatorId = (operator.shortCode != null && operator.shortCode!.isNotEmpty) ? operator.shortCode! : operator.id;
                        final circleId = circle.code.isNotEmpty ? circle.code : circle.id;
                        
                        if (operatorId.isEmpty || circleId.isEmpty) {
                          return const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(AppSpacing.lg),
                              child: Text(
                                'Please select an Operator and Circle to view plans.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                            ),
                          );
                        }
                        
                        final plansAsync = ref.watch(plansProvider((operatorId: operatorId, circle: circleId, serviceType: operator.type.name)));
                      
                        return plansAsync.when(
                          loading: () => SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => const Padding(
                                padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 8),
                                child: SkeletonBox(width: double.infinity, height: 150, borderRadius: 18),
                              ),
                              childCount: 5,
                            ),
                          ),
                          error: (err, _) => SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.xxl),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.cloud_off_rounded, size: 48, color: AppColors.textHint),
                                  const SizedBox(height: AppSpacing.md),
                                  const Text(
                                    'Unable to load plans',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    err.toString(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                                  ),
                                  const SizedBox(height: AppSpacing.lg),
                                  ElevatedButton.icon(
                                    onPressed: () => ref.refresh(plansProvider((operatorId: operatorId, circle: circleId, serviceType: operator.type.name))),
                                    icon: const Icon(Icons.refresh, size: 18),
                                    label: const Text('Retry'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryBlue,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          data: (allCategories) {
                            // 1. Separate category map (for normal browsing) & deduplicated global plans (for search)
                            final categoriesMap = <String, List<MobilePlan>>{};
                            final activeCategories = <String>[];
                            final uniquePlansMap = <String, _PlanWithCategories>{};

                            for (final category in allCategories) {
                              final normCategoryName = PlanCategoryNormalizer.normalize(category.name);
                              final activePlans = category.plans
                                  .where((p) => p.isActive)
                                  .map((p) => p.category == null ? p.copyWithCategory(category.name) : p)
                                  .toList();

                              if (activePlans.isNotEmpty) {
                                if (categoriesMap.containsKey(normCategoryName)) {
                                  categoriesMap[normCategoryName]!.addAll(activePlans);
                                } else {
                                  activeCategories.add(normCategoryName);
                                  categoriesMap[normCategoryName] = List.from(activePlans);
                                }

                                for (final p in activePlans) {
                                  final key = _planDeduplicationKey(p);
                                  if (uniquePlansMap.containsKey(key)) {
                                    if (!uniquePlansMap[key]!.categories.contains(normCategoryName)) {
                                      uniquePlansMap[key]!.categories.add(normCategoryName);
                                    }
                                  } else {
                                    uniquePlansMap[key] = _PlanWithCategories(
                                      plan: p,
                                      categories: [normCategoryName],
                                    );
                                  }
                                }
                              }
                            }

                            if (activeCategories.isEmpty) {
                              return const SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.all(AppSpacing.xxl),
                                  child: Column(
                                    children: [
                                      Icon(Icons.search_off_rounded, size: 48, color: AppColors.textHint),
                                      SizedBox(height: AppSpacing.md),
                                      Text(
                                        'No plans available',
                                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                                      ),
                                      SizedBox(height: AppSpacing.xs),
                                      Text(
                                        'Try searching for another amount or category.',
                                        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            // Auto-select first category if current invalid
                            if (!activeCategories.contains(_selectedCategory)) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) setState(() => _selectedCategory = activeCategories.first);
                              });
                            }

                            final isSearching = _searchQuery.isNotEmpty;

                            if (isSearching) {
                              // ── STATE B: GLOBAL MULTI-CATEGORY SEARCH ──
                              final query = _searchQuery;
                              final compactQuery = query.replaceAll(' ', '');

                              final matchingEntries = uniquePlansMap.values.where((entry) {
                                return _calculatePlanSearchRank(entry.plan, entry.categories, query, compactQuery) < 999;
                              }).toList();

                              // Deterministic ranking: Exact price match first, then data/validity, then others
                              matchingEntries.sort((a, b) {
                                final rankA = _calculatePlanSearchRank(a.plan, a.categories, query, compactQuery);
                                final rankB = _calculatePlanSearchRank(b.plan, b.categories, query, compactQuery);
                                if (rankA != rankB) return rankA.compareTo(rankB);

                                final priceA = double.tryParse(a.plan.rs ?? '0') ?? 0;
                                final priceB = double.tryParse(b.plan.rs ?? '0') ?? 0;
                                return priceA.compareTo(priceB);
                              });

                              return SliverMainAxisGroup(
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: _SearchResultsHeader(
                                      query: query,
                                      count: matchingEntries.length,
                                      onClear: () {
                                        setState(() {
                                          _searchController.clear();
                                          _searchQuery = '';
                                        });
                                      },
                                    ),
                                  ),
                                  if (matchingEntries.isEmpty)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.all(AppSpacing.xxl),
                                        child: Column(
                                          children: [
                                            const Icon(Icons.search_off_rounded, size: 48, color: AppColors.textHint),
                                            const SizedBox(height: AppSpacing.md),
                                            Text(
                                              'No plans found for "$query"',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                                            ),
                                            const SizedBox(height: AppSpacing.xs),
                                            const Text(
                                              'Try another amount, data allowance, or benefit.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                                            ),
                                            const SizedBox(height: AppSpacing.lg),
                                            OutlinedButton(
                                              onPressed: () {
                                                setState(() {
                                                  _searchController.clear();
                                                  _searchQuery = '';
                                                });
                                              },
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: AppColors.primaryBlue,
                                                side: const BorderSide(color: AppColors.primaryBlue),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                              ),
                                              child: const Text('Clear Search'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    SliverPadding(
                                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                                      sliver: SliverList(
                                        delegate: SliverChildBuilderDelegate(
                                          (context, index) {
                                            final entry = matchingEntries[index];
                                            final plan = entry.plan;
                                            final isSelected = _isSamePlan(state.selectedPlan, plan);
                                            final primaryCategory = entry.categories.isNotEmpty ? entry.categories.first : _selectedCategory;

                                            return Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 6),
                                              child: _PremiumPlanCard(
                                                plan: plan,
                                                isSelected: isSelected,
                                                categoryBadges: entry.categories,
                                                onTap: () => ref.read(rechargeFlowProvider.notifier).setPlan(plan, categoryName: primaryCategory),
                                                onDetailsTap: () {
                                                  showModalBottomSheet(
                                                    context: context,
                                                    isScrollControlled: true,
                                                    backgroundColor: Colors.transparent,
                                                    builder: (context) => _PlanDetailsSheet(
                                                      plan: plan,
                                                      operatorName: operator.name,
                                                      circleName: circle.state,
                                                      onRecharge: () {
                                                        Navigator.pop(context);
                                                        ref.read(rechargeFlowProvider.notifier).setPlan(plan, categoryName: primaryCategory);
                                                        context.push(RouteNames.rechargeConfirm);
                                                      },
                                                    ),
                                                  );
                                                },
                                              ),
                                            );
                                          },
                                          childCount: matchingEntries.length,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            }

                            // ── STATE A: NORMAL CATEGORY BROWSING (Search is empty) ──
                            final selectedPlans = categoriesMap[_selectedCategory] ?? [];

                            return SliverMainAxisGroup(
                              slivers: [
                                SliverToBoxAdapter(
                                  child: _CategorySelectorRow(
                                    categories: activeCategories,
                                    categoriesMap: categoriesMap,
                                    selectedCategory: _selectedCategory,
                                    onSelected: (cat) => setState(() => _selectedCategory = cat),
                                  ),
                                ),
                                SliverPadding(
                                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                                  sliver: SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) {
                                        final plan = selectedPlans[index];
                                        final isSelected = _isSamePlan(state.selectedPlan, plan);
                                        
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 6),
                                          child: _PremiumPlanCard(
                                            plan: plan,
                                            isSelected: isSelected,
                                            onTap: () => ref.read(rechargeFlowProvider.notifier).setPlan(plan, categoryName: _selectedCategory),
                                            onDetailsTap: () {
                                              showModalBottomSheet(
                                                context: context,
                                                isScrollControlled: true,
                                                backgroundColor: Colors.transparent,
                                                builder: (context) => _PlanDetailsSheet(
                                                  plan: plan,
                                                  operatorName: operator.name,
                                                  circleName: circle.state,
                                                  onRecharge: () {
                                                    Navigator.pop(context);
                                                    ref.read(rechargeFlowProvider.notifier).setPlan(plan, categoryName: _selectedCategory);
                                                    context.push(RouteNames.rechargeConfirm);
                                                  },
                                                ),
                                              );
                                            },
                                          ),
                                        );
                                      },
                                      childCount: selectedPlans.length,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 120)),
                  ]
                ],
              ),
            ),
            
            // ── Sticky Bottom Summary Bar ──
            if (hasPlan)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 15, offset: const Offset(0, -5))],
                ),
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
                child: SafeArea(
                  top: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Amount Payable', style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(
                              CurrencyFormatter.fromPaiseNoDecimal(state.customAmountPaise ?? ((double.tryParse(state.selectedPlan?.rs ?? '0') ?? 0) * 100).toInt()),
                              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.lg),
                      SizedBox(
                        height: 52,
                        width: 140,
                        child: ElevatedButton(
                          onPressed: () => context.push(RouteNames.rechargeConfirm),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryBlue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('PROCEED', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, letterSpacing: 1)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
}

class _CategorySelectorRow extends StatelessWidget {
  const _CategorySelectorRow({
    required this.categories,
    required this.categoriesMap,
    required this.selectedCategory,
    required this.onSelected,
  });

  final List<String> categories;
  final Map<String, List<MobilePlan>> categoriesMap;
  final String selectedCategory;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 8),
        child: Row(
          children: categories.map((cat) {
            final count = categoriesMap[cat]?.length ?? 0;
            final isSelected = cat == selectedCategory;

            return Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: GestureDetector(
                onTap: () => onSelected(cat),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primaryBlue : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? AppColors.primaryBlue : AppColors.border.withValues(alpha: 0.4),
                    ),
                    boxShadow: isSelected 
                      ? [BoxShadow(color: AppColors.primaryBlue.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))]
                      : [],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cat,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          color: isSelected ? Colors.white : AppColors.textSecondary,
                        ),
                      ),
                      if (count > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.white.withValues(alpha: 0.25) : AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            count.toString(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isSelected ? Colors.white : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

bool _isSamePlan(MobilePlan? selected, MobilePlan cardPlan) {
  if (selected == null) return false;
  if (selected.id.isNotEmpty && cardPlan.id.isNotEmpty) {
    return selected.id == cardPlan.id;
  }
  final selRs = double.tryParse(selected.rs ?? '0') ?? 0;
  final cardRs = double.tryParse(cardPlan.rs ?? '0') ?? 0;
  return selRs == cardRs &&
      (selected.validity ?? '') == (cardPlan.validity ?? '') &&
      (selected.desc ?? '') == (cardPlan.desc ?? '');
}

class _PlanWithCategories {
  final MobilePlan plan;
  final List<String> categories;

  _PlanWithCategories({
    required this.plan,
    required this.categories,
  });
}

String _planDeduplicationKey(MobilePlan plan) {
  final id = plan.id.trim();
  final rs = (plan.rs ?? '').trim();
  final val = (plan.validity ?? '').trim().toLowerCase();
  final desc = (plan.desc ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (id.isNotEmpty) {
    return '${id}_${rs}_${val}_$desc';
  }
  return '${rs}_${val}_$desc';
}

int _calculatePlanSearchRank(MobilePlan plan, List<String> categories, String query, String compactQuery) {
  final rs = (plan.rs ?? '').trim().toLowerCase();
  final queryNum = query.replaceAll(RegExp(r'[^\d.]'), '');

  // 1. Exact price match gets top priority
  if (rs == query || (queryNum.isNotEmpty && rs == queryNum)) {
    return 1;
  }

  // 2. Price starts with query
  if (rs.startsWith(query) || (queryNum.isNotEmpty && rs.startsWith(queryNum))) {
    return 2;
  }

  final parsed = plan.parsedDetails;

  // 2b. Exact match on Talktime (raw or display)
  if (parsed.isTopUp) {
    if (parsed.talktimeRaw != null && (parsed.talktimeRaw == query || parsed.talktimeRaw == queryNum)) {
      return 2;
    }
    if (parsed.talktimeDisplay != null && (parsed.talktimeDisplay!.toLowerCase().contains(query.toLowerCase()))) {
      return 2;
    }
  }

  final data = (parsed.data ?? '').toLowerCase();
  final compactData = data.replaceAll(' ', '');
  final val = parsed.validityDisplay.toLowerCase();
  final compactVal = val.replaceAll(' ', '');

  // 3. Exact or prefix match on Data or Validity
  if (data == query || compactData == compactQuery || (val.isNotEmpty && (val == query || compactVal == compactQuery))) {
    return 3;
  }
  if (data.contains(query) || compactData.contains(compactQuery) || (val.isNotEmpty && (val.contains(query) || compactVal.contains(compactQuery)))) {
    return 4;
  }

  // 4. Match in Benefits or Category names
  if (parsed.benefits.any((b) => b.toLowerCase().contains(query) || b.toLowerCase().replaceAll(' ', '').contains(compactQuery)) ||
      categories.any((c) => c.toLowerCase().contains(query) || c.toLowerCase().replaceAll(' ', '').contains(compactQuery))) {
    return 5;
  }

  // 5. Match in Calls or SMS
  if ((parsed.calls ?? '').toLowerCase().contains(query) ||
      (parsed.sms ?? '').toLowerCase().contains(query)) {
    return 6;
  }

  // 6. Match in raw description, summary, or talktime
  final desc = (plan.desc ?? '').toLowerCase();
  final compactDesc = desc.replaceAll(' ', '');
  if (desc.contains(query) || compactDesc.contains(compactQuery) || 
      (parsed.summary ?? '').toLowerCase().contains(query) ||
      (parsed.talktimeRaw ?? '').contains(query) ||
      (parsed.topUp ?? '').toLowerCase().contains(query)) {
    return 7;
  }

  return 999;
}

class _SearchResultsHeader extends StatelessWidget {
  final String query;
  final int count;
  final VoidCallback onClear;

  const _SearchResultsHeader({
    required this.query,
    required this.count,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 8, AppSpacing.lg, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Search results for "$query"',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '$count ${count == 1 ? "plan" : "plans"} found across all categories',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onClear,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Clear',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanHeader extends StatelessWidget {
  final String price;
  final bool isSelected;

  const _PlanHeader({
    required this.price,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '₹$price',
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
            letterSpacing: -0.5,
          ),
        ),
        Icon(
          Icons.arrow_forward_ios_rounded,
          size: 14,
          color: isSelected ? AppColors.primaryBlue : const Color(0xFF94A3B8),
        ),
      ],
    );
  }
}

class _TopUpPlanInfo extends StatelessWidget {
  final ParsedPlanDetails parsed;

  const _TopUpPlanInfo({required this.parsed});

  @override
  Widget build(BuildContext context) {
    final talktime = parsed.talktimeDisplay ??
        (parsed.topUp != null
            ? (parsed.topUp!.startsWith('Rs') || parsed.topUp!.startsWith('₹')
                ? parsed.topUp!
                : '₹${parsed.topUp}')
            : '—');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'TALKTIME',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          talktime,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _PlanPrimaryInfo extends StatelessWidget {
  final ParsedPlanDetails parsed;

  const _PlanPrimaryInfo({required this.parsed});

  @override
  Widget build(BuildContext context) {
    String col1Label = 'DATA';
    String col1Value = parsed.data ?? '—';

    if (parsed.data == null && parsed.calls != null) {
      col1Label = 'CALLS';
      col1Value = parsed.calls!;
    }

    final col2Value = parsed.validityDisplay.isNotEmpty ? parsed.validityDisplay : '—';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                col1Label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                col1Value,
                style: const TextStyle(
                  fontSize: 18,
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
          height: 32,
          width: 1,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFFE2E8F0),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'VALIDITY',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                col2Value,
                style: const TextStyle(
                  fontSize: 18,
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
    );
  }
}

class _PlanSecondaryInfo extends StatelessWidget {
  final ParsedPlanDetails parsed;

  const _PlanSecondaryInfo({required this.parsed});

  @override
  Widget build(BuildContext context) {
    final callsText = parsed.calls;
    final smsText = parsed.sms;

    if (callsText == null && smsText == null) {
      return const SizedBox.shrink();
    }

    final parts = <String>[];
    if (callsText != null) {
      if (parsed.callsDetail != null && parsed.callsDetail!.isNotEmpty) {
        parts.add('$callsText (${parsed.callsDetail})');
      } else {
        parts.add(callsText);
      }
    }
    if (smsText != null) {
      parts.add(smsText);
    }

    return Text(
      parts.join('  •  '),
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: Color(0xFF475569),
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _PlanBenefitChips extends StatelessWidget {
  final List<String> benefits;

  const _PlanBenefitChips({required this.benefits});

  @override
  Widget build(BuildContext context) {
    if (benefits.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        ...benefits.take(3).map((benefit) {
          Color chipBg = const Color(0xFFF3E8FF);
          Color chipText = const Color(0xFF7E22CE);

          if (benefit == 'Unlimited 5G') {
            chipBg = const Color(0xFFDCFCE7);
            chipText = const Color(0xFF15803D);
          } else if (benefit == 'JioHotstar' || benefit == 'Netflix' || benefit == 'Amazon Prime') {
            chipBg = const Color(0xFFEFF6FF);
            chipText = AppColors.primaryBlue;
          }

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: chipBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              benefit,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: chipText,
              ),
            ),
          );
        }),
        if (benefits.length > 3)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '+${benefits.length - 3} more',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFF64748B),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlanSummary extends StatelessWidget {
  final String? summary;

  const _PlanSummary({this.summary});

  @override
  Widget build(BuildContext context) {
    if (summary == null || summary!.trim().isEmpty) return const SizedBox.shrink();

    return Text(
      summary!,
      style: const TextStyle(
        fontSize: 12,
        color: Color(0xFF64748B),
        height: 1.3,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _PlanActions extends StatelessWidget {
  final bool isSelected;
  final VoidCallback onDetailsTap;
  final VoidCallback onRechargeTap;

  const _PlanActions({
    required this.isSelected,
    required this.onDetailsTap,
    required this.onRechargeTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: InkWell(
            onTap: onDetailsTap,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'View Details',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryBlue,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: AppColors.primaryBlue,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 40,
          child: ElevatedButton(
            onPressed: onRechargeTap,
            style: ElevatedButton.styleFrom(
              backgroundColor: isSelected ? AppColors.primaryBlue : Colors.white,
              foregroundColor: isSelected ? Colors.white : AppColors.primaryBlue,
              elevation: 0,
              minimumSize: const Size(84, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: AppColors.primaryBlue, width: 1.5),
              ),
            ),
            child: Text(
              isSelected ? 'Selected' : 'Recharge',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}

typedef _PremiumPlanCard = MobilePlanCard;

class MobilePlanCard extends StatelessWidget {
  const MobilePlanCard({
    super.key,
    required this.plan,
    required this.isSelected,
    required this.onTap,
    required this.onDetailsTap,
    this.categoryBadges,
  });

  final MobilePlan plan;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDetailsTap;
  final List<String>? categoryBadges;

  @override
  Widget build(BuildContext context) {
    final parsed = plan.parsedDetails;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFF8FAFC) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? AppColors.primaryBlue : const Color(0xFFE2E8F0),
          width: isSelected ? 2.0 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Plan Header: Price & arrow
                _PlanHeader(
                  price: plan.rs ?? '0',
                  isSelected: isSelected,
                ),
                const SizedBox(height: 12),

                // 2. Primary Info: Top Up Info OR Standard Data & Validity Info
                if (parsed.isTopUp)
                  _TopUpPlanInfo(parsed: parsed)
                else
                  _PlanPrimaryInfo(parsed: parsed),

                // 3. Secondary Info: Calls & SMS (only for non-top-up plans)
                if (!parsed.isTopUp && (parsed.calls != null || parsed.sms != null)) ...[
                  const SizedBox(height: 10),
                  _PlanSecondaryInfo(parsed: parsed),
                ],

                // 4. Benefit Chips
                if (parsed.benefits.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _PlanBenefitChips(benefits: parsed.benefits),
                ],

                // 5. Plan Summary Note (if any)
                if (parsed.summary != null && parsed.summary!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _PlanSummary(summary: parsed.summary),
                ],

                // 6. Category Badges (shown during search or when provided)
                if (categoryBadges != null && categoryBadges!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: categoryBadges!.map((cat) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFCBD5E1), width: 0.8),
                      ),
                      child: Text(
                        cat.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                          letterSpacing: 0.5,
                        ),
                      ),
                    )).toList(),
                  ),
                ],

                // 7. Divider
                const SizedBox(height: 12),
                const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
                const SizedBox(height: 10),

                // 8. Actions: View Details & Recharge
                _PlanActions(
                  isSelected: isSelected,
                  onDetailsTap: onDetailsTap,
                  onRechargeTap: onTap,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlanDetailsSheet extends StatelessWidget {
  final MobilePlan plan;
  final String operatorName;
  final String circleName;
  final VoidCallback onRecharge;

  const PlanDetailsSheet({
    super.key,
    required this.plan,
    required this.operatorName,
    required this.circleName,
    required this.onRecharge,
  });

  @override
  Widget build(BuildContext context) {
    final parsed = plan.parsedDetails;
    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height * 0.90;

    return Container(
      constraints: BoxConstraints(
        maxHeight: maxHeight,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Pinned Drag Handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // 2. Scrollable Content Area (Inside Flexible so short content stays compact, long content scrolls)
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.sm,
                  AppSpacing.xl,
                  AppSpacing.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Price & Operator / Circle header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '₹${plan.rs ?? "0"}',
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$operatorName • $circleName',
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (parsed.validityDisplay.isNotEmpty && !parsed.isTopUp) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.primaryBlueLight.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              parsed.validityDisplay,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryBlue,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Specs Summary
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        children: [
                          if (parsed.isTopUp) ...[
                            _DetailRow(
                              icon: Icons.account_balance_wallet_outlined,
                              iconColor: Colors.amber,
                              label: 'Talktime Value',
                              value: parsed.talktimeDisplay ?? parsed.topUp ?? '₹${plan.rs ?? "0"}',
                            ),
                          ] else ...[
                            if (parsed.data != null)
                              _DetailRow(
                                icon: Icons.wifi_rounded,
                                iconColor: Colors.blueAccent,
                                label: 'Data',
                                value: parsed.data!,
                              ),
                            if (parsed.validityDisplay.isNotEmpty)
                              _DetailRow(
                                icon: Icons.calendar_today_rounded,
                                iconColor: Colors.deepPurple,
                                label: 'Validity',
                                value: parsed.validityDisplay,
                              ),
                            if (parsed.calls != null)
                              _DetailRow(
                                icon: Icons.phone_in_talk_rounded,
                                iconColor: AppColors.primaryBlue,
                                label: 'Calls',
                                value: '${parsed.calls}${parsed.callsDetail != null ? " (${parsed.callsDetail})" : ""}',
                              ),
                            if (parsed.sms != null)
                              _DetailRow(
                                icon: Icons.chat_bubble_outline_rounded,
                                iconColor: Colors.green,
                                label: 'SMS',
                                value: parsed.sms!,
                              ),
                            if (parsed.topUp != null)
                              _DetailRow(
                                icon: Icons.account_balance_wallet_outlined,
                                iconColor: Colors.amber,
                                label: 'Talktime',
                                value: parsed.topUp!,
                              ),
                            if (parsed.summary != null && parsed.summary!.isNotEmpty)
                              _DetailRow(
                                icon: Icons.info_outline_rounded,
                                iconColor: Colors.blueGrey,
                                label: 'Note',
                                value: parsed.summary!,
                              ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Benefits
                    if (parsed.benefits.isNotEmpty) ...[
                      const Text('Benefits', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: parsed.benefits.map((b) => Chip(
                          label: Text(
                            b,
                            softWrap: true,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryBlue),
                          ),
                          backgroundColor: AppColors.primaryBlueLight.withValues(alpha: 0.1),
                          side: BorderSide.none,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        )).toList(),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],

                    // Full Provider Description (no fixed height, softWrap: true)
                    Text(
                      parsed.isTopUp ? 'Original Plan Description' : 'More Details',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Text(
                        plan.desc ?? 'No description provided.',
                        softWrap: true,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 3. Pinned Bottom Action Area (Never scrolls, never covered, safe for gesture/system bars)
            Container(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 12, AppSpacing.xl, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Colors.grey.shade200, width: 1),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    offset: const Offset(0, -2),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: onRecharge,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Recharge Now', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _PlanDetailsSheet = PlanDetailsSheet;

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          SizedBox(
            width: 95,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              softWrap: true,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonalMobileRecentContacts extends ConsumerWidget {
  const _PersonalMobileRecentContacts({
    required this.onSelectNumber,
    required this.onViewAllContacts,
  });

  final ValueChanged<String> onSelectNumber;
  final VoidCallback onViewAllContacts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentContacts = ref.watch(personalRecentContactsProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Recent Contacts',
                style: PersonalTheme.sectionTitle,
              ),
              TextButton(
                onPressed: onViewAllContacts,
                style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
                child: const Text(
                  'View All Contacts',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (recentContacts.isEmpty)
            PersonalSurface(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Icon(Icons.contacts_outlined, color: PersonalTheme.primary, size: 22),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Tap View All Contacts to select a number from your phonebook.',
                      style: PersonalTheme.itemSubtitle,
                    ),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: recentContacts.take(6).length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final contact = recentContacts[index];
                  return Material(
                    color: PersonalTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () => onSelectNumber(contact.mobileNumber),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 170,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PersonalTheme.border),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: PersonalTheme.primarySoft,
                              child: Text(
                                contact.initials,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: PersonalTheme.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    contact.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PersonalTheme.itemTitle,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    contact.mobileNumber,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PersonalTheme.caption,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}