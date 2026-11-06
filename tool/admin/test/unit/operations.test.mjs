// Failure paths of grantAdmin that the emulators cannot produce on demand:
// the claim update failing after the role mirror was written, and the
// project guard that runs before every write. Uses small in-memory fakes of
// the Auth and Firestore calls grantAdmin makes.

import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { FieldValue } from 'firebase-admin/firestore';

import { createIo } from '../../src/cli.js';
import { CliError, ExitCode } from '../../src/errors.js';
import { assertProjectBeforeWrite, grantAdmin } from '../../src/operations.js';
import { captureStream } from '../helpers.mjs';

function applyPatch(current, patch) {
  const next = { ...current };
  for (const [key, value] of Object.entries(patch)) {
    if (value === FieldValue.delete()) delete next[key];
    else next[key] = value;
  }
  return next;
}

class FakeFirestore {
  constructor(docs = {}) {
    this.docs = new Map(Object.entries(docs));
    this.writes = [];
    this.added = [];
  }

  collection(name) {
    return {
      doc: (id) => this.ref(`${name}/${id}`, id),
      add: async (data) => {
        this.added.push({ collection: name, data });
        return { id: `auto-${this.added.length}` };
      },
    };
  }

  ref(path, id) {
    const snapshot = () => {
      const data = this.docs.get(path);
      return { id, exists: data !== undefined, data: () => (data === undefined ? undefined : { ...data }), get: (field) => data?.[field] };
    };
    return {
      path,
      id,
      get: async () => snapshot(),
      update: async (patch) => {
        if (!this.docs.has(path)) throw Object.assign(new Error('5 NOT_FOUND'), { code: 5 });
        this.docs.set(path, applyPatch(this.docs.get(path), patch));
        this.writes.push(['update', path, Object.keys(patch)]);
      },
      delete: async () => {
        this.docs.delete(path);
        this.writes.push(['delete', path]);
      },
    };
  }

  async runTransaction(fn) {
    const operations = [];
    const tx = {
      get: async (ref) => ref.get(),
      create: (ref, data) => operations.push(() => {
        if (this.docs.has(ref.path)) throw new Error('6 ALREADY_EXISTS');
        this.docs.set(ref.path, { ...data });
        this.writes.push(['create', ref.path]);
      }),
      update: (ref, patch) => operations.push(() => {
        this.docs.set(ref.path, applyPatch(this.docs.get(ref.path), patch));
        this.writes.push(['update', ref.path, Object.keys(patch)]);
      }),
    };
    const result = await fn(tx);
    for (const operation of operations) operation();
    return result;
  }
}

class FakeAuth {
  constructor(users) {
    this.users = new Map(users.map((user) => [user.uid, { metadata: {}, disabled: false, ...user }]));
    this.claimsError = null;
    this.calls = [];
  }

  async getUser(uid) {
    const user = this.users.get(uid);
    if (!user) throw Object.assign(new Error('no user'), { code: 'auth/user-not-found' });
    return { ...user };
  }

  async setCustomUserClaims(uid, claims) {
    this.calls.push(['setCustomUserClaims', uid]);
    if (this.claimsError) throw this.claimsError;
    this.users.get(uid).customClaims = claims ?? undefined;
  }
}

function session({ users, docs, projectId = 'demo-babli-admin' }) {
  const stdout = captureStream();
  const stderr = captureStream();
  return {
    app: { options: { projectId } },
    project: 'demo-babli-admin',
    verifiedProject: 'demo-babli-admin',
    auth: new FakeAuth(users),
    db: new FakeFirestore(docs),
    target: { emulator: true },
    io: createIo(stdout, stderr),
    principal: 'unit test',
    stdout,
    stderr,
  };
}

const PROFILE = { firstName: 'Asha', lastName: 'Rao', email: 'owner@example.com', gender: 2, age: '25-34', image: null, userId: 'u1' };
const USER = { uid: 'u1', email: 'owner@example.com' };

describe('grantAdmin failure handling', () => {
  test('undoes the role it wrote when the claim cannot be set (existing profile)', async () => {
    const s = session({ users: [USER], docs: { 'Users/u1': PROFILE } });
    s.auth.claimsError = new Error('simulated claim failure');
    await assert.rejects(grantAdmin(s, await s.auth.getUser('u1'), { dryRun: false }), /simulated claim failure/);
    assert.deepEqual(s.db.docs.get('Users/u1'), PROFILE, 'profile back to how it was');
    assert.deepEqual(s.db.writes, [['update', 'Users/u1', ['role']], ['update', 'Users/u1', ['role']]]);
    assert.equal(s.db.added.length, 0, 'no audit entry for a failed change');
  });

  test('deletes the profile it created when the claim cannot be set', async () => {
    const s = session({ users: [USER], docs: {} });
    s.auth.claimsError = new Error('simulated claim failure');
    await assert.rejects(grantAdmin(s, await s.auth.getUser('u1'), { dryRun: false }), /simulated claim failure/);
    assert.equal(s.db.docs.has('Users/u1'), false);
    assert.deepEqual(s.db.writes, [['create', 'Users/u1'], ['delete', 'Users/u1']]);
  });

  test('keeps a role mirror it did not write', async () => {
    const s = session({ users: [USER], docs: { 'Users/u1': { ...PROFILE, role: 'admin' } } });
    s.auth.claimsError = new Error('simulated claim failure');
    await assert.rejects(grantAdmin(s, await s.auth.getUser('u1'), { dryRun: false }), /simulated claim failure/);
    assert.equal(s.db.docs.get('Users/u1').role, 'admin');
    assert.deepEqual(s.db.writes, []);
  });

  test('refuses claims that would exceed 1000 bytes before writing anything', async () => {
    const s = session({ users: [{ ...USER, customClaims: { note: 'x'.repeat(985) } }], docs: { 'Users/u1': PROFILE } });
    await assert.rejects(grantAdmin(s, await s.auth.getUser('u1'), { dryRun: false }), (error) => {
      assert.ok(error instanceof CliError);
      assert.equal(error.exitCode, ExitCode.REFUSED);
      return true;
    });
    assert.deepEqual(s.db.writes, []);
    assert.deepEqual(s.auth.calls, []);
  });

  test('no write happens when the initialised app is not the --project one', async () => {
    const s = session({ users: [USER], docs: { 'Users/u1': PROFILE }, projectId: 'demo-other-project' });
    await assert.rejects(grantAdmin(s, await s.auth.getUser('u1'), { dryRun: false }), (error) => {
      assert.ok(error instanceof CliError);
      assert.equal(error.exitCode, ExitCode.WRONG_PROJECT);
      assert.match(error.message, /set up for "demo-other-project", not "demo-babli-admin"/);
      return true;
    });
    assert.deepEqual(s.db.writes, []);
    assert.deepEqual(s.auth.calls, []);
  });

  test('assertProjectBeforeWrite also needs the project verified by cli.js', () => {
    const s = session({ users: [USER], docs: {} });
    assert.doesNotThrow(() => assertProjectBeforeWrite(s));
    assert.throws(() => assertProjectBeforeWrite({ ...s, verifiedProject: undefined }), /Safety check failed/);
    assert.throws(() => assertProjectBeforeWrite({ ...s, app: { options: {} } }), /Safety check failed/);
  });
});
