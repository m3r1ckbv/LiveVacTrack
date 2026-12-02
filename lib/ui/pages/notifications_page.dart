import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/app_notification.dart';
import '../../data/models/app_user.dart';
import '../../state/notification_providers.dart';
import '../../state/repository_providers.dart';
import '../organisms/notification_list_view.dart';
import 'page_helpers.dart';

/// Shows `users/{uid}/notifications` for the signed-in staff member.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({required this.user, super.key});

  final AppUser user;

  static Future<void> open(BuildContext context, AppUser user) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => NotificationsPage(user: user)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<AppNotification>> async =
        ref.watch(notificationsProvider(user.id));
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: NotificationListView(
        notifications: async.value ?? <AppNotification>[],
        loading: async.isLoading,
        error: errorTextFor(async),
        onOpen: (AppNotification notification) {
          if (notification.read) return;
          _run(
            context,
            ref.read(notificationRepositoryProvider).markRead(
                  user.id,
                  notification.id,
                ),
          );
        },
        onMarkAllRead: () => _run(
          context,
          ref.read(notificationRepositoryProvider).markAllRead(user.id),
        ),
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<void> action) async {
    try {
      await action;
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }
}

/// App-bar bell with the unread count. Opens [NotificationsPage].
class NotificationBell extends ConsumerWidget {
  const NotificationBell({required this.user, super.key});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int unread = ref.watch(unreadNotificationCountProvider(user.id));
    return IconButton(
      tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
      onPressed: () => NotificationsPage.open(context, user),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text('$unread'),
        child: Icon(
          unread > 0
              ? Icons.notifications_rounded
              : Icons.notifications_none_rounded,
        ),
      ),
    );
  }
}
