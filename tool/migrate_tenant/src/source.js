// Reading today's single-store data (the migration source) and the sign-in
// accounts of the project-level pool.

import { MIGRATION_RUNS, PLATFORM_ADMINS } from '../../admin/src/platform-model.js';
import { FLAT_COLLECTIONS, KNOWN_ROOT_COLLECTIONS } from './plan.js';

/** Docs of Users/{uid}/{name} only (collection groups also match Businesses/... paths). */
async function legacyUserSubcollection(db, name) {
  const snapshot = await db.collectionGroup(name).get();
  return snapshot.docs
    .map((doc) => ({ segments: doc.ref.path.split('/'), doc }))
    .filter(({ segments }) => segments.length === 4 && segments[0] === 'Users' && segments[2] === name)
    .map(({ segments, doc }) => ({ uid: segments[1], id: doc.id, data: doc.data() }))
    .sort((a, b) => a.uid.localeCompare(b.uid) || a.id.localeCompare(b.id));
}

/** @returns {Promise<import('./plan.js').Source>} */
export async function readSource(db) {
  const flat = {};
  for (const name of Object.keys(FLAT_COLLECTIONS)) {
    const snapshot = await db.collection(name).get();
    flat[name] = snapshot.docs.map((doc) => ({ id: doc.id, data: doc.data() }));
  }
  const users = (await db.collection('Users').get()).docs.map((doc) => ({ id: doc.id, data: doc.data() }));
  const [carts, favorites, orders] = await Promise.all([
    legacyUserSubcollection(db, 'Cart'),
    legacyUserSubcollection(db, 'Favorites'),
    legacyUserSubcollection(db, 'Orders'),
  ]);
  return { flat, users, carts, favorites, orders };
}

/** Root collections that are neither migrated nor known platform collections (reported, not touched). */
export async function unknownRootCollections(db) {
  const collections = await db.listCollections();
  return collections.map((ref) => ref.id).filter((id) => !KNOWN_ROOT_COLLECTIONS.includes(id)).sort();
}

/** userId of Businesses/{bid}/Orders/{id} for each id (null when missing). */
export async function existingOrderOwners(db, businessId, orderIds) {
  const owners = new Map();
  const ids = [...orderIds];
  for (let i = 0; i < ids.length; i += 100) {
    const refs = ids.slice(i, i + 100).map((id) => db.doc(`Businesses/${businessId}/Orders/${id}`));
    if (refs.length === 0) continue;
    const snapshots = await db.getAll(...refs);
    snapshots.forEach((snapshot) => owners.set(snapshot.id, snapshot.exists ? snapshot.get('userId') ?? null : null));
  }
  return owners;
}

/**
 * uid -> {role} of each Businesses/{bid}/Users/{uid} that already exists
 * (role undefined when the document has none). A re-run keeps these roles.
 */
export async function existingBusinessUsers(db, businessId, uids) {
  const found = new Map();
  const ids = [...uids];
  for (let i = 0; i < ids.length; i += 100) {
    const refs = ids.slice(i, i + 100).map((uid) => db.doc(`Businesses/${businessId}/Users/${uid}`));
    if (refs.length === 0) continue;
    const snapshots = await db.getAll(...refs);
    for (const snapshot of snapshots) if (snapshot.exists) found.set(snapshot.id, { role: snapshot.get('role') });
  }
  return found;
}

/** uids whose Businesses/{bid}/Admins/{uid} has status 'removed' (removed by the Super Admin). */
export async function removedAdminUids(db, businessId) {
  const snapshot = await db.collection(`Businesses/${businessId}/Admins`).where('status', '==', 'removed').get();
  return new Set(snapshot.docs.map((doc) => doc.id));
}

/** uids with any PlatformAdmins/{uid} record (active or revoked). */
export async function platformAdminUids(db) {
  const snapshot = await db.collection(PLATFORM_ADMINS).get();
  return new Set(snapshot.docs.map((doc) => doc.id));
}

/** The copy ledger of a run: MigrationRuns/{runId}/CopiedPaths/{n} = {businessId, paths}. */
export const LEDGER_COLLECTION = 'CopiedPaths';
const LEDGER_CHUNK = 2000;

/**
 * Every target path an earlier migrate run of [businessId] recorded as
 * copied. A missing target in this set was deleted in the new app on purpose.
 * @returns {Promise<Set<string>>}
 */
export async function ledgerPaths(db, businessId) {
  const runs = await db.collection(MIGRATION_RUNS).where('kind', '==', 'migrate').get();
  const paths = new Set();
  for (const run of runs.docs) {
    if (run.get('businessId') !== businessId) continue;
    const chunks = await run.ref.collection(LEDGER_COLLECTION).get();
    for (const chunk of chunks.docs) for (const p of chunk.get('paths') ?? []) paths.add(p);
  }
  return paths;
}

/** Writes the ledger of run [runId] in chunks of 2000 paths. */
export async function writeLedger(db, runId, businessId, paths, { beforeWrite } = {}) {
  const runRef = db.collection(MIGRATION_RUNS).doc(runId);
  for (let i = 0; i < paths.length; i += LEDGER_CHUNK) {
    beforeWrite?.();
    const id = String(i / LEDGER_CHUNK).padStart(4, '0');
    await runRef.collection(LEDGER_COLLECTION).doc(id).set({ businessId, paths: paths.slice(i, i + LEDGER_CHUNK) });
  }
}

/** Every account of an Auth instance (1000 per page). */
export async function listAllUsers(auth) {
  const users = [];
  let pageToken;
  do {
    const page = await auth.listUsers(1000, pageToken);
    users.push(...page.users);
    pageToken = page.pageToken;
  } while (pageToken);
  return users;
}

/** An account for the backup file: no password hash or salt. */
export function accountForBackup(user) {
  return {
    uid: user.uid,
    email: user.email ?? null,
    emailVerified: Boolean(user.emailVerified),
    displayName: user.displayName ?? null,
    phoneNumber: user.phoneNumber ?? null,
    photoURL: user.photoURL ?? null,
    disabled: Boolean(user.disabled),
    creationTime: user.metadata?.creationTime ?? null,
    lastSignInTime: user.metadata?.lastSignInTime ?? null,
    providers: (user.providerData ?? []).map((provider) => provider.providerId),
    customClaims: user.customClaims ?? null,
  };
}
