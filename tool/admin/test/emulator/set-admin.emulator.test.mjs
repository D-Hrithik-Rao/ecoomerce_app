// set-admin.js against the local Auth + Firestore emulators (demo- project).
// Run with: npm run test:emulators

import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, beforeEach, describe, test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';

import { FieldValue } from 'firebase-admin/firestore';

import { main } from '../../src/cli.js';
import { collectAdminAccounts } from '../../src/operations.js';
import { FakeTTY, captureStream, decodeJwtPayload, projectRoot, runCli, toolDir } from '../helpers.mjs';
import {
  adminSdk,
  clearEmulators,
  closeAdminSdk,
  emulatorContext,
  listUsersStatus,
  loadFirestoreRules,
  signIn,
} from './emulator-helpers.mjs';

const { project } = emulatorContext();
const CUSTOMER_PASSWORD = 'Customer-Pass-123';
const driveRootIsRepo = existsSync(path.join(path.parse(projectRoot).root, '.git'));

let auth;
let db;

before(() => {
  ({ auth, db } = adminSdk());
});
beforeEach(() => clearEmulators());
after(() => closeAdminSdk());

/** set-admin.js --project <emulator project> ...args */
// grant / --create need --legacy (v1 ignores the claim); --list and --revoke accept it too.
const cli = (...args) => runCli(['--project', project, '--legacy', ...args]);

/** A customer as the app registers one: sign-in account plus the 7-field signup profile. */
async function registerCustomer(email, { claims, profile = true, displayName, extra = {} } = {}) {
  const created = await auth.createUser({ email, password: CUSTOMER_PASSWORD, ...(displayName ? { displayName } : {}) });
  if (claims) await auth.setCustomUserClaims(created.uid, claims);
  if (profile) {
    await db.collection('Users').doc(created.uid).set({
      firstName: 'Asha', lastName: 'Rao', email, gender: 2, age: '25-34', image: null, userId: created.uid, ...extra,
    });
  }
  return auth.getUser(created.uid);
}

/** Test setup: makes [user] a full admin (claim + role mirror) directly with the Admin SDK. */
async function makeAdmin(user) {
  await auth.setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), admin: true });
  await db.collection('Users').doc(user.uid).set({ role: 'admin' }, { merge: true });
}

async function state(uid) {
  const [user, snapshot] = await Promise.all([
    auth.getUser(uid).catch(() => null),
    db.collection('Users').doc(uid).get(),
  ]);
  return {
    user,
    claims: user?.customClaims ?? null,
    profile: snapshot.exists ? snapshot.data() : null,
    updateTime: snapshot.updateTime ?? null,
  };
}

async function auditEntries(uid) {
  const snapshot = await db.collection('AdminAuditLog').where('targetUid', '==', uid).get();
  return snapshot.docs.map((doc) => doc.data());
}

function assertNotAdmin(current) {
  assert.notEqual(current.claims?.admin, true, 'no admin claim');
  assert.notEqual(current.profile?.role, 'admin', 'no role mirror');
}

describe('grant (default command)', () => {
  test('makes a registered account an admin: claim merged, role mirror set, profile kept', async () => {
    const owner = await registerCustomer('owner@example.com', { claims: { tier: 'gold' } });
    const before = await state(owner.uid);

    const result = await cli('--email', 'Owner@Example.com');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /local emulators/);
    assert.match(result.stdout, /set Users\/\S+\.role = 'admin'/);
    assert.match(result.stdout, /keeping the existing claims: tier/);
    assert.match(result.stdout, /Done: owner@example\.com is now an admin of demo-babli-admin/);
    assert.match(result.stdout, /sign out and sign in again/);

    const now = await state(owner.uid);
    assert.deepEqual(now.claims, { tier: 'gold', admin: true });
    assert.deepEqual(now.profile, { ...before.profile, role: 'admin' });

    const audit = await auditEntries(owner.uid);
    assert.equal(audit.length, 1);
    assert.equal(audit[0].action, 'setAdminRole');
    assert.equal(audit[0].actor, 'tool/admin/set-admin.js');
    assert.equal(audit[0].actorUid, null);
    assert.deepEqual(audit[0].details, { admin: true, hadClaim: false, hadRole: false, profileCreated: false, tokensRevoked: false });
  });

  test('is idempotent: a second run changes nothing', async () => {
    const owner = await registerCustomer('owner@example.com');
    assert.equal((await cli('--email', 'owner@example.com')).code, 0);
    const first = await state(owner.uid);

    const again = await cli('--email', 'owner@example.com');
    assert.equal(again.code, 0, again.output);
    assert.match(again.stdout, /already an admin .* Nothing changed/);
    const second = await state(owner.uid);
    assert.deepEqual(second.claims, first.claims);
    assert.ok(second.updateTime.isEqual(first.updateTime), 'the profile was not written again');
    assert.equal((await auditEntries(owner.uid)).length, 1);
  });

  test('--dry-run shows the plan and changes nothing', async () => {
    const owner = await registerCustomer('owner@example.com');
    const result = await cli('--email', 'owner@example.com', '--dry-run');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /Would change \(dry run/);
    assert.match(result.stdout, /add the custom claim admin: true/);
    assertNotAdmin(await state(owner.uid));
    assert.equal((await auditEntries(owner.uid)).length, 0);
  });

  test('creates a complete profile when Users/{uid} is missing', async () => {
    const bare = await registerCustomer('bare@example.com', { profile: false });
    const named = await registerCustomer('named@example.com', { profile: false, displayName: 'Priya K Sharma' });
    for (const email of ['bare@example.com', 'named@example.com']) {
      const result = await cli('--email', email);
      assert.equal(result.code, 0, result.output);
      assert.match(result.stdout, /create Users\/\S+: a complete profile/);
    }
    assert.deepEqual((await state(bare.uid)).profile, {
      firstName: 'Store', lastName: 'Admin', email: 'bare@example.com', gender: 1, age: '', image: null, userId: bare.uid, role: 'admin',
    });
    assert.deepEqual((await state(named.uid)).profile, {
      firstName: 'Priya', lastName: 'K Sharma', email: 'named@example.com', gender: 1, age: '', image: null, userId: named.uid, role: 'admin',
    });
    assert.equal((await auditEntries(bare.uid))[0].details.profileCreated, true);
  });

  test('works with --uid', async () => {
    const owner = await registerCustomer('owner@example.com');
    const result = await cli('--uid', owner.uid);
    assert.equal(result.code, 0, result.output);
    const now = await state(owner.uid);
    assert.equal(now.claims.admin, true);
    assert.equal(now.profile.role, 'admin');
  });

  test('repairs half an admin: claim without role, role without claim', async () => {
    const claimOnly = await registerCustomer('claim.only@example.com', { claims: { admin: true } });
    const roleOnly = await registerCustomer('role.only@example.com', { extra: { role: 'admin' } });
    const first = await cli('--email', 'claim.only@example.com');
    assert.equal(first.code, 0, first.output);
    assert.doesNotMatch(first.stdout, /add the custom claim/);
    const second = await cli('--email', 'role.only@example.com');
    assert.equal(second.code, 0, second.output);
    assert.doesNotMatch(second.stdout, /\.role = 'admin'/);
    for (const user of [claimOnly, roleOnly]) {
      const now = await state(user.uid);
      assert.equal(now.claims.admin, true);
      assert.equal(now.profile.role, 'admin');
    }
  });

  test('an unknown email exits with 5', async () => {
    const result = await cli('--email', 'nobody@example.com');
    assert.equal(result.code, 5, result.output);
    assert.match(result.stderr, /No sign-in account with the email nobody@example\.com/);
    assert.match(result.stderr, /Register this email in the Babli Fashions app first/);
  });

  test('refuses disabled accounts, deleted-account tombstones and restricted profiles (exit 6)', async () => {
    const disabled = await registerCustomer('disabled@example.com');
    await auth.updateUser(disabled.uid, { disabled: true });
    const tombstone = await auth.createUser({ email: 'tomb@example.com', password: CUSTOMER_PASSWORD });
    await db.collection('Users').doc(tombstone.uid).set({
      userId: tombstone.uid, accountStatus: 'deleted', deletedAt: FieldValue.serverTimestamp(), deletedBy: 'someAdminUid',
    });
    const restricted = await registerCustomer('restricted@example.com', { extra: { accountStatus: 'restricted' } });

    for (const [email, pattern] of [
      ['disabled@example.com', /is disabled/],
      ['tomb@example.com', /tombstone/],
      ['restricted@example.com', /accountStatus "restricted"/],
    ]) {
      const result = await cli('--email', email);
      assert.equal(result.code, 6, `${email}\n${result.output}`);
      assert.match(result.stderr, pattern);
    }
    for (const uid of [disabled.uid, tombstone.uid, restricted.uid]) assertNotAdmin(await state(uid));
  });
});

describe('--create', () => {
  test('creates the account with the emulator-only test password; it signs in with an admin token', async () => {
    const password = 'Emulator-Only-Pass-42';
    const result = await runCli(['--project', project, '--email', 'new.admin@example.com', '--create', '--legacy'], {
      env: { ...process.env, SET_ADMIN_TEST_PASSWORD: password },
    });
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /Created the sign-in account new\.admin@example\.com/);
    assert.match(result.stdout, /Done: new\.admin@example\.com is now an admin/);
    assert.doesNotMatch(result.output, /Emulator-Only-Pass-42/);
    assert.doesNotMatch(result.output, /\[redacted\]/, 'the password was never even sent to the output');

    const user = await auth.getUserByEmail('new.admin@example.com');
    const now = await state(user.uid);
    assert.deepEqual(now.claims, { admin: true });
    assert.deepEqual(now.profile, {
      firstName: 'Store', lastName: 'Admin', email: 'new.admin@example.com', gender: 1, age: '', image: null, userId: user.uid, role: 'admin',
    });
    assert.equal(decodeJwtPayload(await signIn('new.admin@example.com', password)).admin, true);
  });

  test('reads the password from a terminal with hidden typing (in-process, scripted keystrokes)', async () => {
    const stdin = new FakeTTY(['Typed-Admin-Passx\u007f-2026\r', 'Typed-Admin-Pass-2026\r']);
    const stdout = captureStream();
    const stderr = captureStream();
    const env = { ...process.env };
    delete env.SET_ADMIN_TEST_PASSWORD;
    const code = await main({
      argv: ['--project', project, '--email', 'typed.admin@example.com', '--create', '--legacy'],
      env,
      stdin,
      stdout,
      stderr,
      projectRoot,
    });
    const output = `${stdout.text()}\n${stderr.text()}`;
    assert.equal(code, 0, output);
    assert.match(stderr.text(), /typing is hidden/);
    assert.match(stderr.text(), /Type the same password again/);
    assert.doesNotMatch(output, /Typed-Admin-Pass/);
    assert.deepEqual(stdin.rawModes, [true, false, true, false]);
    assert.equal(decodeJwtPayload(await signIn('typed.admin@example.com', 'Typed-Admin-Pass-2026')).admin, true);
  });

  test('a too short password exits with 7 and creates nothing', async () => {
    const result = await runCli(['--project', project, '--email', 'new.admin@example.com', '--create', '--legacy'], {
      env: { ...process.env, SET_ADMIN_TEST_PASSWORD: 'short-pass' },
    });
    assert.equal(result.code, 7, result.output);
    assert.match(result.stderr, /at least 12 characters/);
    await assert.rejects(auth.getUserByEmail('new.admin@example.com'), { code: 'auth/user-not-found' });
  });

  test('without a terminal (and without the test variable) it exits with 7 and creates nothing', async () => {
    const env = { ...process.env };
    delete env.SET_ADMIN_TEST_PASSWORD;
    const result = await runCli(['--project', project, '--email', 'new.admin@example.com', '--create', '--legacy'], { env, input: 'Piped-Password-123\n' });
    assert.equal(result.code, 7, result.output);
    assert.match(result.stderr, /not an interactive terminal/);
    assert.doesNotMatch(result.output, /Piped-Password-123/);
    await assert.rejects(auth.getUserByEmail('new.admin@example.com'), { code: 'auth/user-not-found' });
  });

  test('never takes over an existing account (exit 6); an existing admin is left as is (exit 0)', async () => {
    const existing = await registerCustomer('taken@example.com');
    const env = { ...process.env, SET_ADMIN_TEST_PASSWORD: 'Another-Password-77' };
    const refused = await runCli(['--project', project, '--email', 'taken@example.com', '--create', '--legacy'], { env });
    assert.equal(refused.code, 6, refused.output);
    assert.match(refused.stderr, /never takes over an existing account/);
    assert.match(refused.stderr, /without --create/);
    assertNotAdmin(await state(existing.uid));
    await signIn('taken@example.com', CUSTOMER_PASSWORD); // password untouched

    await makeAdmin(existing);
    const idempotent = await runCli(['--project', project, '--email', 'taken@example.com', '--create', '--legacy'], { env });
    assert.equal(idempotent.code, 0, idempotent.output);
    assert.match(idempotent.stdout, /already exists and is already an admin/);
    await signIn('taken@example.com', CUSTOMER_PASSWORD);
  });

  test('--dry-run creates nothing and does not ask for a password', async () => {
    const result = await cli('--email', 'new.admin@example.com', '--create', '--dry-run');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /create the sign-in account new\.admin@example\.com/);
    assert.doesNotMatch(result.stderr, /typing is hidden/);
    await assert.rejects(auth.getUserByEmail('new.admin@example.com'), { code: 'auth/user-not-found' });
  });
});

describe('--revoke', () => {
  test('refuses to remove the last working admin (exit 6), also in a dry run; a disabled admin does not count', async () => {
    const owner = await registerCustomer('owner@example.com');
    await makeAdmin(owner);
    const former = await registerCustomer('former@example.com');
    await makeAdmin(former);
    await auth.updateUser(former.uid, { disabled: true });

    for (const extra of [['--dry-run'], []]) {
      const result = await cli('--email', 'owner@example.com', '--revoke', ...extra);
      assert.equal(result.code, 6, result.output);
      assert.match(result.stderr, /last working admin/);
      assert.match(result.stderr, /--force/);
    }
    const now = await state(owner.uid);
    assert.equal(now.claims.admin, true);
    assert.equal(now.profile.role, 'admin');
  });

  test('removes the role mirror, the admin claim (other claims kept) and the sessions', async () => {
    const owner = await registerCustomer('owner@example.com');
    await makeAdmin(owner);
    const helper = await registerCustomer('helper@example.com', { claims: { tier: 'gold' } });
    await makeAdmin(helper);
    const before = await state(helper.uid);
    await sleep(1100); // tokensValidAfterTime has one-second resolution

    const result = await cli('--email', 'helper@example.com', '--revoke');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /keeping the other claims: tier/);
    assert.match(result.stdout, /Done: helper@example\.com is no longer an admin/);

    const now = await state(helper.uid);
    assert.deepEqual(now.claims, { tier: 'gold' });
    assert.equal(now.profile.role, undefined);
    assert.equal(now.profile.firstName, 'Asha', 'the rest of the profile is kept');
    assert.ok(new Date(now.user.tokensValidAfterTime) > new Date(before.user.tokensValidAfterTime), 'refresh tokens revoked');

    const ownerNow = await state(owner.uid);
    assert.equal(ownerNow.claims.admin, true);
    assert.equal(ownerNow.profile.role, 'admin');

    const audit = await auditEntries(helper.uid);
    assert.equal(audit.length, 1);
    assert.deepEqual(audit[0].details, { admin: false, hadClaim: true, hadRole: true, profileCreated: false, tokensRevoked: true, forced: false });
  });

  test('--force removes the last admin', async () => {
    const owner = await registerCustomer('owner@example.com');
    await makeAdmin(owner);
    const result = await cli('--email', 'owner@example.com', '--revoke', '--force');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stderr, /WARNING: --force: removing the last admin/);
    const now = await state(owner.uid);
    // Clearing claims with null leaves none (the Auth emulator reports {}, production omits the field).
    assert.deepEqual(now.claims ?? {}, {}, 'no claims left');
    assert.equal(now.profile.role, undefined);
    assert.equal((await auditEntries(owner.uid))[0].details.forced, true);
  });

  test('is idempotent: revoking a non-admin changes nothing', async () => {
    const customer = await registerCustomer('customer@example.com');
    const before = await state(customer.uid);
    const result = await cli('--email', 'customer@example.com', '--revoke');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /is not an admin .* Nothing changed/);
    const now = await state(customer.uid);
    assert.ok(now.updateTime.isEqual(before.updateTime));
    assert.equal(now.user.tokensValidAfterTime, before.user.tokensValidAfterTime);
    assert.equal((await auditEntries(customer.uid)).length, 0);
  });

  test('--uid cleans up a role mirror whose sign-in account is gone', async () => {
    await db.collection('Users').doc('orphanUid123').set({
      firstName: 'Old', lastName: 'Admin', email: 'gone@example.com', gender: 1, age: '', image: null, userId: 'orphanUid123', role: 'admin',
    });
    const result = await cli('--uid', 'orphanUid123', '--revoke');
    assert.equal(result.code, 0, result.output);
    const profile = (await db.collection('Users').doc('orphanUid123').get()).data();
    assert.equal(profile.role, undefined);
    assert.equal(profile.email, 'gone@example.com');
  });

  test('an unknown email exits with 5', async () => {
    const result = await cli('--email', 'nobody@example.com', '--revoke');
    assert.equal(result.code, 5, result.output);
    assert.match(result.stderr, /--uid/);
  });
});

describe('--list', () => {
  async function seedMixedAdmins() {
    const owner = await registerCustomer('owner@example.com');
    await makeAdmin(owner);
    await registerCustomer('claim.only@example.com', { claims: { admin: true } });
    await registerCustomer('role.only@example.com', { extra: { role: 'admin' } });
    const disabled = await registerCustomer('disabled.admin@example.com');
    await makeAdmin(disabled);
    await auth.updateUser(disabled.uid, { disabled: true });
    await registerCustomer('customer@example.com');
    await db.collection('Users').doc('orphanUid123').set({
      firstName: 'Old', lastName: 'Admin', email: 'gone@example.com', gender: 1, age: '', image: null, userId: 'orphanUid123', role: 'admin',
    });
  }

  test('--json reports every admin and every role-mirror mismatch', async () => {
    await seedMixedAdmins();
    const result = await cli('--list', '--json');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stderr, /list admins/, 'the banner goes to stderr so stdout is pure JSON');
    const report = JSON.parse(result.stdout);
    assert.equal(report.project, project);
    assert.equal(report.target, 'emulators');
    assert.equal(report.scannedAccounts, 5);
    assert.equal(report.workingAdmins, 1);
    const byEmail = Object.fromEntries(report.accounts.map((account) => [account.email, account]));
    assert.deepEqual(Object.keys(byEmail).sort(), [
      'claim.only@example.com', 'disabled.admin@example.com', 'gone@example.com', 'owner@example.com', 'role.only@example.com',
    ]);
    assert.equal(report.accounts[0].email, 'owner@example.com', 'working admins first');
    assert.deepEqual(
      Object.fromEntries(Object.entries(byEmail).map(([email, account]) => [email, account.state])),
      {
        'owner@example.com': 'ok',
        'claim.only@example.com': 'role mirror missing',
        'role.only@example.com': 'claim missing',
        'disabled.admin@example.com': 'sign-in disabled',
        'gone@example.com': 'no sign-in account',
      },
    );
    assert.equal(byEmail['gone@example.com'].signIn, 'missing');
    assert.equal(byEmail['owner@example.com'].claim, true);
    assert.equal(byEmail['owner@example.com'].role, true);
  });

  test('text output with repair hints', async () => {
    await seedMixedAdmins();
    const result = await cli('--list');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /Scanned 5 sign-in account\(s\)/);
    assert.match(result.stdout, /owner@example\.com\s+\S+\s+yes\s+yes\s+enabled/);
    assert.match(result.stdout, /1 working admin\(s\)/);
    assert.match(result.stdout, /4 account\(s\) need attention/);
    assert.match(result.stdout, /--uid orphanUid123 --revoke/);
  });

  test('pages through all sign-in accounts', async () => {
    for (let i = 0; i < 5; i += 1) {
      const user = await auth.createUser({ email: `user${i}@example.com`, password: CUSTOMER_PASSWORD });
      if (i % 2 === 0) await auth.setCustomUserClaims(user.uid, { admin: true });
      if (i === 0 || i === 2) await db.collection('Users').doc(user.uid).set({ role: 'admin', userId: user.uid });
    }
    const result = await collectAdminAccounts({ auth, db }, { pageSize: 2 });
    assert.equal(result.pages, 3);
    assert.equal(result.scannedAccounts, 5);
    assert.equal(result.accounts.length, 3);
    assert.equal(result.workingAdmins, 2);
  });

  test('an empty project says how to make the first admin', async () => {
    const result = await cli('--list');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /No account has the admin claim or the role mirror/);
  });
});

describe('project and credentials safety', () => {
  test('a --project different from the emulator project is refused (exit 3) for every command', async () => {
    const owner = await registerCustomer('owner@example.com');
    for (const args of [
      ['--email', 'owner@example.com'],
      ['--email', 'owner@example.com', '--revoke'],
      ['--email', 'new.admin@example.com', '--create'],
      ['--list'],
    ]) {
      const result = await runCli(['--project', 'demo-other-place', '--legacy', ...args], {
        env: { ...process.env, SET_ADMIN_TEST_PASSWORD: 'Emulator-Only-Pass-42' },
      });
      assert.equal(result.code, 3, `${args.join(' ')}\n${result.output}`);
      assert.match(result.stderr, /emulators were started for project "demo-babli-admin".*--project is "demo-other-place"/);
    }
    assertNotAdmin(await state(owner.uid));
    await assert.rejects(auth.getUserByEmail('new.admin@example.com'), { code: 'auth/user-not-found' });
  });

  test('warns when GOOGLE_APPLICATION_CREDENTIALS points into the project folder (or the D:\\ repository)', async () => {
    await registerCustomer('owner@example.com');
    const inside = await runCli(['--project', project, '--email', 'owner@example.com', '--dry-run', '--legacy'], {
      env: { ...process.env, GOOGLE_APPLICATION_CREDENTIALS: path.join(toolDir, 'test', 'service-account-not-a-real-key.json') },
    });
    assert.equal(inside.code, 0, inside.output);
    assert.match(inside.stderr, /WARNING: The credentials file .* is stored in an unsafe place/);
    assert.match(inside.stderr, /inside the project folder/);
    if (driveRootIsRepo) assert.match(inside.stderr, /inside the git working tree/);

    const outside = await runCli(['--project', project, '--email', 'owner@example.com', '--dry-run', '--legacy'], {
      env: { ...process.env, GOOGLE_APPLICATION_CREDENTIALS: path.join(os.tmpdir(), 'service-account-not-a-real-key.json') },
    });
    assert.equal(outside.code, 0, outside.output);
    assert.doesNotMatch(outside.stderr, /unsafe place/);
  });
});

describe('with the real firestore.rules', () => {
  test('an admin made by the tool passes the rules after signing in again; --revoke ends it at once', async () => {
    await loadFirestoreRules(readFileSync(path.join(projectRoot, 'firestore.rules'), 'utf8'));
    await registerCustomer('owner@example.com');
    const customerToken = await signIn('owner@example.com', CUSTOMER_PASSWORD);
    assert.equal(await listUsersStatus(customerToken), 403, 'a customer cannot list Users');

    assert.equal((await cli('--email', 'owner@example.com')).code, 0);
    assert.equal(await listUsersStatus(customerToken), 403, 'the old token has no admin claim: the owner has to sign in again');
    const adminToken = await signIn('owner@example.com', CUSTOMER_PASSWORD);
    assert.equal(decodeJwtPayload(adminToken).admin, true);
    assert.equal(await listUsersStatus(adminToken), 200, 'claim + role mirror: admin under the rules');

    const second = await registerCustomer('second@example.com');
    await makeAdmin(second);
    assert.equal((await cli('--email', 'owner@example.com', '--revoke')).code, 0);
    assert.equal(decodeJwtPayload(adminToken).admin, true, 'the old token still carries the claim...');
    assert.equal(await listUsersStatus(adminToken), 403, '...but without the role mirror the rules deny at once');
  });
});
