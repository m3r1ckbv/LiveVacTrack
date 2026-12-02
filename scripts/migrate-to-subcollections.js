#!/usr/bin/env node
/**
 * One-off backfill of the denormalized copies:
 *
 *   vaccinations/{id}   COPY to  animals/{animalId}/vaccinations/{id}
 *   verifications/{id}  COPY to  users/{inspectorUid}/scanHistory/{id}
 *
 * The top-level collections stay as the source of truth; the document id and
 * every field are kept. Shots that were saved only under an animal (while
 * that subcollection was briefly the only copy) are copied up to
 * vaccinations/{id} first. Records whose parent (animal or inspector) does
 * not exist are skipped and listed.
 *
 * Run from the scripts/ directory, after the new firestore.rules are deployed:
 *
 *   node migrate-to-subcollections.js --project livevactrack-3be1d --dry-run
 *   node migrate-to-subcollections.js --project livevactrack-3be1d
 *
 * Requires a service account key (GOOGLE_APPLICATION_CREDENTIALS) or
 * application default credentials.
 */

const admin = require('firebase-admin');
const { program } = require('commander');

program
  .option('--project <project>', 'Firebase project id')
  .option('--dry-run', 'only report what would move')
  .parse(process.argv);

const options = program.opts();

admin.initializeApp({
  credential: admin.credential.applicationDefault(),
  projectId: options.project,
});

const db = admin.firestore();

// Firestore allows 500 writes per batch.
const PER_BATCH = 400;

const MOVES = [
  { from: 'vaccinations', to: 'vaccinations', parent: 'animals', parentField: 'animalId', keep: true },
  { from: 'verifications', to: 'scanHistory', parent: 'users', parentField: 'inspectorUid', keep: true },
];

/** Copies shots that exist only under an animal up to vaccinations/{id}. */
async function backfillVaccinationsFromAnimals() {
  const all = await db.collectionGroup('vaccinations').get();
  const topLevel = new Set(all.docs.filter((d) => !d.ref.parent.parent).map((d) => d.id));
  const missing = all.docs.filter((d) => d.ref.parent.parent && !topLevel.has(d.id));
  console.log(`
animals/{id}/vaccinations missing from vaccinations: ${missing.length}`);
  if (options.dryRun || missing.length === 0) return;
  for (let i = 0; i < missing.length; i += PER_BATCH) {
    const batch = db.batch();
    for (const doc of missing.slice(i, i + PER_BATCH)) {
      batch.set(db.collection('vaccinations').doc(doc.id), doc.data());
    }
    await batch.commit();
  }
  console.log(`  copied up ${missing.length}`);
}

async function migrate({ from, to, parent, parentField, keep }) {
  const old = await db.collection(from).get();
  console.log(`\n${from}: ${old.size} top-level document(s)`);
  if (old.empty) return;

  const parentIds = new Set(
    (await db.collection(parent).select().get()).docs.map((d) => d.id)
  );
  const movable = [];
  const orphans = [];
  for (const doc of old.docs) {
    const parentId = doc.data()[parentField];
    if (parentId && parentIds.has(parentId)) movable.push(doc);
    else orphans.push(doc.id);
  }

  console.log(`  to ${keep ? 'copy' : 'move'} into ${parent}/{${parentField}}/${to}: ${movable.length}`);
  if (orphans.length) {
    console.log(`  left in place (no matching ${parent} document): ${orphans.join(', ')}`);
  }
  if (options.dryRun) return;

  for (let i = 0; i < movable.length; i += PER_BATCH) {
    const batch = db.batch();
    for (const doc of movable.slice(i, i + PER_BATCH)) {
      const target = db
        .collection(parent)
        .doc(doc.data()[parentField])
        .collection(to)
        .doc(doc.id);
      batch.set(target, doc.data());
      if (!keep) batch.delete(doc.ref);
    }
    await batch.commit();
    console.log(`  done ${Math.min(i + PER_BATCH, movable.length)} / ${movable.length}`);
  }
}

async function main() {
  await backfillVaccinationsFromAnimals();
  for (const move of MOVES) await migrate(move);
  console.log(options.dryRun ? '\nDry run: nothing was changed.' : '\nDone.');
}

main().catch((error) => {
  console.error('Migration failed:', error.message);
  process.exit(1);
});
