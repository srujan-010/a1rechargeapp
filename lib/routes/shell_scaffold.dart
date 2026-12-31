// lib/routes/shell_scaffold.dart
// Bottom navigation shell scaffold shared across all 5 main tabs.
// Persistent navigation state via StatefulShellRoute.indexedStack.

import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/app_colors.dart';
import '../core/services/recharge_session_manager.dart';

import '../core/providers/core_providers.dart';
import '../core/providers/maintenance_provider.dart';
import '../core/utils/route_resolver.dart';
import '../features/announcements/domain/models/admin_announcement.dart';
import '../features/announcements/presentation/announcement_provider.dart';
import '../features/announcements/presentation/widgets/announcement_popup_dialog.dart';

class ShellScaffold extends ConsumerWidget {
  const ShellScaffold({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _retailerTabs = [
    _TabItem(icon: Icons.home_outlined, activeIcon: Icons.home, label: 'Home'),
    _TabItem(icon: Icons.history_outlined, activeIcon: Icons.history, label: 'History'),
    _TabItem(icon: Icons.grid_view_outlined, activeIcon: Icons.grid_view, label: 'Services'),
    _TabItem(icon: Icons.account_balance_wallet_outlined, activeIcon: Icons.account_balance_wallet, label: 'Wallet'),
    _TabItem(icon: Icons.person_outline, activeIcon: Icons.person, label: 'Profile'),
  ];

  static const _personalTabs = [
    _TabItem(icon: Icons.home_outlined, activeIcon: Icons.home, label: 'Home'),
    _TabItem(icon: Icons.history_outlined, activeIcon: Icons.history, label: 'History'),
    _TabItem(icon: Icons.local_offer_outlined, activeIcon: Icons.local_offer_rounded, label: 'Offers'),
    _TabItem(icon: Icons.person_outline, activeIcon: Icons.person, label: 'Profile'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep wallet real-time sync manager actively listening while user is in main shell
    ref.watch(walletSyncManagerProvider);

    final userSession = ref.watch(sessionProvider).valueOrNull;
    final isPersonal = userSession?.isPersonal ?? false;
    final activeTabs = isPersonal ? _personalTabs : _retailerTabs;

    // Map personal tab index to shell branch index (since personal skips Wallet at branch index 3)
    int getBranchIndex(int tabIndex) {
      if (!isPersonal) return tabIndex;
      // For personal: Tab 0 -> Branch 0 (Home), Tab 1 -> Branch 1 (History), Tab 2 -> Branch 2 (Services), Tab 3 -> Branch 4 (Profile)
      if (tabIndex < 3) return tabIndex;
      return 4;
    }

    int getTabIndex(int branchIndex) {
      if (!isPersonal) return branchIndex;
      if (branchIndex < 3) return branchIndex;
      if (branchIndex == 4) return 3;
      return 0;
    }

    final currentTabIndex = getTabIndex(shell.currentIndex);

    return Scaffold(
      extendBody: true, // Crucial for floating nav bar
      body: Stack(
        children: [
          shell,
          const _AnnouncementPopupHost(),
        ],
      ),
      bottomNavigationBar: _CustomBottomNav(
        tabs: activeTabs,
        currentIndex: currentTabIndex,
        onTap: (tabIndex) {
          HapticFeedback.lightImpact();
          // Leaving current service flow on bottom nav tab change
          ref.read(rechargeSessionProvider.notifier).endSession();
          final targetBranch = getBranchIndex(tabIndex);
          shell.goBranch(
            targetBranch,
            initialLocation: targetBranch == shell.currentIndex,
          );
        },
      ),
    );
  }
}

class _AnnouncementPopupHost extends ConsumerStatefulWidget {
  const _AnnouncementPopupHost();

  @override
  ConsumerState<_AnnouncementPopupHost> createState() => _AnnouncementPopupHostState();
}

class _AnnouncementPopupHostState extends ConsumerState<_AnnouncementPopupHost> {
  ProviderSubscription<AnnouncementState>? _announcementSub;
  ProviderSubscription<MaintenanceState>? _maintenanceSub;
  bool _postFrameScheduled = false;

  @override
  void initState() {
    super.initState();
    _announcementSub = ref.listenManual<AnnouncementState>(
      announcementProvider,
      (_, next) => _scheduleCheck(next),
    );
    _maintenanceSub = ref.listenManual<MaintenanceState>(
      maintenanceProvider,
      (_, __) => _scheduleCheck(ref.read(announcementProvider)),
    );
    _scheduleCheck(ref.read(announcementProvider));
  }

  @override
  void dispose() {
    _announcementSub?.close();
    _maintenanceSub?.close();
    super.dispose();
  }

  void _scheduleCheck(AnnouncementState state) {
    if (_postFrameScheduled) return;
    final userSession = ref.read(sessionProvider).valueOrNull;
    final maintenance = ref.read(maintenanceProvider);
    if (userSession == null || maintenance.isMaintenanceActive) return;

    final popup = state.currentPopup;
    if (popup == null || state.isPopupShowing) return;

    final notifier = ref.read(announcementProvider.notifier);
    if (!notifier.tryClaimPopupForPresentation(popup.id)) return;

    _postFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameScheduled = false;
      if (!mounted) {
        notifier.releasePopupLock();
        return;
      }
      _presentAnnouncementDialog(popup);
    });
  }

  Future<void> _presentAnnouncementDialog(AdminAnnouncement announcement) async {
    final notifier = ref.read(announcementProvider.notifier);
    unawaited(notifier.markPopupPresented(announcement));

    var handledDismiss = false;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: !announcement.isBlockingEmergency,
        builder: (dialogContext) {
          return AnnouncementPopupDialog(
            announcement: announcement,
            onDismiss: () {
              handledDismiss = true;
              Navigator.of(dialogContext).pop();
              notifier.dismissAnnouncement(announcement, action: 'dismiss');
            },
            onActionTap: announcement.actionLabel.isNotEmpty &&
                    announcement.actionDestination.isNotEmpty
                ? () {
                    handledDismiss = true;
                    Navigator.of(dialogContext).pop();
                    notifier.dismissAnnouncement(announcement, action: 'action');
                    if (mounted) {
                      final target = RouteResolver.resolve(announcement.actionDestination);
                      context.go(target);
                    }
                  }
                : null,
          );
        },
      );
    } finally {
      if (!handledDismiss) {
        await notifier.dismissAnnouncement(announcement, action: 'barrier_or_back');
      } else {
        notifier.releasePopupLock();
      }
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _CustomBottomNav extends StatelessWidget {
  const _CustomBottomNav({
    required this.tabs,
    required this.currentIndex,
    required this.onTap,
  });

  final List<_TabItem> tabs;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.9), // Glass base
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: List.generate(tabs.length, (i) {
                  final tab = tabs[i];
                  final isActive = currentIndex == i;
                  return _NavItem(
                    tab: tab,
                    isActive: isActive,
                    onTap: () => onTap(i),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.tab,
    required this.isActive,
    required this.onTap,
  });

  final _TabItem tab;
  final bool isActive;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );
  late final Animation<double> _scaleAnimation = Tween<double>(begin: 1.0, end: 0.9).animate(_controller);

  void _onTapDown(TapDownDetails details) => _controller.forward();
  void _onTapUp(TapUpDetails details) => _controller.reverse();
  void _onTapCancel() => _controller.reverse();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.tab.label,
      button: true,
      selected: widget.isActive,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        onTap: () {
          widget.onTap();
        },
        child: ScaleTransition(
          scale: _scaleAnimation,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: widget.isActive ? 16 : 12,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: widget.isActive ? AppColors.primaryBlue : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.isActive ? widget.tab.activeIcon : widget.tab.icon,
                  size: 24,
                  color: widget.isActive ? Colors.white : AppColors.textSecondary,
                ),
                if (widget.isActive) ...[
                  const SizedBox(width: 8),
                  Text(
                    widget.tab.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ]
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem {
  const _TabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}
