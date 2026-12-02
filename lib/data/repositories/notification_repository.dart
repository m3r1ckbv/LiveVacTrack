import '../demo/demo_store.dart';
import '../models/app_notification.dart';
import '../models/quarantine.dart';

/// A staff member's inbox (`users/{uid}/notifications`).
abstract class NotificationRepository {
  /// Newest first.
  Stream<List<AppNotification>> watchForUser(String uid);

  Future<void> markRead(String uid, String notificationId);

  Future<void> markAllRead(String uid);
}

class DemoNotificationRepository implements NotificationRepository {
  DemoNotificationRepository(this._store);

  final DemoStore _store;

  @override
  Stream<List<AppNotification>> watchForUser(String uid) =>
      _store.watchNotifications(uid);

  @override
  Future<void> markRead(String uid, String notificationId) async =>
      _store.markNotificationRead(uid, notificationId);

  @override
  Future<void> markAllRead(String uid) async =>
      _store.markAllNotificationsRead(uid);
}

/// The wording of each notification, shared by demo and live mode so both
/// produce the same records.
class NotificationTemplates {
  const NotificationTemplates._();

  /// Roles told about quarantine changes: they issue and check permits.
  static const List<String> quarantineAudience = <String>['clerk', 'inspector'];

  static AppNotification quarantineDeclared({
    required String id,
    required Quarantine quarantine,
    required int revokedCount,
    required String createdBy,
    required DateTime at,
  }) {
    return AppNotification(
      id: id,
      type: NotificationType.quarantineDeclared,
      title: 'Quarantine: ${quarantine.areaName}',
      message: '${quarantine.reason}. New permits from this municipality/city '
          'are blocked; $revokedCount recent permit(s) were revoked.',
      createdAt: at,
      createdBy: createdBy,
      related: <String, String>{
        'collection': 'quarantines',
        'id': quarantine.id,
        'label': quarantine.areaName,
      },
    );
  }

  static AppNotification quarantineLifted({
    required String id,
    required Quarantine quarantine,
    required String createdBy,
    required DateTime at,
  }) {
    return AppNotification(
      id: id,
      type: NotificationType.quarantineLifted,
      title: 'Quarantine lifted: ${quarantine.areaName}',
      message: 'Permits can be issued for this municipality/city again.',
      createdAt: at,
      createdBy: createdBy,
      related: <String, String>{
        'collection': 'quarantines',
        'id': quarantine.id,
        'label': quarantine.areaName,
      },
    );
  }

  /// Sent to the clerk who issued the revoked permits.
  static AppNotification permitsRevoked({
    required String id,
    required Quarantine quarantine,
    required List<String> permitIds,
    required String createdBy,
    required DateTime at,
  }) {
    return AppNotification(
      id: id,
      type: NotificationType.permitsRevoked,
      title: '${permitIds.length} of your permit(s) revoked',
      message: 'Revoked by the quarantine in ${quarantine.areaName}: '
          '${permitIds.join(', ')}.',
      createdAt: at,
      createdBy: createdBy,
      permitIds: permitIds,
      related: <String, String>{
        'collection': 'quarantines',
        'id': quarantine.id,
        'label': quarantine.areaName,
      },
    );
  }

  static AppNotification accountCreated({
    required String id,
    required String displayName,
    required String roleLabel,
    required String createdBy,
    required DateTime at,
  }) {
    return AppNotification(
      id: id,
      type: NotificationType.accountCreated,
      title: 'Welcome to LiveVacTrack, $displayName',
      message: 'Your $roleLabel account is ready. Change your password from '
          'the Profile tab.',
      createdAt: at,
      createdBy: createdBy,
    );
  }
}
