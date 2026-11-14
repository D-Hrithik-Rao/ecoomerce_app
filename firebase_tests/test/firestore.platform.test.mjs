// Emulator tests for ../firestore.rules: the multi-business (Spark mode) rules.
//
// - Two-business isolation matrix: babli (tenantId '') and acme
//   (tenantId 'acme-t1') against every kind of actor.
// - Licence-key activation (one batch), admin removal by the Super Admin,
//   lock modes, cash on delivery, integrations, AMC and receipt numbers,
//   audit logs, platform documents and the read-only legacy paths.
// Tenant users are mocked with authenticatedContext(uid, { firebase:
// { sign_in_provider: 'password', tenant } }) (see tokenFor in helpers.mjs).
// Run with `npm test` (starts and stops the emulators) from firebase_tests/.

import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  addDoc,
  collection,
  collectionGroup,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import {
  ADMIN_CLAIMS,
  B,
  BIZ,
  FUTURE,
  KEYS,
  ORDER,
  PAST,
  ROOT,
  TENANT,
  UID,
  auditEntry,
  bp,
  businessDoc,
  cartItem,
  codIntegration,
  createTestEnv,
  keyHash,
  newOrder,
  normaliseKey,
  productMap,
  publicProfile,
  seed,
  stageUpdate,
  stamp,
  tokenFor,
} from './helpers.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

/** Actors of the isolation matrix: [name, uid, token options]. */
const ACTORS = [
  ['anon', null, null],
  ['shopperA', UID.alice, {}],                                       // babli shopper (pool)
  ['shopperB', UID.carol, { tenant: TENANT.acme }],                  // acme shopper
  ['adminA', UID.admin, {}],                                         // babli admin
  ['adminB', UID.acmeAdmin, { tenant: TENANT.acme }],                // acme admin
  ['sa', UID.sa, {}],                                                // Super Admin
  ['oldClaim', UID.oldClaim, { claims: ADMIN_CLAIMS }],              // admin:true claim, no role doc
  ['wrongTenant', UID.acmeAdmin, { tenant: TENANT.wrong }],          // acme admin's uid, foreign tenant
  ['adminBpool', UID.acmeAdmin, {}],                                 // acme admin's uid, project pool token
];

function contexts(testEnv) {
  const fs = {};
  for (const [name, uid, options] of ACTORS) {
    fs[name] = uid ? testEnv.authenticatedContext(uid, tokenFor(uid, options)).firestore()
      : testEnv.unauthenticatedContext().firestore();
  }
  return fs;
}

const uidOf = Object.fromEntries(ACTORS.map(([name, uid]) => [name, uid]));

/** Everyone signed in to the business's auth pool (tenant). */
const IN_TENANT = {
  babli: ['shopperA', 'adminA', 'sa', 'oldClaim', 'adminBpool'],
  acme: ['shopperB', 'adminB'],
};
const ADMIN = { babli: ['adminA'], acme: ['adminB'] };
const SHOPPER = { babli: 'shopperA', acme: 'shopperB' };
const SHOPPER_UID = { babli: UID.alice, acme: UID.carol };
const ORDER_OF = { babli: ORDER.placed, acme: ORDER.carol };

/** test/fixtures/rules/admin_key_activation_batch.json (shared with the Dart tests). */
const ACTIVATION_FIXTURE = JSON.parse(readFileSync(path.join(ROOT, 'test', 'fixtures', 'rules', 'admin_key_activation_batch.json'), 'utf8'));

/** The fixture's writes with its placeholders filled in (fresh copies). */
function activationWrites({ bid, uid, keyId, email }) {
  const fill = (value) => {
    if (value === '<serverTimestamp>') return serverTimestamp();
    if (typeof value === 'string') {
      return value.replaceAll('<bid>', bid).replaceAll('<uid>', uid).replaceAll('<keyId>', keyId).replaceAll('<email>', email)
        .replaceAll('<auto>', randomUUID().replaceAll('-', '').slice(0, 20));
    }
    if (Array.isArray(value)) return value.map(fill);
    if (value && typeof value === 'object') return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, fill(v)]));
    return value;
  };
  return ACTIVATION_FIXTURE.writes.map((w) => ({ op: w.op, path: fill(w.path), data: fill(w.data) }));
}

let unique = 0;
const nextId = (prefix) => `${prefix}${(unique += 1)}`;

// =============================================================================
describe('firestore.rules: two-business isolation matrix', function () {
  let testEnv;
  let fs;

  before(async function () {
    testEnv = await createTestEnv({ firestore: true });
    fs = contexts(testEnv);
    await testEnv.clearFirestore();
    await seed(testEnv);
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  // [operation, (db, bid, actor) => promise, (bid) => actors allowed]
  const OPS = [
    ['get the business document', (db, bid) => getDoc(doc(db, `Businesses/${bid}`)),
      (bid) => [...ADMIN[bid], 'sa']],
    ['get Public/profile', (db, bid) => getDoc(doc(db, bp(bid, 'Public/profile'))),
      () => ACTORS.map(([n]) => n)],
    ['get Settings/store', (db, bid) => getDoc(doc(db, bp(bid, 'Settings/store'))),
      () => ACTORS.map(([n]) => n)],
    ['list Products', (db, bid) => getDocs(collection(db, bp(bid, 'Products'))),
      () => ACTORS.map(([n]) => n)],
    ['create a product', (db, bid, actor) => {
      const id = nextId('m');
      return setDoc(doc(db, bp(bid, `Products/${id}`)), { ...productMap(id), ...stamp(uidOf[actor]) });
    }, (bid) => ADMIN[bid]],
    ['update Settings/store', (db, bid, actor) => updateDoc(doc(db, bp(bid, 'Settings/store')),
      { shippingFee: 49, ...stamp(uidOf[actor]) }), (bid) => [...ADMIN[bid], 'sa']],
    // The bulk upload's column matching: its own admins only, not even the Super Admin.
    ['get Settings/importMapping', (db, bid) => getDoc(doc(db, bp(bid, 'Settings/importMapping'))),
      (bid) => ADMIN[bid]],
    ['set Settings/importMapping', (db, bid, actor) => setDoc(doc(db, bp(bid, 'Settings/importMapping')), {
      version: 1, headerRow: 1, headers: 'SKU\u001fTitle', columns: { sku: 'SKU' }, fixedValues: {},
      groupBy: '', groupByColor: false, trimLeadingZeros: false, genderValues: {}, categoryValues: {},
      ...stamp(uidOf[actor]),
    }), (bid) => ADMIN[bid]],
    ['list Users', (db, bid) => getDocs(collection(db, bp(bid, 'Users'))),
      (bid) => ADMIN[bid]],
    ["get the shopper's profile", (db, bid) => getDoc(doc(db, bp(bid, `Users/${SHOPPER_UID[bid]}`))),
      (bid) => [SHOPPER[bid], ...ADMIN[bid]]],
    ["list the shopper's cart", (db, bid) => getDocs(collection(db, bp(bid, `Users/${SHOPPER_UID[bid]}/Cart`))),
      (bid) => [SHOPPER[bid]]],
    ["add to the shopper's cart", (db, bid) => addDoc(collection(db, bp(bid, `Users/${SHOPPER_UID[bid]}/Cart`)), cartItem()),
      (bid) => [SHOPPER[bid]]],
    ["list the shopper's favorites", (db, bid) => getDocs(collection(db, bp(bid, `Users/${SHOPPER_UID[bid]}/Favorites`))),
      (bid) => [SHOPPER[bid]]],
    ['list all Orders', (db, bid) => getDocs(collection(db, bp(bid, 'Orders'))),
      (bid) => ADMIN[bid]],
    ["query the shopper's Orders (userId ==)", (db, bid) => getDocs(query(collection(db, bp(bid, 'Orders')),
      where('userId', '==', SHOPPER_UID[bid]))), (bid) => [SHOPPER[bid], ...ADMIN[bid]]],
    ["get the shopper's order", (db, bid) => getDoc(doc(db, bp(bid, `Orders/${ORDER_OF[bid]}`))),
      (bid) => [SHOPPER[bid], ...ADMIN[bid]]],
    ['place an order as oneself', (db, bid, actor) => {
      const ref = doc(collection(db, bp(bid, 'Orders')));
      return setDoc(ref, newOrder(ref.id, uidOf[actor] ?? 'nobody', { bid }));
    }, (bid) => IN_TENANT[bid]],
    ['list Admins', (db, bid) => getDocs(collection(db, bp(bid, 'Admins'))),
      (bid) => [...ADMIN[bid], 'sa']],
    ['list AdminKeys', (db, bid) => getDocs(collection(db, bp(bid, 'AdminKeys'))),
      () => ['sa']],
    ['get an AdminKey by its hash', (db, bid) => getDoc(doc(db, bp(bid, `AdminKeys/${keyHash(bid === 'babli' ? KEYS.valid : KEYS.acme)}`))),
      (bid) => [...IN_TENANT[bid], 'sa']],
    ['list AmcPeriods', (db, bid) => getDocs(collection(db, bp(bid, 'AmcPeriods'))),
      (bid) => [...ADMIN[bid], 'sa']],
    ['list AmcPayments', (db, bid) => getDocs(collection(db, bp(bid, 'AmcPayments'))),
      (bid) => [...ADMIN[bid], 'sa']],
    ['get Integrations/cod', (db, bid) => getDoc(doc(db, bp(bid, 'Integrations/cod'))),
      (bid) => [...IN_TENANT[bid], 'sa']],
    ['list AuditLog', (db, bid) => getDocs(collection(db, bp(bid, 'AuditLog'))),
      (bid) => [...ADMIN[bid], 'sa']],
    ['list OrderAudits', (db, bid) => getDocs(collection(db, bp(bid, 'OrderAudits'))),
      (bid) => ADMIN[bid]],
    ['get Stats/summary', (db, bid) => getDoc(doc(db, bp(bid, 'Stats/summary'))),
      (bid) => [...ADMIN[bid], 'sa']],
  ];

  for (const bid of [BIZ.babli, BIZ.acme]) {
    for (const [name, op, expected] of OPS) {
      it(`${bid}: ${name}`, async function () {
        const want = new Set(expected(bid));
        const mismatches = [];
        for (const [actor] of ACTORS) {
          let ok;
          try {
            await op(fs[actor], bid, actor);
            ok = true;
          } catch (e) {
            if (!/permission|PERMISSION_DENIED/i.test(`${e.code} ${e.message}`)) throw e;
            ok = false;
          }
          if (ok !== want.has(actor)) mismatches.push(`${actor}: ${ok ? 'allowed' : 'denied'}, expected ${want.has(actor) ? 'allowed' : 'denied'}`);
        }
        assert.deepEqual(mismatches, []);
      });
    }

    it(`${bid}: an order stage update is allowed only for its own admins`, async function () {
      const confirmed = bid === BIZ.babli ? ORDER.confirmed : ORDER.carol;
      for (const actor of ACTORS.map(([n]) => n).filter((n) => !ADMIN[bid].includes(n))) {
        await denied(updateDoc(doc(fs[actor], bp(bid, `Orders/${confirmed}`)),
          stageUpdate('shipped', { reached: 'confirmed', adminUid: uidOf[actor] ?? 'x' })));
      }
      await allowed(updateDoc(doc(fs[ADMIN[bid][0]], bp(bid, `Orders/${confirmed}`)),
        stageUpdate('shipped', { reached: 'confirmed', adminUid: uidOf[ADMIN[bid][0]] })));
    });
  }

  it('only the Super Admin can list Businesses', async function () {
    await allowed(getDocs(collection(fs.sa, 'Businesses')));
    for (const actor of ACTORS.map(([n]) => n).filter((n) => n !== 'sa')) {
      await denied(getDocs(collection(fs[actor], 'Businesses')));
    }
  });

  it('nobody, not even an admin or the Super Admin, can run a collection-group query across businesses', async function () {
    for (const group of ['Orders', 'Users', 'Products', 'Cart', 'AdminKeys', 'AuditLog']) {
      for (const actor of ['adminA', 'adminB', 'sa', 'oldClaim', 'shopperA']) {
        await denied(getDocs(collectionGroup(fs[actor], group)));
      }
    }
  });
});

// =============================================================================
describe('firestore.rules: multi-business behaviour', function () {
  let testEnv;
  const db = {};

  before(async function () {
    testEnv = await createTestEnv({ firestore: true });
    Object.assign(db, contexts(testEnv));
    const ctx = (uid, options = {}) => testEnv.authenticatedContext(uid, tokenFor(uid, options)).firestore();
    db.newbie = ctx(UID.newbie);
    db.newbieVerified = testEnv.authenticatedContext(UID.newbie, { ...tokenFor(UID.newbie), email_verified: true }).firestore();
    db.alice = db.shopperA;
    db.admin = db.adminA;
    db.admin2 = ctx(UID.admin2);
    db.nora = ctx(UID.nora);
    db.dave = ctx(UID.dave);
    db.rita = ctx(UID.rita);
    db.acmeNewbie = ctx(UID.acmeNewbie, { tenant: TENANT.acme });
    db.acmeNewbieWrongTenant = ctx(UID.acmeNewbie, { tenant: TENANT.wrong });
    db.acmeNewbiePool = ctx(UID.acmeNewbie);
    db.saInactive = ctx(UID.saInactive);
    db.saTenant = ctx(UID.sa, { tenant: TENANT.acme });
    db.oldClaimTenant = ctx(UID.oldClaim, { tenant: TENANT.acme, claims: ADMIN_CLAIMS });
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    await testEnv.clearFirestore();
    await seed(testEnv);
  });

  const asRoot = (fn) => testEnv.withSecurityRulesDisabled((context) => fn(context.firestore()));
  const lockBusiness = (bid, lockMode) => asRoot((root) => updateDoc(doc(root, `Businesses/${bid}`),
    { status: 'locked', lockMode, lockReason: 'AMC unpaid' }));

  function placeOrder(fs, uid, bid = BIZ.babli, overrides = {}) {
    const ref = doc(collection(fs, bp(bid, 'Orders')));
    return setDoc(ref, newOrder(ref.id, uid, { bid, ...overrides }));
  }

  // ---------------------------------------------------------------------------
  // Licence-key activation
  // ---------------------------------------------------------------------------

  /**
   * The activation batch of MULTI_BUSINESS_SPEC.md 0, built from the shared
   * fixture test/fixtures/rules/admin_key_activation_batch.json (the Dart
   * test pins the real app batch to the same file, so the two can not
   * drift): key used, role admin, Admins record, audit entry. `parts` leaves
   * steps out (fixture order: key, user, admins, audit); overrides tamper.
   */
  function activate(fs, {
    bid = BIZ.babli, uid, key, proof, keyId, email, parts = ['key', 'user', 'admins', 'audit'],
    keyUpdate = {}, admin = {}, audit = {},
  }) {
    const normalised = key === undefined ? ACTIVATION_FIXTURE.proof : normaliseKey(key);
    const id = keyId ?? keyHash(normalised);
    const mail = email ?? `${uid}@example.com`;
    const writes = activationWrites({ bid, uid, keyId: id, email: mail });
    const [keyWrite, userWrite, adminsWrite, auditWrite] = writes;
    keyWrite.data = { ...keyWrite.data, proof: proof ?? normalised, ...keyUpdate };
    adminsWrite.data = { ...adminsWrite.data, ...admin };
    auditWrite.data = { ...auditWrite.data, details: { ...auditWrite.data.details, keyLast4: normalised.slice(-4) }, ...audit };
    const batch = writeBatch(fs);
    const apply = (w) => (w.op === 'update' ? batch.update(doc(fs, w.path), w.data) : batch.set(doc(fs, w.path), w.data));
    if (parts.includes('key')) apply(keyWrite);
    if (parts.includes('user')) apply(userWrite);
    if (parts.includes('userMerge')) batch.set(doc(fs, userWrite.path), userWrite.data, { merge: true });
    if (parts.includes('admins')) apply(adminsWrite);
    if (parts.includes('audit')) apply(auditWrite);
    return batch.commit();
  }

  it('the shared activation fixture is the four-write batch of spec 0.1, and works verbatim', async function () {
    assert.deepEqual(ACTIVATION_FIXTURE.writes.map((w) => [w.op, w.path]), [
      ['update', 'Businesses/<bid>/AdminKeys/<keyId>'],
      ['update', 'Businesses/<bid>/Users/<uid>'],
      ['set', 'Businesses/<bid>/Admins/<uid>'],
      ['set', 'Businesses/<bid>/AuditLog/<auto>'],
    ]);
    assert.equal(keyHash(ACTIVATION_FIXTURE.proof), keyHash(KEYS.valid));
    const batch = writeBatch(db.newbie);
    for (const w of activationWrites({ bid: BIZ.babli, uid: UID.newbie, keyId: keyHash(ACTIVATION_FIXTURE.proof), email: `${UID.newbie}@example.com` })) {
      if (w.op === 'update') batch.update(doc(db.newbie, w.path), w.data);
      else batch.set(doc(db.newbie, w.path), w.data);
    }
    await allowed(batch.commit());
  });

  describe('Admin key activation (one batch)', function () {
    it('allows a valid key: key used, role admin, Admins record and audit entry in one batch', async function () {
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));
      let key;
      await asRoot(async (root) => { key = (await getDoc(doc(root, B(`AdminKeys/${keyHash(KEYS.valid)}`)))).data(); });
      assert.equal(key.status, 'used');
      assert.equal(key.usedBy, UID.newbie);
      await allowed(getDocs(collection(db.newbie, B('Users'))));    // now an admin
    });

    it('allows the batch without the audit entry (the audit is the app\'s duty)', async function () {
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, parts: ['key', 'user', 'admins'] }));
    });

    it('allows a key typed with dashes and lower case once the app normalises it', async function () {
      const typed = KEYS.valid.toLowerCase();
      await allowed(activate(db.newbie, { uid: UID.newbie, key: typed, proof: normaliseKey(typed) }));
    });

    it('denies a proof that is not normalised (dashes / lower case)', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, proof: KEYS.valid }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, proof: normaliseKey(KEYS.valid).toLowerCase() }));
    });

    it('denies a wrong proof (another key) for the key document', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, proof: normaliseKey(KEYS.bound) }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, proof: 'AAAABBBBCCCCDDDD' }));
    });

    it('denies a key that was already used, and the same key a second time', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.used }));
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));
      await denied(activate(db.alice, { uid: UID.alice, key: KEYS.valid }));
    });

    it('denies an expired key', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.expired }));
    });

    it('denies a revoked key', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.revoked }));
    });

    it('allows an email-bound key for its verified email; denies it for another email or an unverified one', async function () {
      await denied(activate(db.alice, { uid: UID.alice, key: KEYS.bound }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.bound }));      // email_verified missing
      await allowed(activate(db.newbieVerified, { uid: UID.newbie, key: KEYS.bound }));
    });

    it('allows an acme key for an acme shopper in the acme tenant', async function () {
      await allowed(activate(db.acmeNewbie, { bid: BIZ.acme, uid: UID.acmeNewbie, key: KEYS.acme }));
      await allowed(getDocs(collection(db.acmeNewbie, bp(BIZ.acme, 'Users'))));
    });

    it('denies a key used from the wrong tenant (foreign tenant, project pool, other business)', async function () {
      await denied(activate(db.acmeNewbieWrongTenant, { bid: BIZ.acme, uid: UID.acmeNewbie, key: KEYS.acme }));
      await denied(activate(db.acmeNewbiePool, { bid: BIZ.acme, uid: UID.acmeNewbie, key: KEYS.acme }));
      await denied(activate(db.newbie, { bid: BIZ.acme, uid: UID.newbie, key: KEYS.acme }));
      // An acme user cannot use a babli key either.
      await denied(activate(db.acmeNewbie, { bid: BIZ.babli, uid: UID.acmeNewbie, key: KEYS.valid }));
    });

    it('denies setting role admin without consuming a key', async function () {
      await denied(updateDoc(doc(db.newbie, B(`Users/${UID.newbie}`)), { role: 'admin' }));
      // role + Admins record naming an unused key that is not consumed
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, parts: ['user', 'admins'] }));
      // role + Admins record naming a key someone else already used
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.used, parts: ['user', 'admins'] }));
      // role + Admins record without any key document
      await denied(activate(db.newbie, { uid: UID.newbie, key: 'ZZZZ-ZZZZ-ZZZZ-ZZZZ', parts: ['user', 'admins'] }));
    });

    it('denies consuming a key without the role and Admins steps (all or nothing)', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, parts: ['key'] }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, parts: ['key', 'user'] }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, parts: ['key', 'admins'] }));
    });

    it('denies marking the key used by someone else, or with a device-clock usedAt', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, keyUpdate: { usedBy: UID.alice } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, keyUpdate: { usedAt: Timestamp.now() } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, keyUpdate: { label: 'Mine' } }));
    });

    it('denies an Admins record with wrong fields', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, admin: { activatedAt: Timestamp.now() } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, admin: { status: 'removed' } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, admin: { extra: 1 } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, email: 'boss@example.com' }));
    });

    it('denies a user without a Users profile', async function () {
      await denied(activate(db.nora, { uid: UID.nora, key: KEYS.valid, parts: ['key', 'userMerge', 'admins'] }));
    });

    it('denies a disabled or restricted shopper', async function () {
      await denied(activate(db.dave, { uid: UID.dave, key: KEYS.valid }));
      await denied(activate(db.rita, { uid: UID.rita, key: KEYS.valid }));
    });

    it('denies the Super Admin activating a key on the project pool', async function () {
      await denied(activate(db.sa, { uid: UID.sa, key: KEYS.valid }));
    });

    it('denies activation while the business is locked', async function () {
      await lockBusiness(BIZ.babli, 'admin');
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));
    });

    it('allows a removed admin to come back with a new key (Admins record is replaced)', async function () {
      await asRoot(async (root) => {
        await updateDoc(doc(root, B(`Users/${UID.admin2}`)), { role: '' });
        await updateDoc(doc(root, B(`Admins/${UID.admin2}`)), { status: 'removed', removedAt: Timestamp.now(), removedBy: UID.sa });
      });
      await allowed(activate(db.admin2, { uid: UID.admin2, key: KEYS.valid }));
    });

    it('denies overwriting an active Admins record', async function () {
      await denied(activate(db.admin2, { uid: UID.admin2, key: KEYS.valid }));
    });

    it('lets a user of the tenant get a key by its hash, but not list keys', async function () {
      await allowed(getDoc(doc(db.newbie, B(`AdminKeys/${keyHash(KEYS.valid)}`))));
      await denied(getDocs(collection(db.newbie, B('AdminKeys'))));
      await denied(getDocs(collection(db.admin, B('AdminKeys'))));
      await denied(getDoc(doc(db.acmeNewbie, B(`AdminKeys/${keyHash(KEYS.valid)}`))));
      await denied(getDoc(doc(db.anon, B(`AdminKeys/${keyHash(KEYS.valid)}`))));
    });
  });

  // ---------------------------------------------------------------------------
  describe('AdminKeys: Super Admin generates and revokes', function () {
    const NEW_KEY = 'NEW1-NEW2-NEW3-NEW4';
    const keyDoc = (overrides = {}) => ({
      keyHash: keyHash(NEW_KEY), last4: 'NEW4', label: 'Store manager', boundEmail: '',
      status: 'unused', expiresAt: FUTURE, createdAt: serverTimestamp(), createdBy: UID.sa, ...overrides,
    });
    const newKeyRef = (fs, id = keyHash(NEW_KEY), bid = BIZ.babli) => doc(fs, bp(bid, `AdminKeys/${id}`));

    it('allows the Super Admin to create a key (doc id = sha256 hex) and list keys newest first', async function () {
      await allowed(setDoc(newKeyRef(db.sa), keyDoc()));
      await allowed(setDoc(newKeyRef(db.sa, keyHash('ACME-NEW2-NEW3-NEW4'), BIZ.acme), keyDoc({ keyHash: keyHash('ACME-NEW2-NEW3-NEW4') })));
      await allowed(getDocs(query(collection(db.sa, B('AdminKeys')), orderBy('createdAt', 'desc'))));
    });

    it('allows an email-bound key (lower case email)', async function () {
      await allowed(setDoc(newKeyRef(db.sa), keyDoc({ boundEmail: 'boss@example.com' })));
    });

    for (const [name, id, overrides] of [
      ['a doc id that is not the hash', 'not-a-hash', {}],
      ['keyHash different from the doc id', undefined, { keyHash: keyHash('OTHER-KEY') }],
      ['an upper-case hex doc id', keyHash(NEW_KEY).toUpperCase(), { keyHash: keyHash(NEW_KEY).toUpperCase() }],
      ['status used', undefined, { status: 'used' }],
      ['an expiry in the past', undefined, { expiresAt: PAST }],
      ['an upper-case bound email', undefined, { boundEmail: 'Boss@Example.com' }],
      ['a device-clock createdAt', undefined, { createdAt: Timestamp.now() }],
      ['createdBy someone else', undefined, { createdBy: UID.admin }],
      ['the plain key stored in it', undefined, { key: NEW_KEY }],
      ['last4 of 5 characters', undefined, { last4: 'NEW45' }],
    ]) {
      it(`denies a key with ${name}`, async function () {
        await denied(setDoc(newKeyRef(db.sa, id), keyDoc(overrides)));
      });
    }

    it('denies admins, shoppers and an inactive Super Admin creating keys', async function () {
      await denied(setDoc(newKeyRef(db.admin), keyDoc({ createdBy: UID.admin })));
      await denied(setDoc(newKeyRef(db.alice), keyDoc({ createdBy: UID.alice })));
      await denied(setDoc(newKeyRef(db.saInactive), keyDoc({ createdBy: UID.saInactive })));
      await denied(setDoc(newKeyRef(db.saTenant), keyDoc()));
    });

    it('denies a key for a business that does not exist', async function () {
      await denied(setDoc(newKeyRef(db.sa, keyHash(NEW_KEY), 'nobiz'), keyDoc()));
    });

    it('allows the Super Admin to revoke an unused key; denies revoking a used one', async function () {
      const revoke = { status: 'revoked', revokedAt: serverTimestamp(), revokedBy: UID.sa };
      await allowed(updateDoc(doc(db.sa, B(`AdminKeys/${keyHash(KEYS.valid)}`)), revoke));
      await denied(updateDoc(doc(db.sa, B(`AdminKeys/${keyHash(KEYS.used)}`)), revoke));
      await denied(updateDoc(doc(db.sa, B(`AdminKeys/${keyHash(KEYS.bound)}`)), { ...revoke, revokedAt: Timestamp.now() }));
    });

    it('denies the Super Admin un-using or deleting a key', async function () {
      await denied(updateDoc(doc(db.sa, B(`AdminKeys/${keyHash(KEYS.used)}`)), { status: 'unused' }));
      await denied(deleteDoc(doc(db.sa, B(`AdminKeys/${keyHash(KEYS.valid)}`))));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Super Admin removes an admin', function () {
    function removal(fs, { bid = BIZ.babli, uid, parts = ['user', 'admins'], user = {}, admin = {}, by = UID.sa }) {
      const batch = writeBatch(fs);
      if (parts.includes('user')) batch.update(doc(fs, bp(bid, `Users/${uid}`)), { role: '', ...user });
      if (parts.includes('admins')) {
        batch.update(doc(fs, bp(bid, `Admins/${uid}`)), { status: 'removed', removedAt: serverTimestamp(), removedBy: by, ...admin });
      }
      return batch.commit();
    }

    it("allows role -> '' plus Admins status 'removed' in one batch; access ends at once", async function () {
      await allowed(getDocs(collection(db.admin2, B('Users'))));
      await allowed(removal(db.sa, { uid: UID.admin2 }));
      await denied(getDocs(collection(db.admin2, B('Users'))));
    });

    it('allows removing an acme admin (the Super Admin is project level)', async function () {
      await allowed(removal(db.sa, { bid: BIZ.acme, uid: UID.acmeAdmin }));
    });

    it('denies only one half of the removal', async function () {
      await denied(removal(db.sa, { uid: UID.admin2, parts: ['user'] }));
      await denied(removal(db.sa, { uid: UID.admin2, parts: ['admins'] }));
    });

    it('denies the Super Admin changing anything else on the user', async function () {
      await denied(removal(db.sa, { uid: UID.admin2, user: { firstName: 'X' } }));
      await denied(removal(db.sa, { uid: UID.admin2, user: { role: 'customer' } }));
      await denied(removal(db.sa, { uid: UID.admin2, admin: { removedAt: Timestamp.now() } }));
      await denied(removal(db.sa, { uid: UID.admin2, admin: { email: 'x@example.com' } }));
    });

    it('denies the Super Admin touching a user without an Admins record', async function () {
      await denied(updateDoc(doc(db.sa, B(`Users/${UID.alice}`)), { role: '' }));
      await denied(updateDoc(doc(db.sa, B(`Users/${UID.alice}`)), { role: 'admin' }));
    });

    it('denies an admin, an inactive Super Admin or a Super Admin with a tenant token removing an admin', async function () {
      await denied(removal(db.admin, { uid: UID.admin2, by: UID.admin }));
      await denied(removal(db.saInactive, { uid: UID.admin2, by: UID.saInactive }));
      await denied(removal(db.saTenant, { bid: BIZ.acme, uid: UID.acmeAdmin }));
    });
  });

  // ---------------------------------------------------------------------------
  describe('The Super Admin cannot read shopper data', function () {
    for (const bid of [BIZ.babli, BIZ.acme]) {
      const shopper = bid === BIZ.babli ? UID.alice : UID.carol;
      it(`${bid}: denies the Super Admin reading Users, Cart, Favorites and Orders`, async function () {
        await denied(getDoc(doc(db.sa, bp(bid, `Users/${shopper}`))));
        await denied(getDocs(collection(db.sa, bp(bid, 'Users'))));
        await denied(getDocs(collection(db.sa, bp(bid, `Users/${shopper}/Cart`))));
        await denied(getDocs(collection(db.sa, bp(bid, `Users/${shopper}/Favorites`))));
        await denied(getDocs(collection(db.sa, bp(bid, 'Orders'))));
        await denied(getDocs(query(collection(db.sa, bp(bid, 'Orders')), where('userId', '==', shopper))));
        await denied(getDoc(doc(db.sa, bp(bid, `Orders/${bid === BIZ.babli ? ORDER.placed : ORDER.carol}`))));
        await denied(getDocs(collection(db.sa, bp(bid, 'OrderAudits'))));
      });

      it(`${bid}: allows the Super Admin the business, Admins, AMC, integrations, audit and Stats`, async function () {
        await allowed(getDoc(doc(db.sa, `Businesses/${bid}`)));
        await allowed(getDocs(collection(db.sa, bp(bid, 'Admins'))));
        await allowed(getDocs(collection(db.sa, bp(bid, 'AmcPeriods'))));
        await allowed(getDocs(collection(db.sa, bp(bid, 'Integrations'))));
        await allowed(getDocs(collection(db.sa, bp(bid, 'AuditLog'))));
        await allowed(getDoc(doc(db.sa, bp(bid, 'Stats/summary'))));
      });
    }

    it('an inactive Super Admin or one with a tenant token gets nothing', async function () {
      await denied(getDocs(collection(db.saInactive, 'Businesses')));
      await denied(getDocs(collection(db.saTenant, 'Businesses')));
      await denied(getDocs(collection(db.saTenant, bp(BIZ.acme, 'Admins'))));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Lock modes', function () {
    it("lockMode 'admin': admin writes are refused, admin reads and shopper orders still work", async function () {
      await lockBusiness(BIZ.babli, 'admin');
      await denied(setDoc(doc(db.admin, B('Products/lockp')), { ...productMap('lockp'), ...stamp() }));
      await denied(updateDoc(doc(db.admin, B('Products/p2')), { archived: true, ...stamp() }));
      await denied(deleteDoc(doc(db.admin, B('Products/p3'))));
      await denied(setDoc(doc(db.admin, B('Categories/kids')), { categoryId: 'kids', title: 'Kids', image: '', ...stamp() }));
      await denied(deleteDoc(doc(db.admin, B('Categories/women'))));
      await denied(updateDoc(doc(db.admin, B('Settings/store')), { shippingFee: 0, ...stamp() }));
      await denied(updateDoc(doc(db.admin, B(`Orders/${ORDER.placed}`)), stageUpdate('confirmed')));
      await denied(updateDoc(doc(db.admin, B(`Users/${UID.alice}`)), { accountStatus: 'restricted', ...stamp() }));
      await denied(updateDoc(doc(db.admin, B('Integrations/cod')), { enabled: false, status: 'off', ...stamp() }));
      await allowed(getDocs(collection(db.admin, B('Users'))));
      await allowed(getDocs(collection(db.admin, B('Orders'))));
      await allowed(getDoc(doc(db.admin, `Businesses/${BIZ.babli}`)));
      await allowed(placeOrder(db.alice, UID.alice));
    });

    it("lockMode 'all': admin writes AND new orders are refused; the catalog stays readable", async function () {
      await lockBusiness(BIZ.babli, 'all');
      await denied(setDoc(doc(db.admin, B('Products/lockp')), { ...productMap('lockp'), ...stamp() }));
      await denied(placeOrder(db.alice, UID.alice));
      await denied(placeOrder(db.admin, UID.admin));
      await allowed(getDocs(collection(db.anon, B('Products'))));
      await allowed(getDoc(doc(db.anon, B('Public/profile'))));
    });

    it('locking babli does not affect acme', async function () {
      await lockBusiness(BIZ.babli, 'all');
      await allowed(setDoc(doc(db.adminB, bp(BIZ.acme, 'Products/okp')), { ...productMap('okp'), ...stamp(UID.acmeAdmin) }));
      await allowed(placeOrder(db.shopperB, UID.carol, BIZ.acme));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Cash on delivery gate on orders', function () {
    it('allows an order while Integrations/cod is allowed and enabled', async function () {
      await allowed(placeOrder(db.alice, UID.alice));
    });

    it('denies an order when COD is disabled by the admin', async function () {
      await asRoot((root) => updateDoc(doc(root, B('Integrations/cod')), { enabled: false, status: 'off' }));
      await denied(placeOrder(db.alice, UID.alice));
    });

    it('denies an order when COD is not allowed by the Super Admin', async function () {
      await asRoot((root) => updateDoc(doc(root, B('Integrations/cod')), { allowed: false }));
      await denied(placeOrder(db.alice, UID.alice));
    });

    it('denies an order when the business has no Integrations/cod document', async function () {
      await asRoot((root) => deleteDoc(doc(root, B('Integrations/cod'))));
      await denied(placeOrder(db.alice, UID.alice));
    });

    it('COD switched off in acme does not affect babli', async function () {
      await asRoot((root) => updateDoc(doc(root, bp(BIZ.acme, 'Integrations/cod')), { enabled: false, status: 'off' }));
      await denied(placeOrder(db.shopperB, UID.carol, BIZ.acme));
      await allowed(placeOrder(db.alice, UID.alice));
    });

    it('denies an acme shopper placing an order in babli, and the reverse', async function () {
      await denied(placeOrder(db.shopperB, UID.carol, BIZ.babli));
      await denied(placeOrder(db.alice, UID.alice, BIZ.acme));
    });

    it("denies an order whose businessId is not the path's business", async function () {
      await denied(placeOrder(db.alice, UID.alice, BIZ.babli, { businessId: BIZ.acme }));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Integrations: Super Admin allows, admins enable and configure', function () {
    const cod = (fs, bid = BIZ.babli) => doc(fs, bp(bid, 'Integrations/cod'));

    it('allows the Super Admin to disallow COD, which forces enabled false', async function () {
      await allowed(updateDoc(cod(db.sa), { allowed: false, enabled: false, status: 'off', ...stamp(UID.sa) }));
    });

    it('denies disallowing while leaving it enabled', async function () {
      await denied(updateDoc(cod(db.sa), { allowed: false, ...stamp(UID.sa) }));
    });

    it('allows the Super Admin to change keysManagedBy', async function () {
      await allowed(updateDoc(cod(db.sa), { keysManagedBy: 'superAdmin', ...stamp(UID.sa) }));
    });

    it('denies the Super Admin switching a provider on or changing its settings', async function () {
      await asRoot((root) => updateDoc(doc(root, B('Integrations/cod')), { enabled: false, status: 'off' }));
      await denied(updateDoc(cod(db.sa), { enabled: true, status: 'on', ...stamp(UID.sa) }));
      await denied(updateDoc(cod(db.sa), { settings: { extraCharge: 10 }, ...stamp(UID.sa) }));
    });

    it('denies allowing a provider that is not available in the catalog', async function () {
      await denied(updateDoc(doc(db.sa, B('Integrations/razorpay')), { allowed: true, ...stamp(UID.sa) }));
    });

    it('allows the Super Admin to create a switched-off integration for a business', async function () {
      await asRoot((root) => deleteDoc(doc(root, bp(BIZ.acme, 'Integrations/cod'))));
      await allowed(setDoc(cod(db.sa, BIZ.acme), codIntegration({ allowed: false, enabled: false, status: 'off', settings: {}, ...stamp(UID.sa) })));
    });

    it('denies the Super Admin creating an integration that is already enabled or inconsistent', async function () {
      await asRoot((root) => deleteDoc(doc(root, bp(BIZ.acme, 'Integrations/cod'))));
      await denied(setDoc(cod(db.sa, BIZ.acme), codIntegration({ ...stamp(UID.sa) })));
      await denied(setDoc(cod(db.sa, BIZ.acme), codIntegration({ enabled: false, status: 'on', ...stamp(UID.sa) })));
      await denied(setDoc(cod(db.sa, BIZ.acme), codIntegration({ enabled: false, status: 'off', providerId: 'x', ...stamp(UID.sa) })));
    });

    it('allows an admin to switch COD off and on (status mirrors enabled)', async function () {
      await allowed(updateDoc(cod(db.admin), { enabled: false, status: 'off', ...stamp() }));
      await allowed(updateDoc(cod(db.admin), { enabled: true, status: 'on', ...stamp() }));
    });

    it('denies a status that does not mirror enabled', async function () {
      await denied(updateDoc(cod(db.admin), { enabled: false, status: 'on', ...stamp() }));
    });

    it('allows valid COD settings (extraCharge >= 0, maxOrderValue > 0 or null)', async function () {
      await allowed(updateDoc(cod(db.admin), { settings: { extraCharge: 40, maxOrderValue: 5000 }, ...stamp() }));
      await allowed(updateDoc(cod(db.admin), { settings: { extraCharge: 0, maxOrderValue: null }, ...stamp() }));
      await allowed(updateDoc(cod(db.admin), { settings: { extraCharge: 25.5 }, ...stamp() }));
    });

    for (const [name, settings] of [
      ['a negative extraCharge', { extraCharge: -1, maxOrderValue: null }],
      ['extraCharge as text', { extraCharge: '40', maxOrderValue: null }],
      ['maxOrderValue 0', { extraCharge: 0, maxOrderValue: 0 }],
      ['an unknown setting', { extraCharge: 0, maxOrderValue: null, apiKey: 'secret' }],
      ['settings that are not a map', 'cod'],
    ]) {
      it(`denies COD settings with ${name}`, async function () {
        await denied(updateDoc(cod(db.admin), { settings, ...stamp() }));
      });
    }

    it('denies admin changes while the provider is not allowed', async function () {
      await asRoot((root) => updateDoc(doc(root, B('Integrations/cod')), { allowed: false, enabled: false, status: 'off' }));
      await denied(updateDoc(cod(db.admin), { enabled: true, status: 'on', ...stamp() }));
      await denied(updateDoc(cod(db.admin), { settings: { extraCharge: 10 }, ...stamp() }));
    });

    it('denies an admin changing allowed or keysManagedBy, or creating an integration', async function () {
      await denied(updateDoc(cod(db.admin), { allowed: false, enabled: false, status: 'off', ...stamp() }));
      await denied(updateDoc(cod(db.admin), { keysManagedBy: 'superAdmin', ...stamp() }));
      await denied(updateDoc(doc(db.admin, B('Integrations/razorpay')), { allowed: true, ...stamp() }));
      await denied(setDoc(doc(db.admin, B('Integrations/shiprocket')), codIntegration({ providerId: 'shiprocket', ...stamp() })));
    });

    it('denies the other business admin, shoppers and visitors writing integrations', async function () {
      await denied(updateDoc(cod(db.adminB), { enabled: false, status: 'off', ...stamp(UID.acmeAdmin) }));
      await denied(updateDoc(cod(db.alice), { enabled: false, status: 'off', ...stamp(UID.alice) }));
      await denied(updateDoc(cod(db.anon), { enabled: false, status: 'off' }));
    });

    it('denies anyone deleting an integration', async function () {
      await denied(deleteDoc(cod(db.sa)));
      await denied(deleteDoc(cod(db.admin)));
    });

    it('lets shoppers of the business read integrations, not visitors', async function () {
      await allowed(getDocs(collection(db.alice, B('Integrations'))));
      await denied(getDoc(cod(db.anon)));
      await denied(getDoc(cod(db.shopperB)));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Audit logs are append-only', function () {
    const auditCol = (fs, bid = BIZ.babli) => collection(fs, bp(bid, 'AuditLog'));

    it('allows a Super Admin entry (actorRole superAdmin); an admin entry only inside key activation (rules-sec-09)', async function () {
      await allowed(addDoc(auditCol(db.sa), auditEntry(UID.sa, 'superAdmin', { businessId: BIZ.babli })));
      await allowed(addDoc(auditCol(db.sa), auditEntry(UID.sa, 'superAdmin')));    // businessId optional
      await denied(addDoc(auditCol(db.admin), auditEntry(UID.admin, 'admin', { action: 'product.update', businessId: BIZ.babli })));
      await denied(addDoc(auditCol(db.admin), auditEntry(UID.admin, 'admin')));
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));    // carries the admin.activate entry
    });

    for (const [name, fs, entry] of [
      ['an admin claiming actorRole superAdmin', 'admin', () => auditEntry(UID.admin, 'superAdmin')],
      ["the Super Admin claiming actorRole admin", 'sa', () => auditEntry(UID.sa, 'admin')],
      ['actorRole system', 'admin', () => auditEntry(UID.admin, 'system')],
      ['someone else as actorUid', 'admin', () => auditEntry(UID.admin2, 'admin')],
      ['a device-clock createdAt', 'admin', () => auditEntry(UID.admin, 'admin', { createdAt: Timestamp.now() })],
      ['another businessId', 'admin', () => auditEntry(UID.admin, 'admin', { businessId: BIZ.acme })],
      ['an unknown field', 'admin', () => auditEntry(UID.admin, 'admin', { secret: 'x' })],
      ['details that are not a map', 'admin', () => auditEntry(UID.admin, 'admin', { details: 'x' })],
      ['an empty action', 'admin', () => auditEntry(UID.admin, 'admin', { action: '' })],
      ['a shopper as actor', 'alice', () => auditEntry(UID.alice, 'admin')],
      ['the acme admin in babli', 'adminB', () => auditEntry(UID.acmeAdmin, 'admin')],
      ['the old-claim user', 'oldClaim', () => auditEntry(UID.oldClaim, 'admin')],
    ]) {
      it(`denies an entry with ${name}`, async function () {
        await denied(addDoc(auditCol(db[fs]), entry()));
      });
    }

    it('denies updating or deleting an entry, even for the Super Admin', async function () {
      await denied(updateDoc(doc(db.admin, B('AuditLog/a1')), { action: 'edited' }));
      await denied(deleteDoc(doc(db.admin, B('AuditLog/a1'))));
      await denied(updateDoc(doc(db.sa, B('AuditLog/a1')), { action: 'edited' }));
      await denied(deleteDoc(doc(db.sa, B('AuditLog/a1'))));
    });

    it('PlatformAuditLog: Super Admin appends and reads; nobody edits; admins and shoppers have no access', async function () {
      await allowed(addDoc(collection(db.sa, 'PlatformAuditLog'), auditEntry(UID.sa, 'superAdmin', { businessId: BIZ.acme })));
      await allowed(getDocs(collection(db.sa, 'PlatformAuditLog')));
      await denied(updateDoc(doc(db.sa, 'PlatformAuditLog/pa1'), { action: 'edited' }));
      await denied(deleteDoc(doc(db.sa, 'PlatformAuditLog/pa1')));
      await denied(addDoc(collection(db.admin, 'PlatformAuditLog'), auditEntry(UID.admin, 'admin')));
      await denied(getDocs(collection(db.admin, 'PlatformAuditLog')));
      await denied(getDocs(collection(db.alice, 'PlatformAuditLog')));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Businesses/{bid}, Public/profile and Settings/store', function () {
    const NEW = 'newco';
    // A non-empty tenant id is claimed with Tenants/{tenantId} {businessId}
    // in the same batch (rules-sec-03); mapping: null leaves it out.
    function createBusiness(fs, { bid = NEW, tenantId = 'newco-t3', biz = {}, profile = {}, withProfile = true, mapping } = {}) {
      const batch = writeBatch(fs);
      batch.set(doc(fs, `Businesses/${bid}`), businessDoc(bid, tenantId, {
        createdAt: serverTimestamp(), createdBy: UID.sa, ...stamp(UID.sa), ...biz,
      }));
      if (withProfile) batch.set(doc(fs, bp(bid, 'Public/profile')), publicProfile(bid, { ...stamp(UID.sa), ...profile }));
      const claim = mapping === undefined ? (tenantId ? { businessId: bid } : null) : mapping;
      if (claim) batch.set(doc(fs, `Tenants/${tenantId}`), claim);
      return batch.commit();
    }

    function setLock(fs, { bid = BIZ.babli, status = 'locked', lockMode = 'admin', lockReason = 'AMC unpaid', withProfile = true, profile = {} } = {}) {
      const batch = writeBatch(fs);
      batch.update(doc(fs, `Businesses/${bid}`), { status, lockMode, lockReason, ...stamp(UID.sa) });
      if (withProfile) batch.update(doc(fs, bp(bid, 'Public/profile')), { status, lockMode, ...stamp(UID.sa), ...profile });
      return batch.commit();
    }

    it('allows the Super Admin to create a business with its public profile in one batch', async function () {
      await allowed(createBusiness(db.sa));
    });

    it('denies creating a business without its public profile', async function () {
      await denied(createBusiness(db.sa, { withProfile: false }));
    });

    for (const [name, options] of [
      ["the project pool (tenantId '') that babli holds", { tenantId: '' }],
      ['an invalid id (upper case)', { bid: 'NewCo' }],
      ['an invalid id (too short)', { bid: 'ab' }],
      ['businessId different from the doc id', { biz: { businessId: 'other' } }],
      ['status locked without a lock mode', { biz: { status: 'locked' } }],
      ['a device-clock createdAt', { biz: { createdAt: Timestamp.now() } }],
      ['an unknown field', { biz: { plan: 'gold' } }],
      ['an unknown amc state', { biz: { amc: { state: 'great' } } }],
      ['a profile that is shown open while the business is locked', { biz: { status: 'locked', lockMode: 'all', lockReason: 'x' } }],
    ]) {
      it(`denies creating a business with ${name}`, async function () {
        await denied(createBusiness(db.sa, options));
      });
    }

    it('denies admins, shoppers and the old-claim user creating a business', async function () {
      await denied(createBusiness(db.admin));
      await denied(createBusiness(db.alice));
      await denied(createBusiness(db.oldClaim));
    });

    it('allows the Super Admin to lock and unlock with the profile in the same batch', async function () {
      await allowed(setLock(db.sa, { lockMode: 'all' }));
      await allowed(setLock(db.sa, { status: 'active', lockMode: '', lockReason: '' }));
    });

    it('denies a lock without the profile, without a reason, or with a mismatching profile', async function () {
      await denied(setLock(db.sa, { withProfile: false }));
      await denied(setLock(db.sa, { lockReason: '  ' }));
      await denied(setLock(db.sa, { profile: { lockMode: 'all' } }));
      await denied(setLock(db.sa, { status: 'active', lockMode: 'admin' }));
    });

    it('allows the Super Admin to rename a business and update its AMC summary without touching the profile', async function () {
      await allowed(updateDoc(doc(db.sa, `Businesses/${BIZ.acme}`), {
        name: 'Acme Stores', 'amc.state': 'expiring', 'amc.endDate': '2026-12-01', ...stamp(UID.sa),
      }));
    });

    it('denies the Super Admin changing createdAt/createdBy or the business id', async function () {
      await denied(updateDoc(doc(db.sa, `Businesses/${BIZ.acme}`), { createdBy: UID.admin, ...stamp(UID.sa) }));
      await denied(updateDoc(doc(db.sa, `Businesses/${BIZ.acme}`), { businessId: 'other', ...stamp(UID.sa) }));
    });

    it("denies moving acme to the project pool; allows babli to keep tenantId ''", async function () {
      await denied(updateDoc(doc(db.sa, `Businesses/${BIZ.acme}`), { tenantId: '', ...stamp(UID.sa) }));
      await allowed(updateDoc(doc(db.sa, `Businesses/${BIZ.babli}`), { name: 'Babli', ...stamp(UID.sa) }));
    });

    it('denies an admin writing their own business document (lock, tenant, name)', async function () {
      await denied(updateDoc(doc(db.admin, `Businesses/${BIZ.babli}`), { name: 'Mine', ...stamp() }));
      await denied(setLock(db.admin, { status: 'active', lockMode: '', lockReason: '' }));
      await denied(deleteDoc(doc(db.sa, `Businesses/${BIZ.babli}`)));
    });

    it('denies the Public/profile being written by an admin, or out of step with the business', async function () {
      await denied(updateDoc(doc(db.admin, B('Public/profile')), { name: 'X', ...stamp() }));
      await denied(updateDoc(doc(db.sa, B('Public/profile')), { status: 'locked', lockMode: 'all', ...stamp(UID.sa) }));
      await allowed(updateDoc(doc(db.sa, B('Public/profile')), { name: 'Babli Fashions', supportPhone: '+91 1', ...stamp(UID.sa) }));
      await denied(setDoc(doc(db.sa, B('Public/other')), publicProfile(BIZ.babli, stamp(UID.sa))));
    });

    it('allows an admin to save Settings/store; denies invalid values, shoppers and other businesses', async function () {
      const settings = (fs, overrides = {}, uid = UID.admin) => updateDoc(doc(fs, B('Settings/store')), { ...overrides, ...stamp(uid) });
      await allowed(settings(db.admin, { shippingFee: 49, freeShippingAbove: 999, contactEmail: 'shop@babli.example', contactPhone: '+91 2' }));
      await allowed(settings(db.admin, { freeShippingAbove: null }));
      await denied(settings(db.admin, { shippingFee: -1 }));
      await denied(settings(db.admin, { shippingFee: '99' }));
      await denied(settings(db.admin, { freeShippingAbove: 'none' }));
      await denied(settings(db.admin, { theme: 'dark' }));
      await denied(updateDoc(doc(db.admin, B('Settings/store')), { shippingFee: 10 }));
      await denied(settings(db.alice, { shippingFee: 0 }, UID.alice));
      await denied(settings(db.adminB, { shippingFee: 0 }, UID.acmeAdmin));
      await denied(setDoc(doc(db.admin, B('Settings/secret')), { shippingFee: 0, ...stamp() }));
    });

    it('allows the Super Admin to create Settings/store for a new business', async function () {
      await createBusiness(db.sa);
      await allowed(setDoc(doc(db.sa, bp(NEW, 'Settings/store')), { shippingFee: 99, freeShippingAbove: null, ...stamp(UID.sa) }));
    });
  });

  // ---------------------------------------------------------------------------
  describe('AMC periods, payments and receipt numbers', function () {
    const period = (overrides = {}) => ({
      startDate: '2027-04-01', endDate: '2028-03-31', amount: 15000, paidAmount: 0, paymentStatus: 'unpaid',
      notes: 'Renewal', paymentLinkUrl: 'https://rzp.io/l/abc123',
      createdAt: serverTimestamp(), createdBy: UID.sa, ...stamp(UID.sa), ...overrides,
    });

    // The counter names the payment it was bumped for (lastPayment, rules-sec-06).
    function recordPayment(fs, { bid = BIZ.babli, receiptNo = 'AMC/26-27/0005', counter = { next: 6 }, counterId = 'receipt_26-27', payment = {}, bump = true, createCounter = false } = {}) {
      const batch = writeBatch(fs);
      const paymentRef = doc(collection(fs, bp(bid, 'AmcPayments')));
      if (bump) {
        const ref = doc(fs, `PlatformCounters/${counterId}`);
        const data = { lastPayment: paymentRef.path, ...counter };
        if (createCounter) batch.set(ref, data);
        else batch.update(ref, data);
      }
      batch.set(paymentRef, {
        periodId: 'p2026', amount: 5000, mode: 'upi', reference: 'UPI 42', receivedAt: Timestamp.now(),
        receiptNo, recordedBy: UID.sa, createdAt: serverTimestamp(), ...payment,
      });
      batch.update(doc(fs, bp(bid, 'AmcPeriods/p2026')), { paidAmount: 17000, ...stamp(UID.sa) });
      return batch.commit();
    }

    it('allows the Super Admin to create a period with a payment link and update it', async function () {
      await allowed(setDoc(doc(db.sa, B('AmcPeriods/p2027')), period()));
      await allowed(updateDoc(doc(db.sa, B('AmcPeriods/p2027')), { paymentLinkUrl: '', paymentStatus: 'paid', paidAmount: 15000, ...stamp(UID.sa) }));
    });

    for (const [name, overrides] of [
      ['an http payment link', { paymentLinkUrl: 'http://rzp.io/l/x' }],
      ['an end date before the start date', { endDate: '2027-01-01' }],
      ['a date that is not YYYY-MM-DD', { startDate: '01/04/2027' }],
      ['a negative amount', { amount: -1 }],
      ['an unknown payment status', { paymentStatus: 'overdue' }],
      ['an unknown field', { discount: 10 }],
      ['no stamp', { updatedAt: Timestamp.now() }],
    ]) {
      it(`denies a period with ${name}`, async function () {
        await denied(setDoc(doc(db.sa, B('AmcPeriods/p2027')), period(overrides)));
      });
    }

    it('denies admins writing periods; lets them read periods and payments', async function () {
      await denied(setDoc(doc(db.admin, B('AmcPeriods/p2027')), period({ createdBy: UID.admin, ...stamp() })));
      await denied(updateDoc(doc(db.admin, B('AmcPeriods/p2026')), { paymentStatus: 'paid', ...stamp() }));
      await allowed(getDocs(collection(db.admin, B('AmcPeriods'))));
      await allowed(getDocs(collection(db.admin, B('AmcPayments'))));
      await denied(getDocs(collection(db.alice, B('AmcPeriods'))));
      await denied(getDocs(collection(db.adminB, B('AmcPayments'))));
    });

    it('allows a payment whose receipt number comes from the counter in the same batch', async function () {
      await allowed(recordPayment(db.sa));
    });

    it('allows the first receipt of a new financial year (counter created with next 2)', async function () {
      await allowed(recordPayment(db.sa, { receiptNo: 'AMC/27-28/0001', counterId: 'receipt_27-28', counter: { next: 2 }, createCounter: true }));
    });

    it('denies a payment without bumping the counter, with a reused number, or a skipped one', async function () {
      await denied(recordPayment(db.sa, { bump: false }));
      await denied(recordPayment(db.sa, { receiptNo: 'AMC/26-27/0004', counter: { next: 6 } }));
      await denied(recordPayment(db.sa, { receiptNo: 'AMC/26-27/0006', counter: { next: 7 } }));
      await denied(recordPayment(db.sa, { receiptNo: 'RCPT-0005' }));
    });

    it('denies a payment for a missing period, with a bad mode, or recorded by someone else', async function () {
      await denied(recordPayment(db.sa, { payment: { periodId: 'nope' } }));
      await denied(recordPayment(db.sa, { payment: { mode: 'crypto' } }));
      await denied(recordPayment(db.sa, { payment: { recordedBy: 'system' } }));
      await denied(recordPayment(db.sa, { payment: { amount: 0 } }));
    });

    it('denies editing or deleting a payment, and admins recording one', async function () {
      await denied(updateDoc(doc(db.sa, B('AmcPayments/pay1')), { amount: 1 }));
      await denied(deleteDoc(doc(db.sa, B('AmcPayments/pay1'))));
      await denied(recordPayment(db.admin, { payment: { recordedBy: UID.admin } }));
    });

    it('PlatformCounters: Super Admin reads and bumps by exactly 1 with a payment; nobody else', async function () {
      await allowed(getDoc(doc(db.sa, 'PlatformCounters/receipt_26-27')));
      // A bump on its own is refused (rules-sec-06); see the payment tests.
      await denied(updateDoc(doc(db.sa, 'PlatformCounters/receipt_26-27'), { next: 6 }));
      await denied(recordPayment(db.sa, { counter: { next: 7 }, receiptNo: 'AMC/26-27/0006' }));
      await denied(recordPayment(db.sa, { counter: { next: 5 }, receiptNo: 'AMC/26-27/0004' }));
      await denied(recordPayment(db.sa, { counter: { next: 6, extra: 1 } }));
      await allowed(recordPayment(db.sa, { counter: { next: 6 } }));
      await denied(setDoc(doc(db.sa, 'PlatformCounters/other'), { next: 1 }));
      await denied(deleteDoc(doc(db.sa, 'PlatformCounters/receipt_26-27')));
      await denied(getDoc(doc(db.admin, 'PlatformCounters/receipt_26-27')));
      await denied(updateDoc(doc(db.admin, 'PlatformCounters/receipt_26-27'), { next: 6 }));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Platform documents', function () {
    const branding = (overrides = {}) => ({
      platformName: 'Acme Platform', logoUrl: 'https://cdn.example/logo.png',
      copyrightText: '© 2026 Acme Platform. All rights reserved.', poweredByText: 'Powered by Acme Platform',
      supportEmail: 'help@platform.example', supportPhone: '+91 3', termsUrl: '', privacyUrl: 'https://platform.example/privacy',
      ...stamp(UID.sa), ...overrides,
    });
    const defaults = (overrides = {}) => ({
      reminderDaysBefore: [30, 15, 7, 1, 0], reminderRepeatAfterDays: 7, keyExpiryDays: 30, defaultShippingFee: 99,
      ...stamp(UID.sa), ...overrides,
    });

    it('PlatformSettings/branding: public read; the Super Admin writes it (stamped)', async function () {
      await allowed(getDoc(doc(db.anon, 'PlatformSettings/branding')));
      await allowed(setDoc(doc(db.sa, 'PlatformSettings/branding'), branding()));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/branding'), branding({ logoUrl: 'javascript:alert(1)' })));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/branding'), branding({ platformName: '' })));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/branding'), branding({ updatedBy: UID.admin })));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/branding'), branding({ secret: 'x' })));
      await denied(setDoc(doc(db.admin, 'PlatformSettings/branding'), branding(stamp(UID.admin))));
      await denied(getDocs(collection(db.anon, 'PlatformSettings')));
    });

    it('PlatformSettings/defaults: Super Admin only', async function () {
      await allowed(getDoc(doc(db.sa, 'PlatformSettings/defaults')));
      await denied(getDoc(doc(db.admin, 'PlatformSettings/defaults')));
      await denied(getDoc(doc(db.anon, 'PlatformSettings/defaults')));
      await allowed(setDoc(doc(db.sa, 'PlatformSettings/defaults'), defaults({ keyExpiryDays: 14 })));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/defaults'), defaults({ keyExpiryDays: 0 })));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/defaults'), defaults({ defaultShippingFee: -5 })));
      await denied(setDoc(doc(db.admin, 'PlatformSettings/defaults'), defaults(stamp(UID.admin))));
      await denied(setDoc(doc(db.sa, 'PlatformSettings/other'), defaults()));
    });

    it('IntegrationCatalog: signed-in users read; the Super Admin writes valid entries', async function () {
      await allowed(getDocs(collection(db.alice, 'IntegrationCatalog')));
      await allowed(getDocs(collection(db.shopperB, 'IntegrationCatalog')));
      await denied(getDocs(collection(db.anon, 'IntegrationCatalog')));
      const entry = { name: 'Shiprocket', category: 'shipping', status: 'coming_soon', needsKeys: true, description: 'Shipping', ...stamp(UID.sa) };
      await allowed(setDoc(doc(db.sa, 'IntegrationCatalog/shiprocket'), entry));
      await denied(setDoc(doc(db.sa, 'IntegrationCatalog/x'), { ...entry, category: 'crm' }));
      await denied(setDoc(doc(db.admin, 'IntegrationCatalog/x'), { ...entry, ...stamp() }));
      await denied(deleteDoc(doc(db.sa, 'IntegrationCatalog/cod')));
    });

    it('Tenants: the Super Admin gets one mapping; nobody lists, changes or deletes one, or creates a stray one', async function () {
      await allowed(getDoc(doc(db.sa, 'Tenants/_default')));
      await allowed(getDoc(doc(db.sa, 'Tenants/unknown-t1')));
      await denied(getDocs(collection(db.sa, 'Tenants')));
      await denied(getDoc(doc(db.adminB, `Tenants/${TENANT.acme}`)));
      await denied(getDoc(doc(db.saInactive, 'Tenants/_default')));
      // A mapping without the business that claims it in the same batch.
      await denied(setDoc(doc(db.sa, 'Tenants/x-t1'), { businessId: 'xco' }));
      await denied(setDoc(doc(db.sa, 'Tenants/x-t1'), { businessId: BIZ.acme }));
      // Create-once: no overwrite, no delete, not even to the same business.
      await denied(setDoc(doc(db.sa, `Tenants/${TENANT.acme}`), { businessId: BIZ.acme }));
      await denied(updateDoc(doc(db.sa, `Tenants/${TENANT.acme}`), { businessId: BIZ.babli }));
      await denied(deleteDoc(doc(db.sa, `Tenants/${TENANT.acme}`)));
      await denied(deleteDoc(doc(db.sa, 'Tenants/_default')));
    });

    it('PlatformAdmins: own record readable, Super Admin lists, nobody writes', async function () {
      await allowed(getDoc(doc(db.sa, `PlatformAdmins/${UID.sa}`)));
      await allowed(getDoc(doc(db.alice, `PlatformAdmins/${UID.alice}`)));      // missing: "not a Super Admin"
      await allowed(getDoc(doc(db.saInactive, `PlatformAdmins/${UID.saInactive}`)));
      await denied(getDoc(doc(db.alice, `PlatformAdmins/${UID.sa}`)));
      await allowed(getDocs(collection(db.sa, 'PlatformAdmins')));
      await denied(getDocs(collection(db.admin, 'PlatformAdmins')));
      await denied(setDoc(doc(db.alice, `PlatformAdmins/${UID.alice}`), { active: true }));
      await denied(updateDoc(doc(db.saInactive, `PlatformAdmins/${UID.saInactive}`), { active: true }));
      await denied(setDoc(doc(db.sa, 'PlatformAdmins/friend'), { active: true }));
    });

    it('Reserved collections (PlatformStats, Reminders, MailQueue, WebhookEvents, AmcPaymentLinks, Stats) are not writable', async function () {
      await denied(setDoc(doc(db.sa, 'PlatformStats/summary'), { businessCount: 1 }));
      await denied(setDoc(doc(db.sa, 'Reminders/r1'), { businessId: 'babli' }));
      await denied(setDoc(doc(db.sa, 'MailQueue/m1'), { to: ['x@example.com'] }));
      await denied(getDoc(doc(db.sa, 'MailQueue/m1')));
      await denied(setDoc(doc(db.sa, 'WebhookEvents/w1'), { type: 'x' }));
      await denied(setDoc(doc(db.sa, B('AmcPaymentLinks/l1')), { periodId: 'p2026' }));
      await denied(setDoc(doc(db.admin, B('Stats/summary')), { orderCount: 0 }));
      await allowed(getDoc(doc(db.sa, 'PlatformStats/summary')));
    });

    it('Ages: global, public read, no writes', async function () {
      await allowed(getDocs(collection(db.anon, 'Ages')));
      await allowed(getDocs(collection(db.shopperB, 'Ages')));
      await denied(setDoc(doc(db.sa, 'Ages/a9'), { value: '65+' }));
    });
  });

  // ---------------------------------------------------------------------------
  //  Review findings (multi-business v1 review). Every former `knownGap`
  //  (rules-sec-03, -04, -06) is now a normal test. For a future gap whose
  //  fix needs app changes, declare
  //    const knownGap = process.env.RULES_KNOWN_GAPS ? it : it.skip;
  //  so it stays pending unless RULES_KNOWN_GAPS=1 is set.
  // ---------------------------------------------------------------------------

  describe('rules-sec-02: a Super Admin account is never an admin of the project-pool business', function () {
    beforeEach(async function () {
      // A legacy Babli admin who was migrated (role 'admin' + Admins record)
      // and is also a Super Admin; and a revoked Super Admin with role 'admin'.
      await asRoot(async (root) => {
        await updateDoc(doc(root, B(`Users/${UID.sa}`)), { role: 'admin' });
        await setDoc(doc(root, B(`Admins/${UID.sa}`)), {
          uid: UID.sa, email: `${UID.sa}@example.com`, name: 'Owner', keyId: keyHash('OLD9-OLD9-OLD9-OLD9'),
          activatedAt: Timestamp.now(), status: 'active',
        });
        await setDoc(doc(root, B(`Users/${UID.saInactive}`)), { firstName: 'Old', lastName: 'Sa', email: `${UID.saInactive}@example.com`, gender: 1, age: '', image: null, userId: UID.saInactive, role: 'admin' });
      });
    });

    it("denies a Super Admin whose Babli role is 'admin' reading Babli shoppers' profiles and orders", async function () {
      await denied(getDocs(collection(db.sa, B('Users'))));
      await denied(getDoc(doc(db.sa, B(`Users/${UID.alice}`))));
      await denied(getDocs(collection(db.sa, B('Orders'))));
      await denied(getDoc(doc(db.sa, B(`Orders/${ORDER.placed}`))));
      await denied(getDocs(collection(db.sa, B('OrderAudits'))));
    });

    it("denies a Super Admin whose Babli role is 'admin' writing as a Babli admin", async function () {
      await denied(setDoc(doc(db.sa, B('Products/sa1p')), { ...productMap('sa1p'), ...stamp(UID.sa) }));
      await denied(updateDoc(doc(db.sa, B(`Orders/${ORDER.placed}`)), stageUpdate('confirmed', { adminUid: UID.sa })));
      await denied(updateDoc(doc(db.sa, B(`Users/${UID.alice}`)), { accountStatus: 'disabled', ...stamp(UID.sa) }));
      await denied(addDoc(collection(db.sa, B('AuditLog')), auditEntry(UID.sa, 'admin')));
    });

    it("also denies a revoked Super Admin (PlatformAdmins active false) with role 'admin'", async function () {
      await denied(getDocs(collection(db.saInactive, B('Users'))));
      await denied(getDocs(collection(db.saInactive, B('Orders'))));
    });

    it('keeps the Super Admin\'s own profile and Super Admin reads; other admins are unaffected', async function () {
      await allowed(getDoc(doc(db.sa, B(`Users/${UID.sa}`))));
      await allowed(getDocs(collection(db.sa, B('Admins'))));
      await allowed(getDoc(doc(db.sa, `Businesses/${BIZ.babli}`)));
      await allowed(getDocs(collection(db.admin, B('Users'))));
      await allowed(getDocs(collection(db.adminB, bp(BIZ.acme, 'Users'))));
    });

    it('lets the Super Admin remove that admin role (role -> \'\', Admins removed)', async function () {
      const batch = writeBatch(db.sa);
      batch.update(doc(db.sa, B(`Users/${UID.sa}`)), { role: '' });
      batch.update(doc(db.sa, B(`Admins/${UID.sa}`)), { status: 'removed', removedAt: serverTimestamp(), removedBy: UID.sa });
      await allowed(batch.commit());
    });
  });

  describe('rules-sec-04: email-bound licence keys need a verified email', function () {
    it('denies a bound key for an unverified token carrying the bound email', async function () {
      const unverified = testEnv.authenticatedContext(UID.newbie, { email: `${UID.newbie}@example.com`, email_verified: false }).firestore();
      await denied(activate(unverified, { uid: UID.newbie, key: KEYS.bound }));
    });

    it('allows a bound key for a verified token carrying the bound email', async function () {
      const verified = testEnv.authenticatedContext(UID.newbie, { email: `${UID.newbie}@example.com`, email_verified: true }).firestore();
      await allowed(activate(verified, { uid: UID.newbie, key: KEYS.bound }));
    });
  });

  describe('rules-sec-03: a tenant belongs to one business (Tenants/{tenantId}, create-once)', function () {
    // claim: write Tenants/{tenantId} {businessId: bid} in the batch, as the
    // Super Admin app does when the mapping does not exist yet.
    function createBusiness(fs, bid, tenantId, { claim = true } = {}) {
      const batch = writeBatch(fs);
      batch.set(doc(fs, `Businesses/${bid}`), businessDoc(bid, tenantId, { createdAt: serverTimestamp(), createdBy: UID.sa, ...stamp(UID.sa) }));
      batch.set(doc(fs, bp(bid, 'Public/profile')), publicProfile(bid, stamp(UID.sa)));
      if (claim) batch.set(doc(fs, `Tenants/${tenantId}`), { businessId: bid });
      return batch.commit();
    }
    function moveTenant(fs, bid, tenantId, { claim = true } = {}) {
      const batch = writeBatch(fs);
      batch.update(doc(fs, `Businesses/${bid}`), { tenantId, ...stamp(UID.sa) });
      if (claim) batch.set(doc(fs, `Tenants/${tenantId}`), { businessId: bid });
      return batch.commit();
    }

    it("denies creating a business with acme's tenant (Tenants/acme-t1 names acme)", async function () {
      await denied(createBusiness(db.sa, 'newco', TENANT.acme, { claim: false }));
      await denied(createBusiness(db.sa, 'newco', TENANT.acme));
    });

    it("denies moving babli, or a new business, onto acme's tenant", async function () {
      await denied(moveTenant(db.sa, BIZ.babli, TENANT.acme, { claim: false }));
      await denied(moveTenant(db.sa, BIZ.babli, TENANT.acme));
      await allowed(createBusiness(db.sa, 'newco', 'newco-t3'));
      await denied(moveTenant(db.sa, 'newco', TENANT.acme, { claim: false }));
    });

    it('denies the tenant id _default (the project-pool mapping) or a malformed tenant id', async function () {
      await denied(createBusiness(db.sa, 'newco', '_default', { claim: false }));
      await denied(createBusiness(db.sa, 'newco', '_default'));
      await denied(createBusiness(db.sa, 'newco', 'bad tenant', { claim: false }));
    });

    it('allows a tenant mapped to the same business by the tool (no write needed)', async function () {
      await asRoot((root) => setDoc(doc(root, 'Tenants/newco-t9'), { businessId: 'newco' }));
      await allowed(createBusiness(db.sa, 'newco', 'newco-t9', { claim: false }));
    });

    it('allows a console-pasted tenant only together with its mapping in the same batch', async function () {
      await denied(createBusiness(db.sa, 'other', 'console-t5', { claim: false }));
      await allowed(createBusiness(db.sa, 'other', 'console-t5'));
      await allowed(asRoot(async (root) => assert.deepEqual((await getDoc(doc(root, 'Tenants/console-t5'))).data(), { businessId: 'other' })));
    });

    it('allows a tenant id change that claims the new tenant; the old mapping stays with the business', async function () {
      await denied(moveTenant(db.sa, BIZ.acme, 'acme-t2', { claim: false }));
      await allowed(moveTenant(db.sa, BIZ.acme, 'acme-t2'));
      await allowed(moveTenant(db.sa, BIZ.acme, TENANT.acme, { claim: false }));     // back to its own mapping
      await denied(createBusiness(db.sa, 'newco', 'acme-t2'));
    });

    it('denies a mapping that names another business than the one claiming the tenant', async function () {
      const batch = writeBatch(db.sa);
      batch.set(doc(db.sa, 'Businesses/newco'), businessDoc('newco', 'newco-t7', { createdAt: serverTimestamp(), createdBy: UID.sa, ...stamp(UID.sa) }));
      batch.set(doc(db.sa, bp('newco', 'Public/profile')), publicProfile('newco', stamp(UID.sa)));
      batch.set(doc(db.sa, 'Tenants/newco-t7'), { businessId: BIZ.acme });
      await denied(batch.commit());
    });

    it('lets acme keep its own tenant on other updates', async function () {
      await allowed(updateDoc(doc(db.sa, `Businesses/${BIZ.acme}`), { name: 'Acme Two', ...stamp(UID.sa) }));
    });

    it('denies a second business on a console-pasted tenant another business already claimed', async function () {
      await allowed(createBusiness(db.sa, 'newco', 'console-t5'));
      await denied(createBusiness(db.sa, 'other', 'console-t5'));
      await denied(createBusiness(db.sa, 'other', 'console-t5', { claim: false }));
    });
  });

  describe('rules-sec-06: receipt numbers have no gaps or duplicates', function () {
    // The counter's lastPayment names the FIRST payment of the batch.
    function paymentBatch(fs, receipts, { counter = { next: 6 }, bid = BIZ.babli, lastPayment } = {}) {
      const batch = writeBatch(fs);
      const refs = receipts.map(() => doc(collection(fs, bp(bid, 'AmcPayments'))));
      batch.update(doc(fs, 'PlatformCounters/receipt_26-27'), { lastPayment: lastPayment ?? refs[0]?.path ?? '', ...counter });
      receipts.forEach((receiptNo, i) => {
        batch.set(refs[i], {
          periodId: 'p2026', amount: 5000, mode: 'upi', reference: 'UPI 42', receivedAt: Timestamp.now(),
          receiptNo, recordedBy: UID.sa, createdAt: serverTimestamp(),
        });
      });
      return batch.commit();
    }

    it('denies creating a new year\'s counter at any number but 2 (the 0001 transaction\'s value)', async function () {
      await denied(setDoc(doc(db.sa, 'PlatformCounters/receipt_28-29'), { next: 500 }));
      await denied(setDoc(doc(db.sa, 'PlatformCounters/receipt_28-29'), { next: 1 }));
      await denied(setDoc(doc(db.sa, 'PlatformCounters/receipt_28-29'), { next: 3 }));
    });

    it('still allows one payment with one bump', async function () {
      await allowed(paymentBatch(db.sa, ['AMC/26-27/0005']));
    });

    it('denies two payments sharing one counter bump (duplicate receipt)', async function () {
      await denied(paymentBatch(db.sa, ['AMC/26-27/0005', 'AMC/26-27/0005']));
    });

    it('denies bumping the counter without a payment (gap)', async function () {
      await denied(updateDoc(doc(db.sa, 'PlatformCounters/receipt_26-27'), { next: 6 }));
      await denied(setDoc(doc(db.sa, 'PlatformCounters/receipt_28-29'), { next: 2 }));
      await denied(paymentBatch(db.sa, [], { lastPayment: B('AmcPayments/pay1') }));                 // an old payment
      await denied(updateDoc(doc(db.sa, 'PlatformCounters/receipt_26-27'), { next: 6, lastPayment: B('AmcPayments/nothing') }));
    });

    it('denies a counter bump that names a payment of another financial year or number', async function () {
      await denied(paymentBatch(db.sa, ['AMC/27-28/0005']));
      await denied(paymentBatch(db.sa, ['AMC/26-27/0007']));
    });
  });

  describe('rules-sec-08: removing a migrated Babli admin also ends the legacy reads', function () {
    const legacyReads = (fs) => [
      getDocs(collection(fs, 'Users')),
      getDoc(doc(fs, `Users/${UID.alice}`)),
      getDocs(collection(fs, `Users/${UID.alice}/Orders`)),
      getDocs(collection(fs, `Users/${UID.alice}/Cart`)),
      getDocs(collection(fs, 'OrderAudits')),
      getDocs(collection(fs, 'AdminAuditLog')),
    ];
    const migratedAdmin = (status) => asRoot(async (root) => {
      await setDoc(doc(root, B(`Users/${UID.oldClaim}`)), { firstName: 'Old', lastName: 'Admin', email: `${UID.oldClaim}@example.com`, gender: 1, age: '', image: null, userId: UID.oldClaim, role: status === 'active' ? 'admin' : '' });
      await setDoc(doc(root, B(`Admins/${UID.oldClaim}`)), {
        uid: UID.oldClaim, email: `${UID.oldClaim}@example.com`, name: 'Old Admin', keyId: keyHash('OLD8-OLD8-OLD8-OLD8'),
        activatedAt: Timestamp.now(), status,
        ...(status === 'removed' ? { removedAt: Timestamp.now(), removedBy: UID.sa } : {}),
      });
    });

    it('keeps the legacy reads for a migrated admin who is still active', async function () {
      await migratedAdmin('active');
      for (const read of legacyReads(db.oldClaim)) await allowed(read);
    });

    it('denies the legacy reads once the Super Admin has removed the admin in Babli', async function () {
      await migratedAdmin('removed');
      for (const read of legacyReads(db.oldClaim)) await denied(read);
    });

    it('the Super Admin removal batch itself works for the migrated admin', async function () {
      await migratedAdmin('active');
      const batch = writeBatch(db.sa);
      batch.update(doc(db.sa, B(`Users/${UID.oldClaim}`)), { role: '' });
      batch.update(doc(db.sa, B(`Admins/${UID.oldClaim}`)), { status: 'removed', removedAt: serverTimestamp(), removedBy: UID.sa });
      await allowed(batch.commit());
      await denied(getDocs(collection(db.oldClaim, 'Users')));
    });
  });

  describe('rules-sec-09: admins write only small entries, each inside the change it records (activation here)', function () {
    const adminEntry = (fs, uid, details, overrides = {}) => addDoc(collection(fs, B('AuditLog')),
      auditEntry(uid, 'admin', { action: 'admin.activate', businessId: BIZ.babli, target: { type: 'admin', id: uid }, details, ...overrides }));
    const details = (uid) => ({ keyLast4: 'TPRA', email: `${uid}@example.com` });

    it('allows the activation batch with its entry {keyLast4, email}', async function () {
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));
    });

    it('denies an admin appending entries outside the activation batch, even the activation entry itself', async function () {
      await denied(adminEntry(db.admin, UID.admin, details(UID.admin)));
      await denied(adminEntry(db.admin, UID.admin, {}));
      await denied(adminEntry(db.admin, UID.admin, { note: 'x' }, { action: 'product.update' }));
      // A just-activated admin can not keep appending afterwards.
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid }));
      await denied(adminEntry(db.newbie, UID.newbie, details(UID.newbie)));
    });

    it('denies another action, other details keys, or oversized details in the activation batch', async function () {
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { action: 'product.update' } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { details: { keyLast4: 'TPRA', email: 'a@b.c', note: 'x' } } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { details: { keyLast4: 'TPRA', email: 'x'.repeat(2001) } } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { details: { keyLast4: { blob: 'x' }, email: 'a@b.c' } } }));
      await denied(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { details: { keyLast4: ['x'], email: 'a@b.c' } } }));
      await allowed(activate(db.newbie, { uid: UID.newbie, key: KEYS.valid, audit: { details: { email: 'a@b.c' } } }));
    });

    it('denies admin entries while the business is locked; Super Admin entries are allowed and not limited', async function () {
      await lockBusiness(BIZ.babli, 'admin');
      await denied(adminEntry(db.admin, UID.admin, details(UID.admin)));
      await allowed(addDoc(collection(db.sa, B('AuditLog')), auditEntry(UID.sa, 'superAdmin', {
        businessId: BIZ.babli, details: { amount: 5000, receiptNo: 'AMC/26-27/0005', note: 'n'.repeat(5000) },
      })));
    });
  });

  // The store app's audited admin saves, replayed exactly as
  // lib/data/business/repository/admin_settings_repository_impl.dart writes them.
  describe('Store app: Settings/store and integration saves carry their admin audit entry', function () {
    const auditDoc = (uid, action, target, details, bid = BIZ.babli) => ({
      action, actorUid: uid, actorRole: 'admin', businessId: bid, target, details, createdAt: serverTimestamp(),
    });
    function saveStoreSettings(fs, { uid = UID.admin, bid = BIZ.babli, settings = {}, details, withSettings = true, entry = {} } = {}) {
      const s = { shippingFee: 49, freeShippingAbove: null, contactEmail: 'shop@babli.example', contactPhone: '', ...settings };
      const batch = writeBatch(fs);
      if (withSettings) batch.set(doc(fs, bp(bid, 'Settings/store')), { ...s, updatedAt: serverTimestamp(), updatedBy: uid });
      batch.set(doc(collection(fs, bp(bid, 'AuditLog'))), {
        ...auditDoc(uid, 'settings.store.update', { type: 'settings', id: 'store' },
          details ?? { shippingFee: String(s.shippingFee), freeShippingAbove: s.freeShippingAbove == null ? '' : String(s.freeShippingAbove) }, bid),
        ...entry,
      });
      return batch.commit();
    }
    function saveIntegration(fs, { uid = UID.admin, bid = BIZ.babli, providerId = 'cod', enabled = true, settings = { extraCharge: 40, maxOrderValue: null }, details, auditProvider, withUpdate = true, entry = {} } = {}) {
      const batch = writeBatch(fs);
      if (withUpdate) {
        batch.update(doc(fs, bp(bid, `Integrations/${providerId}`)), {
          enabled, settings, status: enabled ? 'on' : 'off', updatedAt: serverTimestamp(), updatedBy: uid,
        });
      }
      batch.set(doc(collection(fs, bp(bid, 'AuditLog'))), {
        ...auditDoc(uid, 'integration.update', { type: 'integration', id: auditProvider ?? providerId },
          details ?? { enabled: enabled ? 'true' : 'false', extraCharge: '40', maxOrderValue: '' }, bid),
        ...entry,
      });
      return batch.commit();
    }

    it('allows the exact store-settings batch and the exact COD batch', async function () {
      await allowed(saveStoreSettings(db.admin));
      await allowed(saveStoreSettings(db.admin, { settings: { shippingFee: 0, freeShippingAbove: 999.5 } }));
      await allowed(saveIntegration(db.admin));
      await allowed(saveIntegration(db.admin, { enabled: false, details: { enabled: 'false', extraCharge: '0', maxOrderValue: '5000' }, settings: { extraCharge: 0, maxOrderValue: 5000 } }));
      await allowed(saveIntegration(db.adminB, { uid: UID.acmeAdmin, bid: BIZ.acme }));
    });

    it('denies the entry without the write it records, or naming another document', async function () {
      await denied(saveStoreSettings(db.admin, { withSettings: false }));
      await denied(saveIntegration(db.admin, { withUpdate: false }));
      await denied(saveIntegration(db.admin, { auditProvider: 'razorpay' }));
      await denied(saveStoreSettings(db.admin, { entry: { target: { type: 'settings', id: 'other' } } }));
      await denied(saveIntegration(db.admin, { entry: { target: { type: 'settings', id: 'cod' } } }));
      await denied(saveStoreSettings(db.admin, { entry: { action: 'integration.update' } }));
    });

    it('denies non-text, long or extra details', async function () {
      await denied(saveStoreSettings(db.admin, { details: { shippingFee: 49, freeShippingAbove: '' } }));
      await denied(saveStoreSettings(db.admin, { details: { shippingFee: '49', freeShippingAbove: '', note: 'x' } }));
      await denied(saveStoreSettings(db.admin, { details: { shippingFee: 'x'.repeat(65) } }));
      await denied(saveIntegration(db.admin, { details: { enabled: 'yes', extraCharge: '40', maxOrderValue: '' } }));
      await denied(saveIntegration(db.admin, { details: { enabled: 'true', extraCharge: { v: 40 }, maxOrderValue: '' } }));
      await denied(saveIntegration(db.admin, { details: { enabled: 'true', apiKey: 'secret' } }));
    });

    it('denies these entries from a shopper, another business admin, or while the business is locked', async function () {
      await denied(saveStoreSettings(db.alice, { uid: UID.alice }));
      await denied(saveStoreSettings(db.adminB, { uid: UID.acmeAdmin }));
      await lockBusiness(BIZ.babli, 'admin');
      await denied(saveStoreSettings(db.admin));
      await denied(saveIntegration(db.admin));
    });
  });

  // ---------------------------------------------------------------------------
  describe('Legacy top-level paths (read-only for the old admin check)', function () {
    const LEGACY_READS = [
      ['Products', (fs) => getDocs(collection(fs, 'Products'))],
      ['Categories', (fs) => getDocs(collection(fs, 'Categories'))],
      ['Banners', (fs) => getDocs(collection(fs, 'Banners'))],
      ['Users', (fs) => getDocs(collection(fs, 'Users'))],
      ['a profile', (fs) => getDoc(doc(fs, `Users/${UID.alice}`))],
      ['a cart', (fs) => getDocs(collection(fs, `Users/${UID.alice}/Cart`))],
      ['favorites', (fs) => getDocs(collection(fs, `Users/${UID.alice}/Favorites`))],
      ['orders', (fs) => getDocs(collection(fs, `Users/${UID.alice}/Orders`))],
      ['OrderAudits', (fs) => getDocs(collection(fs, 'OrderAudits'))],
      ['AdminAuditLog', (fs) => getDocs(collection(fs, 'AdminAuditLog'))],
    ];

    for (const [name, read] of LEGACY_READS) {
      it(`allows the old admin (claim + root role) to read legacy ${name}; denies everyone else`, async function () {
        await allowed(read(db.oldClaim));
        for (const actor of ['anon', 'shopperA', 'adminA', 'sa', 'oldClaimTenant', 'adminB']) {
          await denied(read(db[actor]));
        }
      });
    }

    it('denies every client write to legacy paths, even for the old admin', async function () {
      await denied(setDoc(doc(db.oldClaim, 'Products/p9'), { ...productMap('p9'), ...stamp(UID.oldClaim) }));
      await denied(updateDoc(doc(db.oldClaim, 'Categories/men'), { title: 'X' }));
      await denied(deleteDoc(doc(db.oldClaim, 'Banners/b1')));
      await denied(updateDoc(doc(db.oldClaim, `Users/${UID.alice}`), { accountStatus: 'disabled' }));
      await denied(addDoc(collection(db.alice, `Users/${UID.alice}/Cart`), cartItem()));
      await denied(addDoc(collection(db.alice, `Users/${UID.alice}/Orders`), { products: [] }));
      await denied(setDoc(doc(db.alice, `Users/${UID.alice}`), { firstName: 'A' }));
      await denied(setDoc(doc(db.oldClaim, 'AdminAuditLog/x'), { action: 'fake' }));
    });

    it("denies the old admin's collectionGroup('Orders') query (no {path=**} rule)", async function () {
      await denied(getDocs(collectionGroup(db.oldClaim, 'Orders')));
    });
  });
});
