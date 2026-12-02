import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/firestore_paths.dart';
import '../../core/errors/app_exception.dart';
import '../../core/errors/error_mapper.dart';
import '../../core/utils/quarantine_scope.dart';
import '../enums/quarantine_status.dart';
import '../models/app_notification.dart';
import '../models/app_user.dart';
import '../models/permit.dart';
import '../models/quarantine.dart';
import '../repositories/notification_repository.dart';
import '../repositories/quarantine_repository.dart';
import 'firebase_notification_repository.dart';

/// One write added to a batch.
typedef _Write = void Function(WriteBatch batch);

/// Quarantines for official accounts.
///
/// Declaring, activating and lifting run on the disease control officer's
/// device. The Cloud Functions that used to do this cannot be deployed on the
/// Spark plan. A quarantine covers its barangay's whole municipality/city:
/// declaring or re-activating it revokes, in the same write, the permits
/// issued there in the last [QuarantineScope.revokeWindowDays] days, and
/// lifting it lets new permits be issued again.
///
/// Every change also notifies the clerks and inspectors, in the same batch,
/// by adding a document to each one's `users/{uid}/notifications`
/// subcollection.
class FirebaseQuarantineRepository implements QuarantineRepository {
  FirebaseQuarantineRepository(this._firestore);

  final FirebaseFirestore _firestore;

  static const Duration _serverTimeout = Duration(seconds: 15);
  static const String _offlineMessage =
      'No connection. Quarantines can only be changed while online, so every '
      'affected permit is revoked at the same time.';

  /// Firestore allows at most 500 writes in one batch.
  static const int _batchLimit = 500;

  CollectionReference<Map<String, dynamic>> get _quarantines =>
      _firestore.collection(FirestorePaths.quarantines);

  @override
  Stream<List<Quarantine>> watchQuarantines() {
    return _quarantines
        .orderBy('startedAt', descending: true)
        .limit(50)
        .snapshots()
        .map((QuerySnapshot<Map<String, dynamic>> snapshot) => snapshot.docs
            .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                Quarantine.fromMap(doc.id, doc.data()))
            .toList());
  }

  @override
  Future<int> declareQuarantine({
    required String areaId,
    required String areaName,
    required String reason,
    required AppUser officer,
  }) async {
    final String area = areaId.trim();
    final String why = reason.trim();
    if (area.isEmpty || why.isEmpty) {
      throw const AppException('Select an area and enter a reason.');
    }

    await _ensureMunicipalityFree(area);

    final DateTime now = DateTime.now();
    final DocumentReference<Map<String, dynamic>> ref = _quarantines.doc();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> affected =
        await _affectedPermits(area, now);
    final Quarantine quarantine = Quarantine(
      id: ref.id,
      areaId: area,
      areaName: areaName.trim().isEmpty ? area : areaName.trim(),
      reason: why,
      status: QuarantineStatus.active,
      startedAt: now,
      declaredBy: officer.id,
    );

    await _commitAll(<_Write>[
      (WriteBatch batch) => batch.set(ref, <String, dynamic>{
            'areaId': quarantine.areaId,
            'areaName': quarantine.areaName,
            'reason': why,
            'status': 'active',
            'startedAt': Timestamp.fromDate(now),
            'declaredBy': officer.id,
            // Copy of users/{declaredBy}.displayName (denormalized).
            'declaredByName': officer.displayName,
            'sourceMessageId': null,
            'revokedPermitCount': affected.length,
            'createdAt': FieldValue.serverTimestamp(),
          }),
      ..._revocations(affected, now, ref.id),
      ...await _activationNotices(quarantine, affected, officer, now),
    ]);
    return affected.length;
  }

  @override
  Future<void> activateQuarantine({
    required String quarantineId,
    required AppUser officer,
  }) async {
    final Quarantine loaded = await _load(quarantineId);
    if (loaded.isActive) {
      throw const AppException('This quarantine is already active.');
    }
    await _ensureMunicipalityFree(loaded.areaId);

    final DateTime now = DateTime.now();
    final List<QueryDocumentSnapshot<Map<String, dynamic>>> affected =
        await _affectedPermits(loaded.areaId, now);
    final Quarantine quarantine = Quarantine(
      id: loaded.id,
      areaId: loaded.areaId,
      areaName: loaded.areaName,
      reason: loaded.reason,
      status: QuarantineStatus.active,
      startedAt: now,
      declaredBy: loaded.declaredBy,
    );

    await _commitAll(<_Write>[
      (WriteBatch batch) => batch.update(
            _quarantines.doc(quarantine.id),
            <String, dynamic>{
              'status': 'active',
              'startedAt': Timestamp.fromDate(now),
              'liftedAt': null,
              'revokedPermitCount': FieldValue.increment(affected.length),
              'updatedAt': FieldValue.serverTimestamp(),
            },
          ),
      ..._revocations(affected, now, quarantine.id),
      ...await _activationNotices(quarantine, affected, officer, now),
    ]);
  }

  @override
  Future<void> liftQuarantine({
    required String quarantineId,
    required AppUser officer,
  }) async {
    final Quarantine quarantine = await _load(quarantineId);
    if (!quarantine.isActive) {
      throw const AppException('This quarantine is already lifted.');
    }
    final DateTime now = DateTime.now();
    final List<String> audience = await _audience();
    await _commitAll(<_Write>[
      (WriteBatch batch) => batch.update(
            _quarantines.doc(quarantine.id),
            <String, dynamic>{
              'status': 'lifted',
              'liftedAt': Timestamp.fromDate(now),
              'updatedAt': FieldValue.serverTimestamp(),
            },
          ),
      for (final String uid in audience)
        _notify(
          uid,
          NotificationTemplates.quarantineLifted(
            id: '',
            quarantine: quarantine,
            createdBy: officer.id,
            at: now,
          ),
        ),
    ]);
  }

  // ------------------------------------------------------------ notifications

  /// Active clerks and inspectors: they issue and check permits, so they
  /// must hear about quarantine changes.
  Future<List<String>> _audience() async {
    final QuerySnapshot<Map<String, dynamic>> users = await _serverGet(
      _firestore
          .collection(FirestorePaths.users)
          .where('role', whereIn: NotificationTemplates.quarantineAudience)
          .get(const GetOptions(source: Source.server)),
    );
    return users.docs
        .where((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
            doc.data()['disabled'] != true && doc.data()['removed'] != true)
        .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) => doc.id)
        .toList();
  }

  /// A quarantine notice for every clerk and inspector, plus one
  /// permits-revoked notice per clerk who issued a revoked permit.
  Future<List<_Write>> _activationNotices(
    Quarantine quarantine,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> affected,
    AppUser officer,
    DateTime now,
  ) async {
    final List<String> audience = await _audience();
    final Map<String, List<String>> byClerk = <String, List<String>>{};
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in affected) {
      final String clerk = (doc.data()['requestedBy'] as String?) ?? '';
      if (clerk.isEmpty) continue;
      byClerk.putIfAbsent(clerk, () => <String>[]).add(doc.id);
    }
    return <_Write>[
      for (final String uid in audience)
        _notify(
          uid,
          NotificationTemplates.quarantineDeclared(
            id: '',
            quarantine: quarantine,
            revokedCount: affected.length,
            createdBy: officer.id,
            at: now,
          ),
        ),
      for (final MapEntry<String, List<String>> entry in byClerk.entries)
        _notify(
          entry.key,
          NotificationTemplates.permitsRevoked(
            id: '',
            quarantine: quarantine,
            permitIds: entry.value,
            createdBy: officer.id,
            at: now,
          ),
        ),
    ];
  }

  /// Adds a notification to `users/{uid}/notifications`.
  _Write _notify(String uid, AppNotification notification) {
    final DocumentReference<Map<String, dynamic>> ref =
        _firestore.collection(FirestorePaths.userNotifications(uid)).doc();
    return (WriteBatch batch) => batch.set(
          ref,
          FirebaseNotificationRepository.newDocument(notification),
        );
  }

  // ----------------------------------------------------------------- helpers

  /// One active quarantine per municipality/city: it already covers every
  /// barangay there.
  Future<void> _ensureMunicipalityFree(String areaId) async {
    final QuerySnapshot<Map<String, dynamic>> active = await _serverGet(
      _quarantines
          .where('status', isEqualTo: 'active')
          .get(const GetOptions(source: Source.server)),
    );
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in active.docs) {
      final Quarantine other = Quarantine.fromMap(doc.id, doc.data());
      if (QuarantineScope.sameMunicipality(other.areaId, areaId)) {
        throw AppException(
          'This municipality/city is already under an active quarantine '
          '(${other.areaName}).',
        );
      }
    }
  }

  Future<Quarantine> _load(String quarantineId) async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot = await _serverGet(
      _quarantines
          .doc(quarantineId)
          .get(const GetOptions(source: Source.server)),
    );
    if (!snapshot.exists) {
      throw const AppException('That quarantine no longer exists.');
    }
    return Quarantine.fromMap(snapshot.id, snapshot.data()!);
  }

  /// Permits a quarantine on [areaId] starting at [now] revokes: issued in
  /// the area's municipality/city within the last
  /// [QuarantineScope.revokeWindowDays] days.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _affectedPermits(
    String areaId,
    DateTime now,
  ) async {
    // Server side: issued permits from the window (index: status, issuedAt).
    // Client side: keep the ones in the same municipality/city.
    final QuerySnapshot<Map<String, dynamic>> recent = await _serverGet(
      _firestore
          .collection(FirestorePaths.permits)
          .where('status', isEqualTo: 'issued')
          .where(
            'issuedAt',
            isGreaterThanOrEqualTo:
                Timestamp.fromDate(QuarantineScope.revokeCutoff(now)),
          )
          .get(const GetOptions(source: Source.server)),
    );
    return recent.docs
        .where((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
            QuarantineScope.revokes(
              Permit.fromMap(doc.id, doc.data()),
              quarantineAreaId: areaId,
              quarantineAt: now,
            ))
        .toList();
  }

  List<_Write> _revocations(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> affected,
    DateTime now,
    String quarantineId,
  ) {
    final Map<String, dynamic> revoke = <String, dynamic>{
      'status': 'revoked',
      'revokedAt': Timestamp.fromDate(now),
      'revokedReason': 'quarantine',
      // Which quarantines/{id} revoked it (relationship).
      'revokedByQuarantineId': quarantineId,
    };
    return <_Write>[
      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in affected)
        (WriteBatch batch) => batch.update(doc.reference, revoke),
    ];
  }

  /// Commits [writes] in as few batches as possible. The quarantine change
  /// comes first, so in the usual case (under 500 writes) the quarantine, its
  /// revocations and its notifications are one atomic write.
  Future<void> _commitAll(List<_Write> writes) async {
    WriteBatch batch = _firestore.batch();
    int inBatch = 0;
    for (final _Write write in writes) {
      if (inBatch == _batchLimit) {
        await _write(batch.commit());
        batch = _firestore.batch();
        inBatch = 0;
      }
      write(batch);
      inBatch++;
    }
    if (inBatch > 0) await _write(batch.commit());
  }

  /// Runs a server read and turns "no connection" into a clear message.
  Future<T> _serverGet<T>(Future<T> read) async {
    try {
      return await read.timeout(_serverTimeout);
    } on TimeoutException {
      throw const AppException(_offlineMessage);
    } on FirebaseException catch (error) {
      if (error.code == 'unavailable') {
        throw const AppException(_offlineMessage);
      }
      throw ErrorMapper.firestore(error);
    }
  }

  Future<void> _write(Future<void> write) async {
    try {
      await write.timeout(_serverTimeout);
    } on TimeoutException {
      throw const AppException(_offlineMessage);
    } catch (error) {
      throw ErrorMapper.firestore(error);
    }
  }
}
