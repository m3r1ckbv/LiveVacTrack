#!/usr/bin/env node
/**
 * LiveVacTrack - sample data for the Firestore database demonstration.
 *
 * Fills every collection and the users/{uid}/notifications subcollection
 * with FICTIONAL records (no real farmers or contact details), using every
 * Firestore data type the app relies on: String, Number, Boolean,
 * Timestamp, Array and Map.
 *
 * Run from the scripts/ directory:
 *
 *   npm install
 *   node seed-sample-data.js --project livevactrack-3be1d
 *
 * Options:
 *   --city <code>        PSGC city/municipality code for the sample area
 *                        (default: the registry user's city, else 0102801000)
 *   --other-city <code>  a second municipality for permit destinations
 *                        (default 0102805000)
 *   --password <pw>      password for any sample staff accounts this script
 *                        has to create (default Sample1234!)
 *   --clear              delete the sample documents instead of writing them
 *
 * Every sample document id starts with "S-" so the data is easy to spot in
 * the console and safe to re-run (documents are overwritten, not doubled).
 *
 * Requires a service account key (GOOGLE_APPLICATION_CREDENTIALS) or
 * application default credentials, as provision-user.js does.
 */

const crypto = require('crypto');
const admin = require('firebase-admin');
const { program } = require('commander');

program
  .option('--project <project>', 'Firebase project id')
  .option('--city <code>', 'PSGC city/municipality code (10 digits)')
  .option('--other-city <code>', 'second PSGC city code', '0102805000')
  .option('--password <password>', 'password for created sample staff', 'Sample1234!')
  .option('--clear', 'delete the sample documents')
  .parse(process.argv);

const options = program.opts();

admin.initializeApp({
  credential: admin.credential.applicationDefault(),
  projectId: options.project,
});

const db = admin.firestore();
const auth = admin.auth();
const { Timestamp, FieldValue } = admin.firestore;

const DAY = 24 * 60 * 60 * 1000;
const now = new Date();
const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
const daysFromToday = (n) => new Date(today.getTime() + n * DAY);
const ts = (date) => Timestamp.fromDate(date);
const endOfDay = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate(), 23, 59, 59);

// ------------------------------------------------------------- PSGC areas

async function barangaysOf(cityCode) {
  try {
    const res = await fetch(
      `https://psgc.cloud/api/v2/cities-municipalities/${cityCode}/barangays`
    );
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const body = await res.json();
    const rows = Array.isArray(body) ? body : body.data || [];
    return rows
      .filter((r) => r && r.code && r.name)
      .map((r) => ({ id: String(r.code), name: String(r.name) }));
  } catch (error) {
    console.warn(`  (PSGC lookup for ${cityCode} failed: ${error.message}; using placeholder names)`);
    return [];
  }
}

async function pickAreas(cityCode, count, label) {
  const found = await barangaysOf(cityCode);
  const prefix = cityCode.substring(0, 7);
  const areas = [];
  for (let i = 0; i < count; i++) {
    areas.push(
      found[i] || { id: `${prefix}${String(i + 1).padStart(3, '0')}`, name: `${label} Barangay ${i + 1}` }
    );
  }
  return areas;
}

// ----------------------------------------------------------------- staff

const SAMPLE_STAFF = {
  registry: { name: 'Rosa Registrar', email: 'registry.sample@livevactrack.test' },
  vet: { name: 'Dr. Victor Vale', email: 'vet.sample@livevactrack.test' },
  clerk: { name: 'Clara Clerk', email: 'clerk.sample@livevactrack.test' },
  inspector: { name: 'Ivan Inspector', email: 'inspector.sample@livevactrack.test' },
  disease_control: { name: 'Dr. Diana Control', email: 'disease.sample@livevactrack.test' },
};

/** Uses an existing active staff member of each role, or creates one. */
async function staffByRole(area) {
  const staff = {};
  const created = [];
  for (const [role, sample] of Object.entries(SAMPLE_STAFF)) {
    const existing = await db.collection('users').where('role', '==', role).get();
    const active = existing.docs.find((d) => !d.data().disabled && !d.data().removed);
    if (active) {
      staff[role] = { uid: active.id, name: active.data().displayName || sample.name };
      continue;
    }
    if (options.clear) continue; // never create accounts just to delete data
    let user;
    try {
      user = await auth.getUserByEmail(sample.email);
    } catch (_) {
      user = await auth.createUser({
        email: sample.email,
        password: options.password,
        displayName: sample.name,
        emailVerified: true,
      });
    }
    await db.collection('users').doc(user.uid).set({
      displayName: sample.name,
      email: sample.email,
      role,
      areaId: area.id,
      areaName: area.name,
      disabled: false,
      createdAt: FieldValue.serverTimestamp(),
    });
    await auth.setCustomUserClaims(user.uid, { role });
    staff[role] = { uid: user.uid, name: sample.name };
    created.push(`${sample.email} (${role})`);
  }
  return { staff, created };
}

// ------------------------------------------------------------------ data

function buildData(staff, areas, otherAreas) {
  const [home, second] = areas;
  const away = otherAreas[0];

  const farmers = [
    { id: 'S-FRM-001', fullName: 'Juan Sampleton', area: home, contactNo: '0900 000 0101' },
    { id: 'S-FRM-002', fullName: 'Maria Fictional', area: home, contactNo: '0900 000 0102' },
    { id: 'S-FRM-003', fullName: 'Pedro Placeholder', area: second, contactNo: '0900 000 0103' },
  ];

  const animals = [
    { id: 'S-ANM-001', tagNo: 'S-LV-001', species: 'Cattle', breed: 'Brahman', farmer: farmers[0], shotDaysAgo: 30, validDays: 335 },
    { id: 'S-ANM-002', tagNo: 'S-LV-002', species: 'Swine', breed: 'Large White', farmer: farmers[0], shotDaysAgo: 20, validDays: 160 },
    { id: 'S-ANM-003', tagNo: 'S-LV-003', species: 'Carabao', breed: 'Philippine Carabao', farmer: farmers[1], shotDaysAgo: 400, validDays: 365 },
    { id: 'S-ANM-004', tagNo: 'S-LV-004', species: 'Goat', breed: 'Anglo-Nubian', farmer: farmers[2], shotDaysAgo: 10, validDays: 180 },
    { id: 'S-ANM-005', tagNo: 'S-LV-005', species: 'Swine', breed: 'Duroc', farmer: farmers[2], shotDaysAgo: null },
  ];

  const vaccinations = [];
  animals.forEach((a, i) => {
    if (a.shotDaysAgo == null) return;
    const dateGiven = daysFromToday(-a.shotDaysAgo);
    const validUntil = new Date(dateGiven.getTime() + a.validDays * DAY);
    a.vaccination = {
      id: `S-VAC-00${i + 1}`,
      vaccineName: a.species === 'Swine' ? 'Classical Swine Fever vaccine' : 'Hemorrhagic Septicemia vaccine',
      batchNo: `BATCH-S${100 + i}`,
      dateGiven,
      validUntil,
    };
    vaccinations.push({ ...a.vaccination, animal: a });
  });

  // Quarantine in the past (lifted), which revoked one permit.
  const quarantineStart = daysFromToday(-8);
  const quarantine = {
    id: 'S-QTN-001',
    area: second,
    reason: 'Sample: suspected disease report (fictional drill)',
    startedAt: quarantineStart,
    liftedAt: daysFromToday(-3),
  };

  const permits = [
    // Valid: travel tomorrow.
    { id: 'S-PMT-001', animal: animals[0], travel: daysFromToday(1), issued: daysFromToday(-1), status: 'issued' },
    // Expired: travelled last week.
    { id: 'S-PMT-002', animal: animals[1], travel: daysFromToday(-6), issued: daysFromToday(-7), status: 'issued' },
    // Revoked by the sample quarantine.
    { id: 'S-PMT-003', animal: animals[3], travel: daysFromToday(-7), issued: daysFromToday(-10), status: 'revoked' },
  ].map((p) => ({
    ...p,
    validUntil: endOfDay(p.travel < p.animal.vaccination.validUntil ? p.travel : p.animal.vaccination.validUntil),
    signedCode: crypto.randomBytes(32).toString('hex'),
  }));

  return { farmers, animals, vaccinations, quarantine, permits, away };
}

async function writeAll(staff, data) {
  const batch = db.batch();
  const { farmers, animals, vaccinations, quarantine, permits, away } = data;

  for (const f of farmers) {
    batch.set(db.collection('farmers').doc(f.id), {
      fullName: f.fullName, // String
      barangay: f.area.name,
      areaId: f.area.id,
      contactNo: f.contactNo,
      registeredBy: staff.registry.uid, // -> users/{uid}
      animalCount: animals.filter((a) => a.farmer.id === f.id).length, // Number (denormalized counter)
      createdAt: ts(daysFromToday(-90)), // Timestamp
    });
  }

  for (const a of animals) {
    const v = a.vaccination;
    const valid = v && v.validUntil > now;
    batch.set(db.collection('animals').doc(a.id), {
      tagNo: a.tagNo,
      species: a.species,
      breed: a.breed,
      farmerId: a.farmer.id, // -> farmers/{id}
      farmerName: a.farmer.fullName, // denormalized copy of farmers.fullName
      barangay: a.farmer.area.name,
      areaId: a.farmer.area.id,
      vaxStatus: v ? (valid ? 'valid' : 'expired') : 'none',
      vaccinatedUntil: v ? ts(v.validUntil) : null,
      vaccinationCount: v ? 1 : 0, // Number
      latestVaccination: v // Map (denormalized summary of vaccinations/{id})
        ? {
            vaccinationId: v.id,
            vaccineName: v.vaccineName,
            batchNo: v.batchNo,
            dateGiven: ts(v.dateGiven),
            validUntil: ts(v.validUntil),
            vetName: staff.vet.name,
          }
        : null,
      registeredBy: staff.registry.uid,
      registeredAt: ts(daysFromToday(-60)),
    });
  }

  for (const v of vaccinations) {
    const shot = {
      animalId: v.animal.id, // -> animals/{id}
      vaccineName: v.vaccineName,
      batchNo: v.batchNo,
      dateGiven: ts(v.dateGiven),
      validUntil: ts(v.validUntil),
      vetUid: staff.vet.uid, // -> users/{uid}
      vetName: staff.vet.name, // denormalized copy of users.displayName
      createdAt: ts(v.dateGiven),
    };
    // Source of truth, plus a copy under the animal with the same id.
    batch.set(db.collection('vaccinations').doc(v.id), shot);
    batch.set(db.collection('animals').doc(v.animal.id).collection('vaccinations').doc(v.id), shot);
  }

  batch.set(db.collection('quarantines').doc(quarantine.id), {
    areaId: quarantine.area.id,
    areaName: quarantine.area.name,
    reason: quarantine.reason,
    status: 'lifted',
    startedAt: ts(quarantine.startedAt),
    liftedAt: ts(quarantine.liftedAt),
    declaredBy: staff.disease_control.uid,
    declaredByName: staff.disease_control.name,
    sourceMessageId: null,
    revokedPermitCount: 1, // Number
    createdAt: ts(quarantine.startedAt),
  });

  for (const p of permits) {
    const doc = {
      animalId: p.animal.id, // -> animals/{id}
      farmerId: p.animal.farmer.id, // -> farmers/{id}
      origin: p.animal.farmer.area.name,
      destination: away.name,
      travelDate: ts(p.travel),
      requestedBy: staff.clerk.uid, // -> users/{uid}
      areaId: p.animal.farmer.area.id,
      originAreaId: p.animal.farmer.area.id,
      quarantineAreaIds: [p.animal.farmer.area.id], // Array
      status: p.status,
      signedCode: p.signedCode,
      validUntil: ts(p.validUntil),
      issuedAt: ts(p.issued),
      createdAt: ts(p.issued),
    };
    if (p.status === 'revoked') {
      Object.assign(doc, {
        revokedAt: ts(quarantine.startedAt),
        revokedReason: 'quarantine',
        revokedByQuarantineId: quarantine.id, // -> quarantines/{id}
      });
    }
    batch.set(db.collection('permits').doc(p.id), doc);
  }

  const scans = [
    { id: 'S-VER-001', permit: permits[0], result: 'valid', sig: true, offline: false, hoursAgo: 2 },
    { id: 'S-VER-002', permit: permits[1], result: 'expired', sig: true, offline: false, hoursAgo: 30 },
    { id: 'S-VER-003', permit: permits[2], result: 'revoked', sig: true, offline: false, hoursAgo: 150 },
    { id: 'S-VER-004', permit: permits[0], result: 'unverified', sig: false, offline: true, hoursAgo: 1 },
  ];
  for (const s of scans) {
    const scan = {
      permitId: s.permit.id, // -> permits/{id}
      animalId: s.permit.animal.id, // -> animals/{id}
      result: s.result,
      inspectorUid: staff.inspector.uid, // -> users/{uid}
      checkpointName: 'Sample Checkpoint 1',
      scannedAt: ts(new Date(now.getTime() - s.hoursAgo * 60 * 60 * 1000)),
      wasOffline: s.offline, // Boolean
      signatureValid: s.sig, // Boolean
    };
    // Source of truth, plus a denormalized copy under the inspector
    // (users/{inspectorUid}/scanHistory) with the same id.
    batch.set(db.collection('verifications').doc(s.id), scan);
    batch.set(
      db.collection('users').doc(staff.inspector.uid).collection('scanHistory').doc(s.id),
      scan
    );
  }

  // ------------------------------------- users/{uid}/notifications (subcollection)
  const inbox = (uid) => db.collection('users').doc(uid).collection('notifications');
  const related = {
    collection: 'quarantines',
    id: quarantine.id,
    label: quarantine.area.name,
  };
  for (const role of ['clerk', 'inspector']) {
    const uid = staff[role].uid;
    batch.set(inbox(uid).doc('S-NTF-Q-DECLARED'), {
      type: 'quarantine_declared',
      title: `Quarantine: ${quarantine.area.name}`,
      message: `${quarantine.reason}. New permits from this municipality/city are blocked; 1 recent permit(s) were revoked.`,
      read: true,
      readAt: ts(daysFromToday(-7)),
      createdBy: staff.disease_control.uid,
      related, // Map
      createdAt: ts(quarantine.startedAt),
    });
    batch.set(inbox(uid).doc('S-NTF-Q-LIFTED'), {
      type: 'quarantine_lifted',
      title: `Quarantine lifted: ${quarantine.area.name}`,
      message: 'Permits can be issued for this municipality/city again.',
      read: false,
      readAt: null,
      createdBy: staff.disease_control.uid,
      related,
      createdAt: ts(quarantine.liftedAt),
    });
  }
  batch.set(inbox(staff.clerk.uid).doc('S-NTF-REVOKED'), {
    type: 'permits_revoked',
    title: '1 of your permit(s) revoked',
    message: `Revoked by the quarantine in ${quarantine.area.name}: S-PMT-003.`,
    read: false,
    readAt: null,
    createdBy: staff.disease_control.uid,
    related,
    permitIds: ['S-PMT-003'], // Array
    createdAt: ts(quarantine.startedAt),
  });

  await batch.commit();
}

async function clearAll(staff) {
  const batch = db.batch();
  const animals = await db.collection('animals').get();
  for (const animal of animals.docs.filter((d) => d.id.startsWith('S-'))) {
    const shots = await animal.ref.collection('vaccinations').get();
    shots.docs.forEach((d) => batch.delete(d.ref));
  }
  for (const name of ['farmers', 'animals', 'vaccinations', 'permits', 'quarantines', 'verifications']) {
    const snap = await db.collection(name).get();
    snap.docs.filter((d) => d.id.startsWith('S-')).forEach((d) => batch.delete(d.ref));
  }
  for (const { uid } of Object.values(staff)) {
    for (const sub of ['notifications', 'scanHistory']) {
      const snap = await db.collection('users').doc(uid).collection(sub).get();
      snap.docs.filter((d) => d.id.startsWith('S-')).forEach((d) => batch.delete(d.ref));
    }
  }
  await batch.commit();
  console.log('Sample documents deleted (staff accounts were left in place).');
}

async function main() {
  let cityCode = options.city;
  if (!cityCode) {
    const reg = await db.collection('users').where('role', '==', 'registry').limit(1).get();
    const areaId = reg.empty ? null : reg.docs[0].data().areaId;
    cityCode = /^\d{10}$/.test(areaId || '') ? `${areaId.substring(0, 7)}000` : '0102801000';
  }
  console.log(`Sample area: city ${cityCode}; destinations: city ${options.otherCity}`);
  const areas = await pickAreas(cityCode, 2, 'Sample');
  const otherAreas = await pickAreas(options.otherCity, 1, 'Destination');

  const { staff, created } = await staffByRole(areas[0]);
  if (options.clear) return clearAll(staff);

  await writeAll(staff, buildData(staff, areas, otherAreas));

  console.log('Sample data written:');
  console.log('  farmers 3, animals 5, vaccinations 4 (copied to animals/{id}/vaccinations),');
  console.log('  permits 3, quarantines 1, verifications 4 (copied to users/{inspectorUid}/scanHistory)');
  console.log('  users/{uid}/notifications for the clerk and inspector');
  if (created.length) {
    console.log(`Created sample staff accounts (password ${options.password}):`);
    created.forEach((c) => console.log(`  ${c}`));
  }
}

main().catch((error) => {
  console.error('Seeding failed:', error.message);
  process.exit(1);
});
