# LiveVacTrack: Database Design (Cloud Firestore)

## 1. System title and description

**LiveVacTrack: Livestock Vaccination and Movement-Permit Tracker**

LiveVacTrack is an Android app for a municipal veterinary office. Staff
register farmers and their animals, record vaccinations, issue QR-coded
movement permits, verify permits at checkpoints, and declare area quarantines.
A quarantine revokes recent permits in its municipality and blocks new ones.
Farmers do not use the app. Six staff roles share it: super admin, registry,
veterinarian, permit clerk, checkpoint inspector and disease control.

The database is **Firebase Cloud Firestore** (project `livevactrack-3be1d`).
All sample data is fictional (document ids start with `S-`).

---

## 2. Collection structure

```
users/{uid}                              staff accounts and roles
 ├── notifications/{notificationId}      SUBCOLLECTION: that staff member's inbox
 └── scanHistory/{scanId}               SUBCOLLECTION: copy of that inspector's scans
farmers/{farmerId}                       livestock owners
animals/{animalId}                       registered animals
 └── vaccinations/{vaccinationId}        SUBCOLLECTION: copy of that animal's shots
permits/{permitId}                       movement permits (QR)
quarantines/{quarantineId}               area quarantines
vaccinations/{vaccinationId}             every shot given (source of truth, append-only)
verifications/{verificationId}           every checkpoint scan (source of truth)
```

| Collection | Purpose | Written by (screen) |
| --- | --- | --- |
| `users` | One profile per Firebase Auth account; holds the role that decides which screens the person sees | Super admin, **Staff → Add staff account** |
| `users/{uid}/notifications` | Inbox for one staff member (quarantine declared or lifted, permits revoked, welcome message) | Created automatically by the action that causes it; read from the bell icon |
| `farmers` | Livestock owners (not app users) | Registry, **Farmers → Add** |
| `animals` | Each tagged animal, its owner and its current vaccination status | Registry, **Animals → Add** |
| `vaccinations` | Every shot given, to any animal (source of truth; never edited) | Veterinarian, **Vaccinate** |
| `animals/{id}/vaccinations` | Copy of that animal's shots, for its shot history | Written together with `vaccinations` |
| `permits` | Movement permits with a signed code for the QR | Permit clerk, **Issue** |
| `quarantines` | Quarantine declarations per area, active or lifted | Disease control, **Declare** / **Lift** |
| `verifications` | Every checkpoint scan and its result (source of truth) | Inspector, **Verify** |
| `users/{inspectorUid}/scanHistory` | Copy of that inspector's own scans, for their **History** tab | Written together with `verifications` |

---

## 3. Sample documents: fields and data types

### `users/{uid}`
| Field | Type | Example |
| --- | --- | --- |
| displayName | String | `"Clara Clerk"` |
| email | String | `"clerk.sample@livevactrack.test"` |
| role | String | `"clerk"` |
| areaId | String | `"0102801001"` (PSGC barangay code) |
| areaName | String | `"Poblacion"` |
| disabled | Boolean | `false` |
| createdBy | String (→ users) | uid of the super admin |
| createdAt | Timestamp | `Dec 2, 2026 9:00 AM` |

### `users/{uid}/notifications/{notificationId}` (subcollection)
| Field | Type | Example |
| --- | --- | --- |
| type | String | `"permits_revoked"` |
| title | String | `"1 of your permit(s) revoked"` |
| message | String | `"Revoked by the quarantine in …: S-PMT-003."` |
| read | Boolean | `false` |
| readAt | Timestamp / null | set when the user opens it |
| createdBy | String (→ users) | uid of the disease control officer |
| related | **Map** | `{collection: "quarantines", id: "S-QTN-001", label: "…"}` |
| permitIds | **Array** | `["S-PMT-003"]` |
| createdAt | Timestamp | server time |

### `farmers/{farmerId}`
| Field | Type | Example |
| --- | --- | --- |
| fullName | String | `"Juan Sampleton"` |
| barangay / areaId | String | `"Poblacion"` / `"0102801001"` |
| contactNo | String | `"0900 000 0101"` (fictional) |
| registeredBy | String (→ users) | registry staff uid |
| animalCount | **Number** | `2` |
| createdAt | Timestamp | |

### `animals/{animalId}`
| Field | Type | Example |
| --- | --- | --- |
| tagNo, species, breed | String | `"S-LV-001"`, `"Cattle"`, `"Brahman"` |
| farmerId | String (→ farmers) | `"S-FRM-001"` |
| farmerName | String (duplicated) | `"Juan Sampleton"` |
| barangay, areaId | String | |
| vaxStatus | String | `"valid"` / `"expired"` / `"none"` |
| vaccinatedUntil | Timestamp | |
| vaccinationCount | **Number** | `1` |
| latestVaccination | **Map** (duplicated) | `{vaccinationId, vaccineName, batchNo, dateGiven, validUntil, vetName}` |
| registeredBy | String (→ users) | |
| registeredAt | Timestamp | |

### `vaccinations/{vaccinationId}` and its copy `animals/{animalId}/vaccinations/{vaccinationId}` (same fields, same id)
| Field | Type |
| --- | --- |
| animalId (same as the parent animal; kept for collection-group queries) | String |
| vaccineName, batchNo | String |
| dateGiven, validUntil, createdAt | Timestamp |
| vetUid (→ users) | String |
| vetName (duplicated) | String |

### `permits/{permitId}`
| Field | Type |
| --- | --- |
| animalId (→ animals), farmerId (→ farmers), requestedBy (→ users) | String |
| origin, destination, areaId, originAreaId | String |
| quarantineAreaIds | **Array** of String |
| status | String: `issued` / `revoked` |
| signedCode | String (256-bit random token in the QR) |
| travelDate, validUntil, issuedAt, createdAt | Timestamp |
| revokedAt, revokedReason, revokedByQuarantineId (→ quarantines) | Timestamp, String, String (only when revoked) |

### `quarantines/{quarantineId}`
| Field | Type |
| --- | --- |
| areaId, areaName, reason | String |
| status | String: `active` / `lifted` |
| startedAt, liftedAt, createdAt | Timestamp |
| declaredBy (→ users) | String |
| declaredByName (duplicated) | String |
| revokedPermitCount | **Number** |

### `verifications/{verificationId}` and its copy `users/{inspectorUid}/scanHistory/{verificationId}` (same fields, same id)
| Field | Type |
| --- | --- |
| permitId (→ permits), animalId (→ animals), inspectorUid (→ users) | String |
| result | String: `valid` / `expired` / `revoked` / `invalid` / `unverified` |
| checkpointName | String |
| scannedAt | Timestamp |
| wasOffline, signatureValid | **Boolean** |

---

## 4. Relationships

Documents are linked by storing the other document's id (a reference by id).

```
users ──< farmers.registeredBy
farmers ──< animals.farmerId
animals ──< vaccinations.animalId          users ──< vaccinations.vetUid
animals ──< animals/{id}/vaccinations      (parent–child, subcollection; copy of vaccinations/{same id})
animals ──< permits.animalId               users ──< permits.requestedBy
permits ──< verifications.permitId         users ──< verifications.inspectorUid
users ──< users/{uid}/scanHistory          (parent–child, subcollection; copy of verifications/{same id})
quarantines ──< permits.revokedByQuarantineId
users ──< users/{uid}/notifications        (parent–child, subcollection)
notifications.related.id ──> quarantines/{id}
```

**Example to show in the console:** open `permits/S-PMT-001`, copy
`animalId` (`S-ANM-001`) and open `animals/S-ANM-001`. Its `farmerId`
(`S-FRM-001`) leads to `farmers/S-FRM-001`. Then filter `verifications` by
`permitId == S-PMT-001` to see every scan of that permit, and open the
inspector's `users/{uid}` → **scanHistory** to find the same scan ids.

---

## 5. Subcollections

### 5.1 `users/{uid}/notifications`

A notification always belongs to exactly one recipient, so it is stored
**under that recipient's user document** instead of in a top-level
collection:

- The parent document *is* the recipient, so no `recipientUid` field or
  index is needed. The app reads an inbox with one query:
  `users/{uid}/notifications` ordered by `createdAt` (newest first).
- Security is simple: rules let only the owner read the inbox or mark items
  read, and only `read` and `readAt` may change (see `firestore.rules`).
- Inboxes grow independently; one user's notifications never slow down
  another user's query.

**What creates notifications**

| Action (screen) | Notification(s) written |
| --- | --- |
| Disease control declares or re-activates a quarantine | `quarantine_declared` in every active clerk's and inspector's inbox, plus `permits_revoked` (with `permitIds` Array) to each clerk whose permits were revoked |
| Disease control lifts a quarantine | `quarantine_lifted` to every clerk and inspector |
| Super admin creates a staff account | `account_created` welcome in the new user's inbox |

The notifications are written in the **same batched write** as the action
itself, so a quarantine is never saved without its notifications (and the
other way round).

### 5.2 `animals/{animalId}/vaccinations`

The animal detail screen shows one animal's shot history, so a copy of every
shot is kept **under the animal it was given to**. This follows the same
pattern as the inspectors' `scanHistory` (5.3):

- The shot history is one subcollection read ordered by `dateGiven`, with no
  `where animalId ==` filter over every shot.
- This is a **denormalized copy**: the top-level `vaccinations` collection
  is the source of truth, holding every shot in one place (for example, to
  list all shots from one vaccine batch).
- Rules make both append-only: `create` is allowed for active staff, but
  `update` and `delete` are always denied, so a medical record can't be
  altered and the two copies can't drift apart.

### 5.3 `users/{inspectorUid}/scanHistory`

Each inspector's **History** tab shows only their own scans, so a copy of
every scan is kept **under the inspector's user document**:

- The History tab is one subcollection read ordered by `scannedAt`, with no
  `where inspectorUid ==` filter or composite index.
- Rules: only that inspector (or the super admin) can read it, an inspector
  can only add scans to their own subcollection, and a scan can never be
  edited or deleted (an audit trail).
- This is a **denormalized copy**: the top-level `verifications` collection
  stays the source of truth for the animal detail screen's scan history and
  for looking up scans by permit (see section 6).

---

## 6. Denormalization (duplicated data)

| Duplicated field | Source of truth | Why it is duplicated | How it stays consistent |
| --- | --- | --- | --- |
| `animals.vaxStatus`, `animals.vaccinatedUntil`, `animals.latestVaccination` (Map), `animals.vaccinationCount` | `vaccinations` collection | Issuing a permit must check vaccination status quickly. One read of the animal is enough; no query over all its vaccinations | The vet's **Vaccinate** action writes the vaccination, its copy under the animal **and** the parent animal's summary in one atomic `WriteBatch` (`FirebaseVaccinationRepository.record`). Vaccinations are append-only, so the copy can only change through this path. |
| `animals.farmerName` | `farmers/{farmerId}.fullName` | The animal list and permit screens show the owner's name without reading every farmer | Written when the animal is registered. Farmer names are not edited in the app; if editing is added, the same batch must update `animals where farmerId == id`. |
| `farmers.animalCount` (Number) | count of `animals` where `farmerId` matches | The farmer list shows "2 animals" without counting documents | Registering an animal writes the animal **and** `FieldValue.increment(1)` on the farmer in one batch. |
| `vaccinations.vetName`, `quarantines.declaredByName` | `users/{uid}.displayName` | Historical record: shows who acted at the time, even if the name changes later | Intentionally frozen (a snapshot); the uid field still points to the source. |
| `animals/{animalId}/vaccinations/{id}` (whole shot document) | `vaccinations/{id}` | The animal detail screen reads that animal's own subcollection instead of filtering every shot by `animalId` | Both are written in **one atomic batch with the same document id** (`FirebaseVaccinationRepository.record`). Rules deny `update` and `delete` on both, so they can't drift apart. |
| `users/{inspectorUid}/scanHistory/{id}` (whole scan document) | `verifications/{id}` | The inspector's History tab reads its own subcollection: one small read that only that inspector is allowed to make, instead of filtering every scan by `inspectorUid` | Each scan is written to both places in **one atomic batch with the same document id** (`FirebasePermitRepository._logScan`). Rules deny `update` and `delete` on the copy, and scans are never edited, so the two can't drift apart. |
| notification `title` / `related.label` | `quarantines/{id}.areaName` | The inbox renders without reading the quarantine | Frozen snapshot of the event; `related.id` links to the source. |

---

## 7. System connection and data checking (demo scenarios)

Seed the database first (from `scripts/`):
`npm install`, then `node seed-sample-data.js --project livevactrack-3be1d`.

### Scenario 1: Register an animal (create plus a counter update)
1. Sign in as **registry** → **Animals → Add**, owner *Juan Sampleton*.
2. Firestore: a new document in `animals` with `farmerId = S-FRM-001` and
   `farmerName = "Juan Sampleton"`.
3. Firestore: `farmers/S-FRM-001.animalCount` went from 2 to 3.

### Scenario 2: Record a vaccination (create plus a denormalized update)
1. Sign in as **vet** → **Vaccinate**, pick the new animal, save.
2. Firestore: a new `vaccinations` document with `animalId`, `vaccineName`,
   `dateGiven` and `vetUid`, **and** a document with the same id and fields in
   the animal's **vaccinations** subcollection.
3. Firestore: the animal now has `vaxStatus = "valid"`, `vaccinatedUntil`,
   `vaccinationCount = 1` and the `latestVaccination` Map.

### Scenario 3: Issue and verify a permit (create, retrieve, log)
1. Sign in as **clerk** → **Issue** for that animal. A new `permits`
   document appears with `status = "issued"`, `signedCode` and the
   `quarantineAreaIds` Array.
2. Sign in as **inspector** → **Verify** and scan the QR. The app retrieves
   the permit and shows **VALID**. Firestore: a new `verifications` document
   with `result = "valid"`, `signatureValid = true`, `wasOffline = false`,
   **and** a document with the same id and fields in
   `users/{inspectorUid}/scanHistory`. The inspector's **History** tab lists it.

### Scenario 4: Declare a quarantine (update many plus the notifications subcollection)
1. Sign in as **disease control** → **Declare** for the animal's barangay.
2. Firestore: new `quarantines` document (`status = "active"`,
   `revokedPermitCount = 1`).
3. Firestore: the permit from Scenario 3 now has `status = "revoked"` and
   `revokedByQuarantineId` pointing at the quarantine.
4. Firestore: `users/{clerkUid}/notifications` has a `quarantine_declared`
   and a `permits_revoked` document (`permitIds` contains the permit);
   `users/{inspectorUid}/notifications` has a `quarantine_declared` document.
5. App: the clerk's bell shows the unread count. Opening a notification sets
   `read = true` and `readAt` in Firestore.

---

## 8. Screenshots

_Insert these before submitting:_

1. Firebase Console: the list of top-level collections.
2. `users/{clerkUid}`, opened to show the **notifications** subcollection.
3. A notification document showing the `related` Map and `permitIds` Array.
4. `animals/S-ANM-001` showing `farmerName`, the `latestVaccination` Map and
   its **vaccinations** subcollection, next to the same shot in the top-level
   `vaccinations` collection.
5. App: Registry **Animals → Add** form, plus the new Firestore document.
6. App: Vet **Vaccinate** form, plus the updated animal document.
7. App: Clerk **Issue** permit screen with the QR, plus the `permits` document.
8. App: Inspector **Verify** result and **History** tab, plus the new
   `verifications` document and its copy in `users/{inspectorUid}/scanHistory`.
9. App: Disease control **Declare** form, plus the revoked permit and the
   notifications.
10. App: Notifications screen (bell) before and after marking read.
