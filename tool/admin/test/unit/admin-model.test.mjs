import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import {
  adminState,
  blockingAccountStatus,
  buildAdminProfile,
  claimsBytes,
  hasAdminClaim,
  hasRoleMirror,
  isTombstone,
  otherClaimNames,
  splitDisplayName,
  withAdminClaim,
  withoutAdminClaim,
} from '../../src/admin-model.js';

describe('claims', () => {
  test('only admin === true counts', () => {
    assert.equal(hasAdminClaim({ admin: true }), true);
    for (const claims of [null, undefined, {}, { admin: 'true' }, { admin: 1 }, { admin: false }]) {
      assert.equal(hasAdminClaim(claims), false, JSON.stringify(claims));
    }
  });

  test('grant merges into the existing claims without changing the input', () => {
    const existing = Object.freeze({ tier: 'gold', admin: false });
    assert.deepEqual(withAdminClaim(existing), { tier: 'gold', admin: true });
    assert.deepEqual(withAdminClaim(undefined), { admin: true });
  });

  test('revoke keeps the other claims, or clears them when none are left', () => {
    assert.deepEqual(withoutAdminClaim({ admin: true, tier: 'gold' }), { tier: 'gold' });
    assert.equal(withoutAdminClaim({ admin: true }), null);
    assert.equal(withoutAdminClaim(undefined), null);
  });

  test('size and names', () => {
    assert.equal(claimsBytes({ admin: true }), Buffer.byteLength('{"admin":true}'));
    assert.deepEqual(otherClaimNames({ admin: true, b: 1, a: 2 }), ['a', 'b']);
  });
});

describe('profile', () => {
  test('the created profile has exactly the signup fields plus role', () => {
    assert.deepEqual(buildAdminProfile({ uid: 'uid123', email: 'owner@example.com', displayName: null }), {
      firstName: 'Store',
      lastName: 'Admin',
      email: 'owner@example.com',
      gender: 1,
      age: '',
      image: null,
      userId: 'uid123',
      role: 'admin',
    });
    assert.deepEqual(buildAdminProfile({ uid: 'u', displayName: ' Priya  K  Sharma ' }), {
      firstName: 'Priya',
      lastName: 'K Sharma',
      email: '',
      gender: 1,
      age: '',
      image: null,
      userId: 'u',
      role: 'admin',
    });
  });

  test('splitDisplayName', () => {
    assert.deepEqual(splitDisplayName('Cher'), { firstName: 'Cher', lastName: 'Admin' });
    assert.deepEqual(splitDisplayName('', { firstName: 'A', lastName: 'B' }), { firstName: 'A', lastName: 'B' });
    assert.equal(splitDisplayName('x'.repeat(300)).firstName.length, 256);
  });

  test('role mirror, tombstone and account status', () => {
    assert.equal(hasRoleMirror({ role: 'admin' }), true);
    assert.equal(hasRoleMirror({ role: 'Admin' }), false);
    assert.equal(hasRoleMirror(null), false);
    assert.equal(isTombstone({ accountStatus: 'deleted' }), true);
    assert.equal(isTombstone({ accountStatus: 'disabled' }), false);
    assert.equal(blockingAccountStatus(null), null);
    assert.equal(blockingAccountStatus({}), null);
    assert.equal(blockingAccountStatus({ accountStatus: 'active' }), null);
    assert.equal(blockingAccountStatus({ accountStatus: null }), null);
    assert.equal(blockingAccountStatus({ accountStatus: 'restricted' }), 'restricted');
    assert.equal(blockingAccountStatus({ accountStatus: 'disabled' }), 'disabled');
    assert.equal(blockingAccountStatus({ accountStatus: 3 }), '3');
  });
});

describe('adminState', () => {
  test('every combination', () => {
    assert.equal(adminState({ claim: true, role: true, authUser: true, disabled: false }), 'ok');
    assert.equal(adminState({ claim: true, role: true, authUser: true, disabled: true }), 'sign-in disabled');
    assert.equal(adminState({ claim: true, role: false, authUser: true, disabled: false }), 'role mirror missing');
    assert.equal(adminState({ claim: false, role: true, authUser: true, disabled: false }), 'claim missing');
    assert.equal(adminState({ claim: false, role: true, authUser: false, disabled: false }), 'no sign-in account');
    assert.equal(adminState({ claim: false, role: false, authUser: true, disabled: false }), 'not admin');
  });
});
