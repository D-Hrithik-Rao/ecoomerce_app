// migrate.js against the local Auth + Firestore emulators (demo- project).
// Run with: npm run test:emulators (in tool/migrate_tenant).

import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { after, afterEach, before, beforeEach, describe, test } from 'node:test';

import { adminScript, makeTempDir, removeDir, runCli } from '../../../admin/test/helpers.mjs';
import { adminSdk, clearEmulators, closeAdminSdk, emulatorContext } from '../../../admin/test/emulator/emulator-helpers.mjs';
import { Timestamp } from '../../../admin/src/sdk.js';

const { project } = emulatorContext();
const migrateScript = path.resolve(import.meta.dirname, '..', '..', 'migrate.js');
const PASSWORD = 'Customer-Pass-123';

let auth;
let db;
let backupRoot;

async function clearTenants() {
  const manager = auth.tenantManager();
  const page = await manager.listTenants(100);
  for (const tenant of page.tenants) await manager.deleteTenant(tenant.tenantId);
}

before(() => {
  ({ auth, db } = adminSdk());
});
beforeEach(async () => {
  await clearEmulators();
  await clearTenants();
  backupRoot = makeTempDir('migrate-emulator-backup-');
});
afterEach(() => removeDir(backupRoot));
after(() => closeAdminSdk());

/** node migrate.js <args> --project <emulator project> --backup-dir <temp> */
const migrate = (...args) => runCli([...args, '--project', project, '--backup-dir', backupRoot], { script: migrateScript, timeoutMs: 180_000 });
/** node ../admin/admin.js <args> --project <emulator project> */
const adminCli = (...args) => runCli([...args, '--project', project], { script: adminScript, timeoutMs: 180_000 });

const T0 = Timestamp.fromMillis(Date.parse('2026-10-01T10:00:00Z'));

/**
 * Today's single-store data: 3 customers (u1 a real legacy admin: claim AND
 * role, as the old rules required), a clashing order id o1 (u2 and u3).
 */
async function seedLegacy() {
  for (const [uid, email] of [['u1', 'owner@example.com'], ['u2', 'ravi@example.com'], ['u3', 'meena@example.com']]) {
    await auth.createUser({ uid, email, password: PASSWORD });
  }
  await auth.setCustomUserClaims('u1', { admin: true });
  const set = (p, data) => db.doc(p).set(data);
  await set('Users/u1', { firstName: 'Asha', lastName: 'Rao', email: 'owner@example.com', gender: 2, age: '25-34', image: null, userId: 'u1', role: 'admin' });
  await set('Users/u2', { firstName: 'Ravi', lastName: 'K', email: 'ravi@example.com', gender: 1, age: '18-24', image: null, userId: 'u2' });
  await set('Users/u3', { firstName: 'Meena', lastName: 'S', email: 'meena@example.com', gender: 2, age: '35-44', image: null, userId: 'u3' });
  await set('Users/u2/Cart/c1', { productId: 'p1', productQuantity: 1, createdDate: T0 });
  await set('Users/u2/Favorites/p1', { productId: 'p1', title: 'Tee' });
  await set('Users/u2/Orders/o1', { products: [{ productId: 'p1' }], createdDate: T0, itemCount: 1, totalPrice: 699, shippingAddress: 'A', code: 'BBL-1', status: 'placed' });
  await set('Users/u3/Orders/o1', { products: [{ productId: 'p2' }], createdDate: T0, itemCount: 1, totalPrice: 3499, shippingAddress: 'B', code: 'BBL-1', status: 'placed' });
  await set('Users/u3/Orders/o2', { products: [], createdDate: T0, itemCount: 0, totalPrice: 10, shippingAddress: 'C', userId: 'u3', shippingFee: 0 });
  await set('Categories/men', { categoryId: 'men', title: 'Men', image: '' });
  await set('Products/p1', { productId: 'p1', title: 'Tee', categoryId: 'men', price: 999, discountedPrice: 699, createdDate: T0, sizes: ['M'], colors: [] });
  await set('Products/p2', { productId: 'p2', title: 'Jacket', categoryId: 'men', price: 3499, discountedPrice: 0, createdDate: T0, sizes: ['L'], colors: [] });
  await set('Banners/b1', { bannerId: 'b1', title: 'Sale', subtitle: '', buttonText: '', image: 'https://x/y.png', categoryId: 'men', active: true, order: 0 });
  await set('OrderAudits/o1', { orderPath: 'Users/u2/Orders/o1', ok: true });
  await set('AdminAuditLog/a1', { action: 'setAdminRole', targetUid: 'u1', createdAt: T0 });
}

const data = async (p) => {
  const snapshot = await db.doc(p).get();
  return snapshot.exists ? snapshot.data() : null;
};
const size = async (p) => (await db.collection(p).get()).size;

async function migrationRuns(kind = 'migrate') {
  const snapshot = await db.collection('MigrationRuns').get();
  return snapshot.docs.map((doc) => doc.data()).filter((run) => run.kind === kind);
}

describe('migrate', () => {
  test('dry run (default): backup and plan, nothing written to Firebase', async () => {
    await seedLegacy();
    const result = await migrate();
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /dry run/i);
    assert.match(result.stdout, /Users\/u3\/Orders\/o1 -> Businesses\/babli\/Orders\/o1_u3 \(the id stays with u2\)/);
    const backupDir = /Backup written to (.+)/.exec(result.stdout)?.[1]?.trim();
    assert.ok(backupDir && existsSync(path.join(backupDir, 'Users_Orders.json')), 'backup folder with JSON files');
    assert.ok(backupDir.startsWith(backupRoot));
    assert.equal(await size('Businesses'), 0);
    assert.equal(await size('MigrationRuns'), 0);
    assert.equal(await size('Tenants'), 0);
  });

  test('--apply copies everything into Businesses/babli, keeps the source, and records a successful run', async () => {
    await seedLegacy();
    const result = await migrate('--apply');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /Done: migration run \S+ succeeded/);

    const business = await data('Businesses/babli');
    assert.equal(business.name, 'Babli Fashions');
    assert.equal(business.status, 'active');
    assert.equal(business.lockMode, '');
    assert.equal(business.tenantId, '');
    assert.equal(business.amc.state, 'none');
    assert.deepEqual(await data('Tenants/_default'), { businessId: 'babli' });
    assert.equal((await data('Businesses/babli/Public/profile')).name, 'Babli Fashions');
    assert.equal((await data('Businesses/babli/Settings/store')).shippingFee, 99);
    assert.equal((await data('Businesses/babli/Settings/store')).freeShippingAbove, null);
    const cod = await data('Businesses/babli/Integrations/cod');
    assert.deepEqual([cod.allowed, cod.enabled, cod.keysManagedBy, cod.settings], [true, true, 'admin', { extraCharge: 0, maxOrderValue: null }]);
    assert.equal(await size('IntegrationCatalog'), 4);
    assert.equal((await data('IntegrationCatalog/razorpay')).status, 'coming_soon');
    assert.equal((await data('PlatformSettings/branding')).platformName, 'Your Platform');
    assert.deepEqual((await data('PlatformSettings/defaults')).reminderDaysBefore, [30, 15, 7, 1, 0]);

    // Identical copies with the same ids.
    assert.deepEqual(await data('Businesses/babli/Products/p1'), await data('Products/p1'));
    assert.deepEqual(await data('Businesses/babli/Users/u2'), await data('Users/u2'));
    assert.deepEqual(await data('Businesses/babli/Users/u2/Cart/c1'), await data('Users/u2/Cart/c1'));
    assert.deepEqual(await data('Businesses/babli/Users/u2/Favorites/p1'), await data('Users/u2/Favorites/p1'));
    assert.deepEqual(await data('Businesses/babli/OrderAudits/o1'), { ...(await data('OrderAudits/o1')), orderPath: 'Businesses/babli/Orders/o1' },
      'the audit points at the migrated order');
    assert.deepEqual(await data('Businesses/babli/AuditLog/a1'), await data('AdminAuditLog/a1'));
    assert.equal(await size('Businesses/babli/Banners'), 1);

    // Orders: stamped, clash renamed.
    const o1 = await data('Businesses/babli/Orders/o1');
    assert.deepEqual({ ...o1 }, { ...(await data('Users/u2/Orders/o1')), userId: 'u2', businessId: 'babli', paymentMethod: 'cod', shippingFee: 99, codCharge: 0 });
    assert.equal((await data('Businesses/babli/Orders/o1_u3')).userId, 'u3');
    assert.equal((await data('Businesses/babli/Orders/o1_u3')).totalPrice, 3499);
    assert.equal((await data('Businesses/babli/Orders/o2')).shippingFee, 0, 'an existing shippingFee is kept');
    assert.equal(await size('Businesses/babli/Orders'), 3);

    // Admins.
    assert.equal((await data('Businesses/babli/Users/u1')).role, 'admin');
    const registry = await data('Businesses/babli/Admins/u1');
    assert.deepEqual([registry.uid, registry.email, registry.keyId, registry.status], ['u1', 'owner@example.com', 'migrated', 'active']);
    assert.ok(registry.activatedAt);
    assert.equal(await size('Businesses/babli/Admins'), 1);

    // Source untouched.
    assert.equal(await size('Products'), 2);
    assert.equal(await size('Users/u3/Orders'), 2);

    // Run record and verification.
    const [run] = await migrationRuns();
    assert.equal(run.status, 'success');
    assert.equal(run.businessId, 'babli');
    assert.equal(run.sourceCounts['Users/*/Orders'], 3);
    assert.deepEqual(run.renamedOrders, [{ orderId: 'o1', uid: 'u3', targetId: 'o1_u3', keptBy: 'u2' }]);
    for (const [label, row] of Object.entries(run.verification)) {
      assert.equal(row.missing, 0, label);
      assert.equal(row.source, row.target, label);
    }
    assert.equal(run.verification['Businesses/babli/Orders'].source, 3);
    assert.ok(run.finishedAt instanceof Timestamp);
  });

  test('re-run skips identical targets; differing targets are reported and kept unless --force', async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    const before = (await db.doc('Businesses/babli/Products/p1').get()).updateTime;

    const again = await migrate('--apply');
    assert.equal(again.code, 0, again.output);
    assert.ok((await db.doc('Businesses/babli/Products/p1').get()).updateTime.isEqual(before), 'not rewritten');
    assert.doesNotMatch(again.stdout, /Targets that differ/);

    // The new app changed a target after the first run; a late legacy change appears too.
    await db.doc('Businesses/babli/Products/p1').update({ title: 'Tee (new app)' });
    await db.doc('Businesses/babli').update({ status: 'locked', lockMode: 'admin' });
    await db.doc('Products/p3').set({ productId: 'p3', title: 'Late product' });
    const report = await migrate('--apply');
    assert.equal(report.code, 0, report.output);
    assert.match(report.stdout, /Businesses\/babli\/Products\/p1: differs in title -> kept \(use --force/);
    assert.equal((await data('Businesses/babli/Products/p1')).title, 'Tee (new app)');
    assert.equal((await data('Businesses/babli/Products/p3')).title, 'Late product', 'late source changes are copied');

    const forced = await migrate('--apply', '--force');
    assert.equal(forced.code, 0, forced.output);
    assert.equal((await data('Businesses/babli/Products/p1')).title, 'Tee', 'overwritten from the source');
    assert.equal((await data('Businesses/babli')).status, 'locked', 'a lock is never undone by the migration');
    assert.equal((await migrationRuns()).length, 4, 'one record per --apply run');
  });

  test('--force never gives a removed admin the role back, and keeps roles set in the new app', async () => {
    await seedLegacy();
    await db.doc('OrderAudits/o1_u3').set({ orderPath: 'Users/u3/Orders/o1', ok: false });
    assert.equal((await migrate('--apply')).code, 0);
    assert.equal((await data('Businesses/babli/OrderAudits/o1_u3')).orderPath, 'Businesses/babli/Orders/o1_u3', 'audits follow the clash rename');

    // The Super Admin removes u1 (spec §0.1 batch); u3 becomes an admin with a key in the new app.
    await db.doc('Businesses/babli/Users/u1').update({ role: '' });
    await db.doc('Businesses/babli/Admins/u1').update({ status: 'removed', removedAt: T0, removedBy: 'sa1' });
    await db.doc('Businesses/babli/Users/u3').update({ role: 'admin' });
    await db.doc('Businesses/babli/Users/u1').update({ lastName: 'Rao (new app)' });

    const forced = await migrate('--apply', '--force');
    assert.equal(forced.code, 0, forced.output);
    assert.match(forced.output, /Businesses\/babli\/Users\/u1 is not made an admin/);
    const u1 = await data('Businesses/babli/Users/u1');
    assert.equal(u1.role, '', 'a removed admin stays removed');
    assert.equal(u1.lastName, 'Rao', 'the other fields are still overwritten by --force');
    const registry = await data('Businesses/babli/Admins/u1');
    assert.equal(registry.status, 'removed');
    assert.equal(registry.removedBy, 'sa1');
    assert.equal((await data('Businesses/babli/Users/u3')).role, 'admin', 'a role set in the new app is kept');
    assert.equal(await data('Businesses/babli/Admins/u3'), null, 'the migration adds no registry entry for it');

    // --admin-email cannot bring the role back either.
    const again = await migrate('--apply', '--force', '--admin-email', 'owner@example.com');
    assert.equal(again.code, 0, again.output);
    assert.equal((await data('Businesses/babli/Users/u1')).role, '');
    assert.equal((await data('Businesses/babli/Admins/u1')).status, 'removed');
    const runs = await migrationRuns();
    assert.ok(runs.every((run) => run.status === 'success'));
    assert.ok(runs.some((run) => run.rolesKept?.some((kept) => kept.uid === 'u1' && kept.role === '')));
  });

  test('--admin-email makes another account an admin of babli', async () => {
    await seedLegacy();
    const result = await migrate('--apply', '--admin-email', 'Ravi@Example.com');
    assert.equal(result.code, 0, result.output);
    assert.equal((await data('Businesses/babli/Users/u2')).role, 'admin');
    assert.equal((await data('Businesses/babli/Admins/u2')).keyId, 'migrated');
    assert.equal((await data('Users/u2')).role, undefined, 'the legacy profile is untouched');
    const unknown = await migrate('--admin-email', 'nobody@example.com');
    assert.equal(unknown.code, 5, unknown.output);
  });

  test('--tenant-id: accounts move into the tenant with the same uids; Super Admins stay; without hash parameters they must reset', async () => {
    await seedLegacy();
    const boss = await auth.createUser({ email: 'boss@example.com', password: PASSWORD });
    await db.doc(`PlatformAdmins/${boss.uid}`).set({ active: true, email: 'boss@example.com' });
    const tenant = await auth.tenantManager().createTenant({ displayName: 'babli', emailSignInConfig: { enabled: true, passwordRequired: true } });

    const result = await migrate('--apply', '--tenant-id', tenant.tenantId);
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /must reset their password/);
    assert.match(result.stdout, /ravi@example\.com \(u2\)/);
    const tenantAuth = auth.tenantManager().authForTenant(tenant.tenantId);
    const imported = await tenantAuth.getUsers([{ uid: 'u1' }, { uid: 'u2' }, { uid: 'u3' }, { uid: boss.uid }]);
    assert.deepEqual(imported.users.map((user) => user.uid).sort(), ['u1', 'u2', 'u3']);
    assert.equal(imported.users.find((user) => user.uid === 'u2').email, 'ravi@example.com');
    assert.ok(!imported.users.find((user) => user.uid === 'u2').passwordHash, 'no password without the hash parameters');
    assert.equal((await data('Businesses/babli')).tenantId, tenant.tenantId);
    assert.deepEqual(await data(`Tenants/${tenant.tenantId}`), { businessId: 'babli' });
    assert.equal(await data('Tenants/_default'), null);
    const [run] = await migrationRuns();
    assert.equal(run.auth.imported, 3);
    assert.equal(run.auth.superAdminsExcluded, 1);
    assert.equal(run.auth.needPasswordReset.length, 3);

    const again = await migrate('--apply', '--tenant-id', tenant.tenantId);
    assert.equal(again.code, 0, again.output);
    assert.match(again.stdout, /0 to import, 3 already there/);
  });

  test('--tenant-id with the SCRYPT parameters carries the password hashes over', async () => {
    await seedLegacy();
    const tenant = await auth.tenantManager().createTenant({ displayName: 'babli', emailSignInConfig: { enabled: true, passwordRequired: true } });
    const result = await migrate('--apply', '--tenant-id', tenant.tenantId,
      '--hash-key', 'ZmFrZS1lbXVsYXRvci1rZXk=', '--salt-separator', 'Bw==', '--rounds', '8', '--mem-cost', '14');
    assert.equal(result.code, 0, result.output);
    assert.doesNotMatch(result.output, /ZmFrZS1lbXVsYXRvci1rZXk=/, 'the hash key is never printed');
    assert.doesNotMatch(result.stdout, /must reset their password/);
    const user = await auth.tenantManager().authForTenant(tenant.tenantId).getUser('u2');
    assert.ok(user.passwordHash, 'a password hash was imported');
  });

  // An unknown --tenant-id is refused too, but the Auth emulator creates any
  // tenant on first access, so that case is a unit test (ensureTenantExists).
  test('a taken project-pool slot is refused before anything is written', async () => {
    await seedLegacy();
    await db.doc('Tenants/_default').set({ businessId: 'acme' });
    const taken = await migrate('--apply');
    assert.equal(taken.code, 6, taken.output);
    assert.equal(await size('Businesses'), 0);
  });
});

describe('migrate: review regressions', () => {
  test("a legacy role 'admin' without the admin claim is not migrated as an admin (tools-1)", async () => {
    await seedLegacy();
    await db.doc('Users/u3').update({ role: 'admin' }); // role only, e.g. written while the database was open
    await auth.setCustomUserClaims('u2', { admin: true }); // claim only
    const result = await migrate('--apply');
    assert.equal(result.code, 0, result.output);
    assert.match(result.output, /Users\/u3 \(meena@example\.com\) has role 'admin' but no admin claim/);
    assert.match(result.output, /ravi@example\.com \(u2\) has the admin claim but no Users role 'admin'/);
    assert.equal((await data('Businesses/babli/Users/u3')).role, '', 'copied, but not as an admin');
    assert.equal(await data('Businesses/babli/Admins/u3'), null);
    assert.equal((await data('Businesses/babli/Users/u2')).role, undefined);
    assert.equal((await data('Businesses/babli/Users/u1')).role, 'admin', 'the real legacy admin (claim + role) stays an admin');
    const [run] = await migrationRuns();
    assert.deepEqual(run.admins.map((admin) => admin.uid), ['u1']);
    assert.deepEqual(run.legacyRoleOnly.map((entry) => [entry.uid, entry.reason]), [['u3', 'no admin claim']]);
  });

  test('documents deleted in the new app after the copy stay deleted on re-runs, and purge-legacy accepts them (tools-2)', async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    // The new app: checkout deletes the bag line, the shopper unfavourites, an admin deletes a product.
    await db.doc('Businesses/babli/Users/u2/Cart/c1').delete();
    await db.doc('Businesses/babli/Users/u2/Favorites/p1').delete();
    await db.doc('Businesses/babli/Products/p2').delete();

    const again = await migrate('--apply');
    assert.equal(again.code, 0, again.output);
    assert.match(again.stdout, /deleted in the new app since \(3\)/);
    assert.equal(await data('Businesses/babli/Users/u2/Cart/c1'), null, 'the bought item does not come back into the bag');
    assert.equal(await data('Businesses/babli/Users/u2/Favorites/p1'), null);
    assert.equal(await data('Businesses/babli/Products/p2'), null, 'the deleted product does not come back');
    assert.equal((await migrate('--apply', '--force')).code, 0);
    assert.equal(await data('Businesses/babli/Products/p2'), null, 'not with --force either');
    assert.ok((await migrationRuns()).every((run) => run.status === 'success'));

    const purged = await migrate('purge-legacy', '--apply', '--min-age-days', '0');
    assert.equal(purged.code, 0, purged.output);
    assert.equal(await size('Products'), 0);
    assert.equal(await size('Users'), 0);
    assert.equal(await data('Businesses/babli/Products/p2'), null);
    assert.equal((await migrationRuns('purge'))[0].deletedInApp, 3);
  });

  test("README tenant move: tenant create --force, then --tenant-id keeps the new app's changes; --force backs up what it replaces (tools-3, tools-7)", async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    await db.doc('Businesses/babli/Orders/o1').update({ status: 'delivered' }); // an admin in the new app

    const created = await adminCli('tenant', 'create', 'babli', '--force');
    assert.equal(created.code, 0, created.output);
    const tenantId = (await data('Businesses/babli')).tenantId;
    assert.ok(tenantId, 'tenant create --force sets the tenant id');
    assert.equal(await data('Tenants/_default'), null, 'and frees the project-pool slot');

    const moved = await migrate('--apply', '--tenant-id', tenantId);
    assert.equal(moved.code, 0, moved.output);
    assert.equal((await data('Businesses/babli/Orders/o1')).status, 'delivered', 'post-go-live changes are kept');
    const tenantAuth = auth.tenantManager().authForTenant(tenantId);
    await tenantAuth.updateUser('u2', { password: 'Changed-In-Tenant-1' }); // a shopper changes the password in the new app
    const hashBefore = (await tenantAuth.getUser('u2')).passwordHash;

    const forced = await migrate('--apply', '--tenant-id', tenantId, '--force');
    assert.equal(forced.code, 0, forced.output);
    assert.match(forced.stdout, /0 to import, 3 already there \(never imported again\)/);
    assert.equal((await tenantAuth.getUser('u2')).passwordHash, hashBefore, 'the tenant account is not replaced');
    assert.equal((await data('Businesses/babli/Orders/o1')).status, 'placed', '--force restores the source');
    const file = /backed up in (.+targets-replaced\.json)/.exec(forced.stdout)?.[1]?.trim();
    assert.ok(file && existsSync(file), forced.stdout);
    const replaced = JSON.parse(readFileSync(file, 'utf8'));
    assert.equal(replaced.find((entry) => entry.path === 'Businesses/babli/Orders/o1').data.status, 'delivered', 'the replaced version is in the backup');
    assert.equal((await data('Businesses/babli')).tenantId, tenantId);
  });

  test('--tenant-id that differs from Businesses/babli.tenantId is refused unless --switch-tenant (tools-6)', async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    const tenant = await auth.tenantManager().createTenant({ displayName: 'babli', emailSignInConfig: { enabled: true, passwordRequired: true } }); // made in the console

    const refused = await migrate('--apply', '--tenant-id', tenant.tenantId);
    assert.equal(refused.code, 6, refused.output);
    assert.match(refused.output, /uses tenantId '' \(project pool\), but this run is for tenantId "/);
    assert.equal(await data(`Tenants/${tenant.tenantId}`), null, 'nothing written');
    assert.equal((await auth.tenantManager().authForTenant(tenant.tenantId).listUsers()).users.length, 0, 'no accounts imported');

    const switched = await migrate('--apply', '--tenant-id', tenant.tenantId, '--switch-tenant');
    assert.equal(switched.code, 0, switched.output);
    assert.equal((await data('Businesses/babli')).tenantId, tenant.tenantId);
    assert.equal((await data('Businesses/babli')).status, 'active', 'only the tenant id changes');
    assert.deepEqual(await data(`Tenants/${tenant.tenantId}`), { businessId: 'babli' });
    assert.equal(await data('Tenants/_default'), null, 'the project-pool slot is freed');
    const runs = await migrationRuns();
    const last = runs.find((run) => run.tenantSwitched);
    assert.deepEqual(last.tenantSwitched, { from: '', to: tenant.tenantId });
    assert.equal(last.status, 'success');
  });

  test('--force never merges the migrated registry entry over a key-activated Admins record (tools-9)', async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    const keyId = 'a'.repeat(64);
    await db.doc('Businesses/babli/Admins/u1').update({ keyId, email: 'owner@new.example.com' }); // re-activated with a key
    const forced = await migrate('--apply', '--force');
    assert.equal(forced.code, 0, forced.output);
    const registry = await data('Businesses/babli/Admins/u1');
    assert.equal(registry.keyId, keyId);
    assert.equal(registry.email, 'owner@new.example.com');
  });

  test('on the project pool a Super Admin is never made an admin of babli (tools-5)', async () => {
    await seedLegacy();
    await db.doc('PlatformAdmins/u1').set({ active: true, email: 'owner@example.com' });
    await auth.createUser({ uid: 'sa2', email: 'boss@example.com', password: PASSWORD });
    await db.doc('PlatformAdmins/sa2').set({ active: false, email: 'boss@example.com' });

    const refused = await migrate('--apply', '--admin-email', 'boss@example.com');
    assert.equal(refused.code, 6, refused.output);
    assert.match(refused.output, /is a Super Admin/);
    assert.equal(await size('Businesses'), 0);

    const result = await migrate('--apply');
    assert.equal(result.code, 0, result.output);
    assert.match(result.output, /Users\/u1 is not made an admin: Super Admin account/);
    assert.equal((await data('Businesses/babli/Users/u1')).role, '');
    assert.equal(await data('Businesses/babli/Admins/u1'), null);
  });
});

describe('purge-legacy', () => {
  test('refuses without a successful run, and while the run is younger than 30 days', async () => {
    await seedLegacy();
    const none = await migrate('purge-legacy', '--apply');
    assert.equal(none.code, 6, none.output);
    assert.match(none.stderr, /No successful migration run/);

    assert.equal((await migrate('--apply')).code, 0);
    const young = await migrate('purge-legacy', '--apply');
    assert.equal(young.code, 6, young.output);
    assert.match(young.stderr, /waits 30 day/);
    assert.equal(await size('Products'), 2);
  });

  test('refuses when a legacy document has no copy; otherwise deletes only the legacy data', async () => {
    await seedLegacy();
    assert.equal((await migrate('--apply')).code, 0);
    await db.doc('Users/u2/Orders/late').set({ totalPrice: 1, createdDate: T0 });
    const uncovered = await migrate('purge-legacy', '--apply', '--min-age-days', '0');
    assert.equal(uncovered.code, 6, uncovered.output);
    assert.match(uncovered.stderr, /have no copy/);
    assert.equal(await size('Users/u2/Orders'), 2);

    assert.equal((await migrate('--apply')).code, 0);
    const dry = await migrate('purge-legacy', '--min-age-days', '0');
    assert.equal(dry.code, 0, dry.output);
    assert.equal(await size('Products'), 2, 'a dry run deletes nothing');

    const purged = await migrate('purge-legacy', '--apply', '--min-age-days', '0');
    assert.equal(purged.code, 0, purged.output);
    for (const name of ['Products', 'Categories', 'Banners', 'Users', 'OrderAudits', 'AdminAuditLog']) assert.equal(await size(name), 0, name);
    assert.equal(await size('Users/u2/Orders'), 0);
    assert.equal(await size('Businesses/babli/Products'), 2);
    assert.equal(await size('Businesses/babli/Orders'), 4);
    assert.equal((await migrationRuns('purge')).length, 1);
  });
});
