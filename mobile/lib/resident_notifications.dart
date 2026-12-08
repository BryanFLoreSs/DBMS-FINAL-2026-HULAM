import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

/// Filter groups for the resident Notification Center.
enum NotificationFilterGroup {
  all('All', Icons.notifications_none_rounded),
  listings('Listings', Icons.inventory_2_outlined),
  schedule('Schedule', Icons.auto_fix_high_rounded),
  messages('Messages', Icons.chat_bubble_outline_rounded),
  promotions('Promotions', Icons.campaign_outlined),
  alerts('Alerts', Icons.verified_user_outlined);

  const NotificationFilterGroup(this.label, this.icon);
  final String label;
  final IconData icon;

  bool matchesCategory(String category) => switch (this) {
    NotificationFilterGroup.all => true,
    NotificationFilterGroup.listings =>
      category == 'listing_review' || category == 'booking_request',
    NotificationFilterGroup.schedule => category == 'schedule',
    NotificationFilterGroup.messages => category == 'message',
    NotificationFilterGroup.promotions =>
      category == 'promotion' || category == 'announcement',
    NotificationFilterGroup.alerts =>
      category == 'payment' ||
          category == 'overdue_alert' ||
          category == 'id_verification' ||
          category == 'system',
  };
}

/// A single in-app notification row returned by `get_my_notifications`.
@immutable
class ResidentNotificationItem {
  const ResidentNotificationItem({
    required this.notificationId,
    required this.audience,
    required this.category,
    required this.title,
    required this.body,
    this.actionPath,
    this.actionType,
    this.actionPayload = const {},
    this.emailStatus = 'not_requested',
    required this.isRead,
    required this.createdAt,
  });

  final int notificationId;
  final String audience;
  final String category;
  final String title;
  final String body;
  final String? actionPath;
  final String? actionType;
  final Map<String, dynamic> actionPayload;
  final String emailStatus;
  final bool isRead;
  final DateTime createdAt;

  int? get listingId => (actionPayload['listing_id'] as num?)?.toInt();
  int? get requestId => (actionPayload['request_id'] as num?)?.toInt();
  int? get offerId => (actionPayload['offer_id'] as num?)?.toInt();
  String? get listingName {
    final raw = (actionPayload['listing_name'] as String?)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String? get counterpartName {
    final raw = (actionPayload['counterpart_name'] as String?)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  NotificationFilterGroup get filterGroup {
    for (final group in NotificationFilterGroup.values) {
      if (group == NotificationFilterGroup.all) continue;
      if (group.matchesCategory(category)) return group;
    }
    return NotificationFilterGroup.alerts;
  }

  String get categoryLabel => switch (category) {
    'listing_review' => 'Listing',
    'booking_request' => 'Booking',
    'schedule' => 'Schedule',
    'message' => 'Message',
    'promotion' => 'Promotion',
    'announcement' => 'Announcement',
    'payment' => 'Payment',
    'overdue_alert' => 'Overdue',
    'id_verification' => 'ID Verification',
    _ => 'System',
  };

  IconData get categoryIcon => switch (category) {
    'listing_review' => Icons.inventory_2_outlined,
    'booking_request' => Icons.assignment_outlined,
    'schedule' => Icons.auto_fix_high_rounded,
    'message' => Icons.chat_bubble_outline_rounded,
    'promotion' => Icons.workspace_premium_outlined,
    'announcement' => Icons.campaign_outlined,
    'payment' => Icons.payments_outlined,
    'overdue_alert' => Icons.warning_amber_rounded,
    'id_verification' => Icons.badge_outlined,
    _ => Icons.info_outline_rounded,
  };

  HulamTone get categoryTone => switch (category) {
    'promotion' || 'payment' => HulamTone.success,
    'schedule' || 'overdue_alert' =>
      category == 'overdue_alert' ? HulamTone.danger : HulamTone.attention,
    'listing_review' ||
    'booking_request' ||
    'message' ||
    'announcement' ||
    'id_verification' => HulamTone.info,
    _ => HulamTone.neutral,
  };

  String? get effectiveActionType {
    final explicit = actionType?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return switch (category) {
      'listing_review' => 'open_listing',
      'booking_request' => 'open_requests',
      'schedule' => listingId != null ? 'auto_arrange_dates' : 'open_requests',
      'message' => 'open_chat',
      'promotion' => 'open_profile',
      'announcement' => 'open_explore',
      'payment' || 'overdue_alert' => 'open_requests',
      'id_verification' => 'open_verification',
      _ => null,
    };
  }

  String? get primaryActionLabel => switch (effectiveActionType) {
    'auto_arrange_dates' => 'Auto-arrange dates',
    'open_schedule' => 'Open schedule',
    'open_chat' => category == 'schedule' ? 'Message owner' : 'Reply in chat',
    'open_listing' => 'View my listings',
    'open_inbox' => 'Review in Inbox',
    'open_requests' => 'View request',
    'open_profile' => 'View perks & level',
    'open_explore' => 'Browse Explore',
    'open_verification' => 'Check ID status',
    'respond_date_offer' => 'Review offer',
    'request_new_dates' => 'Pick new dates',
    _ => null,
  };

  IconData get primaryActionIcon => switch (effectiveActionType) {
    'auto_arrange_dates' => Icons.auto_fix_high_rounded,
    'open_schedule' => Icons.calendar_month_outlined,
    'open_chat' => Icons.chat_bubble_outline_rounded,
    'open_listing' => Icons.inventory_2_outlined,
    'open_inbox' => Icons.inbox_outlined,
    'open_requests' => Icons.receipt_long_outlined,
    'open_profile' => Icons.workspace_premium_outlined,
    'open_explore' => Icons.explore_outlined,
    'open_verification' => Icons.badge_outlined,
    'respond_date_offer' => Icons.event_available_outlined,
    'request_new_dates' => Icons.edit_calendar_outlined,
    _ => Icons.arrow_forward_rounded,
  };

  ({String actionType, String label})? get secondaryAction {
    final primary = effectiveActionType;
    if (primary == 'auto_arrange_dates') {
      return (actionType: 'open_inbox', label: 'View inbox');
    }
    if (primary == 'open_inbox' && listingId != null) {
      return (actionType: 'auto_arrange_dates', label: 'Auto-arrange dates');
    }
    if (category == 'schedule' && primary == 'open_chat') {
      return (actionType: 'open_requests', label: 'View requests');
    }
    return null;
  }

  ResidentNotificationItem copyWith({bool? isRead}) {
    return ResidentNotificationItem(
      notificationId: notificationId,
      audience: audience,
      category: category,
      title: title,
      body: body,
      actionPath: actionPath,
      actionType: actionType,
      actionPayload: actionPayload,
      emailStatus: emailStatus,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
    );
  }

  static ResidentNotificationItem? fromRow(Map<String, dynamic> row) {
    final id = (row['notification_id'] as num?)?.toInt();
    final title = (row['title'] as String?)?.trim();
    final body = (row['body'] as String?)?.trim();
    if (id == null ||
        title == null ||
        title.isEmpty ||
        body == null ||
        body.isEmpty) {
      return null;
    }
    final rawPayload = row['action_payload'];
    final payload = rawPayload is Map
        ? Map<String, dynamic>.from(rawPayload)
        : const <String, dynamic>{};

    return ResidentNotificationItem(
      notificationId: id,
      audience: (row['audience'] as String?) ?? 'user',
      category: (row['category'] as String?) ?? 'system',
      title: title,
      body: body,
      actionPath: row['action_path'] as String?,
      actionType: row['action_type'] as String?,
      actionPayload: payload,
      emailStatus: (row['email_status'] as String?) ?? 'not_requested',
      isRead: row['is_read'] == true,
      createdAt:
          DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Fetches notifications visible to the signed-in resident.
Future<List<ResidentNotificationItem>> fetchResidentNotifications(
  SupabaseClient client, {
  int limit = 80,
}) async {
  final raw = await client.rpc<List<dynamic>>(
    'get_my_notifications',
    params: {'limit_count': limit},
  );
  return [
    for (final row in raw)
      if (row is Map)
        ?ResidentNotificationItem.fromRow(Map<String, dynamic>.from(row)),
  ];
}

/// Fetches the unread notification count safely, returning 0 if unavailable.
Future<int> fetchUnreadNotificationCount(SupabaseClient client) async {
  try {
    final raw = await client.rpc<dynamic>('get_my_unread_notification_count');
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 0;
  } catch (_) {
    return 0;
  }
}

/// Marks a single notification (or all visible notifications when null) as read.
Future<void> markResidentNotificationRead(
  SupabaseClient client, {
  int? notificationId,
}) async {
  await client.rpc<void>(
    'mark_notification_read',
    params: {'target_notification_id': notificationId},
  );
}

/// Top-bar bell icon button with live unread counter badge.
class ResidentNotificationBellButton extends StatelessWidget {
  const ResidentNotificationBellButton({
    super.key,
    required this.unreadCount,
    required this.onPressed,
  });

  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final badgeText = unreadCount > 9 ? '9+' : '$unreadCount';

    return Semantics(
      button: true,
      label: unreadCount > 0
          ? 'Notifications ($unreadCount unread)'
          : 'Notifications',
      child: IconButton(
        onPressed: onPressed,
        tooltip: 'Notifications',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              unreadCount > 0
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_outlined,
            ),
            if (unreadCount > 0)
              Positioned(
                right: -5,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 16,
                  ),
                  decoration: BoxDecoration(
                    color: colors.error,
                    borderRadius: BorderRadius.circular(HulamRadius.pill),
                    border: Border.all(color: colors.surface, width: 1.5),
                  ),
                  child: Text(
                    badgeText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.onError,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Resident Notification Center with category filters and inline quick-actions
/// (including Auto-arrange dates, Reply in chat, View perks, etc.).
class ResidentNotificationsScreen extends StatefulWidget {
  const ResidentNotificationsScreen({
    super.key,
    required this.client,
    required this.onAction,
    this.initialFilter = NotificationFilterGroup.all,
  });

  final SupabaseClient client;
  final void Function(ResidentNotificationItem item, String actionType)
  onAction;
  final NotificationFilterGroup initialFilter;

  @override
  State<ResidentNotificationsScreen> createState() =>
      _ResidentNotificationsScreenState();
}

class _ResidentNotificationsScreenState
    extends State<ResidentNotificationsScreen> {
  late NotificationFilterGroup _filter;
  List<ResidentNotificationItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await fetchResidentNotifications(widget.client);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications right now.';
        _loading = false;
      });
    }
  }

  Future<void> _markAllRead() async {
    setState(() {
      _items = [for (final item in _items) item.copyWith(isRead: true)];
    });
    try {
      await markResidentNotificationRead(widget.client);
    } catch (_) {
      // Optimistic read state already applied.
    }
  }

  void _triggerAction(ResidentNotificationItem item, String actionType) {
    if (!item.isRead) {
      setState(() {
        _items = [
          for (final row in _items)
            row.notificationId == item.notificationId
                ? row.copyWith(isRead: true)
                : row,
        ];
      });
      markResidentNotificationRead(
        widget.client,
        notificationId: item.notificationId,
      ).catchError((_) {});
    }
    Navigator.of(context).pop();
    widget.onAction(item, actionType);
  }

  String _formatRelativeTime(DateTime dt) {
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unreadCount = _items.where((i) => !i.isRead).length;
    final filtered = _items
        .where((item) => _filter.matchesCategory(item.category))
        .toList();

    return Scaffold(
      appBar: ResidentAppBar(
        title: 'Notifications',
        actions: [
          if (unreadCount > 0)
            TextButton(
              onPressed: _markAllRead,
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.lg,
                HulamSpace.sm,
                HulamSpace.lg,
                HulamSpace.sm,
              ),
              child: HulamFilterBar(
                children: [
                  for (final group in NotificationFilterGroup.values)
                    () {
                      final groupUnread = _items
                          .where(
                            (i) =>
                                !i.isRead && group.matchesCategory(i.category),
                          )
                          .length;
                      final label = groupUnread > 0
                          ? '${group.label} ($groupUnread)'
                          : group.label;
                      return HulamFilterChip(
                        label: label,
                        icon: group.icon,
                        selected: _filter == group,
                        onTap: () => setState(() => _filter = group),
                      );
                    }(),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.7),
            ),
            Expanded(
              child: _loading && _items.isEmpty
                  ? const HulamSkeletonList(
                      style: HulamSkeletonStyle.row,
                      count: 6,
                      label: 'Loading notifications',
                    )
                  : _error != null && _items.isEmpty
                  ? HulamStateMessage(
                      icon: Icons.cloud_off_outlined,
                      title: 'Notifications unavailable',
                      message: _error!,
                      tone: HulamTone.danger,
                      actionLabel: 'Retry',
                      onAction: _load,
                    )
                  : filtered.isEmpty
                  ? HulamStateMessage(
                      icon: Icons.notifications_none_rounded,
                      title: _filter == NotificationFilterGroup.all
                          ? 'No notifications yet'
                          : 'No ${_filter.label.toLowerCase()} notifications',
                      message: 'Updates for listings, borrower schedules, messages, and promotions will show up here.',
                      actionLabel: _filter == NotificationFilterGroup.all
                          ? null
                          : 'Show all',
                      onAction: _filter == NotificationFilterGroup.all
                          ? null
                          : () => setState(
                              () => _filter = NotificationFilterGroup.all,
                            ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(HulamSpace.lg),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: HulamSpace.md),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final primaryAction = item.effectiveActionType;
                          final primaryLabel = item.primaryActionLabel;
                          final secondary = item.secondaryAction;

                          return Card(
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                HulamRadius.lg,
                              ),
                              side: BorderSide(
                                color: item.isRead
                                    ? colors.outlineVariant.withValues(
                                        alpha: 0.7,
                                      )
                                    : colors.primary.withValues(alpha: 0.45),
                                width: item.isRead ? 1 : 1.5,
                              ),
                            ),
                            color: item.isRead
                                ? colors.surface
                                : colors.primaryContainer.withValues(
                                    alpha: 0.2,
                                  ),
                            child: InkWell(
                              onTap: primaryAction == null
                                  ? () {
                                      if (!item.isRead) {
                                        setState(() {
                                          _items = [
                                            for (final row in _items)
                                              row.notificationId ==
                                                      item.notificationId
                                                  ? row.copyWith(isRead: true)
                                                  : row,
                                          ];
                                        });
                                        markResidentNotificationRead(
                                          widget.client,
                                          notificationId: item.notificationId,
                                        ).catchError((_) {});
                                      }
                                    }
                                  : () => _triggerAction(item, primaryAction),
                              child: Padding(
                                padding: const EdgeInsets.all(HulamSpace.md),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        HulamStatusChip(
                                          label: item.categoryLabel,
                                          tone: item.categoryTone,
                                          icon: item.categoryIcon,
                                        ),
                                        const Spacer(),
                                        if (!item.isRead) ...[
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: colors.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        Text(
                                          _formatRelativeTime(item.createdAt),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: HulamSpace.sm),
                                    Text(
                                      item.title,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: item.isRead
                                                ? FontWeight.w600
                                                : FontWeight.w800,
                                          ),
                                    ),
                                    const SizedBox(height: HulamSpace.xs),
                                    Text(
                                      item.body,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                    if (primaryAction != null &&
                                        primaryLabel != null) ...[
                                      const SizedBox(height: HulamSpace.md),
                                      Wrap(
                                        spacing: HulamSpace.sm,
                                        runSpacing: HulamSpace.xs,
                                        children: [
                                          FilledButton.tonalIcon(
                                            onPressed: () => _triggerAction(
                                              item,
                                              primaryAction,
                                            ),
                                            icon: Icon(
                                              item.primaryActionIcon,
                                              size: 16,
                                            ),
                                            label: Text(primaryLabel),
                                          ),
                                          if (secondary != null)
                                            OutlinedButton(
                                              onPressed: () => _triggerAction(
                                                item,
                                                secondary.actionType,
                                              ),
                                              child: Text(secondary.label),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
