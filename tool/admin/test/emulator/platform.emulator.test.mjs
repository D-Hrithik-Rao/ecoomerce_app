// admin.js platform commands (super-admin, tenant, seed) against the local
// Auth + Firestore emulators (demo- project). Run with: npm run test:emulators

import assert from 'node:assert/strict';
import { after, before, beforeEach, describe, test } from 'node:test';

import { adminScript, runCli } from '../helpers.mjs';
import { adminSdk, clearEmulators, closeAdminSdk, emulatorContext } from './emulator-helpers.mjs';

const { project } = emulatorContext();

let auth;
let db;

/** Deletes every tenant (and with it its accounts) in the Auth emulator. */
async function clearTenants() {
  const manager = auth.tenantManager();
  let pageToken;
  do {
    const page = await manager.listTenants(100, pageToken);
    for (const tenant of page.tenants) await manager.deleteTenant(tenant.tenantId);
    pageToken = page.pageToken;
  } while (pageToken);
}

before(() => {
  ({ auth, db } = adminSdk());
});
beforeEach(async () => {
  await clearEmulators();
  await clearTenants();
});
after(() => closeAdminSdk());

/** node admin.js <args> --project <emulator project> */
const admin = (...args) => runCli([...args, '--project', project], { script: adminScript });

async function platformAdmin(uid) {
  const snapshot = await db.collection('PlatformAdmins').doc(uid).get();
  return snapshot.exists ? snapshot.data() : null;
}

describe('super-admin', () => {
  test('grant needs an existing project-level account', async () => {
    const result = await admin('super-admin', 'grant', 'boss@example.com');
    assert.equal(result.code, 5, result.output);
    assert.match(result.stderr, /Add user/);
    assert.equal((await db.collection('PlatformAdmins').get()).size, 0);
  });

  test('grant: dry run writes nothing; grant writes PlatformAdmins/{uid}; re-run changes nothing', async () => {
    const boss = await auth.createUser({ email: 'boss@example.com', password: 'Boss-Pass-123' });

    const dry = await admin('super-admin', 'grant', 'Boss@Example.com', '--dry-run');
    assert.equal(dry.code, 0, dry.output);
    assert.match(dry.stdout, /Dry run: nothing was changed/);
    assert.equal(await platformAdmin(boss.uid), null);

    const result = await admin('super-admin', 'grant', 'boss@example.com');
    assert.equal(result.code, 0, result.output);
    assert.match(result.stdout, /local emulators/);
    assert.match(result.stdout, /Done: boss@example\.com is now a Super Admin/);
    const doc = await platformAdmin(boss.uid);
    assert.equal(doc.active, true);
    assert.equal(doc.email, 'boss@example.com');
    assert.equal(doc.createdBy, 'tool');
    assert.ok(doc.createdAt, 'createdAt is set');
    assert.equal((await auth.getUser(boss.uid)).customClaims, undefined, 'no custom claims in Spark mode');

    const audit = await db.collection('PlatformAuditLog').where('action', '==', 'grantSuperAdmin').get();
    assert.equal(audit.size, 1);
    assert.deepEqual(audit.docs[0].get('target'), { type: 'platformAdmin', id: boss.uid });

    const again = await admin('super-admin', 'grant', 'boss@example.com');
    assert.equal(again.code, 0, again.output);
    assert.match(again.stdout, /already an active Super Admin/);
  });

  test('grant refuses an admin of the project-pool business; a shopper profile needs --force (tools-5)', async () => {
    const owner = await auth.createUser({ email: 'owner@example.com', password: 'Owner-Pass-123' });
    await db.doc('Tenants/_default').set({ businessId: 'babli' });
    await db.doc(`Businesses/babli/Users/${owner.uid}`).set({ firstName: 'Asha', email: 'owner@example.com', role: 'admin' });
    const refused = await admin('super-admin', 'grant', 'owner@example.com');
    assert.equal(refused.code, 6, refused.output);
    assert.match(refused.stderr, /an admin of business "babli"/);
    assert.match(refused.stderr, /locked out of the babli app/);
    assert.equal(await platformAdmin(owner.uid), null, 'nothing written');
    const forced = await admin('super-admin', 'grant', 'owner@example.com', '--force');
    assert.equal(forced.code, 6, 'an admin is refused even with --force');

    await db.doc(`Businesses/babli/Users/${owner.uid}`).update({ role: '' });
    const shopper = await admin('super-admin', 'grant', 'owner@example.com');
    assert.equal(shopper.code, 6, shopper.output);
    assert.match(shopper.stderr, /can no longer shop there/);
    assert.doesNotMatch(shopper.output, /It works/);
    assert.equal(await platformAdmin(owner.uid), null, 'nothing written');

    const granted = await admin('super-admin', 'grant', 'owner@example.com', '--force');
    assert.equal(granted.code, 0, granted.output);
    assert.match(granted.stderr, /can no longer use the babli app/);
    assert.equal((await platformAdmin(owner.uid)).active, true);
  });

  test('grant refuses a legacy store admin (root Users role or admin claim) who would be migrated as the Babli admin', async () => {
    const legacy = await auth.createUser({ email: 'legacy@example.com', password: 'Legacy-Pass-123' });
    await db.doc(`Users/${legacy.uid}`).set({ firstName: 'Old', email: 'legacy@example.com', role: 'admin' });
    const byRole = await admin('super-admin', 'grant', 'legacy@example.com', '--force');
    assert.equal(byRole.code, 6, byRole.output);
    assert.match(byRole.stderr, /legacy store admin/);

    const claimOnly = await auth.createUser({ email: 'claim@example.com', password: 'Claim-Pass-123' });
    await auth.setCustomUserClaims(claimOnly.uid, { admin: true });
    const byClaim = await admin('super-admin', 'grant', 'claim@example.com', '--force');
    assert.equal(byClaim.code, 6, byClaim.output);
    assert.equal(await platformAdmin(claimOnly.uid), null);
  });

  test('revoke refuses the last active Super Admin, then works once there is another', async () => {
    const first = await auth.createUser({ email: 'first@example.com', password: 'First-Pass-123' });
    const second = await auth.createUser({ email: 'second@example.com', password: 'Second-Pass-123' });
    assert.equal((await admin('super-admin', 'grant', 'first@example.com')).code, 0);

    const refused = await admin('super-admin', 'revoke', 'first@example.com');
    assert.equal(refused.code, 6, refused.output);
    assert.match(refused.stderr, /last active Super Admin/);
    assert.equal((await platformAdmin(first.uid)).active, true);

    assert.equal((await admin('super-admin', 'grant', 'second@example.com')).code, 0);
    const dry = await admin('super-admin', 'revoke', 'first@example.com', '--dry-run');
    assert.equal(dry.code, 0, dry.output);
    assert.equal((await platformAdmin(first.uid)).active, true);

    const revoked = await admin('super-admin', 'revoke', 'first@example.com');
    assert.equal(revoked.code, 0, revoked.output);
    const doc = await platformAdmin(first.uid);
    assert.equal(doc.active, false);
    assert.equal(doc.revokedBy, 'tool');

    const last = await admin('super-admin', 'revoke', 'second@example.com');
    assert.equal(last.code, 6, 'second is now the last one');
    assert.equal((await platformAdmin(second.uid)).active, true);
  });

  test('list (JSON) shows active and revoked Super Admins', async () => {
    await auth.createUser({ email: 'a@example.com', password: 'Aaaa-Pass-123' });
    await auth.createUser({ email: 'b@example.com', password: 'Bbbb-Pass-123' });
    await admin('super-admin', 'grant', 'a@example.com');
    await admin('super-admin', 'grant', 'b@example.com');
    await admin('super-admin', 'revoke', 'a@example.com');
    const result = await admin('super-admin', 'list', '--json');
    assert.equal(result.code, 0, result.output);
    const listed = JSON.parse(result.stdout);
    assert.equal(listed.activeCount, 1);
    assert.deepEqual(listed.admins.map((entry) => [entry.email, entry.active, entry.signIn]), [['b@example.com', true, 'enabled'], ['a@example.com', false, 'enabled']]);
  });
});

describe('tenant (the Auth emulator supports multi-tenancy)', () => {
  test('create: tenant with email/password, Tenants/{tenantId}; existing business gets tenantId; re-run is a no-op', async () => {
    const dry = await admin('tenant', 'create', 'acme', '--dry-run');
    assert.equal(dry.code, 0, dry.output);
    assert.match(dry.stdout, /Identity Platform must be enabled/);
    assert.match(dry.stdout, /allows only 2 tenants/);
    assert.equal((await auth.tenantManager().listTenants()).tenants.length, 0);

    await db.doc('Businesses/acme').set({ businessId: 'acme', tenantId: '' });
    const refused = await admin('tenant', 'create', 'acme');
    assert.equal(refused.code, 6, 'a business on the project pool needs --force');

    const result = await admin('tenant', 'create', 'acme', '--force');
    assert.equal(result.code, 0, result.output);
    const tenants = (await auth.tenantManager().listTenants()).tenants;
    assert.equal(tenants.length, 1);
    const [tenant] = tenants;
    assert.equal(tenant.displayName, 'acme');
    assert.equal(tenant.emailSignInConfig.enabled, true);
    assert.equal(tenant.emailSignInConfig.passwordRequired, true);
    assert.deepEqual((await db.doc(`Tenants/${tenant.tenantId}`).get()).data(), { businessId: 'acme' });
    assert.equal((await db.doc('Businesses/acme').get()).get('tenantId'), tenant.tenantId);

    const again = await admin('tenant', 'create', 'acme');
    assert.equal(again.code, 0, again.output);
    assert.match(again.stdout, /already has the tenant/);
    assert.equal((await auth.tenantManager().listTenants()).tenants.length, 1);
  });

  test('create for a business that does not exist yet only writes the mapping', async () => {
    const result = await admin('tenant', 'create', 'ab1');
    assert.equal(result.code, 0, result.output);
    const [tenant] = (await auth.tenantManager().listTenants()).tenants;
    assert.equal(tenant.displayName, 'ab1-shop');
    assert.equal((await db.doc('Businesses/ab1').get()).exists, false);
    assert.equal((await db.doc(`Tenants/${tenant.tenantId}`).get()).get('businessId'), 'ab1');
  });

  test('list (JSON) joins tenants with their businesses and warns at the Spark limit', async () => {
    await db.doc('Tenants/_default').set({ businessId: 'babli' });
    await admin('tenant', 'create', 'acme');
    await admin('tenant', 'create', 'globex');
    const result = await admin('tenant', 'list', '--json');
    assert.equal(result.code, 0, result.output);
    const listed = JSON.parse(result.stdout);
    assert.equal(listed.tenantCount, 2);
    assert.deepEqual(listed.tenants.map((row) => row.businessId).sort(), ['acme', 'babli', 'globex']);

    const third = await admin('tenant', 'create', 'initech', '--dry-run');
    assert.match(third.stderr, /already has 2 tenant/);
  });
});

describe('seed', () => {
  test('babli: dry run writes nothing; seed writes business, catalog and platform docs; re-run changes nothing', async () => {
    const dry = await admin('seed', '--business', 'babli', '--dry-run');
    assert.equal(dry.code, 0, dry.output);
    assert.equal((await db.collection('Businesses').get()).size, 0);

    const result = await admin('seed', '--business', 'babli');
    assert.equal(result.code, 0, result.output);
    const business = (await db.doc('Businesses/babli').get()).data();
    assert.equal(business.name, 'Babli Fashions');
    assert.equal(business.tenantId, '');
    assert.equal(business.status, 'active');
    assert.equal((await db.doc('Tenants/_default').get()).get('businessId'), 'babli');
    assert.equal((await db.collection('Businesses/babli/Products').get()).size, 6);
    assert.equal((await db.collection('Businesses/babli/Categories').get()).size, 4);
    assert.equal((await db.doc('Businesses/babli/Settings/store').get()).get('shippingFee'), 99);
    assert.equal((await db.doc('Businesses/babli/Integrations/cod').get()).get('enabled'), true);
    assert.equal((await db.doc('PlatformSettings/branding').get()).get('platformName'), 'Your Platform');
    assert.equal((await db.collection('IntegrationCatalog').get()).size, 4);

    const productTime = (await db.doc('Businesses/babli/Products/p1').get()).updateTime;
    const again = await admin('seed', '--business', 'babli');
    assert.equal(again.code, 0, again.output);
    assert.ok((await db.doc('Businesses/babli/Products/p1').get()).updateTime.isEqual(productTime), 'identical docs are not rewritten');
  });

  test('a second business with its own tenant; existing platform settings are kept', async () => {
    await db.doc('PlatformSettings/branding').set({ platformName: 'Acme Cloud' });
    const result = await admin('seed', '--business', 'acme', '--tenant-id', 'acme-t1');
    assert.equal(result.code, 0, result.output);
    // The real service warns that "acme-t1" does not exist; the Auth emulator's
    // getTenant() answers for any id, so that warning cannot be checked here.
    assert.equal((await db.doc('Businesses/acme').get()).get('tenantId'), 'acme-t1');
    assert.equal((await db.doc('Tenants/acme-t1').get()).get('businessId'), 'acme');
    assert.equal((await db.doc('PlatformSettings/branding').get()).get('platformName'), 'Acme Cloud');
  });

  test('refusals: a non-babli business on the project pool, and a taken tenant slot', async () => {
    const pool = await admin('seed', '--business', 'acme');
    assert.equal(pool.code, 6, pool.output);
    await db.doc('Tenants/acme-t1').set({ businessId: 'globex' });
    const taken = await admin('seed', '--business', 'acme', '--tenant-id', 'acme-t1');
    assert.equal(taken.code, 6, taken.output);
    assert.match(taken.stderr, /already belongs to business "globex"/);
    assert.equal((await db.collection('Businesses').get()).size, 0);
  });
});
