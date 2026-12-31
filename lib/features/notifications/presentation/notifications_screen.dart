import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_names.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/utils/app_navigation.dart';
import '../../../core/utils/route_resolver.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../announcements/presentation/announcement_provider.dart';
import '../../announcements/presentation/widgets/admin_announcements_tab.dart';
import '../domain/models/app_notification.dart';
import 'notification_formatter.dart';
import 'notifications_providers.dart';
import 'widgets/notification_category_badge.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final ScrollController _scrollController = ScrollController();
  DisplayNotificationCategory? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 250) {
      ref.read(notificationsProvider.notifier).fetchMore();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    await ref.read(notificationsProvider.notifier).refreshSilently();
  }

  @override
  Widget build(BuildContext context) {
    final notificationsAsync = ref.watch(notificationsProvider);
    final rawNotifications = notificationsAsync.valueOrNull;
    final isPersonal = ref.watch(sessionProvider).valueOrNull?.isPersonal ?? false;
    final unreadCount = ref.watch(unreadNotificationsCountProvider);

    final visibleNotifications = rawNotifications
        ?.where((n) => NotificationFormatter.isVisibleForAccount(n, isPersonal: isPersonal))
        .toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          titleSpacing: 4,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
            onPressed: () => AppNavigation.pop(context, fallbackRoute: RouteNames.dashboard),
          ),
          title: Row(
            children: [
              const Text(
                'Notifications',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                ),
              ),
              if (unreadCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$unreadCount unread',
                    style: const TextStyle(
                      color: Color(0xFF1565C0),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (unreadCount > 0)
              TextButton(
                onPressed: () {
                  ref.read(notificationsProvider.notifier).markAllAsRead();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('All notifications marked as read'),
                      duration: Duration(seconds: 1),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
                child: const Text(
                  'Mark all read',
                  style: TextStyle(
                    color: Color(0xFF1565C0),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            const SizedBox(width: 6),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(46),
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: TabBar(
                labelColor: const Color(0xFF1565C0),
                unselectedLabelColor: const Color(0xFF64748B),
                indicatorColor: const Color(0xFF1565C0),
                indicatorWeight: 2.5,
                labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                tabs: [
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Notifications'),
                        if (unreadCount > 0) ...[
                          const SizedBox(width: 6),
                          _CountBadge(count: unreadCount),
                        ],
                      ],
                    ),
                  ),
                  Tab(
                    child: Consumer(
                      builder: (context, ref, _) {
                        final unreadAnn = ref.watch(
                          announcementProvider.select((s) => s.unreadHistoryCount),
                        );
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Announcements'),
                            if (unreadAnn > 0) ...[
                              const SizedBox(width: 6),
                              _CountBadge(count: unreadAnn),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        body: TabBarView(
          children: [
            _buildNotificationsBody(
              context,
              notificationsAsync,
              visibleNotifications,
              isPersonal: isPersonal,
            ),
            const AdminAnnouncementsTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationsBody(
    BuildContext context,
    AsyncValue<List<AppNotification>> notificationsAsync,
    List<AppNotification>? notifications, {
    required bool isPersonal,
  }) {
    if (notificationsAsync.isLoading && notifications == null) {
      return const _NotificationsSkeleton();
    }

    if (notificationsAsync.hasError && notifications == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded, size: 44, color: Color(0xFFDC2626)),
              const SizedBox(height: 12),
              const Text(
                'Unable to load notifications',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => ref.invalidate(notificationsProvider),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1565C0),
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (notifications == null || notifications.isEmpty) {
      return RefreshIndicator(
        onRefresh: _onRefresh,
        color: const Color(0xFF1565C0),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEFF6FF),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.notifications_none_rounded,
                          size: 36,
                          color: Color(0xFF1565C0),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'No notifications yet',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isPersonal
                            ? 'We will notify you here about your recharges, bill payments, and account security.'
                            : 'We will notify you here about your recharges, wallet updates, and account security.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          color: Color(0xFF64748B),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Collect only categories that actually exist in the list
    final availableCategories = <DisplayNotificationCategory>{};
    for (final n in notifications) {
      availableCategories.add(NotificationFormatter.classifyCategory(n));
    }

    final activeFilter = availableCategories.contains(_selectedCategory) ? _selectedCategory : null;
    final filtered = activeFilter == null
        ? notifications
        : notifications
            .where((n) => NotificationFormatter.classifyCategory(n) == activeFilter)
            .toList();

    // Group into Today, Yesterday, This Week, Earlier
    final grouped = <NotificationDateGroup, List<AppNotification>>{
      NotificationDateGroup.today: [],
      NotificationDateGroup.yesterday: [],
      NotificationDateGroup.thisWeek: [],
      NotificationDateGroup.earlier: [],
    };
    for (final n in filtered) {
      grouped[NotificationFormatter.dateGroupFor(n.timestamp)]!.add(n);
    }

    final isLoadingMore = ref.watch(notificationsProvider.notifier).isLoadingMore;

    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: const Color(0xFF1565C0),
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (availableCategories.length > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      _CategoryChip(
                        label: 'All',
                        selected: activeFilter == null,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      ...availableCategories.map((cat) {
                        return Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: _CategoryChip(
                            label: NotificationFormatter.categoryLabel(cat),
                            selected: activeFilter == cat,
                            onTap: () => setState(() => _selectedCategory = cat),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
          for (final group in NotificationDateGroup.values)
            if (grouped[group]!.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    NotificationFormatter.dateGroupLabel(group),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.separated(
                  itemCount: grouped[group]!.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final notif = grouped[group]![index];
                    return _NotificationCard(
                      key: ValueKey(notif.id),
                      notif: notif,
                    );
                  },
                ),
              ),
            ],
          if (isLoadingMore)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF1565C0)),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFF1565C0),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: selected ? Colors.white : const Color(0xFF334155),
      ),
      backgroundColor: Colors.white,
      selectedColor: const Color(0xFF1565C0),
      side: BorderSide(color: selected ? const Color(0xFF1565C0) : const Color(0xFFE2E8F0)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }
}

class _NotificationCard extends ConsumerWidget {
  const _NotificationCard({super.key, required this.notif});
  final AppNotification notif;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formatted = NotificationFormatter.format(notif);
    final hasAction = notif.action != null && notif.action!.trim().isNotEmpty;

    return Dismissible(
      key: ValueKey('dismiss_${notif.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: const Color(0xFFDC2626),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      onDismissed: (_) {
        ref.read(notificationsProvider.notifier).deleteNotification(notif.id);
      },
      child: Material(
        color: notif.isRead ? Colors.white : const Color(0xFFF8FAFF),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (!notif.isRead) {
              ref.read(notificationsProvider.notifier).markAsRead(notif.id);
            }
            if (hasAction) {
              final target = RouteResolver.resolve(notif.action);
              context.push(target);
            }
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: notif.isRead ? const Color(0xFFE2E8F0) : const Color(0xFFBFDBFE),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NotificationCategoryBadge(
                  notif: notif,
                  category: formatted.category,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              formatted.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: notif.isRead ? FontWeight.w600 : FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          if (!notif.isRead) ...[
                            const SizedBox(width: 8),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF1565C0),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatted.message,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.42,
                          color: Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${NotificationFormatter.categoryLabel(formatted.category)} • ${formatted.friendlyTime}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (hasAction)
                            const Text(
                              'View →',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1565C0),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationsSkeleton extends StatelessWidget {
  const _NotificationsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: 6,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, __) => const SkeletonBox(
        width: double.infinity,
        height: 88,
        borderRadius: 14,
      ),
    );
  }
}
