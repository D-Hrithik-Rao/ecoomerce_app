// Pure parts of the migration: planning (order stamping, id clashes, admins),
// verification, arguments, the account import plan, the backup location
// check and the purge age check. No emulator or network needed.

import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { describe, test } from 'node:test';

import { CliError, ExitCode, redact } from '../../../admin/src/errors.js';
import { Timestamp } from '../../../admin/src/sdk.js';
import { makeTempDir, removeDir } from '../../../admin/test/helpers.mjs';
import { parseMigrateArgs } from '../../src/args.js';
import { REDACTED_HASH, importRecord, planAuthImport, scryptHashOption, unusableHashUsers } from '../../src/auth-import.js';
import { checkBackupRoot, writeBackup } from '../../src/backup.js';
import { ensureTenantExists, makeRunId } from '../../src/migrate.js';
import {
  assignOrderIds, classifyLegacyAdmins, resolveOrderStage, copiedPaths, migratedAudit, migratedOrder, planCopy, sourceCounts, verifyPlanned,
} from '../../src/plan.js';
import { eligibleRun } from '../../src/purge.js';

const projectRoot = path.resolve(import.meta.dirname, '..', '..', '..', '..');

function source(overrides = {}) {
  return {
    flat: {
      Categories: [{ id: 'men', data: { categoryId: 'men', title: 'Men', image: '' } }],
      Products: [{ id: 'p1', data: { productId: 'p1', title: 'Tee' } }],
      Banners: [],
      OrderAudits: [{ id: 'o1', data: { orderPath: 'Users/u1/Orders/o1' } }],
      AdminAuditLog: [{ id: 'a1', data: { action: 'setAdminRole' } }],
    },
    users: [
      { id: 'u1', data: { firstName: 'Asha', lastName: 'Rao', email: 'asha@example.com', role: 'admin' } },
      { id: 'u2', data: { firstName: 'Ravi', lastName: 'K', email: 'ravi@example.com' } },
    ],
    carts: [{ uid: 'u2', id: 'c1', data: { productId: 'p1' } }],
    favorites: [{ uid: 'u2', id: 'p1', data: { productId: 'p1' } }],
    orders: [
      { uid: 'u1', id: 'o1', data: { totalPrice: 100 } },
      { uid: 'u2', id: 'o2', data: { totalPrice: 200, userId: 'u2', shippingFee: 0 } },
    ],
    ...overrides,
  };
}

describe('planning', () => {
  test('orders get userId, businessId, paymentMethod cod, shippingFee 99 and codCharge 0 when missing', () => {
    assert.deepEqual(migratedOrder({ totalPrice: 5 }, 'u1'), {
      totalPrice: 5, userId: 'u1', businessId: 'babli', paymentMethod: 'cod', shippingFee: 99, codCharge: 0, status: 'placed',
    });
    const kept = migratedOrder({ userId: 'other', shippingFee: 0, paymentMethod: 'cod', codCharge: 10 }, 'u1');
    assert.equal(kept.userId, 'u1', 'the owner always comes from the legacy path (tools-10)');
    assert.equal(kept.shippingFee, 0);
    assert.equal(kept.codCharge, 10);
  });

  test('legacy orders get the status OrderStageFlow.resolve shows (dashboard counts by status)', () => {
    const step = (title, done) => ({ title, done, createdDate: null });
    const timeline = [step('Order Placed', true), step('Order Confirmed', true), step('Shipped', true), step('Delivered', false)];
    assert.equal(migratedOrder({ orderStatus: timeline }, 'u1').status, 'shipped');
    assert.equal(migratedOrder({ orderStatus: [...timeline, step('Cancelled', true)] }, 'u1').status, 'cancelled');
    assert.equal(migratedOrder({ status: 'delivered', orderStatus: timeline }, 'u1').status, 'delivered', 'a valid status is kept');
    assert.equal(migratedOrder({ status: 'weird', orderStatus: timeline }, 'u1').status, 'shipped', 'an invalid status is replaced');
    assert.equal(migratedOrder({}, 'u1').status, 'placed');
    // Same title matching as stageForTitle: processing = confirmed, undone steps ignored, unknown titles skipped.
    assert.equal(resolveOrderStage(undefined, [step('Processing', true), step('Shipped', false), step('Packed', true)]), 'confirmed');
    assert.equal(resolveOrderStage(null, 'not a list'), 'placed');
    assert.equal(resolveOrderStage(undefined, [null, step('Order Placed', true)]), 'placed');
  });

  test('order id clash between users: smallest uid keeps the id, others become {oid}_{uid}', () => {
    const orders = [{ uid: 'uB', id: 'o1', data: {} }, { uid: 'uA', id: 'o1', data: {} }, { uid: 'uA', id: 'o2', data: {} }];
    const { targetIds, renamed } = assignOrderIds(orders);
    assert.equal(targetIds.get('uA/o1'), 'o1');
    assert.equal(targetIds.get('uB/o1'), 'o1_uB');
    assert.equal(targetIds.get('uA/o2'), 'o2');
    assert.deepEqual(renamed, [{ orderId: 'o1', uid: 'uB', targetId: 'o1_uB', keptBy: 'uA' }]);
  });

  test('an earlier run decides who keeps a clashing id', () => {
    const orders = [{ uid: 'uB', id: 'o1', data: {} }, { uid: 'uA', id: 'o1', data: {} }];
    const { targetIds } = assignOrderIds(orders, new Map([['o1', 'uB']]));
    assert.equal(targetIds.get('uB/o1'), 'o1');
    assert.equal(targetIds.get('uA/o1'), 'o1_uA');
  });

  const legacyAdmins = new Set(['u1']);

  test('planCopy: same ids, business paths, AuditLog, admins registry', () => {
    const plan = planCopy(source(), { legacyAdmins });
    const paths = plan.items.map((item) => item.path);
    for (const expected of [
      'Businesses/babli/Categories/men', 'Businesses/babli/Products/p1', 'Businesses/babli/OrderAudits/o1',
      'Businesses/babli/AuditLog/a1', 'Businesses/babli/Users/u1', 'Businesses/babli/Users/u2/Cart/c1',
      'Businesses/babli/Users/u2/Favorites/p1', 'Businesses/babli/Orders/o1', 'Businesses/babli/Orders/o2', 'Businesses/babli/Admins/u1',
    ]) assert.ok(paths.includes(expected), expected);
    assert.equal(paths.filter((p) => p.startsWith('Businesses/babli/Admins/')).length, 1);
    const admin = plan.items.find((item) => item.path === 'Businesses/babli/Admins/u1');
    assert.deepEqual(admin.data, { uid: 'u1', email: 'asha@example.com', name: 'Asha Rao', keyId: 'migrated', status: 'active' });
    assert.equal(admin.kind, 'ifAbsent', 'never merged over a key-activated record (tools-9)');
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u1').data.role, 'admin');
    assert.deepEqual(plan.expected['Businesses/babli/Orders'], 2);
  });

  test('--admin-email makes an existing customer admin, or creates the profile', () => {
    const plan = planCopy(source(), { legacyAdmins, extraAdmins: new Map([['u2', { email: 'ravi@example.com' }], ['u9', { email: 'new@example.com', displayName: 'New Boss' }]]) });
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u2').data.role, 'admin');
    const created = plan.items.find((item) => item.path === 'Businesses/babli/Users/u9').data;
    assert.equal(created.role, 'admin');
    assert.equal(created.firstName, 'New');
    assert.deepEqual(plan.admins.map((a) => [a.uid, a.source]), [['u1', 'existing admin'], ['u2', '--admin-email'], ['u9', '--admin-email']]);
  });

  test('OrderAudits point at the migrated order (clash renames included); other orderPaths are kept', () => {
    const targetIds = new Map([['u1/o1', 'o1'], ['u3/o1', 'o1_u3']]);
    assert.deepEqual(migratedAudit({ orderPath: 'Users/u1/Orders/o1', ok: true }, targetIds), { orderPath: 'Businesses/babli/Orders/o1', ok: true });
    assert.equal(migratedAudit({ orderPath: 'Users/u3/Orders/o1' }, targetIds).orderPath, 'Businesses/babli/Orders/o1_u3');
    assert.equal(migratedAudit({ orderPath: 'Users/u9/Orders/o7' }, targetIds).orderPath, 'Businesses/babli/Orders/o7', 'an order no longer in the source keeps its id');
    for (const data of [{ orderPath: 'Businesses/babli/Orders/o1' }, { orderPath: 'weird' }, { ok: true }]) {
      assert.deepEqual(migratedAudit(data, targetIds), data);
    }
    const plan = planCopy(source());
    assert.deepEqual(plan.items.find((item) => item.path === 'Businesses/babli/OrderAudits/o1').data, { orderPath: 'Businesses/babli/Orders/o1' });
  });

  test('re-run: the role of an existing target profile is never changed (a removed admin stays removed)', () => {
    const existingUsers = new Map([['u1', { role: '' }], ['u2', { role: 'admin' }]]);
    const plan = planCopy(source(), { legacyAdmins, existingUsers, extraAdmins: new Map([['u2', { email: 'ravi@example.com' }]]) });
    const u1 = plan.items.find((item) => item.path === 'Businesses/babli/Users/u1').data;
    assert.equal(u1.role, '', 'the source role admin does not come back');
    assert.equal(u1.firstName, 'Asha', 'the other fields are still copied');
    assert.equal(plan.items.some((item) => item.path === 'Businesses/babli/Admins/u1'), false, 'no registry entry for a removed admin');
    assert.deepEqual(plan.rolesKept, [{ uid: 'u1', role: '', reason: 'existing profile (roles are never changed by a re-run)' }]);
    // An admin activated in the new app keeps role admin although the source has none.
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u2').data.role, 'admin');

    // A target without a role field gets none, even when the source or --admin-email says admin.
    const noRole = planCopy(source(), { legacyAdmins, existingUsers: new Map([['u1', { role: undefined }]]) });
    assert.equal('role' in noRole.items.find((item) => item.path === 'Businesses/babli/Users/u1').data, false);
    assert.deepEqual(noRole.admins, []);
  });

  test("admins whose Admins/{uid} is 'removed' get no registry entry and no admin role", () => {
    const plan = planCopy(source(), { legacyAdmins, removedAdmins: new Set(['u1']) });
    assert.equal(plan.items.some((item) => item.path === 'Businesses/babli/Admins/u1'), false);
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u1').data.role, '');
    assert.deepEqual(plan.admins, []);
    assert.deepEqual(plan.rolesKept.map((kept) => [kept.uid, kept.reason]), [['u1', 'removed admin']]);
    // Without existing targets nothing changes: a first run still migrates the admin.
    assert.equal(planCopy(source(), { legacyAdmins }).items.some((item) => item.path === 'Businesses/babli/Admins/u1'), true);
  });

  test("a legacy role 'admin' without the admin claim is not made an admin (tools-1)", () => {
    const plan = planCopy(source());
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u1').data.role, '', 'copied, but not as an admin');
    assert.equal(plan.items.some((item) => item.path === 'Businesses/babli/Admins/u1'), false);
    assert.deepEqual(plan.admins, []);
    // --admin-email still makes it an admin on purpose.
    const named = planCopy(source(), { extraAdmins: new Map([['u1', { email: 'asha@example.com' }]]) });
    assert.deepEqual(named.admins.map((a) => [a.uid, a.source]), [['u1', '--admin-email']]);
  });

  test('legacy admins need the claim AND the role AND an enabled sign-in; the rest is reported', () => {
    const users = [
      { id: 'real', data: { role: 'admin' } },
      { id: 'roleOnly', data: { role: 'admin', email: 'r@example.com' } },
      { id: 'disabled', data: { role: 'admin' } },
      { id: 'gone', data: { role: 'admin', email: 'g@example.com' } },
      { id: 'shopper', data: {} },
    ];
    const accounts = new Map([
      ['real', { uid: 'real', email: 'a@example.com', customClaims: { admin: true } }],
      ['roleOnly', { uid: 'roleOnly', email: 'r@example.com', customClaims: { admin: false } }],
      ['disabled', { uid: 'disabled', email: 'd@example.com', disabled: true, customClaims: { admin: true } }],
      ['shopper', { uid: 'shopper', email: 's@example.com' }],
      ['claimOnly', { uid: 'claimOnly', email: 'c@example.com', customClaims: { admin: true } }],
    ]);
    const result = classifyLegacyAdmins(users, accounts);
    assert.deepEqual([...result.admins], ['real']);
    assert.deepEqual(result.roleOnly.map((entry) => [entry.uid, entry.reason]), [
      ['disabled', 'sign-in disabled'], ['gone', 'no sign-in account'], ['roleOnly', 'no admin claim'],
    ]);
    assert.deepEqual(result.claimOnly, [{ uid: 'claimOnly', email: 'c@example.com' }]);
  });

  test('a Super Admin on the project pool is never made an admin of a new profile (tools-5)', () => {
    const plan = planCopy(source(), { legacyAdmins, blockedAdmins: new Set(['u1']) });
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Users/u1').data.role, '');
    assert.equal(plan.items.some((item) => item.path === 'Businesses/babli/Admins/u1'), false);
    assert.match(plan.rolesKept[0].reason, /Super Admin/);
  });

  test('an order whose stored userId differs from its path owner is reported (tools-10)', () => {
    const data = source();
    data.orders.push({ uid: 'u1', id: 'o9', data: { userId: 'u2', totalPrice: 1 } });
    const plan = planCopy(data);
    assert.equal(plan.items.find((item) => item.path === 'Businesses/babli/Orders/o9').data.userId, 'u1');
    assert.deepEqual(plan.ownerFixed, [{ orderId: 'o9', uid: 'u1', storedUserId: 'u2', targetId: 'o9' }]);
  });

  test('source counts', () => {
    assert.deepEqual(sourceCounts(source()), {
      Categories: 1, Products: 1, Banners: 0, OrderAudits: 1, AdminAuditLog: 1, Users: 2,
      'Users/*/Cart': 1, 'Users/*/Favorites': 1, 'Users/*/Orders': 2,
    });
  });

  test('verification fails on a missing copy or a count mismatch', () => {
    const planned = [
      { kind: 'copy', label: 'X', status: 'identical' },
      { kind: 'copy', label: 'X', status: 'different' },
      { kind: 'bootstrap', label: 'Y', status: 'missing' },
    ];
    assert.equal(verifyPlanned(planned, { X: 2 }).ok, true);
    assert.equal(verifyPlanned(planned, { X: 3 }).ok, false);
    assert.equal(verifyPlanned([...planned, { kind: 'copy', label: 'X', status: 'missing' }], { X: 3 }).ok, false);
  });

  test('a copy deleted in the new app after an earlier run is not missing (tools-2)', () => {
    const planned = [
      { kind: 'copy', label: 'X', status: 'identical', path: 'X/a' },
      { kind: 'copy', label: 'X', status: 'deleted', path: 'X/b' },
      { kind: 'copy', label: 'X', status: 'missing', path: 'X/c' },
    ];
    assert.equal(verifyPlanned(planned.slice(0, 2), { X: 2 }).ok, true);
    assert.equal(verifyPlanned(planned.slice(0, 2), { X: 2 }).byLabel.X.deleted, 1);
    assert.equal(verifyPlanned(planned, { X: 3 }).ok, false);
    assert.deepEqual(copiedPaths(planned), ['X/a', 'X/b'], 'the ledger keeps deleted copies, not missing ones');
  });
});

describe('arguments', () => {
  const base = ['--project', 'demo-x1'];

  test('dry run by default; --apply writes', () => {
    assert.equal(parseMigrateArgs(base).dryRun, true);
    assert.equal(parseMigrateArgs([...base, '--dry-run']).dryRun, true);
    assert.equal(parseMigrateArgs([...base, '--apply']).dryRun, false);
    assert.equal(parseMigrateArgs(base).tenantId, '');
    assert.equal(parseMigrateArgs(['purge-legacy', ...base]).minAgeDays, 30);
    assert.equal(parseMigrateArgs(base).switchTenant, false);
    assert.equal(parseMigrateArgs([...base, '--tenant-id', 't1', '--switch-tenant']).switchTenant, true);
  });

  test('repeatable --admin-email, hash parameters together and only with a tenant', () => {
    const args = parseMigrateArgs([...base, '--admin-email', 'A@b.co', '--admin-email', 'c@d.co', '--admin-email', 'a@b.co']);
    assert.deepEqual(args.adminEmails, ['a@b.co', 'c@d.co']);
    const hashed = parseMigrateArgs([...base, '--tenant-id', 'babli-x1', '--hash-key', 'c2VjcmV0LWtleQ==', '--salt-separator', 'Bw==', '--rounds', '8', '--mem-cost', '14']);
    assert.deepEqual(hashed.hash, { key: 'c2VjcmV0LWtleQ==', saltSeparator: 'Bw==', rounds: 8, memoryCost: 14 });
    assert.equal(redact('key c2VjcmV0LWtleQ== here'), 'key [redacted] here', 'the hash key is masked in all output');
  });

  test('refusals', () => {
    const refuse = (argv, pattern) => assert.throws(() => parseMigrateArgs(argv), (error) => error instanceof CliError
      && error.exitCode === ExitCode.USAGE && pattern.test(error.message));
    refuse([], /--project is required/);
    refuse([...base, '--apply', '--dry-run'], /not both/);
    refuse([...base, '--tenant-id', 't1', '--hash-key', 'abc'], /go together/);
    refuse([...base, '--hash-key', 'a', '--salt-separator', 'b', '--rounds', '8', '--mem-cost', '14'], /only used when .*--tenant-id/);
    refuse([...base, '--tenant-id', 't1', '--hash-key', 'a', '--salt-separator', 'b', '--rounds', '9', '--mem-cost', '14'], /--rounds must be/);
    refuse(['purge-legacy', ...base, '--force'], /only works with the migration/);
    refuse(['purge-legacy', ...base, '--switch-tenant'], /only works with the migration/);
    refuse([...base, '--min-age-days', '3'], /only works with purge-legacy/);
    refuse(['wipe', ...base], /Unknown command/);
    refuse([...base, '--admin-email', 'nope'], /not a valid email/);
  });
});

describe('account import plan', () => {
  const users = [
    { uid: 'sa', email: 'boss@example.com', providerData: [{ providerId: 'password', uid: 'boss@example.com' }], passwordHash: 'aGFzaA==', passwordSalt: 'c2FsdA==' },
    { uid: 'u1', email: 'a@example.com', providerData: [{ providerId: 'password', uid: 'a@example.com' }], passwordHash: 'aGFzaA==', passwordSalt: 'c2FsdA==', metadata: { creationTime: 'Mon, 01 Jan 2024 00:00:00 GMT' } },
    { uid: 'u2', email: 'g@example.com', providerData: [{ providerId: 'google.com', uid: 'g-123', email: 'g@example.com' }] },
    { uid: 'u3', email: 'b@example.com', providerData: [{ providerId: 'password', uid: 'b@example.com' }], passwordHash: 'aGFzaA==', passwordSalt: 'c2FsdA==' },
  ];

  test('Super Admins stay at project level; existing tenant accounts are skipped; password users listed for reset without hash', () => {
    const plan = planAuthImport(users, { excludeUids: new Set(['sa']), existingInTenant: new Set(['u3']) });
    assert.deepEqual(plan.toImport.map((u) => u.uid), ['u1', 'u2']);
    assert.deepEqual(plan.excluded.map((u) => u.uid), ['sa']);
    assert.deepEqual(plan.alreadyInTenant, ['u3']);
    assert.deepEqual(plan.needReset.map((u) => u.uid), ['u1']);
    const withHash = planAuthImport(users, { excludeUids: new Set(['sa']), withHash: true, existingInTenant: new Set(['u3']) });
    assert.deepEqual(withHash.toImport.map((u) => u.uid), ['u1', 'u2']);
    assert.deepEqual(withHash.needReset, []);
  });

  test('accounts already in the tenant are never imported again, even with force (tools-7)', () => {
    const plan = planAuthImport(users, { excludeUids: new Set(['sa']), existingInTenant: new Set(['u1', 'u3']), force: true });
    assert.deepEqual(plan.toImport.map((u) => u.uid), ['u2']);
    assert.deepEqual(plan.alreadyInTenant, ['u1', 'u3']);
  });

  test('a redacted password hash is never imported as a hash (tools-8)', () => {
    const redacted = {
      uid: 'r1', email: 'r@example.com', providerData: [{ providerId: 'password', uid: 'r@example.com' }], passwordHash: REDACTED_HASH, passwordSalt: REDACTED_HASH,
    };
    const record = importRecord(redacted, { withHash: true });
    assert.equal(record.passwordHash, undefined);
    assert.equal(record.passwordSalt, undefined);
    const plan = planAuthImport([redacted, users[1]], { withHash: true });
    assert.deepEqual(plan.needReset.map((u) => u.uid), ['r1'], 'listed for a password reset instead');
    assert.deepEqual(unusableHashUsers([redacted, users[1], users[2]]).map((u) => u.uid), ['r1']);
    assert.deepEqual(unusableHashUsers([{ ...users[1], passwordSalt: '' }]).map((u) => u.uid), ['u1'], 'a missing salt is not usable either');
  });

  test('import records keep the uid and carry the hash only when asked', () => {
    const plain = importRecord(users[1], { withHash: false });
    assert.equal(plain.uid, 'u1');
    assert.equal(plain.passwordHash, undefined);
    assert.equal(plain.providerData, undefined, 'the password provider is implied, not imported');
    assert.deepEqual(plain.metadata, { creationTime: 'Mon, 01 Jan 2024 00:00:00 GMT' });
    const hashed = importRecord(users[1], { withHash: true });
    assert.equal(hashed.passwordHash.toString(), 'hash');
    assert.equal(hashed.passwordSalt.toString(), 'salt');
    assert.deepEqual(importRecord(users[2], { withHash: true }).providerData, [{ uid: 'g-123', providerId: 'google.com', email: 'g@example.com' }]);
    const option = scryptHashOption({ key: 'a2V5', saltSeparator: 'Bw==', rounds: 8, memoryCost: 14 });
    assert.equal(option.hash.algorithm, 'SCRYPT');
    assert.equal(option.hash.key.toString(), 'key');
  });
});

describe('backup', () => {
  test('refuses a folder inside the project or a git working tree', () => {
    assert.throws(() => checkBackupRoot(path.join(projectRoot, 'backups'), { projectRoot }), /inside the project folder/);
    assert.throws(() => checkBackupRoot(path.join(os.tmpdir(), 'x'), { projectRoot, exists: (p) => p.endsWith(`${path.sep}.git`) }), /git working tree/);
  });

  test('writes one JSON file per collection with typed values and a manifest', () => {
    const root = makeTempDir('migrate-backup-test-');
    try {
      const data = source();
      data.flat.Products[0].data.createdDate = Timestamp.fromMillis(0);
      const dir = writeBackup({ root: checkBackupRoot(root, { projectRoot }), project: 'demo-x1', runId: 'r1', source: data, purpose: 'test' });
      assert.ok(existsSync(path.join(dir, 'Users_Orders.json')));
      const products = JSON.parse(readFileSync(path.join(dir, 'Products.json'), 'utf8'));
      assert.equal(products[0].data.createdDate.__type, 'timestamp');
      const manifest = JSON.parse(readFileSync(path.join(dir, 'manifest.json'), 'utf8'));
      assert.equal(manifest.counts.Users, 2);
    } finally {
      removeDir(root);
    }
  });
});

describe('purge age check and run ids', () => {
  const run = (id, daysAgo, extra = {}) => ({
    id, data: { kind: 'migrate', status: 'success', finishedAt: Timestamp.fromMillis(Date.parse('2026-11-06T00:00:00Z') - daysAgo * 86_400_000), ...extra },
  });
  const now = new Date('2026-11-06T00:00:00Z');

  test('needs a successful migrate run at least N days old', () => {
    assert.equal(eligibleRun([], { now, minAgeDays: 30 }).latest, null);
    assert.equal(eligibleRun([run('r1', 10)], { now, minAgeDays: 30 }).eligible, null);
    assert.equal(eligibleRun([run('r1', 31), run('r2', 2)], { now, minAgeDays: 30 }).eligible.id, 'r1');
    assert.equal(eligibleRun([run('r1', 40, { kind: 'purge' })], { now, minAgeDays: 30 }).latest, null);
    assert.equal(eligibleRun([run('r1', 40, { status: 'mismatch' })], { now, minAgeDays: 30 }).latest, null);
    assert.equal(eligibleRun([run('r1', 0)], { now, minAgeDays: 0 }).eligible.id, 'r1');
  });

  test('run ids sort by time', () => {
    assert.match(makeRunId(new Date('2026-11-06T14:22:33Z')), /^20261106-142233-[0-9a-f]{4}$/);
  });
});

describe('tenant check', () => {
  const authWith = (getTenant) => ({ tenantManager: () => ({ getTenant }) });

  test('an unknown tenant is refused; Identity Platform errors are explained', async () => {
    await ensureTenantExists(authWith(async () => ({ tenantId: 't1' })), 't1');
    const notFound = Object.assign(new Error('TENANT_NOT_FOUND'), { code: 'auth/tenant-not-found' });
    await assert.rejects(ensureTenantExists(authWith(async () => { throw notFound; }), 'nope-1'),
      (error) => error.exitCode === ExitCode.REFUSED && /does not exist/.test(error.message) && /tenant create babli/.test(error.hint));
    const disabled = new Error('Multi-tenancy is not enabled for this project.');
    await assert.rejects(ensureTenantExists(authWith(async () => { throw disabled; }), 't1'),
      (error) => error.exitCode === ExitCode.REFUSED && /multi-tenancy is not enabled/.test(error.message));
  });
});
