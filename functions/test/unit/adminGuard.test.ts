import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { HttpsError } from 'firebase-functions/v2/https';

import {
  checkCallerAccount,
  createAdminGuard,
  isTokenStale,
  MESSAGES,
  type CallerAccount,
} from '../../src/auth/adminGuard';

const NOW_S = 1_800_000_000; // seconds
const utc = (seconds: number) => new Date(seconds * 1000).toUTCString();

describe('isTokenStale', () => {
  it('is false when the account was never revoked', () => {
    assert.equal(isTokenStale(NOW_S, undefined), false);
    assert.equal(isTokenStale(NOW_S, null), false);
  });

  it('is true when auth_time is older than tokensValidAfterTime', () => {
    assert.equal(isTokenStale(NOW_S - 1, utc(NOW_S)), true);
    assert.equal(isTokenStale(NOW_S - 3600, utc(NOW_S)), true);
  });

  it('is false for tokens issued at or after the revocation second (verifyIdToken semantics)', () => {
    assert.equal(isTokenStale(NOW_S, utc(NOW_S)), false);
    assert.equal(isTokenStale(NOW_S + 5, utc(NOW_S)), false);
  });

  it('fails closed without a numeric auth_time or with an unreadable revocation time', () => {
    assert.equal(isTokenStale(undefined, undefined), true);
    assert.equal(isTokenStale('1800000000', undefined), true);
    assert.equal(isTokenStale(Number.NaN, undefined), true);
    assert.equal(isTokenStale(NOW_S, 'not a date'), true);
  });
});

describe('checkCallerAccount', () => {
  const admin: CallerAccount = { disabled: false, customClaims: { admin: true }, tokensValidAfterTime: utc(NOW_S - 60) };

  it('accepts an enabled account with the admin claim and a current token', () => {
    assert.equal(checkCallerAccount(admin, NOW_S), null);
  });

  it('rejects a deleted account as unauthenticated', () => {
    assert.deepEqual(checkCallerAccount(null, NOW_S), { code: 'unauthenticated', message: MESSAGES.accountMissing });
  });

  it('rejects a disabled account', () => {
    assert.deepEqual(checkCallerAccount({ ...admin, disabled: true }, NOW_S), { code: 'permission-denied', message: MESSAGES.accountDisabled });
  });

  it('rejects a token issued before the last revocation', () => {
    assert.deepEqual(
      checkCallerAccount({ ...admin, tokensValidAfterTime: utc(NOW_S) }, NOW_S - 10),
      { code: 'unauthenticated', message: MESSAGES.sessionExpired },
    );
  });

  it('rejects an account whose current claims lack admin: true (even if the old token had it)', () => {
    for (const customClaims of [undefined, null, {}, { admin: false }, { admin: 'true' }]) {
      assert.deepEqual(checkCallerAccount({ ...admin, customClaims }, NOW_S), { code: 'permission-denied', message: MESSAGES.onlyAdmins });
    }
  });
});

describe('createAdminGuard (assertAdmin)', () => {
  type Fixture = { accounts: Record<string, CallerAccount>; roles: Record<string, unknown> };
  const fixture: Fixture = {
    accounts: {
      alice: { disabled: false, customClaims: { admin: true } },
      claimOnly: { disabled: false, customClaims: { admin: true } },
      roleOnly: { disabled: false, customClaims: {} },
      disabledAdmin: { disabled: true, customClaims: { admin: true } },
      revokedAdmin: { disabled: false, customClaims: { admin: true }, tokensValidAfterTime: utc(NOW_S) },
    },
    roles: { alice: 'admin', roleOnly: 'admin', disabledAdmin: 'admin', revokedAdmin: 'admin', claimOnly: 'customer' },
  };
  const calls: string[] = [];
  const assertAdmin = createAdminGuard({
    async getAccount(uid) {
      calls.push(`account:${uid}`);
      return fixture.accounts[uid] ?? null;
    },
    async getProfileRole(uid) {
      calls.push(`role:${uid}`);
      return fixture.roles[uid];
    },
  });
  const request = (uid: string | null, authTime: unknown = NOW_S) =>
    ({ auth: uid === null ? undefined : { uid, token: { auth_time: authTime } as never, rawToken: 'raw' } });

  async function rejectsWith(uid: string | null, code: string, message: string, authTime?: unknown) {
    await assert.rejects(assertAdmin(request(uid, authTime)), (error: unknown) => {
      assert.ok(error instanceof HttpsError);
      assert.equal(error.code, code);
      assert.equal(error.message, message);
      return true;
    });
  }

  it('returns the caller uid for an admin (claim AND role)', async () => {
    assert.deepEqual(await assertAdmin(request('alice')), { uid: 'alice' });
  });

  it('rejects unauthenticated calls before reading anything', async () => {
    calls.length = 0;
    await rejectsWith(null, 'unauthenticated', MESSAGES.signIn);
    assert.deepEqual(calls, []);
  });

  it('requires both the claim and the role, like firestore.rules', async () => {
    await rejectsWith('claimOnly', 'permission-denied', MESSAGES.onlyAdmins);
    await rejectsWith('roleOnly', 'permission-denied', MESSAGES.onlyAdmins);
  });

  it('rejects deleted, disabled and revoked admins', async () => {
    await rejectsWith('ghost', 'unauthenticated', MESSAGES.accountMissing);
    await rejectsWith('disabledAdmin', 'permission-denied', MESSAGES.accountDisabled);
    await rejectsWith('revokedAdmin', 'unauthenticated', MESSAGES.sessionExpired, NOW_S - 30);
  });

  it('accepts a revoked admin who signed in again after the revocation', async () => {
    assert.deepEqual(await assertAdmin(request('revokedAdmin', NOW_S + 1)), { uid: 'revokedAdmin' });
  });

  it('propagates lookup failures (they become an internal error with a message)', async () => {
    const failing = createAdminGuard({
      getAccount: async () => { throw new Error('auth down'); },
      getProfileRole: async () => 'admin',
    });
    await assert.rejects(failing(request('alice')), /auth down/);
  });
});
