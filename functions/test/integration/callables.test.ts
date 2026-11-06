import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';

import { Timestamp } from 'firebase-admin/firestore';

import {
  admin,
  callError,
  callOk,
  closeAdmin,
  createAccount,
  createAdmin,
  resetEmulators,
  signIn,
  sleep,
  type TestAccount,
} from './emulator';

const CALLABLES = ['setAdminRole', 'setUserAccountStatus', 'deleteUserAccount'] as const;
const ONLY_ADMINS = 'Only admins can do this.';

async function profileOf(uid: string): Promise<Record<string, unknown> | undefined> {
  return (await admin().db.collection('Users').doc(uid).get()).data();
}

async function auditEntries(targetUid: string, action: string) {
  const snapshot = await admin().db.collection('AdminAuditLog').where('targetUid', '==', targetUid).get();
  return snapshot.docs.map((doc) => doc.data()).filter((entry) => entry.action === action);
}

describe('admin callables on the emulators', () => {
  let alice: TestAccount; // admin making the calls
  let bob: TestAccount; // second admin
  let aliceToken: string;

  before(async () => {
    await resetEmulators();
    alice = await createAdmin('Alice');
    bob = await createAdmin('Bob');
    aliceToken = await signIn(alice);
  });

  after(closeAdmin);

  describe('assertAdmin', () => {
    it('rejects calls without a signed-in user', async () => {
      for (const name of CALLABLES) {
        await callError(name, { uid: bob.uid, admin: false, status: 'active' }, undefined, 'unauthenticated',
          'Sign in with an admin account to do this.');
      }
    });

    it('rejects customers, before looking at the request data', async () => {
      const carl = await createAccount({ name: 'Carl' });
      const token = await signIn(carl);
      for (const name of CALLABLES) {
        await callError(name, { uid: bob.uid, admin: false, status: 'active' }, token, 'permission-denied', ONLY_ADMINS);
        await callError(name, 'not even an object', token, 'permission-denied', ONLY_ADMINS);
      }
    });

    it('requires both the admin claim and the role mirror', async () => {
      const claimOnly = await createAccount({ name: 'ClaimOnly', claims: { admin: true } });
      const roleOnly = await createAccount({ name: 'RoleOnly', profile: { role: 'admin' } });
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, await signIn(claimOnly), 'permission-denied', ONLY_ADMINS);
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'active' }, await signIn(roleOnly), 'permission-denied', ONLY_ADMINS);
    });

    it('re-reads the claim, so removing it works before the ID token expires', async () => {
      const ivy = await createAdmin('Ivy');
      const token = await signIn(ivy); // this token still carries admin: true
      await admin().auth.setCustomUserClaims(ivy.uid, null);
      await callError('setAdminRole', { uid: bob.uid, admin: true }, token, 'permission-denied', ONLY_ADMINS);
    });

    it('rejects a disabled admin whose ID token is still valid', async () => {
      const gina = await createAdmin('Gina');
      const token = await signIn(gina);
      await admin().auth.updateUser(gina.uid, { disabled: true });
      await callError('setAdminRole', { uid: bob.uid, admin: true }, token, 'permission-denied', 'Your account is disabled.');
    });

    it('rejects an ID token issued before the sessions were revoked, and accepts a new sign-in', async () => {
      const hank = await createAdmin('Hank');
      const oldToken = await signIn(hank);
      await sleep(1100); // tokensValidAfterTime has second precision
      await admin().auth.revokeRefreshTokens(hank.uid);
      await callError('setAdminRole', { uid: bob.uid, admin: true }, oldToken, 'unauthenticated', 'Your session has expired. Sign in again.');
      const newToken = await signIn(hank);
      // Past the guard: now the (invalid) request data is what fails.
      await callError('setAdminRole', { uid: bob.uid }, newToken, 'invalid-argument', 'admin must be true or false.');
    });

    it('validates the request data of admins', async () => {
      await callError('setAdminRole', { uid: 'has/slash', admin: true }, aliceToken, 'invalid-argument');
      await callError('setAdminRole', { uid: bob.uid, admin: 'yes' }, aliceToken, 'invalid-argument');
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'deleted' }, aliceToken, 'invalid-argument');
      await callError('setUserAccountStatus', { uid: bob.uid }, aliceToken, 'invalid-argument');
      await callError('deleteUserAccount', null, aliceToken, 'invalid-argument');
      await callError('deleteUserAccount', { uid: '' }, aliceToken, 'invalid-argument');
    });
  });

  describe('setAdminRole', () => {
    it("refuses to change the caller's own role", async () => {
      await callError('setAdminRole', { uid: alice.uid, admin: false }, aliceToken, 'failed-precondition', "You can't change your own admin role.");
      await callError('setAdminRole', { uid: alice.uid, admin: true }, aliceToken, 'failed-precondition');
    });

    it('answers not-found WITH a message and reason for an unknown uid', async () => {
      const failure = await callError('setAdminRole', { uid: 'noSuchUser123', admin: true }, aliceToken, 'not-found', 'No user with that id.');
      assert.deepEqual(failure.details, { reason: 'user-not-found', uid: 'noSuchUser123' });
    });

    it('grants admin (claim merged with existing claims + role mirror), revokes it again, and the change applies at once', async () => {
      const dave = await createAccount({ name: 'Dave', claims: { tier: 'gold' } });
      const daveToken = await signIn(dave); // signed in before the grant: no admin claim in this token
      const carol = await createAccount({ name: 'Carol' });

      assert.deepEqual(await callOk('setAdminRole', { uid: dave.uid, admin: true }, aliceToken), { uid: dave.uid, admin: true });
      assert.deepEqual((await admin().auth.getUser(dave.uid)).customClaims, { tier: 'gold', admin: true });
      const granted = await profileOf(dave.uid);
      assert.equal(granted?.role, 'admin');
      assert.equal(granted?.updatedBy, alice.uid);
      assert.ok(granted?.updatedAt instanceof Timestamp);
      assert.equal(granted?.firstName, 'Dave'); // the rest of the profile is untouched

      // The callables read the claim fresh, so Dave can act before refreshing his token.
      await callOk('setUserAccountStatus', { uid: carol.uid, status: 'restricted' }, daveToken);

      // Granting again is a no-op success.
      assert.deepEqual(await callOk('setAdminRole', { uid: dave.uid, admin: true }, aliceToken), { uid: dave.uid, admin: true });

      await sleep(1100);
      assert.deepEqual(await callOk('setAdminRole', { uid: dave.uid, admin: false }, aliceToken), { uid: dave.uid, admin: false });
      const record = await admin().auth.getUser(dave.uid);
      assert.deepEqual(record.customClaims, { tier: 'gold' });
      const revoked = await profileOf(dave.uid);
      assert.equal('role' in (revoked ?? {}), false);
      assert.equal(revoked?.updatedBy, alice.uid);
      // Sessions were revoked: Dave's old token no longer works anywhere.
      assert.ok(record.tokensValidAfterTime);
      await callError('setUserAccountStatus', { uid: carol.uid, status: 'active' }, daveToken, 'unauthenticated');

      const entries = await auditEntries(dave.uid, 'setAdminRole');
      assert.equal(entries.length, 3);
      for (const entry of entries) {
        assert.equal(entry.actorUid, alice.uid);
        assert.ok(entry.createdAt instanceof Timestamp);
      }
      assert.deepEqual(entries.map((entry) => entry.details.admin).sort(), [false, true, true]);
    });

    it('revoking a user who is not an admin succeeds without revoking their sessions', async () => {
      const paul = await createAccount({ name: 'Paul', claims: { tier: 'silver' } });
      const before = (await admin().auth.getUser(paul.uid)).tokensValidAfterTime;
      await sleep(1100);
      assert.deepEqual(await callOk('setAdminRole', { uid: paul.uid, admin: false }, aliceToken), { uid: paul.uid, admin: false });
      const record = await admin().auth.getUser(paul.uid);
      assert.equal(record.tokensValidAfterTime, before);
      assert.deepEqual(record.customClaims, { tier: 'silver' });
    });

    it('creates a complete profile for an account that has none', async () => {
      const nora = await createAccount({ name: 'Nora', displayName: 'Nora Lee', profile: null });
      await callOk('setAdminRole', { uid: nora.uid, admin: true }, aliceToken);
      const profile = await profileOf(nora.uid);
      assert.ok(profile?.updatedAt instanceof Timestamp);
      assert.deepEqual({ ...profile, updatedAt: 'ts' }, {
        firstName: 'Nora',
        lastName: 'Lee',
        email: nora.email,
        gender: 1,
        age: '',
        image: null,
        userId: nora.uid,
        role: 'admin',
        updatedAt: 'ts',
        updatedBy: alice.uid,
      });
      const noName = await createAccount({ name: 'NoName', profile: null });
      await callOk('setAdminRole', { uid: noName.uid, admin: true }, aliceToken);
      const fallback = await profileOf(noName.uid);
      assert.equal(fallback?.firstName, 'Store');
      assert.equal(fallback?.lastName, 'Admin');
    });

    it('refuses to make a deactivated, restricted or deleted account an admin', async () => {
      const off = await createAccount({ name: 'Off' });
      await admin().auth.updateUser(off.uid, { disabled: true });
      await callError('setAdminRole', { uid: off.uid, admin: true }, aliceToken, 'failed-precondition');
      const limited = await createAccount({ name: 'Limited', profile: { accountStatus: 'restricted' } });
      await callError('setAdminRole', { uid: limited.uid, admin: true }, aliceToken, 'failed-precondition',
        'Set this account to Active before making it an admin.');
      assert.equal((await admin().auth.getUser(limited.uid)).customClaims?.admin, undefined);
      assert.equal((await profileOf(limited.uid))?.role, undefined);
    });

    it('clears a leftover role on a profile whose sign-in account is gone, but cannot grant to it', async () => {
      await admin().db.collection('Users').doc('formerAdmin1').set({
        firstName: 'Former', lastName: 'Admin', email: 'former@example.test', gender: 1, age: '', image: null,
        userId: 'formerAdmin1', role: 'admin',
      });
      await callError('setAdminRole', { uid: 'formerAdmin1', admin: true }, aliceToken, 'not-found', 'No user with that id.');
      assert.deepEqual(await callOk('setAdminRole', { uid: 'formerAdmin1', admin: false }, aliceToken), { uid: 'formerAdmin1', admin: false });
      const profile = await profileOf('formerAdmin1');
      assert.equal(profile?.role, undefined);
      assert.equal(profile?.updatedBy, alice.uid);
    });

    it('lets one admin remove another while another admin remains', async () => {
      const zed = await createAdmin('Zed');
      assert.deepEqual(await callOk('setAdminRole', { uid: zed.uid, admin: false }, aliceToken), { uid: zed.uid, admin: false });
      const entries = await auditEntries(zed.uid, 'setAdminRole');
      assert.equal(entries.length, 1);
      assert.equal(entries[0].details.hadRole, true);
      assert.equal(entries[0].details.tokensRevoked, true);
      assert.ok(typeof entries[0].details.adminCountBefore === 'number' && entries[0].details.adminCountBefore >= 2);
    });
  });

  describe('setUserAccountStatus', () => {
    it('restricts, disables (sign-in blocked, sessions revoked) and re-activates a customer', async () => {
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
    });

    it('refuses the caller, admins and accounts holding only the admin claim', async () => {
      await callError('setUserAccountStatus', { uid: alice.uid, status: 'disabled' }, aliceToken, 'failed-precondition',
        "You can't change the status of your own account.");
      await callError('setUserAccountStatus', { uid: bob.uid, status: 'disabled' }, aliceToken, 'failed-precondition',
        "An admin's account status can't be changed. Remove their admin role first.");
      const claimOnly = await createAccount({ name: 'HalfAdmin', claims: { admin: true } });
      await callError('setUserAccountStatus', { uid: claimOnly.uid, status: 'restricted' }, aliceToken, 'failed-precondition');
      assert.equal((await admin().auth.getUser(bob.uid)).disabled, false);
    });

    it('answers not-found for an unknown uid and failed-precondition for a deleted account', async () => {
      const failure = await callError('setUserAccountStatus', { uid: 'nobodyHere1', status: 'active' }, aliceToken, 'not-found');
      assert.deepEqual(failure.details, { reason: 'user-not-found', uid: 'nobodyHere1' });
      await admin().db.collection('Users').doc('goneUser1').set({ userId: 'goneUser1', accountStatus: 'deleted', deletedBy: alice.uid });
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

      await admin().db.collection('Users').doc('orphanProfile1').set({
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
      const userRef = db.collection('Users').doc(erin.uid);
      await userRef.collection('Cart').doc('c1').set({ productId: 'p1', productQuantity: 1 });
      await userRef.collection('Cart').doc('c2').set({ productId: 'p2', productQuantity: 2 });
      await userRef.collection('Cart').doc('c2').collection('Notes').doc('n1').set({ text: 'nested' });
      await userRef.collection('Favorites').doc('p1').set({ productId: 'p1', title: 'Dress' });
      await userRef.collection('Orders').doc('order1').set({ products: [], createdDate: '2026-01-01', itemCount: 0, totalPrice: 0, shippingAddress: 'A' });
      await userRef.collection('Orders').doc('order2').set({ products: [], createdDate: '2026-01-02', itemCount: 0, totalPrice: 0, shippingAddress: 'B' });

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
      const orders = await userRef.collection('Orders').get();
      assert.equal(orders.size, 2);
      assert.equal(orders.docs.find((doc) => doc.id === 'order1')?.get('shippingAddress'), 'A');

      // Again: nothing left to delete, the original tombstone is kept.
      assert.deepEqual(await callOk('deleteUserAccount', { uid: erin.uid }, aliceToken),
        { uid: erin.uid, authDeleted: false, profileDeleted: false, ordersRetained: 2 });
      const again = (await userRef.get()).data();
      assert.ok(again?.deletedAt instanceof Timestamp && tombstone?.deletedAt instanceof Timestamp);
      assert.equal(again.deletedAt.isEqual(tombstone.deletedAt), true);

      const entries = await auditEntries(erin.uid, 'deleteUserAccount');
      assert.equal(entries.length, 2);
      assert.equal(entries.every((entry) => entry.actorUid === alice.uid), true);
      // The log holds no personal data of the deleted customer.
      assert.equal(JSON.stringify(entries).includes(erin.email), false);
    });

    it('refuses the caller and admins (claim or role); unknown uids are not-found', async () => {
      await callError('deleteUserAccount', { uid: alice.uid }, aliceToken, 'failed-precondition', "You can't delete your own account.");
      await callError('deleteUserAccount', { uid: bob.uid }, aliceToken, 'failed-precondition',
        "Admins can't be deleted. Remove their admin role first.");
      const halfAdmin = await createAccount({ name: 'Claimy', claims: { admin: true } });
      await callError('deleteUserAccount', { uid: halfAdmin.uid }, aliceToken, 'failed-precondition');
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
});
