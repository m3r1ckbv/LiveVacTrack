import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_spacing.dart';
import '../../data/models/app_notification.dart';
import '../atoms/app_button.dart';
import '../atoms/app_skeleton.dart';
import '../molecules/empty_state.dart';
import '../molecules/error_banner.dart';
import '../molecules/notification_tile.dart';
import '../templates/list_template.dart';

/// A staff member's inbox. Tapping an item marks it read.
class NotificationListView extends StatelessWidget {
  const NotificationListView({
    required this.notifications,
    required this.loading,
    super.key,
    this.error,
    this.onOpen,
    this.onMarkAllRead,
  });

  final List<AppNotification> notifications;
  final bool loading;
  final String? error;
  final void Function(AppNotification notification)? onOpen;
  final VoidCallback? onMarkAllRead;

  @override
  Widget build(BuildContext context) {
    final int unread =
        notifications.where((AppNotification n) => !n.read).length;

    final Widget body;
    if (loading && notifications.isEmpty) {
      body = const SkeletonList();
    } else if (error != null && notifications.isEmpty) {
      body = ErrorBanner(message: error!);
    } else if (notifications.isEmpty) {
      body = const EmptyState(
        title: 'No notifications',
        message: 'Quarantine changes and account notices will appear here.',
        icon: Icons.notifications_none_rounded,
      );
    } else {
      body = Column(
        children: <Widget>[
          for (int i = 0; i < notifications.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: AppSpacing.sm),
            NotificationTile(
              notification: notifications[i],
              onTap: onOpen == null ? null : () => onOpen!(notifications[i]),
            ),
          ],
        ],
      );
    }

    return ListTemplate(
      title: 'Notifications',
      subtitle: unread == 0 ? 'All caught up' : '$unread unread',
      action: unread == 0 || onMarkAllRead == null
          ? null
          : AppButton(
              label: 'Mark all read',
              onPressed: onMarkAllRead,
              icon: Icons.done_all_rounded,
              compact: true,
              expand: false,
            ),
      child: body,
    );
  }
}
