import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { HttpsError } from 'firebase-functions/v2/https';

import {
  businessStatus,
  checkCallerAccount,
  createBusinessAdminGuard,
  isTokenStale,
  MESSAGES,
  type BusinessInfo,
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
  const admin: CallerAccount = { disabled: false, tokensValidAfterTime: utc(NOW_S - 60) };

  it('accepts an enabled account with a current token (no claim needed)', () => {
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
});

describe('businessStatus', () => {
  it("defaults to 'active' like the rules (get('status', 'active'))", () => {
    assert.equal(businessStatus({}), 'active');
    assert.equal(businessStatus({ status: 'locked' }), 'locked');
    assert.equal(businessStatus({ status: null }), null);
  });
});

describe('createBusinessAdminGuard (assertBusinessAdmin)', () => {
  // Tenants: '' (_default) -> babli, 't-acme' -> acme, 't-ghost' -> a missing business,
  // 't-moved' -> babli (whose tenantId is '', so the mapping is stale).
  const tenants: Record<string, string> = { _default: 'babli', 't-acme': 'acme', 't-ghost': 'ghost', 't-moved': 'babli' };
  const businesses: Record<string, BusinessInfo> = {
    babli: { tenantId: '', status: 'active' },
    acme: { tenantId: 't-acme' },
    locked: { tenantId: 't-locked', status: 'locked' },
  };
  tenants['t-locked'] = 'locked';
  const roles: Record<string, unknown> = {
    'babli/alice': 'admin', 'babli/carl': undefined, 'babli/former': '', 'babli/disabledAdmin': 'admin',
    'babli/revokedAdmin': 'admin', 'acme/alice': 'admin', 'acme/zoe': 'admin', 'locked/lou': 'admin',
  };
  const accounts: Record<string, CallerAccount> = {
    '/alice': { disabled: false }, '/carl': { disabled: false }, '/former': { disabled: false },
    '/disabledAdmin': { disabled: true }, '/revokedAdmin': { disabled: false, tokensValidAfterTime: utc(NOW_S) },
    't-acme/zoe': { disabled: false }, 't-locked/lou': { disabled: false },
  };
  const calls: string[] = [];
  const assertBusinessAdmin = createBusinessAdminGuard({
    async getTenantBusiness(key) {
      calls.push(`tenant:${key}`);
      return tenants[key] ?? null;
    },
    async findBusinessesByTenant(tenantId) {
      calls.push(`find:${tenantId}`);
      return Object.entries(businesses).filter(([, info]) => info.tenantId === tenantId).map(([bid]) => bid).slice(0, 2);
    },
    async getBusiness(bid) {
      calls.push(`business:${bid}`);
      return businesses[bid] ?? null;
    },
    async getProfileRole(bid, uid) {
      calls.push(`role:${bid}/${uid}`);
      return roles[`${bid}/${uid}`];
    },
    async getAccount(tenantId, uid) {
      calls.push(`account:${tenantId}/${uid}`);
      return accounts[`${tenantId}/${uid}`] ?? null;
    },
  });
  const request = (uid: string | null, { tenant, authTime = NOW_S }: { tenant?: string; authTime?: unknown } = {}) => ({
    auth: uid === null
      ? undefined
      : { uid, token: { auth_time: authTime, firebase: tenant === undefined ? {} : { tenant } } as never, rawToken: 'raw' },
  });

  async function rejectsWith(promise: Promise<unknown>, code: string, message: string) {
    await assert.rejects(promise, (error: unknown) => {
      assert.ok(error instanceof HttpsError);
      assert.equal(error.code, code);
      assert.equal(error.message, message);
      return true;
    });
  }

  it('returns uid, bid and tenantId for an admin of the project-pool business (Tenants/_default)', async () => {
    calls.length = 0;
    assert.deepEqual(await assertBusinessAdmin(request('alice'), { write: true }), { uid: 'alice', bid: 'babli', tenantId: '' });
    assert.ok(calls.includes('tenant:_default'));
    assert.ok(calls.includes('account:/alice'), 'the project-level Auth is used for tenantId ""');
  });

  it("resolves bid from the token's tenant and reads the account in that tenant", async () => {
    calls.length = 0;
    assert.deepEqual(await assertBusinessAdmin(request('zoe', { tenant: 't-acme' })), { uid: 'zoe', bid: 'acme', tenantId: 't-acme' });
    assert.deepEqual(calls.filter((call) => call.startsWith('tenant:') || call.startsWith('account:')), ['tenant:t-acme', 'account:t-acme/zoe']);
  });

  it('rejects unauthenticated calls before reading anything', async () => {
    calls.length = 0;
    await rejectsWith(assertBusinessAdmin(request(null)), 'unauthenticated', MESSAGES.signIn);
    assert.deepEqual(calls, []);
  });

  it('never takes the business from elsewhere: an admin of babli is no admin in another tenant', async () => {
    // alice has role admin in acme too, but signs in without a tenant: she acts on babli only.
    assert.equal((await assertBusinessAdmin(request('alice'))).bid, 'babli');
    // A token of an unmapped tenant, a mapping to a missing business, or a stale mapping is refused.
    await rejectsWith(assertBusinessAdmin(request('alice', { tenant: 't-unknown' })), 'permission-denied', MESSAGES.onlyAdmins);
    await rejectsWith(assertBusinessAdmin(request('alice', { tenant: 't-ghost' })), 'permission-denied', MESSAGES.onlyAdmins);
    await rejectsWith(assertBusinessAdmin(request('alice', { tenant: 't-moved' })), 'permission-denied', MESSAGES.onlyAdmins);
  });

  it("requires role 'admin' on the business profile (shoppers and removed admins are refused)", async () => {
    await rejectsWith(assertBusinessAdmin(request('carl')), 'permission-denied', MESSAGES.onlyAdmins);
    await rejectsWith(assertBusinessAdmin(request('former')), 'permission-denied', MESSAGES.onlyAdmins);
  });

  it('rejects deleted, disabled and revoked admins', async () => {
    await rejectsWith(assertBusinessAdmin(request('ghost')), 'unauthenticated', MESSAGES.accountMissing);
    await rejectsWith(assertBusinessAdmin(request('disabledAdmin')), 'permission-denied', MESSAGES.accountDisabled);
    await rejectsWith(assertBusinessAdmin(request('revokedAdmin', { authTime: NOW_S - 30 })), 'unauthenticated', MESSAGES.sessionExpired);
    assert.equal((await assertBusinessAdmin(request('revokedAdmin', { authTime: NOW_S + 1 }))).uid, 'revokedAdmin');
  });

  it('refuses writes while the business is locked, and allows reads', async () => {
    await rejectsWith(assertBusinessAdmin(request('lou', { tenant: 't-locked' }), { write: true }), 'permission-denied', MESSAGES.businessLocked);
    assert.equal((await assertBusinessAdmin(request('lou', { tenant: 't-locked' }))).bid, 'locked');
  });

  it('stays strict for the project pool: without Tenants/_default no business is looked up by tenantId', async () => {
    const lookups: string[] = [];
    const strict = createBusinessAdminGuard({
      getTenantBusiness: async () => null,
      findBusinessesByTenant: async (tenantId) => { lookups.push(tenantId); return ['babli']; },
      getBusiness: async () => ({ tenantId: '' }),
      getProfileRole: async () => 'admin',
      getAccount: async () => ({ disabled: false }),
    });
    await rejectsWith(strict(request('alice')), 'permission-denied', MESSAGES.onlyAdmins);
    assert.deepEqual(lookups, []);
  });

  it('propagates lookup failures (they become an internal error with a message)', async () => {
    const failing = createBusinessAdminGuard({
      getTenantBusiness: async () => 'babli',
      findBusinessesByTenant: async () => [],
      getBusiness: async () => ({ tenantId: '' }),
      getProfileRole: async () => 'admin',
      getAccount: async () => { throw new Error('auth down'); },
    });
    await assert.rejects(failing(request('alice')), /auth down/);
  });
});

describe('assertBusinessAdmin without a Tenants mapping (tenant made in the console, or tenantId changed later)', () => {
  // The Super Admin app writes only Businesses/{bid}.tenantId; Tenants/{tenantId}
  // is tool-only. 'acme' uses console tenant 't-console' (no mapping); 'moved' was
  // switched from 't-old' to 't-new' (the old mapping is left behind, no new one);
  // 'dup1' and 'dup2' both claim 't-dup'.
  const tenants: Record<string, string> = { _default: 'babli', 't-old': 'moved' };
  const businesses: Record<string, BusinessInfo> = {
    babli: { tenantId: '' },
    acme: { tenantId: 't-console' },
    moved: { tenantId: 't-new' },
    dup1: { tenantId: 't-dup' },
    dup2: { tenantId: 't-dup' },
    locked: { tenantId: 't-locked', status: 'locked' },
  };
  const roles: Record<string, unknown> = {
    'acme/zoe': 'admin', 'acme/sam': undefined, 'moved/max': 'admin', 'dup1/dan': 'admin', 'locked/lou': 'admin',
  };
  const accounts: Record<string, CallerAccount> = {
    't-console/zoe': { disabled: false }, 't-console/sam': { disabled: false }, 't-new/max': { disabled: false },
    't-old/max': { disabled: false }, 't-dup/dan': { disabled: false }, 't-locked/lou': { disabled: false },
  };
  const guard = createBusinessAdminGuard({
    getTenantBusiness: async (key) => tenants[key] ?? null,
    findBusinessesByTenant: async (tenantId) =>
      Object.entries(businesses).filter(([, info]) => info.tenantId === tenantId).map(([bid]) => bid).slice(0, 2),
    getBusiness: async (bid) => businesses[bid] ?? null,
    getProfileRole: async (bid, uid) => roles[`${bid}/${uid}`],
    getAccount: async (tenantId, uid) => accounts[`${tenantId}/${uid}`] ?? null,
  });
  const request = (uid: string, tenant: string) => ({
    auth: { uid, token: { auth_time: NOW_S, firebase: { tenant } } as never, rawToken: 'raw' },
  });
  const refused = (promise: Promise<unknown>, message: string = MESSAGES.onlyAdmins) =>
    assert.rejects(promise, (error: unknown) => error instanceof HttpsError && error.code === 'permission-denied' && error.message === message);

  it('finds the business whose tenantId is the token tenant', async () => {
    assert.deepEqual(await guard(request('zoe', 't-console'), { write: true }), { uid: 'zoe', bid: 'acme', tenantId: 't-console' });
  });

  it('follows a tenantId change made in the Super Admin app; the stale mapping grants nothing', async () => {
    assert.equal((await guard(request('max', 't-new'))).bid, 'moved');
    await refused(guard(request('max', 't-old')));
  });

  it('still requires the admin role, an active business for writes, and exactly one business per tenant', async () => {
    await refused(guard(request('sam', 't-console')));
    await refused(guard(request('lou', 't-locked'), { write: true }), MESSAGES.businessLocked);
    await refused(guard(request('dan', 't-dup')));
    await refused(guard(request('zoe', 't-unknown')));
  });
});
