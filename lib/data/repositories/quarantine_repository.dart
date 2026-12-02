import '../../core/errors/app_exception.dart';
import '../demo/demo_store.dart';
import '../enums/quarantine_status.dart';
import '../models/app_user.dart';
import '../models/permit.dart';
import '../models/quarantine.dart';
import '../services/auth_service.dart';
import 'notification_repository.dart';

abstract class QuarantineRepository {
  Stream<List<Quarantine>> watchQuarantines();

  Future<int> declareQuarantine({
    required String areaId,
    required String areaName,
    required String reason,
    required AppUser officer,
  });

  Future<void> activateQuarantine({
    required String quarantineId,
    required AppUser officer,
  });

  Future<void> liftQuarantine({
    required String quarantineId,
    required AppUser officer,
  });
}

class DemoQuarantineRepository implements QuarantineRepository {
  DemoQuarantineRepository(this._store);

  final DemoStore _store;

  @override
  Stream<List<Quarantine>> watchQuarantines() => _store.watchQuarantines();

  @override
  Future<int> declareQuarantine({
    required String areaId,
    required String areaName,
    required String reason,
    required AppUser officer,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final Quarantine? existing = _store.activeQuarantineFor(areaId);
    if (existing != null) {
      throw AppException(
        'This municipality is already under quarantine '
        '(${existing.areaName}).',
      );
    }

    final DateTime now = DateTime.now();
    final List<Permit> revoked = <Permit>[];
    _store.revokePermitsForArea(areaId, quarantineAt: now, revoked: revoked);
    final Quarantine quarantine = Quarantine(
      id: 'QTN-${now.millisecondsSinceEpoch}',
      areaId: areaId,
      areaName: areaName,
      reason: reason.trim(),
      status: QuarantineStatus.active,
      startedAt: now,
      declaredBy: officer.id,
      sourceMessageId: 'das-${now.millisecondsSinceEpoch}',
    );
    _store.addQuarantine(quarantine);
    _notifyActivated(quarantine, revoked, officer, now);
    return revoked.length;
  }

  /// Same fan-out as live mode: every clerk and inspector, plus a
  /// permits-revoked notice to each clerk who issued a revoked permit.
  void _notifyActivated(
    Quarantine quarantine,
    List<Permit> revoked,
    AppUser officer,
    DateTime now,
  ) {
    for (final String uid in _audience()) {
      _store.addNotification(
        uid,
        NotificationTemplates.quarantineDeclared(
          id: 'n-${now.microsecondsSinceEpoch}-$uid',
          quarantine: quarantine,
          revokedCount: revoked.length,
          createdBy: officer.id,
          at: now,
        ),
      );
    }
    final Map<String, List<String>> byClerk = <String, List<String>>{};
    for (final Permit permit in revoked) {
      byClerk.putIfAbsent(permit.requestedBy, () => <String>[]).add(permit.id);
    }
    byClerk.forEach((String clerkUid, List<String> permitIds) {
      _store.addNotification(
        clerkUid,
        NotificationTemplates.permitsRevoked(
          id: 'n-${now.microsecondsSinceEpoch}-rev-$clerkUid',
          quarantine: quarantine,
          permitIds: permitIds,
          createdBy: officer.id,
          at: now,
        ),
      );
    });
  }

  Iterable<String> _audience() => DemoAuthService.accounts
      .where((DemoAccount a) =>
          NotificationTemplates.quarantineAudience.contains(a.user.role.wire))
      .map((DemoAccount a) => a.user.id);

  @override
  Future<void> activateQuarantine({
    required String quarantineId,
    required AppUser officer,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Quarantine? before = _store.quarantineById(quarantineId);
    if (before == null || before.isActive) return;
    final List<Permit> revoked = _store.activateQuarantine(quarantineId);
    final Quarantine? quarantine = _store.quarantineById(quarantineId);
    if (quarantine != null) {
      _notifyActivated(quarantine, revoked, officer, DateTime.now());
    }
  }

  @override
  Future<void> liftQuarantine({
    required String quarantineId,
    required AppUser officer,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final Quarantine? before = _store.quarantineById(quarantineId);
    if (before == null || !before.isActive) return;
    _store.liftQuarantine(quarantineId);
    final DateTime now = DateTime.now();
    for (final String uid in _audience()) {
      _store.addNotification(
        uid,
        NotificationTemplates.quarantineLifted(
          id: 'n-${now.microsecondsSinceEpoch}-$uid',
          quarantine: before,
          createdBy: officer.id,
          at: now,
        ),
      );
    }
  }
}
