import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';

import { Timestamp } from 'firebase-admin/firestore';

import {
  admin,
  BABLI,
  callError,
  callFunction,
  callOk,
  closeAdmin,
  createAccount,
  createAdmin,
  createBusiness,
  createTenant,
  resetEmulators,
  signIn,
  sleep,
  userPath,
  type TestAccount,
} from './emulator';

const CALLABLES = ['setUserAccountStatus', 'deleteUserAccount'] as const;
const ONLY_ADMINS = 'Only admins can do this.';
const PLATFORM_ACCOUNT = "This account belongs to the platform administrator and can't be changed by a store admin.";

async function profileOf(uid: string, businessId = BABLI): Promise<Record<string, unknown> | undefined> {
  return (await admin().db.doc(userPath(uid, businessId)).get()).data();
}

/** Entries of Businesses/{bid}/AuditLog for [targetUid] and [action]. */
async function auditEntries(targetUid: string, action: string, businessId = BABLI) {
  const snapshot = await admin().db.collection(`Businesses/${businessId}/AuditLog`).where('target.id', '==', targetUid).get();
  return snapshot.docs.map((doc) => doc.data()).filter((entry) => entry.action === action);
}

describe('admin callables on the emulators (business-scoped)', () => {
  let alice: TestAccount; // admin of babli making the calls
  let bob: TestAccount; // second admin of babli
  let aliceToken: string;

  before(async () => {
    await resetEmulators();
    await createBusiness(BABLI, '');
    alice = await createAdmin('Alice');
    bob = await createAdmin('Bob');
    aliceToken = await signIn(alice);
  });

  after(closeAdmin);

  describe('assertBusinessAdmin', () => {
    it('rejects calls without a signed-in user', async () => {
      for (const name of CALLABLES) {
        await callError(name, { uid: bob.uid, status: 'active' }, undefined, 'unauthenticated',
          'Sign in with an admin account to do this.');
      }
    });

    it('rejects shoppers, before looking at the request data', async () => {
      const carl = await createAccount({ name: 'Carl' });
      const token = await signIn(carl);
      for (const name of CALLABLES) {
        await callError(name, { uid: bob.uid, status: 'active' }, token, 'permission-denied', ONLY_ADMINS);
        await callError(name, 'not even an object', token, 'permission-denied', ONLY_ADMINS);
      }
    });

    it("decides by the business profile's role only; an old admin claim is ignored", async () => {
      const claimOnly = await createAccount({ name: 'ClaimOnly', claims: { admin: true, bid: BABLI } });
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, await signIn(claimOnly), 'permission-denied', ONLY_ADMINS);
      // A role on a legacy top-level profile counts for nothing either.
      const legacy = await createAccount({ name: 'Legacy', profile: null });
      await admin().db.doc(`Users/${legacy.uid}`).set({ userId: legacy.uid, role: 'admin' });
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, await signIn(legacy), 'permission-denied', ONLY_ADMINS);
    });

    it('re-reads the role, so a removed admin is refused at once (role cleared by the Super Admin)', async () => {
      const ivy = await createAdmin('Ivy');
      const token = await signIn(ivy);
      const carol = await createAccount({ name: 'CarolIvy' });
      await callOk('setUserAccountStatus', { uid: carol.uid, status: 'restricted' }, token);
      await admin().db.doc(userPath(ivy.uid)).update({ role: '' });
      await callError('setUserAccountStatus', { uid: carol.uid, status: 'active' }, token, 'permission-denied', ONLY_ADMINS);
    });

    it('rejects a disabled admin whose ID token is still valid', async () => {
      const gina = await createAdmin('Gina');
      const token = await signIn(gina);
      await admin().auth.updateUser(gina.uid, { disabled: true });
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, token, 'permission-denied', 'Your account is disabled.');
    });

    it('rejects an ID token issued before the sessions were revoked, and accepts a new sign-in', async () => {
      const hank = await createAdmin('Hank');
      const oldToken = await signIn(hank);
      await sleep(1100); // tokensValidAfterTime has second precision
      await admin().auth.revokeRefreshTokens(hank.uid);
      await callError('setUserAccountStatus', { uid: bob.uid }, oldToken, 'unauthenticated', 'Your session has expired. Sign in again.');
      const newToken = await signIn(hank);
      // Past the guard: now the (invalid) request data is what fails.
      await callError('setUserAccountStatus', { uid: bob.uid }, newToken, 'invalid-argument',
        "status must be 'active', 'restricted' or 'disabled'.");
    });

    it('refuses every change while the business is locked', async () => {
      const { db } = admin();
      const carol = await createAccount({ name: 'CarolLocked' });
      await db.doc(`Businesses/${BABLI}`).update({ status: 'locked', lockMode: 'admin' });
      try {
        for (const name of CALLABLES) {
          await callError(name, { uid: carol.uid, status: 'restricted' }, aliceToken, 'permission-denied',
            'This store is locked, so admin changes are paused. Contact the platform administrator.');
        }
        assert.equal((await profileOf(carol.uid))?.accountStatus, undefined);
      } finally {
        await db.doc(`Businesses/${BABLI}`).update({ status: 'active', lockMode: '' });
      }
    });

    it('takes the business from the token tenant (Tenants mapping), never from the request', async () => {
      const { db } = admin();
      // Without a Tenants/_default mapping the project pool belongs to no business.
      await db.doc('Tenants/_default').delete();
      try {
        await callError('setUserAccountStatus', { uid: bob.uid, status: 'active', businessId: BABLI }, aliceToken, 'permission-denied', ONLY_ADMINS);
      } finally {
        await db.doc('Tenants/_default').set({ businessId: BABLI });
      }
      // A mapping to a business whose tenantId is a different tenant is refused too.
      await db.doc(`Businesses/${BABLI}`).update({ tenantId: 'some-other-tenant' });
      try {
        await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, aliceToken, 'permission-denied', ONLY_ADMINS);
      } finally {
        await db.doc(`Businesses/${BABLI}`).update({ tenantId: '' });
      }
    });

    it('validates the request data of admins', async () => {
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'deleted' }, aliceToken, 'invalid-argument');
      await callError('setUserAccountStatus', { uid: 'has/slash', status: 'active' }, aliceToken, 'invalid-argument');
      await callError('setUserAccountStatus', { uid: bob.uid }, aliceToken, 'invalid-argument');
      await callError('deleteUserAccount', null, aliceToken, 'invalid-argument');
      await callError('deleteUserAccount', { uid: '' }, aliceToken, 'invalid-argument');
    });

    it('setAdminRole no longer exists (admins come only from licence keys)', async () => {
      const outcome = await callFunction('setAdminRole', { uid: bob.uid, admin: true }, aliceToken);
      assert.equal(outcome.ok, false);
      assert.equal(outcome.ok === false && outcome.httpStatus, 404, JSON.stringify(outcome));
    });
  });

  describe('setUserAccountStatus', () => {
    it('restricts, disables (sign-in blocked, sessions revoked) and re-activates a shopper', async () => {
      const carol = await createAccount({ name: 'Carol' });

      assert.deepEqual(await callOk('setUserAccountStatus', { uid: carol.uid, status: 'restricted' }, aliceToken),
        { uid: carol.uid, status: 'restricted', authDisabled: false });
      let profile = await profileOf(carol.uid);
      assert.equal(profile?.accountStatus, 'restricted');
      assert.equal(profile?.updatedBy, alice.uid);
      assert.ok(profile?.updatedAt instanceof Timestamp);
      assert.equal((await admin().auth.getUser(carol.uid)).disabled, false);

      const carolToken = await signIn(carol);
      await sleep(1100);
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: carol.uid, status: 'disabled' }, aliceToken),
        { uid: carol.uid, status: 'disabled', authDisabled: true });
      const disabled = await admin().auth.getUser(carol.uid);
      assert.equal(disabled.disabled, true);
      assert.ok(disabled.tokensValidAfterTime);
      assert.ok(Date.parse(disabled.tokensValidAfterTime) > JSON.parse(Buffer.from(carolToken.split('.')[1], 'base64url').toString()).auth_time * 1000);
      assert.equal((await profileOf(carol.uid))?.accountStatus, 'disabled');

      assert.deepEqual(await callOk('setUserAccountStatus', { uid: carol.uid, status: 'active' }, aliceToken),
        { uid: carol.uid, status: 'active', authDisabled: false });
      assert.equal((await admin().auth.getUser(carol.uid)).disabled, false);
      profile = await profileOf(carol.uid);
      assert.equal(profile?.accountStatus, 'active');
      assert.equal(profile?.firstName, 'Carol');

      const entries = await auditEntries(carol.uid, 'setUserAccountStatus');
      assert.deepEqual(entries.map((entry) => entry.details.status).sort(), ['active', 'disabled', 'restricted']);
      for (const entry of entries) {
        assert.equal(entry.actorUid, alice.uid);
        assert.equal(entry.actorRole, 'admin');
        assert.equal(entry.businessId, BABLI);
        assert.deepEqual(entry.target, { type: 'user', id: carol.uid });
        assert.ok(entry.createdAt instanceof Timestamp);
      }
      assert.equal((await admin().db.collection('AdminAuditLog').get()).size, 0, 'nothing is written to the legacy log');
    });

    it('refuses the caller and admins; an account with only an old admin claim is a shopper', async () => {
      await callError('setUserAccountStatus', { uid: alice.uid, status: 'disabled' }, aliceToken, 'failed-precondition',
        "You can't change the status of your own account.");
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'disabled' }, aliceToken, 'failed-precondition',
        "An admin's account status can't be changed. Remove their admin role first.");
      assert.equal((await admin().auth.getUser(bob.uid)).disabled, false);
      const claimOnly = await createAccount({ name: 'HalfAdmin', claims: { admin: true } });
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: claimOnly.uid, status: 'restricted' }, aliceToken),
        { uid: claimOnly.uid, status: 'restricted', authDisabled: false });
    });

    it("never touches a Super Admin's account (shared project pool)", async () => {
      const boss = await createAccount({ name: 'Boss', profile: null });
      await admin().db.doc(`PlatformAdmins/${boss.uid}`).set({ active: true, email: boss.email });
      for (const name of CALLABLES) {
        await callError(name, { uid: boss.uid, status: 'disabled' }, aliceToken, 'failed-precondition', PLATFORM_ACCOUNT);
      }
      assert.equal((await admin().auth.getUser(boss.uid)).disabled, false);
      assert.equal(await profileOf(boss.uid), undefined);
    });

    it('answers not-found for an unknown uid and failed-precondition for a deleted account', async () => {
      const failure = await callError('setUserAccountStatus', { uid: 'nobodyHere1', status: 'active' }, aliceToken, 'not-found');
      assert.deepEqual(failure.details, { reason: 'user-not-found', uid: 'nobodyHere1' });
      await admin().db.doc(userPath('goneUser1')).set({ userId: 'goneUser1', accountStatus: 'deleted', deletedBy: alice.uid });
      await callError('setUserAccountStatus', { uid: 'goneUser1', status: 'active' }, aliceToken, 'failed-precondition',
        'This account was deleted and can no longer be changed.');
    });

    it('creates a complete profile for a sign-in account without one, and updates a profile without a sign-in account', async () => {
      const quinn = await createAccount({ name: 'Quinn', displayName: 'Quinn', profile: null });
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: quinn.uid, status: 'restricted' }, aliceToken),
        { uid: quinn.uid, status: 'restricted', authDisabled: false });
      const created = await profileOf(quinn.uid);
      assert.equal(created?.firstName, 'Quinn');
      assert.equal(created?.lastName, '');
      assert.equal(created?.email, quinn.email);
      assert.equal(created?.gender, 1);
      assert.equal(created?.userId, quinn.uid);
      assert.equal(created?.accountStatus, 'restricted');
      assert.equal((await admin().db.doc(`Users/${quinn.uid}`).get()).exists, false, 'no legacy profile is written');

      await admin().db.doc(userPath('orphanProfile1')).set({
        firstName: 'Old', lastName: 'Profile', email: 'old@example.test', gender: 1, age: '', image: null, userId: 'orphanProfile1',
      });
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: 'orphanProfile1', status: 'disabled' }, aliceToken),
        { uid: 'orphanProfile1', status: 'disabled', authDisabled: false });
      assert.equal((await profileOf('orphanProfile1'))?.accountStatus, 'disabled');
    });
  });

  describe('deleteUserAccount', () => {
    it('deletes the sign-in account, cart and favorites, keeps the orders, leaves a tombstone, and is idempotent', async () => {
      const erin = await createAccount({ name: 'Erin' });
      const { db, auth } = admin();
      const userRef = db.doc(userPath(erin.uid));
      const orders = db.collection(`Businesses/${BABLI}/Orders`);
      await userRef.collection('Cart').doc('c1').set({ productId: 'p1', productQuantity: 1 });
      await userRef.collection('Cart').doc('c2').set({ productId: 'p2', productQuantity: 2 });
      await userRef.collection('Cart').doc('c2').collection('Notes').doc('n1').set({ text: 'nested' });
      await userRef.collection('Favorites').doc('p1').set({ productId: 'p1', title: 'Dress' });
      // Orders of the business, written as checkout does (onOrderCreated has nothing to stamp).
      const order = (address: string) => ({
        products: [], createdDate: '2026-01-01', itemCount: 0, totalPrice: 0, shippingAddress: address,
        userId: erin.uid, businessId: BABLI, code: 'X', status: 'placed', orderStatus: [], createdAt: Timestamp.now(),
      });
      await orders.doc('erinOrder1').set(order('A'));
      await orders.doc('erinOrder2').set(order('B'));
      await orders.doc('otherOrder1').set({ ...order('C'), userId: 'someoneElse' });

      assert.deepEqual(await callOk('deleteUserAccount', { uid: erin.uid }, aliceToken),
        { uid: erin.uid, authDeleted: true, profileDeleted: true, ordersRetained: 2 });

      await assert.rejects(auth.getUser(erin.uid), (error: { code?: string }) => error.code === 'auth/user-not-found');
      const tombstone = (await userRef.get()).data();
      assert.deepEqual(Object.keys(tombstone ?? {}).sort(), ['accountStatus', 'deletedAt', 'deletedBy', 'userId']);
      assert.equal(tombstone?.userId, erin.uid);
      assert.equal(tombstone?.accountStatus, 'deleted');
      assert.equal(tombstone?.deletedBy, alice.uid);
      assert.ok(tombstone?.deletedAt instanceof Timestamp);
      assert.equal((await userRef.collection('Cart').get()).size, 0);
      assert.equal((await userRef.collection('Cart').doc('c2').collection('Notes').get()).size, 0);
      assert.equal((await userRef.collection('Favorites').get()).size, 0);
      assert.equal((await orders.doc('erinOrder1').get()).get('shippingAddress'), 'A');
      assert.equal((await orders.where('userId', '==', erin.uid).get()).size, 2);

      // Again: nothing left to delete, the original tombstone is kept.
      assert.deepEqual(await callOk('deleteUserAccount', { uid: erin.uid }, aliceToken),
        { uid: erin.uid, authDeleted: false, profileDeleted: false, ordersRetained: 2 });
      const again = (await userRef.get()).data();
      assert.ok(again?.deletedAt instanceof Timestamp && tombstone?.deletedAt instanceof Timestamp);
      assert.equal(again.deletedAt.isEqual(tombstone.deletedAt), true);

      const entries = await auditEntries(erin.uid, 'deleteUserAccount');
      assert.equal(entries.length, 2);
      assert.equal(entries.every((entry) => entry.actorUid === alice.uid && entry.businessId === BABLI), true);
      // The log holds no personal data of the deleted shopper.
      assert.equal(JSON.stringify(entries).includes(erin.email), false);
    });

    it('refuses the caller and admins; unknown uids are not-found', async () => {
      await callError('deleteUserAccount', { uid: alice.uid }, aliceToken, 'failed-precondition', "You can't delete your own account.");
      await callError('deleteUserAccount', { uid: bob.uid }, aliceToken, 'failed-precondition',
        "Admins can't be deleted. Remove their admin role first.");
      const failure = await callError('deleteUserAccount', { uid: 'missingUser9' }, aliceToken, 'not-found', 'No user with that id.');
      assert.deepEqual(failure.details, { reason: 'user-not-found', uid: 'missingUser9' });
      assert.equal((await admin().auth.getUser(bob.uid)).disabled, false);
      assert.equal((await profileOf(bob.uid))?.role, 'admin');
    });

    it('deletes a sign-in account that never had a profile', async () => {
      const ghost = await createAccount({ name: 'NoProfile', profile: null });
      assert.deepEqual(await callOk('deleteUserAccount', { uid: ghost.uid }, aliceToken),
        { uid: ghost.uid, authDeleted: true, profileDeleted: true, ordersRetained: 0 });
      assert.equal((await profileOf(ghost.uid))?.accountStatus, 'deleted');
    });
  });

  describe('a business with its own tenant', () => {
    let tenantId: string;
    let zoe: TestAccount; // admin of acme, in acme's tenant
    let zoeToken: string;

    before(async () => {
      tenantId = await createTenant('acme');
      await createBusiness('acme', tenantId);
      zoe = await createAdmin('Zoe', { businessId: 'acme', tenantId });
      zoeToken = await signIn(zoe);
    });

    it("acts on the business's tenant accounts and profiles only", async () => {
      const tenantAuth = admin().auth.tenantManager().authForTenant(tenantId);
      const shopper = await createAccount({ name: 'AcmeShopper', businessId: 'acme', tenantId });
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: shopper.uid, status: 'disabled' }, zoeToken),
        { uid: shopper.uid, status: 'disabled', authDisabled: true });
      assert.equal((await tenantAuth.getUser(shopper.uid)).disabled, true);
      assert.equal((await profileOf(shopper.uid, 'acme'))?.accountStatus, 'disabled');
      assert.equal((await auditEntries(shopper.uid, 'setUserAccountStatus', 'acme')).length, 1);

      assert.deepEqual(await callOk('deleteUserAccount', { uid: shopper.uid }, zoeToken),
        { uid: shopper.uid, authDeleted: true, profileDeleted: true, ordersRetained: 0 });
      await assert.rejects(tenantAuth.getUser(shopper.uid), (error: { code?: string }) => error.code === 'auth/user-not-found');
    });

    it("cannot reach another business's shoppers, and babli's admin cannot reach acme's", async () => {
      const babliShopper = await createAccount({ name: 'BabliShopper' });
      await callError('setUserAccountStatus', { uid: babliShopper.uid, status: 'disabled' }, zoeToken, 'not-found');
      await callError('deleteUserAccount', { uid: babliShopper.uid }, zoeToken, 'not-found');
      assert.equal((await admin().auth.getUser(babliShopper.uid)).disabled, false);
      assert.equal((await profileOf(babliShopper.uid))?.accountStatus, undefined);

      const acmeShopper = await createAccount({ name: 'AcmeOnly', businessId: 'acme', tenantId });
      await callError('setUserAccountStatus', { uid: acmeShopper.uid, status: 'disabled' }, aliceToken, 'not-found');
      assert.equal((await admin().auth.tenantManager().authForTenant(tenantId).getUser(acmeShopper.uid)).disabled, false);
    });

    it('works without a Tenants mapping (tenant created in the console and pasted into the Super Admin app)', async () => {
      const { db } = admin();
      const consoleTenant = await createTenant('console');
      await createBusiness('console-shop', consoleTenant);
      await db.doc(`Tenants/${consoleTenant}`).delete(); // the Super Admin app never writes Tenants
      const kim = await createAdmin('Kim', { businessId: 'console-shop', tenantId: consoleTenant });
      const kimToken = await signIn(kim);
      const shopper = await createAccount({ name: 'ConsoleShopper', businessId: 'console-shop', tenantId: consoleTenant });
      assert.deepEqual(await callOk('setUserAccountStatus', { uid: shopper.uid, status: 'disabled' }, kimToken),
        { uid: shopper.uid, status: 'disabled', authDisabled: true });
      assert.equal((await profileOf(shopper.uid, 'console-shop'))?.accountStatus, 'disabled');

      // A second business claiming the same tenant makes the lookup ambiguous: refused.
      await db.doc('Businesses/console-twin').set({ businessId: 'console-twin', name: 'twin', tenantId: consoleTenant, status: 'active', lockMode: '' });
      try {
        await callError('setUserAccountStatus', { uid: shopper.uid, status: 'active' }, kimToken, 'permission-denied', ONLY_ADMINS);
      } finally {
        await db.doc('Businesses/console-twin').delete();
      }
    });

    it('an admin of babli signed in to the tenant is no admin of acme', async () => {
      // Same person, separate account in acme's tenant without an acme admin role.
      const twin = await createAccount({ name: 'AliceTwin', businessId: 'acme', tenantId });
      await callError('setUserAccountStatus', { uid: zoe.uid, status: 'active' }, await signIn(twin), 'permission-denied', ONLY_ADMINS);
    });
  });
});
