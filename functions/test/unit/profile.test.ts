import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { HttpsError } from 'firebase-functions/v2/https';

import { REGION } from '../../src/config';
import { runCallable, userNotFound } from '../../src/lib/errors';
import {
  ADMIN_NAME_FALLBACK,
  buildDefaultProfile,
  buildTombstone,
  CUSTOMER_NAME_FALLBACK,
  isAdminProfile,
  isTombstone,
  MAX_NAME_LENGTH,
  splitDisplayName,
} from '../../src/lib/profile';

describe('splitDisplayName', () => {
  it('splits the first word from the rest', () => {
    assert.deepEqual(splitDisplayName('Jane Q  Doe', ADMIN_NAME_FALLBACK), { firstName: 'Jane', lastName: 'Q Doe' });
    assert.deepEqual(splitDisplayName('  Jane  ', ADMIN_NAME_FALLBACK), { firstName: 'Jane', lastName: 'Admin' });
  });

  it("falls back to 'Store'/'Admin' for admins without a display name", () => {
    assert.deepEqual(splitDisplayName(undefined, ADMIN_NAME_FALLBACK), { firstName: 'Store', lastName: 'Admin' });
    assert.deepEqual(splitDisplayName('   ', ADMIN_NAME_FALLBACK), { firstName: 'Store', lastName: 'Admin' });
  });

  it('caps names at the length the rules accept', () => {
    const long = splitDisplayName(`${'a'.repeat(300)} ${'b'.repeat(300)}`, CUSTOMER_NAME_FALLBACK);
    assert.equal(long.firstName.length, MAX_NAME_LENGTH);
    assert.equal(long.lastName.length, MAX_NAME_LENGTH);
  });
});

describe('buildDefaultProfile', () => {
  it('builds the complete signup shape the customer app reads', () => {
    const profile = buildDefaultProfile({ uid: 'u1', email: 'a@b.test', displayName: 'Jane Doe' }, ADMIN_NAME_FALLBACK);
    assert.deepEqual(profile, {
      firstName: 'Jane',
      lastName: 'Doe',
      email: 'a@b.test',
      gender: 1,
      age: '',
      image: null,
      userId: 'u1',
    });
  });

  it('uses an empty email string (never null) and the fallback names', () => {
    const profile = buildDefaultProfile({ uid: 'u2' }, ADMIN_NAME_FALLBACK);
    assert.equal(profile.email, '');
    assert.equal(profile.firstName, 'Store');
    assert.equal(profile.lastName, 'Admin');
  });
});

describe('buildTombstone / isTombstone / isAdminProfile', () => {
  it('builds a tombstone with exactly {userId, accountStatus, deletedAt, deletedBy}', () => {
    const tombstone = buildTombstone('u1', 'admin1', 'TS');
    assert.deepEqual(tombstone, { userId: 'u1', accountStatus: 'deleted', deletedAt: 'TS', deletedBy: 'admin1' });
    assert.equal(isTombstone(tombstone), true);
  });

  it('recognises tombstones only by accountStatus deleted', () => {
    assert.equal(isTombstone({ accountStatus: 'disabled' }), false);
    assert.equal(isTombstone({}), false);
    assert.equal(isTombstone(undefined), false);
  });

  it("treats only role 'admin' on the business profile as an admin (claims are ignored)", () => {
    assert.equal(isAdminProfile({ role: 'admin' }), true);
    assert.equal(isAdminProfile({ role: '' }), false);
    assert.equal(isAdminProfile({ role: 'Admin' }), false);
    assert.equal(isAdminProfile({ admin: true }), false);
    assert.equal(isAdminProfile(undefined), false);
  });
});

describe('errors and config', () => {
  it('keeps the callable region in sync with the Flutter AdminConfig', () => {
    assert.equal(REGION, 'us-central1');
  });

  it('gives not-found a message and a machine-readable reason', () => {
    const error = userNotFound('u1');
    assert.equal(error.code, 'not-found');
    assert.equal(error.message, 'No user with that id.');
    assert.deepEqual(error.details, { reason: 'user-not-found', uid: 'u1' });
  });

  it('passes HttpsErrors through and turns other errors into internal WITH a message', async () => {
    const passthrough = new HttpsError('failed-precondition', 'nope');
    await assert.rejects(runCallable('x', async () => { throw passthrough; }), (error) => error === passthrough);
    await assert.rejects(runCallable('deleteUserAccount', async () => { throw new Error('boom'); }), (error: unknown) => {
      assert.ok(error instanceof HttpsError);
      assert.equal(error.code, 'internal');
      assert.match(error.message, /^deleteUserAccount failed on the server\./);
      return true;
    });
    assert.equal(await runCallable('x', async () => 42), 42);
  });
});
