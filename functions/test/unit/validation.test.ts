import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { HttpsError } from 'firebase-functions/v2/https';

import {
  finiteNumber,
  isAssignableStatus,
  isValidProductId,
  isValidUid,
  parseDeleteUserAccountInput,
  parseSetAdminRoleInput,
  parseSetUserAccountStatusInput,
} from '../../src/lib/validation';

function assertInvalidArgument(fn: () => unknown): void {
  assert.throws(fn, (error: unknown) => {
    assert.ok(error instanceof HttpsError, 'expected an HttpsError');
    assert.equal(error.code, 'invalid-argument');
    assert.ok(error.message.length > 0, 'expected an explanatory message');
    return true;
  });
}

describe('isValidUid', () => {
  it('accepts Firebase Authentication uids (letters and digits, 1-128)', () => {
    assert.equal(isValidUid('a'), true);
    assert.equal(isValidUid('Xy7aBcDeFgHiJkLmNoPqRsTuVw12'), true); // 28 chars, typical email/password uid
    assert.equal(isValidUid('a'.repeat(128)), true);
  });

  it('rejects anything else', () => {
    for (const value of ['', 'a'.repeat(129), 'a/b', 'a-b', 'a_b', 'a b', 'a.b', '..', 'ü', 12, null, undefined, {}, ['a']]) {
      assert.equal(isValidUid(value), false, `uid ${JSON.stringify(value)}`);
    }
  });
});

describe('isValidProductId', () => {
  it('accepts letters, digits, - and _ (1-128)', () => {
    assert.equal(isValidProductId('abc_DEF-123'), true);
    assert.equal(isValidProductId('p'.repeat(128)), true);
  });

  it('rejects paths, dots, blanks, overlong and non-strings', () => {
    for (const value of ['', ' ', 'a/b', 'a.b', '../x', 'p'.repeat(129), 7, null, undefined]) {
      assert.equal(isValidProductId(value), false, `productId ${JSON.stringify(value)}`);
    }
  });
});

describe('isAssignableStatus', () => {
  it('allows exactly active, restricted and disabled', () => {
    assert.equal(isAssignableStatus('active'), true);
    assert.equal(isAssignableStatus('restricted'), true);
    assert.equal(isAssignableStatus('disabled'), true);
    for (const value of ['deleted', 'Active', 'DISABLED', '', null, 1]) {
      assert.equal(isAssignableStatus(value), false, `status ${JSON.stringify(value)}`);
    }
  });
});

describe('finiteNumber', () => {
  it('passes finite numbers and maps everything else to null', () => {
    assert.equal(finiteNumber(0), 0);
    assert.equal(finiteNumber(19.99), 19.99);
    assert.equal(finiteNumber(Number.NaN), null);
    assert.equal(finiteNumber(Number.POSITIVE_INFINITY), null);
    assert.equal(finiteNumber('5'), null);
    assert.equal(finiteNumber(undefined), null);
  });
});

describe('parseSetAdminRoleInput', () => {
  it('returns {uid, admin}', () => {
    assert.deepEqual(parseSetAdminRoleInput({ uid: 'abc123', admin: true }), { uid: 'abc123', admin: true });
    assert.deepEqual(parseSetAdminRoleInput({ uid: 'abc123', admin: false, extra: 1 }), { uid: 'abc123', admin: false });
  });

  it('rejects a missing or non-boolean admin flag', () => {
    assertInvalidArgument(() => parseSetAdminRoleInput({ uid: 'abc123' }));
    assertInvalidArgument(() => parseSetAdminRoleInput({ uid: 'abc123', admin: 'true' }));
    assertInvalidArgument(() => parseSetAdminRoleInput({ uid: 'abc123', admin: 1 }));
  });

  it('rejects bad uids and non-object payloads', () => {
    assertInvalidArgument(() => parseSetAdminRoleInput({ uid: 'a/b', admin: true }));
    assertInvalidArgument(() => parseSetAdminRoleInput({ admin: true }));
    assertInvalidArgument(() => parseSetAdminRoleInput(null));
    assertInvalidArgument(() => parseSetAdminRoleInput(undefined));
    assertInvalidArgument(() => parseSetAdminRoleInput(['abc123', true]));
    assertInvalidArgument(() => parseSetAdminRoleInput('abc123'));
  });
});

describe('parseSetUserAccountStatusInput', () => {
  it('returns {uid, status} for the assignable statuses', () => {
    for (const status of ['active', 'restricted', 'disabled'] as const) {
      assert.deepEqual(parseSetUserAccountStatusInput({ uid: 'u1', status }), { uid: 'u1', status });
    }
  });

  it("rejects 'deleted', unknown statuses and bad uids", () => {
    assertInvalidArgument(() => parseSetUserAccountStatusInput({ uid: 'u1', status: 'deleted' }));
    assertInvalidArgument(() => parseSetUserAccountStatusInput({ uid: 'u1', status: 'banned' }));
    assertInvalidArgument(() => parseSetUserAccountStatusInput({ uid: 'u1' }));
    assertInvalidArgument(() => parseSetUserAccountStatusInput({ uid: '', status: 'active' }));
  });
});

describe('parseDeleteUserAccountInput', () => {
  it('returns {uid}', () => {
    assert.deepEqual(parseDeleteUserAccountInput({ uid: 'u1' }), { uid: 'u1' });
  });

  it('rejects bad input', () => {
    assertInvalidArgument(() => parseDeleteUserAccountInput({ uid: 'Users/u1' }));
    assertInvalidArgument(() => parseDeleteUserAccountInput({}));
    assertInvalidArgument(() => parseDeleteUserAccountInput(42));
  });
});
