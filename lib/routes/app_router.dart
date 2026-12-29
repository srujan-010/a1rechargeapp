// lib/routes/app_router.dart
// Go Router configuration with auth guard, named routes, typed parameters,
// and consistent page transitions (fade + slide, 200ms, easeOutCubic).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/constants/route_names.dart';
import '../core/providers/core_providers.dart';
import '../core/providers/maintenance_provider.dart';
import '../features/maintenance/presentation/maintenance_screen.dart';
import '../core/utils/logger.dart';
import '../features/auth/provider/auth_provider.dart';
import '../features/auth/models/auth_state.dart';

// Import screens (using placeholder references — implemented in Phases 2-12)
import '../features/auth/screens/splash_screen.dart';
import '../features/auth/screens/onboarding_screen.dart';
import '../features/auth/screens/login_screen.dart';
import '../features/auth/screens/otp_screen.dart';
import '../features/auth/screens/registration_screen.dart';
// import '../features/authentication/presentation/mpin_setup_screen.dart';
// import '../features/authentication/presentation/biometric_prompt_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/services/presentation/services_screen.dart';
import '../features/wallet/presentation/wallet_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/wallet/presentation/wallet_statement_screen.dart';
import '../features/wallet/presentation/wallet_topup_screen.dart';
import '../features/wallet/presentation/transaction_details_screen.dart';
import '../features/wallet/domain/models/wallet_transaction.dart';
import '../features/recharge/presentation/mobile_recharge_screen.dart';
import '../features/recharge/presentation/plan_selection_screen.dart';
import '../features/recharge/presentation/recharge_confirmation_screen.dart';
import '../features/recharge/presentation/recharge_receipt_screen.dart';
import '../features/recharge/presentation/recharge_processing_screen.dart';
import '../features/recharge/presentation/recharge_pending_screen.dart';
import '../features/recharge/presentation/recharge_failed_screen.dart';
import '../features/recharge/domain/models/recharge_result.dart';
import '../features/recharge/presentation/recharge_providers.dart';

import '../features/dth/presentation/dth_recharge_screen.dart';
import '../features/dth/presentation/dth_plans_screen.dart';
import '../features/dth/presentation/dth_confirmation_screen.dart';
import '../features/dth/presentation/dth_receipt_screen.dart';
import '../features/bbps/presentation/bbps_screen.dart';
import '../features/bbps/presentation/bbps_state_selection_screen.dart';

import '../features/gas/presentation/screens/gas_operator_selection_screen.dart';
import '../features/gas/presentation/screens/gas_fetch_screen.dart';
import '../features/gas/presentation/screens/gas_pay_confirm_screen.dart';
import '../features/gas/domain/models/gas_models.dart';

import '../features/fastag/presentation/screens/fastag_operator_selection_screen.dart';
import '../features/fastag/presentation/screens/fastag_fetch_screen.dart';
import '../features/fastag/presentation/screens/fastag_recharge_amount_screen.dart';
import '../features/fastag/presentation/screens/fastag_pay_confirm_screen.dart';

import '../features/commission/presentation/commission_slab_screen.dart';
import '../features/bbps/presentation/bbps_biller_screen.dart';
import '../features/bbps/presentation/bbps_fetch_screen.dart';
import '../features/bbps/presentation/bbps_pay_confirm_screen.dart';
import '../features/aeps/presentation/aeps_screen.dart';
import '../features/aeps/presentation/aeps_transaction_screen.dart';
import '../features/aeps/presentation/biometric_auth_screen.dart';
import '../features/aeps/presentation/aeps_receipt_screen.dart';
import '../features/aeps/domain/models/aeps_models.dart';
import '../features/dmt/presentation/dmt_screen.dart';
import '../features/dmt/presentation/dmt_beneficiaries_screen.dart';
import '../features/dmt/presentation/dmt_add_beneficiary_screen.dart';
import '../features/dmt/presentation/dmt_transfer_screen.dart';
import '../features/dmt/presentation/dmt_receipt_screen.dart';
import '../features/dmt/domain/models/dmt_models.dart';
import '../features/insurance/presentation/insurance_screen.dart';
import '../features/insurance/presentation/insurance_product_screen.dart';
import '../features/loan/presentation/loan_screen.dart';
import '../features/loan/presentation/loan_emi_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/wallet_mpin/presentation/create_mpin_screen.dart';
import '../features/wallet_mpin/presentation/confirm_mpin_screen.dart';
import '../features/wallet_mpin/presentation/change_mpin_screen.dart';
import '../features/wallet_mpin/presentation/forgot_mpin_screen.dart';
import '../features/wallet_mpin/presentation/reset_mpin_screen.dart';
import '../features/wallet_mpin/presentation/wallet_mpin_screen.dart';
import '../features/security_pin/presentation/security_pin_screen.dart';
import '../features/security_pin/presentation/create_security_pin_screen.dart';
import '../features/security_pin/presentation/change_security_pin_screen.dart';
import '../features/security_pin/presentation/forgot_security_pin_screen.dart';
import '../features/security_pin/presentation/reset_security_pin_screen.dart';
import '../features/security_pin/presentation/security_pin_unlock_screen.dart';
import '../features/security_pin/providers/security_pin_provider.dart';
import '../features/payment/providers/payment_session_provider.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/settings/presentation/device_info_screen.dart';
import '../features/support/presentation/need_help_screen.dart';
import '../features/settings/presentation/privacy_policy_screen.dart';
import '../features/settings/presentation/terms_conditions_screen.dart';
import '../features/settings/presentation/refund_policy_screen.dart';
import '../features/settings/presentation/about_app_screen.dart';
import '../features/support/presentation/support_screen.dart';
import '../features/profile/presentation/bank_details_screen.dart';
import '../features/profile/presentation/add_bank_screen.dart';
import '../features/profile/presentation/personal_info_screen.dart';
import '../features/profile/presentation/kyc_screen.dart';
import '../features/admin/presentation/admin_wallet_screen.dart';
import '../features/personal/presentation/benefits_savings_screen.dart';

import 'shell_scaffold.dart';

// ─── Router Provider ──────────────────────────────────────────────────────────

final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final sessionListenable = _SessionListenable(ref);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: RouteNames.splash,
    refreshListenable: sessionListenable,
    redirect: (context, state) {
      final authState = ref.read(authNotifierProvider);
      final hasJwt = ref.read(hasValidJwtProvider).valueOrNull ?? false;
      final sessionUser = ref.read(sessionProvider).valueOrNull;

      final secPinState = ref.read(securityPinProvider);
      final bool isSecPinConfigured = secPinState.securityPinConfigured ?? (sessionUser?.hasSecurityPin ?? false);
      final bool isSecPinEnabled = secPinState.securityPinEnabled ?? (sessionUser?.securityPinEnabled ?? isSecPinConfigured);
      final bool isProtectionActive = isSecPinConfigured && isSecPinEnabled;
      final isUnlocked = secPinState.isAppUnlocked;

      final isAuthenticated = (authState is AuthStateAuthenticated) || (hasJwt && sessionUser != null);
      final isAuthRoute = state.matchedLocation.startsWith('/auth');
      final isSplash = state.matchedLocation == RouteNames.splash;
      final isAppLockRoute = state.matchedLocation == RouteNames.appLock;
      final isForgotResetPinRoute = state.matchedLocation.startsWith('/security-pin/forgot') || state.matchedLocation.startsWith('/security-pin/reset');

      final paymentSession = ref.read(paymentSessionProvider);

      AppLogger.info('Router Redirect Check: CurrentRoute=${state.matchedLocation}, AuthState=${authState.runtimeType}, hasJwt=$hasJwt, isAuthenticated=$isAuthenticated, isProtectionActive=$isProtectionActive, isUnlocked=$isUnlocked, isPaymentInProgress=${paymentSession.isPaymentInProgress}', tag: 'Router');

      // Allow splash to always render
      if (isSplash) return null;

      // Global Maintenance Mode guard (highest priority across entire app)
      final maintenanceState = ref.read(maintenanceProvider);
      final isMaintenanceRoute = state.matchedLocation == RouteNames.maintenance;
      if (maintenanceState.isMaintenanceActive) {
        if (isMaintenanceRoute) return null;
        AppLogger.info('[MAINTENANCE] Router redirect triggered -> ${RouteNames.maintenance}', tag: 'Maintenance');
        return RouteNames.maintenance;
      }
      if (isMaintenanceRoute) {
        if (!isAuthenticated) return RouteNames.otpLogin;
        if (isProtectionActive && !isUnlocked) return RouteNames.appLock;
        return RouteNames.dashboard;
      }

      // 0. Active Razorpay Payment Session -> Bypass security lock redirect to preserve payment flow
      if (paymentSession.isPaymentInProgress) {
        AppLogger.info('Router Decision: Active Razorpay Payment Session (${paymentSession.status}). Security PIN lock bypassed.', tag: 'Router');
        return null;
      }

      // 1. Unauthenticated → redirect to OTP login
      if (!isAuthenticated && !isAuthRoute) {
        AppLogger.info('Router Decision: Redirecting Unauthenticated user to ${RouteNames.otpLogin}', tag: 'Router');
        return RouteNames.otpLogin;
      }

      // 2. Authenticated
      if (isAuthenticated) {
        // Security PIN protection enabled & app locked -> Gate access to App Lock screen
        if (isProtectionActive && !isUnlocked) {
          if (isAppLockRoute || isForgotResetPinRoute) return null;

          AppLogger.info('Router Decision: Security PIN required. Redirecting to ${RouteNames.appLock}', tag: 'Router');
          return RouteNames.appLock;
        }

        // Authenticated & Unlocked (or PIN not configured) -> Redirect away from Auth / AppLock routes
        if (isAuthRoute || isAppLockRoute) {
          AppLogger.info('Router Decision: Redirecting Authenticated & Unlocked user to ${RouteNames.dashboard}', tag: 'Router');
          return RouteNames.dashboard;
        }
      }

      return null; // No redirect needed
    },

    routes: [
      // ─── Splash & Maintenance ──────────────────────────────────────
        GoRoute(
          path: RouteNames.splash,
          builder: (context, state) => const SplashScreen(),
        ),
        GoRoute(
          path: RouteNames.maintenance,
          builder: (context, state) => const MaintenanceScreen(),
        ),
        GoRoute(
          path: RouteNames.onboarding,
          pageBuilder: (context, state) => CustomTransitionPage(
            key: state.pageKey,
            child: const OnboardingScreen(),
            transitionsBuilder: (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
          ),
        ),

      // ─── MPIN Flows ────────────────────────────────────────────────
      GoRoute(
        path: RouteNames.createMpin,
        name: RouteNames.createMpin,
        builder: (context, state) => const CreateMpinScreen(),
      ),
      GoRoute(
        path: RouteNames.confirmMpin,
        name: RouteNames.confirmMpin,
        builder: (context, state) {
          final originalMpin = state.extra as String? ?? '';
          return ConfirmMpinScreen(originalMpin: originalMpin);
        },
      ),
      GoRoute(
        path: RouteNames.forgotMpin,
        name: RouteNames.forgotMpin,
        builder: (context, state) => const ForgotMpinScreen(),
      ),
      GoRoute(
        path: RouteNames.resetMpin,
        name: RouteNames.resetMpin,
        builder: (context, state) => const ResetMpinScreen(),
      ),

      // ─── Security PIN Flows ──────────────────────────────────────────
      GoRoute(
        path: RouteNames.appLock,
        name: RouteNames.appLock,
        builder: (context, state) => const SecurityPinUnlockScreen(),
      ),
      GoRoute(
        path: RouteNames.createSecurityPin,
        name: RouteNames.createSecurityPin,
        builder: (context, state) => const CreateSecurityPinScreen(),
      ),
      GoRoute(
        path: RouteNames.changeSecurityPin,
        name: RouteNames.changeSecurityPin,
        builder: (context, state) => const ChangeSecurityPinScreen(),
      ),
      GoRoute(
        path: RouteNames.forgotSecurityPin,
        name: RouteNames.forgotSecurityPin,
        builder: (context, state) => const ForgotSecurityPinScreen(),
      ),
      GoRoute(
        path: RouteNames.resetSecurityPin,
        name: RouteNames.resetSecurityPin,
        builder: (context, state) => const ResetSecurityPinScreen(),
      ),

      // ─── Authentication ────────────────────────────────────────────
      GoRoute(
        path: RouteNames.otpLogin,
        name: 'otp-login',
        pageBuilder: (context, state) => _slideUpPage(
          state: state,
          child: const LoginScreen(),
        ),
        routes: [
          GoRoute(
            path: 'verify',
            name: 'otp-verify',
            pageBuilder: (context, state) {
              final extra = state.extra as Map<String, dynamic>? ?? {};
              final phone = extra['phone'] as String? ?? '';
              return _slideRightPage(
                state: state,
                child: OtpScreen(phone: phone),
              );
            },
          ),
        ],
      ),
      GoRoute(
        path: '/auth/register',
        name: 'register',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? {};
          return _slideUpPage(
            state: state,
            child: RegistrationScreen(
              mobile: extra['mobile'] ?? extra['phone'] ?? '',
              tempSessionToken: extra['tempSessionToken'] ?? '',
            ),
          );
        },
      ),
      GoRoute(
        path: RouteNames.registration,
        name: 'registration',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? {};
          return _slideUpPage(
            state: state,
            child: RegistrationScreen(
              mobile: extra['mobile'] ?? extra['phone'] ?? '',
              tempSessionToken: extra['tempSessionToken'] ?? '',
            ),
          );
        },
      ),
      GoRoute(
        path: '/need-help',
        name: 'need-help',
        pageBuilder: (context, state) {
          final txn = state.extra as WalletTransaction;
          return _slideUpPage(
            state: state,
            child: NeedHelpScreen(transaction: txn),
          );
        },
      ),
      GoRoute(
        path: '/personal/benefits',
        name: RouteNames.personalBenefits,
        pageBuilder: (context, state) => _slideRightPage(
          state: state,
          child: const BenefitsSavingsScreen(),
        ),
      ),
      // GoRoute(
      //   path: RouteNames.mpinSetup,
      //   name: 'mpin-setup',
      //   pageBuilder: (context, state) => _slideRightPage(
      //     state: state,
      //     child: const MpinSetupScreen(),
      //   ),
      // ),
      // GoRoute(
      //   path: RouteNames.biometricPrompt,
      //   name: 'biometric',
      //   pageBuilder: (context, state) => _slideRightPage(
      //     state: state,
      //     child: const BiometricPromptScreen(),
      //   ),
      // ),

      // ─── Shell (Bottom Nav) ────────────────────────────────────────
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => ShellScaffold(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.dashboard,
                name: 'dashboard',
                pageBuilder: (context, state) => _fadePage(
                  state: state,
                  child: const DashboardScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.transactionHistory,
                name: 'history',
                pageBuilder: (context, state) => _slideRightPage(
                  state: state,
                  child: const HistoryScreen(),
                ),
                routes: [
                  GoRoute(
                    path: 'detail/:txnId',
                    name: 'transaction-detail',
                    pageBuilder: (context, state) => _slideRightPage(
                      state: state,
                      child: TransactionDetailsScreen(
                        txnId: state.pathParameters['txnId'] ?? '',
                        transaction: state.extra as WalletTransaction?,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Services branch — grid of all available services
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/shell/services',
                name: 'services',
                pageBuilder: (context, state) => _fadePage(
                  state: state,
                  child: const ServicesScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.wallet,
                name: 'wallet',
                pageBuilder: (context, state) => _fadePage(
                  state: state,
                  child: const WalletScreen(),
                ),
                routes: [
                  GoRoute(
                    path: 'statement',
                    name: 'wallet-statement',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const WalletStatementScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'topup',
                    name: 'wallet-topup',
                    parentNavigatorKey: rootNavigatorKey,
                    pageBuilder: (c, s) {
                      double? initialAmt;
                      if (s.extra is num) {
                        initialAmt = (s.extra as num).toDouble();
                      } else if (s.extra is Map) {
                        final map = s.extra as Map;
                        if (map['initialAmount'] is num) {
                          initialAmt = (map['initialAmount'] as num).toDouble();
                        } else if (map['suggestedAmountPaise'] is num) {
                          initialAmt = (map['suggestedAmountPaise'] as num).toDouble() / 100;
                        }
                      }
                      return _slideUpPage(
                        state: s,
                        child: WalletTopupScreen(initialAmount: initialAmt),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RouteNames.profileView,
                name: 'profile',
                pageBuilder: (context, state) => _fadePage(
                  state: state,
                  child: const ProfileScreen(),
                ),
                routes: [
                  GoRoute(
                    path: 'change-mpin',
                    name: 'change-mpin',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const ChangeMpinScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'wallet-mpin',
                    name: 'wallet-mpin',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const WalletMpinScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'security-pin',
                    name: 'security-pin',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const SecurityPinScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'personal-info',
                    name: 'personal-info',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const PersonalInfoScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'kyc',
                    name: 'kyc',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const KycScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'commission-slab',
                    name: 'commission-slab',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const CommissionSlabScreen(),
                    ),
                  ),
                  GoRoute(
                    path: 'bank',
                    name: 'bank-details',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const BankDetailsScreen(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'change-mpin',
                        name: RouteNames.changeMpin,
                        pageBuilder: (context, state) => _slideRightPage(
                          state: state,
                          child: const ChangeMpinScreen(),
                        ),
                      ),
                      GoRoute(
                        path: 'add-bank',
                        name: 'add-bank',
                        pageBuilder: (c, s) {
                          final extra = s.extra as Map<String, dynamic>?;
                          return _slideUpPage(
                            state: s,
                            child: AddBankScreen(extraData: extra),
                          );
                        },
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'biometric',
                    name: 'biometric-settings',
                    pageBuilder: (c, s) => _slideRightPage(
                      state: s,
                      child: const _PlaceholderScreen(title: 'Biometric Settings'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // ─── Feature Routes (push over shell) ────────────────────────
      GoRoute(
        path: RouteNames.mobileRecharge,
        name: 'mobile-recharge',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const MobileRechargeScreen()),
      ),
      GoRoute(
        path: RouteNames.rechargePlans,
        name: 'mobile-recharge-plans',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const PlanSelectionScreen()),
      ),
      GoRoute(
        path: RouteNames.rechargeConfirm,
        name: 'mobile-recharge-confirm',
        pageBuilder: (c, s) => _slideUpPage(state: s, child: const RechargeConfirmationScreen()),
      ),
      GoRoute(
        path: RouteNames.rechargeReceipt,
        name: 'mobile-recharge-receipt',
        pageBuilder: (c, s) {
          final receipt = _resolveRechargeReceipt(s, ref);
          if (receipt == null) {
            return _fadePage(state: s, child: const _ReceiptUnavailableScreen());
          }
          return _fadePage(state: s, child: RechargeReceiptScreen(receipt: receipt));
        },
      ),
      GoRoute(
        path: RouteNames.rechargeProcessing,
        name: 'recharge-processing',
        pageBuilder: (c, s) {
          final data = s.extra as Map<String, dynamic>? ?? {};
          return _fadePage(state: s, child: RechargeProcessingScreen(data: data));
        },
      ),
      GoRoute(
        path: RouteNames.rechargePending,
        name: 'recharge-pending',
        pageBuilder: (c, s) {
          final receipt = _resolveRechargeReceipt(s, ref);
          if (receipt == null) {
            return _fadePage(state: s, child: const _ReceiptUnavailableScreen());
          }
          return _fadePage(state: s, child: RechargePendingScreen(receipt: receipt));
        },
      ),
      GoRoute(
        path: RouteNames.rechargeFailed,
        name: 'recharge-failed',
        pageBuilder: (c, s) {
          final receipt = _resolveRechargeReceipt(s, ref);
          if (receipt == null) {
            return _fadePage(state: s, child: const _ReceiptUnavailableScreen());
          }
          return _fadePage(state: s, child: RechargeFailedScreen(receipt: receipt));
        },
      ),

      GoRoute(
        path: RouteNames.dthRecharge,
        name: 'dth-recharge',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DthRechargeScreen()),
      ),
      GoRoute(
        path: RouteNames.dthPlans,
        name: 'dth-plans',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DthPlansScreen()),
      ),
      GoRoute(
        path: RouteNames.dthConfirm,
        name: 'dth-confirm',
        pageBuilder: (c, s) => _slideUpPage(state: s, child: const DthConfirmationScreen()),
      ),
      GoRoute(
        path: RouteNames.dthReceipt,
        name: 'dth-receipt',
        pageBuilder: (c, s) {
          final receipt = _resolveRechargeReceipt(s, ref);
          if (receipt == null) {
            return _fadePage(state: s, child: const _ReceiptUnavailableScreen());
          }
          return _fadePage(state: s, child: DthReceiptScreen(receipt: receipt));
        },
      ),
      GoRoute(
        path: RouteNames.bbps,
        name: 'bbps',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const BbpsScreen()),
      ),
      GoRoute(
        path: RouteNames.bbpsStateSelection,
        name: 'bbps-states',
        pageBuilder: (c, s) {
          final category = s.pathParameters['category'] ?? 'electricity';
          return _slideRightPage(state: s, child: BbpsStateSelectionScreen(category: category));
        },
      ),
      GoRoute(
        path: RouteNames.bbpsBiller,
        name: 'bbps-biller',
        pageBuilder: (c, s) {
          final category = s.pathParameters['category'] ?? 'electricity';
          final stateParam = s.uri.queryParameters['state'];
          return _slideRightPage(state: s, child: BbpsBillerScreen(category: category, state: stateParam));
        },
      ),
      GoRoute(
        path: RouteNames.bbpsBillFetch,
        name: 'bbps-fetch',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideRightPage(state: s, child: BbpsFetchScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.bbpsPayConfirm,
        name: 'bbps-pay',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideUpPage(state: s, child: BbpsPayConfirmScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.gas,
        name: 'gas',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const GasOperatorSelectionScreen()),
      ),
      GoRoute(
        path: RouteNames.gasBillFetch,
        name: 'gas-fetch',
        pageBuilder: (c, s) {
          final operator = s.extra as GasOperator?;
          if (operator == null) {
            return _slideRightPage(state: s, child: const Scaffold(body: Center(child: Text('Invalid Provider'))));
          }
          return _slideRightPage(state: s, child: GasFetchScreen(operator: operator));
        },
      ),
      GoRoute(
        path: RouteNames.gasPayConfirm,
        name: 'gas-pay',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideUpPage(state: s, child: GasPayConfirmScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.fastag,
        name: 'fastag',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const FastagOperatorSelectionScreen()),
      ),
      GoRoute(
        path: RouteNames.fastagFetch,
        name: 'fastag-fetch',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideRightPage(state: s, child: FastagFetchScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.fastagRechargeAmount,
        name: 'fastag-recharge',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideRightPage(state: s, child: FastagRechargeAmountScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.fastagPayConfirm,
        name: 'fastag-pay',
        pageBuilder: (c, s) {
          final billerId = s.pathParameters['billerId'] ?? '';
          return _slideUpPage(state: s, child: FastagPayConfirmScreen(billerId: billerId));
        },
      ),
      GoRoute(
        path: RouteNames.aeps,
        name: 'aeps',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AepsScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsCashWithdrawal,
        name: 'aeps-cash-withdrawal',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AepsTransactionScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsBalanceEnquiry,
        name: 'aeps-balance-enquiry',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AepsTransactionScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsMiniStatement,
        name: 'aeps-mini-statement',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AepsTransactionScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsAadhaarPay,
        name: 'aeps-aadhaar-pay',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AepsTransactionScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsBiometric,
        name: 'aeps-biometric',
        pageBuilder: (c, s) => _slideUpPage(state: s, child: const BiometricAuthScreen()),
      ),
      GoRoute(
        path: RouteNames.aepsReceipt,
        name: 'aeps-receipt',
        pageBuilder: (c, s) {
          final result = s.extra as AepsResult?;
          if (result == null) {
            return _fadePage(state: s, child: const Scaffold(body: Center(child: Text('Invalid Receipt'))));
          }
          return _fadePage(state: s, child: AepsReceiptScreen(result: result));
        },
      ),
      GoRoute(
        path: RouteNames.dmt,
        name: 'dmt',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DmtScreen()),
      ),
      GoRoute(
        path: RouteNames.dmtBeneficiaries,
        name: 'dmt-beneficiaries',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DmtBeneficiariesScreen()),
      ),
      GoRoute(
        path: RouteNames.dmtAddBeneficiary,
        name: 'dmt-add-beneficiary',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DmtAddBeneficiaryScreen()),
      ),
      GoRoute(
        path: RouteNames.dmtTransfer,
        name: 'dmt-transfer',
        pageBuilder: (c, s) {
          final beneficiaryId = s.pathParameters['beneficiaryId'] ?? '';
          return _slideRightPage(state: s, child: DmtTransferScreen(beneficiaryId: beneficiaryId));
        },
      ),
      GoRoute(
        path: RouteNames.dmtReceipt,
        name: 'dmt-receipt',
        pageBuilder: (c, s) {
          final result = s.extra as DmtResult?;
          if (result == null) {
            return _fadePage(state: s, child: const Scaffold(body: Center(child: Text('Invalid Receipt'))));
          }
          return _fadePage(state: s, child: DmtReceiptScreen(result: result));
        },
      ),
      GoRoute(
        path: RouteNames.insurance,
        name: 'insurance',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const InsuranceScreen()),
      ),
      GoRoute(
        path: RouteNames.insuranceProduct,
        name: 'insurance-product',
        pageBuilder: (c, s) {
          final productId = s.pathParameters['productId'] ?? '';
          return _slideRightPage(state: s, child: InsuranceProductScreen(productId: productId));
        },
      ),
      GoRoute(
        path: RouteNames.loan,
        name: 'loan',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const LoanScreen()),
      ),
      GoRoute(
        path: RouteNames.loanEmi,
        name: 'loan-emi',
        pageBuilder: (c, s) {
          final providerId = s.pathParameters['providerId'] ?? '';
          return _slideRightPage(state: s, child: LoanEmiScreen(providerId: providerId));
        },
      ),
      GoRoute(
        path: RouteNames.notifications,
        name: 'notifications',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const NotificationsScreen()),
      ),
      GoRoute(
        path: RouteNames.settings,
        name: 'settings',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const SettingsScreen()),
      ),
      GoRoute(
        path: RouteNames.privacyPolicy,
        name: 'privacy-policy',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const PrivacyPolicyScreen()),
      ),
      GoRoute(
        path: RouteNames.termsAndConditions,
        name: 'terms-and-conditions',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const TermsConditionsScreen()),
      ),
      GoRoute(
        path: RouteNames.refundPolicy,
        name: 'refund-policy',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const RefundPolicyScreen()),
      ),
      GoRoute(
        path: RouteNames.aboutApp,
        name: 'about-app',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AboutAppScreen()),
      ),
      GoRoute(
        path: RouteNames.deviceInfo,
        name: 'device-info',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const DeviceInfoScreen()),
      ),
      GoRoute(
        path: RouteNames.support,
        name: 'support',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const SupportScreen()),
      ),
      GoRoute(
        path: RouteNames.adminWalletCredit,
        name: 'admin-wallet-credit',
        pageBuilder: (c, s) => _slideRightPage(state: s, child: const AdminWalletScreen()),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text('Route not found: ${state.uri}'),
          ],
        ),
      ),
    ),
  );
});

// ─── Page Transition Helpers ──────────────────────────────────────────────────

CustomTransitionPage<T> _fadePage<T>({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 200),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        ),
        child: child,
      );
    },
  );
}

CustomTransitionPage<T> _slideRightPage<T>({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 250),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final slide = Tween<Offset>(
        begin: const Offset(1.0, 0.0),
        end: Offset.zero,
      ).animate(CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      ));
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return SlideTransition(
        position: slide,
        child: FadeTransition(opacity: fade, child: child),
      );
    },
  );
}

CustomTransitionPage<T> _slideUpPage<T>({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 300),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final slide = Tween<Offset>(
        begin: const Offset(0.0, 1.0),
        end: Offset.zero,
      ).animate(CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      ));
      return SlideTransition(position: slide, child: child);
    },
  );
}

// ─── Auth Redirect Listenable ─────────────────────────────────────────────────

class _SessionListenable extends ChangeNotifier {
  _SessionListenable(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
    ref.listen(authNotifierProvider, (_, __) => notifyListeners());
    ref.listen(hasValidJwtProvider, (_, __) => notifyListeners());
    ref.listen(securityPinProvider, (_, __) => notifyListeners());
    ref.listen(paymentSessionProvider, (_, __) => notifyListeners());
    ref.listen(maintenanceProvider, (_, __) => notifyListeners());
  }
}

// ─── End Router ─────────────────────────────────────────────────────────────

// ─── Generic Placeholder Screen ───────────────────────────────────────────────
// Used for profile sub-routes that are not yet implemented.

class _PlaceholderScreen extends StatelessWidget {
  const _PlaceholderScreen({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Text('$title — coming soon'),
      ),
    );
  }
}

RechargeReceipt? _resolveRechargeReceipt(GoRouterState s, Ref ref) {
  final extra = s.extra;
  if (extra is RechargeReceipt) {
    return extra;
  }
  if (extra is Map) {
    try {
      return RechargeReceipt.fromJson(Map<String, dynamic>.from(extra));
    } catch (_) {}
  }
  final cached = ref.read(lastRechargeReceiptProvider);
  if (cached == null) return null;
  final txnId = s.pathParameters['txnId'];
  if (txnId != null && txnId.isNotEmpty && cached.transactionId != txnId) {
    return cached;
  }
  return cached;
}

class _ReceiptUnavailableScreen extends StatelessWidget {
  const _ReceiptUnavailableScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transaction Receipt'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(RouteNames.dashboard),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.receipt_long_rounded, size: 56, color: Color(0xFF64748B)),
              const SizedBox(height: 16),
              const Text(
                'Receipt details are no longer in memory.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'You can view the latest status and full receipt from Transaction History.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => context.go(RouteNames.dashboard),
                child: const Text('Back to Dashboard'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.go(RouteNames.transactionHistory),
                child: const Text('Open Transaction History'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
