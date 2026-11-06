import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { canRevokeAdmin, MIN_ADMINS } from '../../src/lib/adminPolicy';
import {
  claimsPayloadBytes,
  hasAdminClaim,
  MAX_CLAIMS_BYTES,
  withAdminClaim,
  withoutAdminClaim,
} from '../../src/lib/claims';

describe('hasAdminClaim', () => {
  it('is true only for admin === true', () => {
    assert.equal(hasAdminClaim({ admin: true }), true);
    assert.equal(hasAdminClaim({ admin: 'true' }), false);
    assert.equal(hasAdminClaim({ admin: 1 }), false);
    assert.equal(hasAdminClaim({ admin: false }), false);
    assert.equal(hasAdminClaim({}), false);
    assert.equal(hasAdminClaim(null), false);
    assert.equal(hasAdminClaim(undefined), false);
  });
});

describe('withAdminClaim', () => {
  it('merges admin: true into the existing claims without modifying them', () => {
    const existing = { tier: 'gold', beta: true };
    const merged = withAdminClaim(existing);
    assert.deepEqual(merged, { tier: 'gold', beta: true, admin: true });
    assert.deepEqual(existing, { tier: 'gold', beta: true });
  });

  it('works without existing claims and overrides a non-boolean admin value', () => {
    assert.deepEqual(withAdminClaim(undefined), { admin: true });
    assert.deepEqual(withAdminClaim(null), { admin: true });
    assert.deepEqual(withAdminClaim({ admin: 'yes' }), { admin: true });
  });
});

describe('withoutAdminClaim', () => {
  it('removes only the admin claim', () => {
    const existing = { admin: true, tier: 'gold' };
    assert.deepEqual(withoutAdminClaim(existing), { tier: 'gold' });
    assert.deepEqual(existing, { admin: true, tier: 'gold' });
  });

  it('returns null (clear all claims) when nothing else is left', () => {
    assert.equal(withoutAdminClaim({ admin: true }), null);
    assert.equal(withoutAdminClaim({}), null);
    assert.equal(withoutAdminClaim(null), null);
    assert.equal(withoutAdminClaim(undefined), null);
  });
});

describe('claimsPayloadBytes', () => {
  it('measures the UTF-8 JSON size Firebase limits to 1000 bytes', () => {
    assert.equal(MAX_CLAIMS_BYTES, 1000);
    assert.equal(claimsPayloadBytes({ admin: true }), '{"admin":true}'.length);
    assert.equal(claimsPayloadBytes(null), 2);
    assert.equal(claimsPayloadBytes({ n: 'é' }), Buffer.byteLength('{"n":"é"}'));
    assert.ok(claimsPayloadBytes({ big: 'x'.repeat(1000) }) > MAX_CLAIMS_BYTES);
  });
});

describe('canRevokeAdmin (last-admin guard)', () => {
  it('keeps at least one admin', () => {
    assert.equal(MIN_ADMINS, 1);
    assert.equal(canRevokeAdmin(2, true), true);
    assert.equal(canRevokeAdmin(5, true), true);
    assert.equal(canRevokeAdmin(1, true), false);
    assert.equal(canRevokeAdmin(0, true), false);
  });

  it('always allows revoking from a target without the role (the count does not drop)', () => {
    assert.equal(canRevokeAdmin(1, false), true);
    assert.equal(canRevokeAdmin(0, false), true);
  });
});
