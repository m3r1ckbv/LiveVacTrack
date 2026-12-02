/// Firestore collection names. Only official accounts use Firestore; demo
/// mode runs offline on the in-memory demo store.
///
/// Top-level collections:
///   users, farmers, animals, vaccinations, permits, quarantines,
///   verifications
///
/// Subcollections:
///   users/{uid}/notifications            - the staff member's inbox
///   users/{inspectorUid}/scanHistory     - copy of that inspector's scans
///   animals/{animalId}/vaccinations      - copy of that animal's shots
///
/// `vaccinations` and `verifications` are the sources of truth; the two
/// copies are written in the same batch with the same document id.
class FirestorePaths {
  const FirestorePaths._();

  static const String users = 'users';
  static const String farmers = 'farmers';
  static const String animals = 'animals';
  static const String permits = 'permits';
  static const String quarantines = 'quarantines';

  /// Every checkpoint scan (source of truth).
  static const String verifications = 'verifications';

  /// Subcollection name under each `users/{uid}` document.
  static const String notifications = 'notifications';

  /// Subcollection under each inspector's `users/{uid}` document: a
  /// denormalized copy of their own `verifications`, same document ids.
  static const String scanHistory = 'scanHistory';

  /// Path of one inspector's scan copies: `users/{uid}/scanHistory`.
  static String inspectorScanHistory(String uid) =>
      '$users/$uid/$scanHistory';

  /// Every vaccination given (source of truth). Also the name of the copy
  /// subcollection under each `animals/{animalId}` document.
  static const String vaccinations = 'vaccinations';

  /// Path of one staff member's inbox: `users/{uid}/notifications`.
  static String userNotifications(String uid) => '$users/$uid/$notifications';

  /// Path of one animal's shots: `animals/{animalId}/vaccinations`.
  static String animalVaccinations(String animalId) =>
      '$animals/$animalId/$vaccinations';
}
