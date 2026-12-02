import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/firestore_paths.dart';
import '../../core/errors/error_mapper.dart';
import '../models/app_notification.dart';
import '../repositories/notification_repository.dart';

/// Reads and updates `users/{uid}/notifications`.
///
/// Notifications are created by the action that causes them (declaring or
/// lifting a quarantine, creating a staff account), in the same batch as that
/// action; see [FirebaseQuarantineRepository] and
/// [FirebaseStaffAccountService].
class FirebaseNotificationRepository implements NotificationRepository {
  FirebaseNotificationRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _inbox(String uid) =>
      _firestore.collection(FirestorePaths.userNotifications(uid));

  @override
  Stream<List<AppNotification>> watchForUser(String uid) {
    return _inbox(uid)
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((QuerySnapshot<Map<String, dynamic>> snapshot) => snapshot.docs
            .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                AppNotification.fromMap(doc.id, doc.data()))
            .toList());
  }

  @override
  Future<void> markRead(String uid, String notificationId) async {
    try {
      await _inbox(uid).doc(notificationId).update(<String, dynamic>{
        'read': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      throw ErrorMapper.firestore(error);
    }
  }

  @override
  Future<void> markAllRead(String uid) async {
    try {
      final QuerySnapshot<Map<String, dynamic>> unread =
          await _inbox(uid).where('read', isEqualTo: false).get();
      if (unread.docs.isEmpty) return;
      final WriteBatch batch = _firestore.batch();
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in unread.docs) {
        batch.update(doc.reference, <String, dynamic>{
          'read': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    } catch (error) {
      throw ErrorMapper.firestore(error);
    }
  }

  /// Firestore data for a new notification. `createdAt` uses the server
  /// clock so every inbox sorts the same way.
  static Map<String, dynamic> newDocument(AppNotification notification) =>
      <String, dynamic>{
        ...notification.toMap(),
        'read': false,
        'readAt': null,
        'createdAt': FieldValue.serverTimestamp(),
      };
}
