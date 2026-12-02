import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/firestore_paths.dart';
import '../../core/errors/error_mapper.dart';
import '../../core/utils/date_utils.dart';
import '../enums/vax_status.dart';
import '../models/vaccination.dart';
import '../repositories/vaccination_repository.dart';

class FirebaseVaccinationRepository implements VaccinationRepository {
  FirebaseVaccinationRepository(this._firestore);

  final FirebaseFirestore _firestore;

  /// One animal's shot history, read from the denormalized copy under the
  /// animal (`animals/{animalId}/vaccinations`): a single subcollection read,
  /// newest first, with no filter over every shot.
  @override
  Stream<List<Vaccination>> watchForAnimal(String animalId) {
    return _firestore
        .collection(FirestorePaths.animalVaccinations(animalId))
        .orderBy('dateGiven', descending: true)
        .snapshots()
        .map((QuerySnapshot<Map<String, dynamic>> snapshot) => snapshot.docs
            .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
                Vaccination.fromMap(doc.id, doc.data()))
            .toList());
  }

  /// Saves the vaccination in one atomic batch, with the same document id:
  /// - `vaccinations/{id}`: source of truth (every shot in one place)
  /// - `animals/{animalId}/vaccinations/{id}`: copy for the animal's history
  /// - the parent animal's summary (status, valid-until, latest shot, count)
  ///
  /// Shots are never edited, so the copies cannot drift apart. This used to
  /// be left to the `onVaccinationCreated` Cloud Function, which cannot be
  /// deployed on the Spark plan.
  @override
  Future<void> record(Vaccination vaccination) async {
    try {
      final DocumentReference<Map<String, dynamic>> animalRef = _firestore
          .collection(FirestorePaths.animals)
          .doc(vaccination.animalId);

      // Keep a later valid-until date if the animal already has one (for
      // example when an older vaccination is entered after a newer one).
      DateTime? currentUntil;
      try {
        final DocumentSnapshot<Map<String, dynamic>> animal =
            await animalRef.get();
        currentUntil = dateFromValue(animal.data()?['vaccinatedUntil']);
      } on FirebaseException {
        currentUntil = null;
      }

      final Map<String, dynamic> shot = vaccination.toMap();
      final WriteBatch batch = _firestore.batch()
        ..set(
          _firestore
              .collection(FirestorePaths.vaccinations)
              .doc(vaccination.id),
          shot,
        )
        ..set(
          animalRef
              .collection(FirestorePaths.vaccinations)
              .doc(vaccination.id),
          shot,
        );

      // Every shot is counted on the animal.
      final Map<String, dynamic> animalUpdate = <String, dynamic>{
        'vaccinationCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      // Denormalized summary of the newest shot. The top-level
      // vaccinations collection is the source of truth; this copy lets the permit check and the
      // animal list read one document.
      if (currentUntil == null || vaccination.validUntil.isAfter(currentUntil)) {
        animalUpdate.addAll(<String, dynamic>{
          'vaxStatus': vaccination.validUntil.isAfter(DateTime.now())
              ? VaxStatus.valid.wire
              : VaxStatus.expired.wire,
          'vaccinatedUntil': Timestamp.fromDate(vaccination.validUntil),
          'latestVaccination': <String, dynamic>{
            'vaccinationId': vaccination.id,
            'vaccineName': vaccination.vaccineName,
            'batchNo': vaccination.batchNo,
            'dateGiven': Timestamp.fromDate(vaccination.dateGiven),
            'validUntil': Timestamp.fromDate(vaccination.validUntil),
            'vetName': vaccination.vetName,
          },
        });
      }
      batch.update(animalRef, animalUpdate);

      await batch.commit();
    } catch (error) {
      throw ErrorMapper.firestore(error);
    }
  }
}
