import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/app_notification.dart';
import 'repository_providers.dart';

/// The signed-in staff member's inbox: `users/{uid}/notifications`.
final notificationsProvider =
    StreamProvider.family<List<AppNotification>, String>(
  (Ref ref, String uid) =>
      ref.watch(notificationRepositoryProvider).watchForUser(uid),
);

final unreadNotificationCountProvider =
    Provider.family<int, String>((Ref ref, String uid) {
  final List<AppNotification> rows =
      ref.watch(notificationsProvider(uid)).value ?? <AppNotification>[];
  return rows.where((AppNotification n) => !n.read).length;
});
