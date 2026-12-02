import '../../core/utils/date_utils.dart';

/// What a notification is about. The wire value is stored in Firestore.
enum NotificationType {
  quarantineDeclared('quarantine_declared'),
  quarantineLifted('quarantine_lifted'),
  permitsRevoked('permits_revoked'),
  accountCreated('account_created'),
  general('general');

  const NotificationType(this.wire);

  final String wire;

  static NotificationType fromWire(String? value) {
    for (final NotificationType type in NotificationType.values) {
      if (type.wire == value) return type;
    }
    return NotificationType.general;
  }
}

/// One item in a staff member's inbox.
///
/// Stored as a subcollection of the recipient:
/// `users/{recipientUid}/notifications/{notificationId}`. The recipient is the
/// parent document, so no `recipientUid` field is needed and a user's inbox is
/// read with one subcollection query.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.createdAt,
    this.read = false,
    this.readAt,
    this.createdBy,
    this.related,
    this.permitIds = const <String>[],
  });

  final String id;
  final NotificationType type;
  final String title;
  final String message;
  final DateTime createdAt;

  /// Unread notifications are counted on the bell badge.
  final bool read;
  final DateTime? readAt;

  /// uid of the staff member whose action created the notification.
  final String? createdBy;

  /// The record this notification points to, e.g.
  /// `{collection: 'quarantines', id: 'abc', label: 'Poblacion, Batac'}`.
  final Map<String, String>? related;

  /// Permits affected (for `permits_revoked`).
  final List<String> permitIds;

  AppNotification copyWith({bool? read, DateTime? readAt}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      message: message,
      createdAt: createdAt,
      read: read ?? this.read,
      readAt: readAt ?? this.readAt,
      createdBy: createdBy,
      related: related,
      permitIds: permitIds,
    );
  }

  factory AppNotification.fromMap(String id, Map<String, dynamic> map) {
    final Object? related = map['related'];
    final Object? permitIds = map['permitIds'];
    return AppNotification(
      id: id,
      type: NotificationType.fromWire(map['type'] as String?),
      title: (map['title'] as String?) ?? '',
      message: (map['message'] as String?) ?? '',
      createdAt: dateFromValue(map['createdAt']) ?? DateTime.now(),
      read: map['read'] == true,
      readAt: dateFromValue(map['readAt']),
      createdBy: map['createdBy'] as String?,
      related: related is Map
          ? related.map(
              (Object? key, Object? value) =>
                  MapEntry<String, String>('$key', '${value ?? ''}'),
            )
          : null,
      permitIds: permitIds is List
          ? permitIds.map((Object? e) => '$e').toList()
          : const <String>[],
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'type': type.wire,
        'title': title,
        'message': message,
        'createdAt': createdAt,
        'read': read,
        'readAt': readAt,
        'createdBy': createdBy,
        if (related != null) 'related': related,
        if (permitIds.isNotEmpty) 'permitIds': permitIds,
      };
}
