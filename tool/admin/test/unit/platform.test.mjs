// Platform (multi-business) pieces that need no emulator: id rules, the
// tenant display name, default documents, argument parsing, value equality,
// the sync planner, tenant error mapping, and `tenant create` against small
// in-memory fakes (quota and Identity Platform errors cannot be produced by
// the Auth emulator).

import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { GeoPoint, Timestamp } from 'firebase-admin/firestore';

import { createIo } from '../../src/cli.js';
import { actionFor, differenceLines, markDeleted, summarize } from '../../src/doc-sync.js';
import { CliError, ExitCode } from '../../src/errors.js';
import { differingFields, firestoreEqual, toJsonValue } from '../../src/firestore-values.js';
import { isPlatformCommand, parsePlatformArgs } from '../../src/platform-args.js';
import {
  codIntegration, defaultBranding, defaultPlatformDefaults, integrationCatalog, isValidBusinessId,
  isValidTenantDisplayName, tenantDisplayName, tenantKey,
} from '../../src/platform-model.js';
import {
  businessBootstrapItems, demoCatalog, mapTenantError, runTenantCreate, runTenantList, seedItems, tenantWarnings,
} from '../../src/platform-ops.js';
import { captureStream } from '../helpers.mjs';

describe('platform model', () => {
  test('business ids follow [a-z][a-z0-9-]{2,29}', () => {
    for (const id of ['babli', 'acme', 'abc', 'a-b-c', 'shop-2026']) assert.ok(isValidBusinessId(id), id);
    for (const id of ['ab', 'Babli', '1abc', 'a_b', 'a'.repeat(31), '', null]) assert.ok(!isValidBusinessId(id), String(id));
  });

  test('tenant display name: 4-20 letters, digits, hyphens, starting with a letter', () => {
    assert.equal(tenantDisplayName('babli'), 'babli');
    assert.equal(tenantDisplayName('abc'), 'abc-shop');
    assert.equal(tenantDisplayName('a-very-long-business-name'), 'a-very-long-business');
    assert.equal(tenantDisplayName('abcdefghijklmnopqrs-tuv'), 'abcdefghijklmnopqrs');
    for (const id of ['babli', 'abc', 'x'.repeat(30), 'ab-', 'shop-2026-north-east-zone']) {
      assert.ok(isValidTenantDisplayName(tenantDisplayName(id)), id);
    }
    assert.throws(() => tenantDisplayName('Bad'));
  });

  test('Tenants key: tenant id, or _default for the project pool', () => {
    assert.equal(tenantKey(''), '_default');
    assert.equal(tenantKey('acme-t1'), 'acme-t1');
  });

  test('placeholder platform defaults and catalog (spec §1, §5)', () => {
    assert.equal(defaultBranding().platformName, 'Your Platform');
    assert.equal(defaultBranding().copyrightText, '© 2026 Your Platform. All rights reserved.');
    assert.deepEqual(defaultPlatformDefaults(), { reminderDaysBefore: [30, 15, 7, 1, 0], reminderRepeatAfterDays: 7, keyExpiryDays: 30, defaultShippingFee: 99 });
    const catalog = integrationCatalog();
    assert.deepEqual(Object.keys(catalog).sort(), ['cod', 'razorpay', 'shiprocket', 'unicommerce']);
    assert.equal(catalog.cod.status, 'available');
    assert.equal(catalog.cod.needsKeys, false);
    for (const id of ['razorpay', 'shiprocket', 'unicommerce']) assert.equal(catalog[id].status, 'coming_soon');
    assert.deepEqual(codIntegration().settings, { extraCharge: 0, maxOrderValue: null });
    assert.equal(codIntegration({ allowed: false }).enabled, false);
  });

  test('business bootstrap: only businessId and tenantId of the business doc are compared', () => {
    const items = businessBootstrapItems({ businessId: 'babli', name: 'Babli Fashions', tenantId: '' });
    const business = items.find((item) => item.path === 'Businesses/babli');
    assert.equal(business.data.status, 'active');
    assert.equal(business.data.lockMode, '');
    assert.equal(business.data.amc.state, 'none');
    assert.ok(!business.ignore.includes('tenantId') && !business.ignore.includes('businessId'));
    assert.ok(business.ignore.includes('status'), 'a lock set later is never undone');
    assert.deepEqual(items.find((item) => item.path === 'Tenants/_default').data, { businessId: 'babli' });
    for (const path of ['Businesses/babli/Public/profile', 'Businesses/babli/Settings/store', 'Businesses/babli/Integrations/cod']) {
      assert.equal(items.find((item) => item.path === path).kind, 'ifAbsent', path);
    }
    assert.equal(items.find((item) => item.path === 'Businesses/babli/Settings/store').data.shippingFee, 99);
  });

  test('demo seed uses today\'s product shape and business paths', () => {
    const { products } = demoCatalog('acme');
    assert.equal(products.length, 6);
    for (const product of products) {
      assert.ok(product.createdDate instanceof Timestamp);
      assert.ok(product.discountedPrice < product.price);
      assert.match(product.sku, /^[A-Z0-9][A-Z0-9._/-]*$/);
    }
    const paths = seedItems({ businessId: 'acme', tenantId: 'acme-t1' }).map((item) => item.path);
    assert.ok(paths.includes('Businesses/acme/Products/p1'));
    assert.ok(paths.includes('Tenants/acme-t1'));
    assert.ok(paths.includes('IntegrationCatalog/cod'));
  });
});

describe('platform arguments', () => {
  const base = ['--project', 'demo-x1'];

  test('recognises the subcommands', () => {
    assert.ok(isPlatformCommand(['super-admin', 'list']));
    assert.ok(isPlatformCommand(['seed']));
    assert.ok(!isPlatformCommand(['--email', 'a@b.co']));
  });

  test('super-admin grant / revoke / list', () => {
    const grant = parsePlatformArgs(['super-admin', 'grant', 'Boss@Example.com', ...base, '--dry-run']);
    assert.equal(grant.mode, 'super-admin grant');
    assert.equal(grant.email, 'boss@example.com');
    assert.equal(grant.dryRun, true);
    assert.equal(parsePlatformArgs(['super-admin', 'revoke', 'a@b.co', ...base]).mode, 'super-admin revoke');
    assert.equal(parsePlatformArgs(['super-admin', 'list', ...base, '--json']).json, true);
  });

  test('tenant create / list and seed', () => {
    const create = parsePlatformArgs(['tenant', 'create', 'acme', ...base, '--force']);
    assert.equal(create.businessId, 'acme');
    assert.equal(create.force, true);
    const seed = parsePlatformArgs(['seed', '--business', 'acme', '--tenant-id', 'acme-t1', ...base]);
    assert.deepEqual([seed.mode, seed.businessId, seed.tenantId], ['seed', 'acme', 'acme-t1']);
    assert.equal(parsePlatformArgs(['seed', '--business', 'babli', ...base]).tenantId, '');
  });

  test('refusals', () => {
    const refuse = (argv, pattern) => assert.throws(() => parsePlatformArgs(argv), (error) => error instanceof CliError
      && error.exitCode === ExitCode.USAGE && pattern.test(error.message));
    refuse(['super-admin', 'grant', 'a@b.co'], /--project is required/);
    refuse(['super-admin', 'grant', ...base], /needs the email/);
    refuse(['super-admin', 'grant', 'not-an-email', ...base], /not a valid email/);
    refuse(['super-admin', 'promote', 'a@b.co', ...base], /needs one of/);
    refuse(['super-admin', 'list', 'a@b.co', ...base], /takes no email/);
    refuse(['super-admin', 'list', ...base, '--dry-run'], /never changes anything/);
    refuse(['super-admin', 'revoke', 'a@b.co', ...base, '--force'], /--force only works/);
    assert.equal(parsePlatformArgs(['super-admin', 'grant', 'a@b.co', ...base, '--force']).force, true);
    refuse(['tenant', 'create', 'Acme', ...base], /not a valid business id/);
    refuse(['tenant', 'create', ...base], /needs the business id/);
    refuse(['seed', ...base], /needs --business/);
    refuse(['seed', '--business', 'acme', '--tenant-id', 'bad id', ...base], /not a valid tenant id/);
    refuse(['tenant', 'list', ...base, '--business', 'acme'], /only work with seed/);
    refuse(['super-admin', 'grant', 'a@b.co', ...base, '--password', 'x'], /never accepted/);
  });
});

describe('Firestore value equality and JSON', () => {
  test('deep equality with typed values, key order ignored', () => {
    const t = Timestamp.fromMillis(1_700_000_000_000);
    assert.ok(firestoreEqual({ a: 1, b: { c: [1, 'x', t] } }, { b: { c: [1, 'x', Timestamp.fromMillis(1_700_000_000_000)] }, a: 1 }));
    assert.ok(!firestoreEqual({ a: [1, 2] }, { a: [2, 1] }));
    assert.ok(!firestoreEqual({ a: 1 }, { a: 1, b: null }));
    assert.ok(!firestoreEqual({ t }, { t: Timestamp.fromMillis(1) }));
    assert.ok(firestoreEqual(new GeoPoint(1, 2), new GeoPoint(1, 2)));
    assert.ok(firestoreEqual(Buffer.from('ab'), new Uint8Array([97, 98])));
    assert.deepEqual(differingFields({ a: 1, b: 2, c: 3 }, { a: 1, b: 5, d: 4 }), ['b', 'c', 'd']);
  });

  test('JSON backup values keep the type', () => {
    const json = toJsonValue({ t: Timestamp.fromMillis(0), g: new GeoPoint(1, 2), list: [Buffer.from('a')] });
    assert.equal(json.t.__type, 'timestamp');
    assert.equal(json.t.iso, '1970-01-01T00:00:00.000Z');
    assert.deepEqual(json.g, { __type: 'geopoint', latitude: 1, longitude: 2 });
    assert.deepEqual(json.list, [{ __type: 'bytes', base64: 'YQ==' }]);
  });
});

describe('sync planner', () => {
  const item = (status, kind = 'copy') => ({ path: `C/${status}`, kind, status, diff: status === 'different' ? ['x'] : [], label: 'C', data: {} });

  test('actions: create missing, overwrite/merge differing only with force', () => {
    assert.equal(actionFor(item('missing'), { force: false }), 'create');
    assert.equal(actionFor(item('identical'), { force: true }), 'skip');
    assert.equal(actionFor(item('different'), { force: false }), 'skip');
    assert.equal(actionFor(item('different'), { force: true }), 'overwrite');
    assert.equal(actionFor(item('different', 'bootstrap'), { force: true }), 'merge');
    assert.equal(actionFor(item('present', 'ifAbsent'), { force: true }), 'skip');
  });

  test('a missing target copied by an earlier run is "deleted" and never created again (tools-2)', () => {
    const planned = markDeleted([item('missing'), { ...item('missing'), path: 'C/gone' }, item('identical')], new Set(['C/gone', 'C/identical']));
    assert.deepEqual(planned.map((entry) => entry.status), ['missing', 'deleted', 'identical']);
    assert.equal(actionFor(planned[1], { force: true }), 'skip');
    assert.equal(summarize(planned).C.deleted, 1);
    assert.equal(summarize(planned).C.created, 1);
    assert.deepEqual(differenceLines(planned), []);
  });

  test('summary and difference report', () => {
    const planned = [item('missing'), item('identical'), item('different'), item('present', 'ifAbsent')];
    assert.deepEqual(summarize(planned, { force: true }).C, { total: 4, created: 1, identical: 1, different: 1, overwritten: 1, present: 1, deleted: 0 });
    assert.match(differenceLines(planned)[0], /C\/different: differs in x -> kept \(use --force/);
  });
});

describe('tenant errors', () => {
  test('quota, billing and Identity Platform errors get friendly messages', () => {
    const quota = mapTenantError(Object.assign(new Error('QUOTA_EXCEEDED : Exceeded quota for tenants'), { code: 'auth/quota-exceeded' }));
    assert.equal(quota.exitCode, ExitCode.REFUSED);
    assert.match(quota.message, /tenant limit .* allows 2 tenants/);
    const billing = mapTenantError(new Error('BILLING_NOT_ENABLED'));
    assert.match(billing.message, /billing account/);
    const disabled = mapTenantError(Object.assign(new Error('Multi-tenancy is not enabled for this project.'), { code: 'auth/internal-error' }));
    assert.match(disabled.message, /Identity Platform with multi-tenancy is not enabled/);
    assert.equal(mapTenantError(new Error('socket hang up')), null);
  });
});

// ---------------------------------------------------------------------------
//  tenant create with fakes
// ---------------------------------------------------------------------------

class FakeDb {
  constructor(docs = {}) {
    this.docs = new Map(Object.entries(docs));
    this.added = [];
  }

  doc(path) {
    return {
      path,
      get: async () => {
        const data = this.docs.get(path);
        return { exists: data !== undefined, data: () => data, get: (field) => data?.[field] };
      },
    };
  }

  collection(name) {
    const top = () => [...this.docs].filter(([path]) => path.startsWith(`${name}/`) && path.split('/').length === 2)
      .map(([path, data]) => ({ id: path.split('/')[1], data: () => data, get: (key) => data[key] }));
    return {
      doc: (id) => this.doc(`${name}/${id}`),
      get: async () => ({ docs: top() }),
      where: (field, _op, value) => ({
        get: async () => ({
          docs: [...this.docs].filter(([path, data]) => path.startsWith(`${name}/`) && path.split('/').length === 2 && data[field] === value)
            .map(([path, data]) => ({ id: path.split('/')[1], data: () => data, get: (key) => data[key] })),
        }),
      }),
      add: async (data) => this.added.push({ collection: name, data }),
    };
  }

  batch() {
    const ops = [];
    return {
      create: (ref, data) => ops.push(() => {
        if (this.docs.has(ref.path)) throw new Error('ALREADY_EXISTS');
        this.docs.set(ref.path, data);
      }),
      update: (ref, data) => ops.push(() => this.docs.set(ref.path, { ...this.docs.get(ref.path), ...data })),
      delete: (ref) => ops.push(() => this.docs.delete(ref.path)),
      commit: async () => ops.forEach((op) => op()),
    };
  }
}

function tenantSession({ docs, tenants = [], createError } = {}) {
  const created = [];
  const stdout = captureStream();
  const stderr = captureStream();
  const auth = {
    tenantManager: () => ({
      listTenants: async () => ({ tenants }),
      createTenant: async (config) => {
        if (createError) throw createError;
        created.push(config);
        return { tenantId: 'acme-abc12', ...config };
      },
    }),
  };
  return {
    session: {
      app: { options: { projectId: 'demo-x1' } }, project: 'demo-x1', verifiedProject: 'demo-x1',
      auth, db: new FakeDb(docs), io: createIo(stdout, stderr), principal: 'test', target: { emulator: true },
    },
    created, stdout, stderr,
  };
}

describe('tenant create (fakes)', () => {
  const args = (extra = {}) => ({ businessId: 'acme', dryRun: false, force: false, ...extra });

  test('creates the tenant with email/password and writes Tenants/{tenantId}', async () => {
    const { session, created, stdout } = tenantSession();
    const result = await runTenantCreate(session, args());
    assert.equal(result.tenantId, 'acme-abc12');
    assert.deepEqual(created, [{ displayName: 'acme', emailSignInConfig: { enabled: true, passwordRequired: true } }]);
    assert.deepEqual(session.db.docs.get('Tenants/acme-abc12'), { businessId: 'acme' });
    assert.match(stdout.text(), /Identity Platform must be enabled/);
    assert.match(stdout.text(), /allows only 2 tenants/);
    assert.equal(session.db.added[0].data.action, 'createTenant');
  });

  test('sets tenantId on an existing business only with --force when it uses the project pool', async () => {
    const docs = { 'Businesses/acme': { businessId: 'acme', tenantId: '' } };
    await assert.rejects(runTenantCreate(tenantSession({ docs }).session, args()), (error) => error.exitCode === ExitCode.REFUSED);
    const { session } = tenantSession({ docs });
    await runTenantCreate(session, args({ force: true }));
    assert.equal(session.db.docs.get('Businesses/acme').tenantId, 'acme-abc12');
  });

  test('--force on a business that leaves the project pool also frees Tenants/_default (tools-6)', async () => {
    const docs = { 'Businesses/acme': { businessId: 'acme', tenantId: '' }, 'Tenants/_default': { businessId: 'acme' } };
    const { session, stdout } = tenantSession({ docs });
    await runTenantCreate(session, args({ force: true }));
    assert.equal(session.db.docs.get('Businesses/acme').tenantId, 'acme-abc12');
    assert.deepEqual(session.db.docs.get('Tenants/acme-abc12'), { businessId: 'acme' });
    assert.equal(session.db.docs.has('Tenants/_default'), false, 'the pool slot no longer names the business');
    assert.match(stdout.text(), /delete Tenants\/_default/);
  });

  test('a business that already has a tenant is left alone', async () => {
    const { session, created } = tenantSession({ docs: { 'Businesses/acme': { tenantId: 'acme-old' } } });
    const result = await runTenantCreate(session, args());
    assert.deepEqual(result, { changed: false, tenantId: 'acme-old' });
    assert.equal(created.length, 0);
  });

  test('dry run creates nothing; a full quota warns before trying', async () => {
    const { session, created, stderr } = tenantSession({ tenants: [{ tenantId: 'a' }, { tenantId: 'b' }] });
    await runTenantCreate(session, args({ dryRun: true }));
    assert.equal(created.length, 0);
    assert.equal(session.db.docs.size, 0);
    assert.match(stderr.text(), /already has 2 tenant/);
  });

  test('quota error from Google becomes a friendly refusal and writes nothing', async () => {
    const createError = Object.assign(new Error('QUOTA_EXCEEDED : tenant quota'), { code: 'auth/quota-exceeded' });
    const { session } = tenantSession({ createError });
    await assert.rejects(runTenantCreate(session, args()), (error) => error.exitCode === ExitCode.REFUSED && /tenant limit/.test(error.message));
    assert.equal(session.db.docs.size, 0);
  });
});

describe('tenant list warnings (console-created tenants)', () => {
  test('a tenant without Email/Password gets a specific warning naming the provider and operation-not-allowed', () => {
    const warnings = tenantWarnings({
      tenants: [
        { tenantId: '', displayName: '(project pool)', emailPassword: true, businessId: 'babli' },
        { tenantId: 'acme-x1y2', displayName: 'acme', emailPassword: false, businessId: 'acme' },
        { tenantId: 'globex-a1', displayName: 'globex', emailPassword: true, businessId: 'globex' },
      ],
      orphanMappings: [],
    });
    assert.equal(warnings.length, 1);
    assert.match(warnings[0], /Tenant "acme-x1y2" has Email\/Password sign-in turned off/);
    assert.match(warnings[0], /auth\/operation-not-allowed/);
    assert.match(warnings[0], /Identity Platform > Tenants > acme-x1y2 > Providers/);
  });

  test('an unmapped tenant and an orphan mapping are reported; healthy tenants give no warnings', () => {
    const warnings = tenantWarnings({
      tenants: [{ tenantId: 'loose-t1', displayName: 'loose', emailPassword: true, businessId: null }],
      orphanMappings: ['gone-t9'],
    });
    assert.equal(warnings.length, 2);
    assert.match(warnings[0], /Tenant "loose-t1" is not mapped to a business \(no Tenants\/loose-t1\)/);
    assert.match(warnings[0], /Super Admin app/);
    assert.match(warnings[1], /Tenants\/gone-t9 maps a tenant that does not exist/);
    assert.deepEqual(tenantWarnings({ tenants: [{ tenantId: 'ok-1', emailPassword: true, businessId: 'ok' }] }), []);
  });

  test('tenant list prints the warnings and includes them in --json', async () => {
    const tenants = [
      { tenantId: 'acme-x1y2', displayName: 'acme', emailSignInConfig: { enabled: false } },
      { tenantId: 'globex-a1', displayName: 'globex', emailSignInConfig: { enabled: true, passwordRequired: true } },
    ];
    const docs = { 'Tenants/_default': { businessId: 'babli' }, 'Tenants/acme-x1y2': { businessId: 'acme' } };
    const text = tenantSession({ docs, tenants });
    const result = await runTenantList(text.session, { json: false });
    assert.equal(result.warnings.length, 2);
    assert.match(text.stdout.text(), /acme-x1y2\s+acme\s+disabled\s+acme/);
    assert.match(text.stderr.text(), /"acme-x1y2" has Email\/Password sign-in turned off/);
    assert.match(text.stderr.text(), /"globex-a1" is not mapped to a business/);

    const json = tenantSession({ docs, tenants });
    await runTenantList(json.session, { json: true });
    const printed = JSON.parse(json.stdout.text());
    assert.equal(printed.warnings.length, 2);
    assert.equal(printed.tenants.find((row) => row.tenantId === 'acme-x1y2').emailPassword, false);
  });
});
