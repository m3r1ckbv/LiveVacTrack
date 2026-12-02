import 'package:flutter_test/flutter_test.dart';

import 'package:livevactrack/data/demo/demo_store.dart';
import 'package:livevactrack/data/enums/user_role.dart';
import 'package:livevactrack/data/models/animal.dart';
import 'package:livevactrack/data/models/app_notification.dart';
import 'package:livevactrack/data/models/app_user.dart';
import 'package:livevactrack/data/models/farmer.dart';
import 'package:livevactrack/data/models/permit.dart';
import 'package:livevactrack/data/enums/vax_status.dart';
import 'package:livevactrack/data/repositories/notification_repository.dart';
import 'package:livevactrack/data/repositories/permit_repository.dart';
import 'package:livevactrack/data/repositories/quarantine_repository.dart';
import 'package:livevactrack/data/services/staff_account_service.dart';

const AppUser clerk = AppUser(
  id: 'u-clerk',
  displayName: 'Carla Dizon',
  role: UserRole.clerk,
  areaId: 'sta-cruz',
);

const AppUser officer = AppUser(
  id: 'u-disease',
  displayName: 'Dr. Maya Lim',
  role: UserRole.diseaseControl,
  areaId: 'poblacion',
);

void main() {
  final DemoStore store = DemoStore.instance;
  final DemoNotificationRepository inbox = DemoNotificationRepository(store);
  final DemoQuarantineRepository quarantines = DemoQuarantineRepository(store);
  final DemoPermitRepository permits = DemoPermitRepository(store);

  Future<List<AppNotification>> inboxOf(String uid) =>
      inbox.watchForUser(uid).first;

  test('seeded inboxes live under each clerk and inspector', () async {
    final List<AppNotification> rows = await inboxOf('u-inspector');
    expect(rows, isNotEmpty);
    expect(rows.first.createdAt.isAfter(rows.last.createdAt), isTrue);
    expect(await inboxOf('u-vet'), isEmpty);
  });

  test('declaring a quarantine notifies clerks and inspectors, and tells '
      'the issuing clerk which permits were revoked', () async {
    final Animal animal = store.animals.firstWhere(
      (Animal a) => a.areaId == 'sta-cruz' && a.isVaccinatedFor(DateTime.now()),
    );
    final Permit permit = await permits.issuePermit(
      animal: animal,
      origin: animal.barangay,
      destination: 'Legazpi City',
      travelDate: DateTime.now().add(const Duration(days: 1)),
      clerk: clerk,
    );

    final int clerkBefore = (await inboxOf('u-clerk')).length;
    final int inspectorBefore = (await inboxOf('u-inspector')).length;

    final int revoked = await quarantines.declareQuarantine(
      areaId: 'sta-cruz',
      areaName: 'Barangay Sta. Cruz',
      reason: 'Test outbreak',
      officer: officer,
    );
    expect(revoked, greaterThanOrEqualTo(1));

    final List<AppNotification> clerkInbox = await inboxOf('u-clerk');
    final List<AppNotification> inspectorInbox = await inboxOf('u-inspector');
    expect(inspectorInbox.length, inspectorBefore + 1);
    expect(clerkInbox.length, clerkBefore + 2);
    expect(
      inspectorInbox.where(
        (AppNotification n) =>
            n.type == NotificationType.quarantineDeclared &&
            n.related?['label'] == 'Barangay Sta. Cruz',
      ),
      hasLength(1),
    );
    final AppNotification revokedNotice = clerkInbox.firstWhere(
      (AppNotification n) => n.type == NotificationType.permitsRevoked,
    );
    expect(revokedNotice.permitIds, contains(permit.id));
    expect(revokedNotice.read, isFalse);
  });

  test('marking read updates only that notification', () async {
    final List<AppNotification> before = await inboxOf('u-clerk');
    final AppNotification target =
        before.firstWhere((AppNotification n) => !n.read);
    await inbox.markRead('u-clerk', target.id);
    final List<AppNotification> after = await inboxOf('u-clerk');
    final AppNotification updated =
        after.firstWhere((AppNotification n) => n.id == target.id);
    expect(updated.read, isTrue);
    expect(updated.readAt, isNotNull);

    await inbox.markAllRead('u-clerk');
    expect(
      (await inboxOf('u-clerk')).every((AppNotification n) => n.read),
      isTrue,
    );
  });

  test('a new staff account gets a welcome notification', () async {
    final StaffAccountResult result =
        await DemoStaffAccountService().createStaffAccount(
      email: 'new.inspector@sample.test',
      password: 'password123',
      displayName: 'Sample Inspector',
      role: 'inspector',
      areaId: 'poblacion',
      areaName: 'Barangay Poblacion',
    );
    final List<AppNotification> rows = await inboxOf(result.uid);
    expect(rows, hasLength(1));
    expect(rows.single.type, NotificationType.accountCreated);
  });

  test('adding an animal increments the farmer animalCount', () {
    final Farmer farmer = store.farmers.first;
    final int before = farmer.animalCount;
    store.addAnimal(
      Animal(
        id: 'a-count-test',
        tagNo: 'LV-999',
        species: 'Goat',
        breed: 'Boer',
        farmerId: farmer.id,
        farmerName: farmer.fullName,
        barangay: farmer.barangay,
        areaId: farmer.areaId,
        vaxStatus: VaxStatus.none,
      ),
    );
    expect(store.farmerById(farmer.id)!.animalCount, before + 1);
  });

  test('notification map round-trips its Map and Array fields', () {
    final AppNotification n = AppNotification.fromMap('x', <String, dynamic>{
      'type': 'permits_revoked',
      'title': 't',
      'message': 'm',
      'read': false,
      'createdAt': DateTime(2026, 1, 1),
      'related': <String, dynamic>{'collection': 'quarantines', 'id': 'q1'},
      'permitIds': <dynamic>['PMT-1', 'PMT-2'],
    });
    expect(n.type, NotificationType.permitsRevoked);
    expect(n.related!['collection'], 'quarantines');
    expect(n.permitIds, <String>['PMT-1', 'PMT-2']);
    expect(n.toMap()['permitIds'], <String>['PMT-1', 'PMT-2']);
  });
}
