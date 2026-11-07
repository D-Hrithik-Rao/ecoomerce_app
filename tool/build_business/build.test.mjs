// node --test tool/build_business/build.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import * as build from './build.mjs';

const { BuildError, describe, loadConfig, planBuild, validateConfig } = build;
// Looked up at call time so the other tests still run on a build.mjs without it.
const keepOutput = (...args) => build.keepOutput(...args);

function tempRoot(configs) {
  const root = mkdtempSync(join(tmpdir(), 'build-business-'));
  mkdirSync(join(root, 'businesses'));
  for (const [bid, config] of Object.entries(configs)) {
    writeFileSync(join(root, 'businesses', `${bid}.json`), JSON.stringify(config));
  }
  return root;
}

test('babli: dart defines and Gradle properties from businesses/babli.json', () => {
  const [step] = planBuild('babli');
  assert.deepEqual(step.args, [
    'build', 'apk', '--release', '--dart-define=BUSINESS_ID=babli', '--dart-define=TENANT_ID=',
  ]);
  assert.deepEqual(step.env, { ORG_GRADLE_PROJECT_appId: 'com.hr.com', ORG_GRADLE_PROJECT_appName: 'Babli Fashions' });
  const text = describe(step);
  assert.match(text, /\$env:ORG_GRADLE_PROJECT_appName = 'Babli Fashions'/);
  assert.match(text, /ORG_GRADLE_PROJECT_appName='Babli Fashions' flutter build apk/);
});

test('another business with a tenant', () => {
  const root = tempRoot({ acme: { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' } });
  const [step] = planBuild('acme', { root, mode: 'debug' });
  assert.ok(step.args.includes('--debug'));
  assert.ok(step.args.includes('--dart-define=TENANT_ID=acme-t1'));
  assert.equal(step.env.ORG_GRADLE_PROJECT_appId, 'com.example.acme');
});

test('superadmin: Android with its own app id, plus web', () => {
  const steps = planBuild('superadmin');
  assert.equal(steps.length, 2);
  assert.deepEqual(steps[0].args, ['build', 'apk', '--release', '-t', 'lib/main_super_admin.dart']);
  assert.equal(steps[0].env.ORG_GRADLE_PROJECT_appId, 'com.hr.com.superadmin');
  assert.deepEqual(steps[1].args, ['build', 'web', '--release', '-t', 'lib/main_super_admin.dart']);
  assert.deepEqual(planBuild('superadmin', { web: true }).map((s) => s.args[1]), ['web']);
});

test('config validation', () => {
  const ok = { businessId: 'acme', tenantId: 't1', appName: 'Acme', androidApplicationId: 'com.example.acme' };
  assert.deepEqual(validateConfig(ok, 'acme'), ok);
  assert.throws(() => validateConfig({ ...ok, businessId: 'Acme' }), BuildError);
  assert.throws(() => validateConfig(ok, 'other'), /must match/);
  assert.throws(() => validateConfig({ ...ok, tenantId: '' }), /project pool/);
  assert.throws(() => validateConfig({ ...ok, androidApplicationId: 'acme' }), BuildError);
  assert.throws(() => validateConfig({ ...ok, appName: ' ' }), BuildError);
  assert.throws(() => planBuild('missing-one', { root: tempRoot({}) }), /Missing/);
});

test('tenantId is trimmed and must look like a tenant id (no spaces or shell characters)', () => {
  const ok = { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' };
  assert.equal(validateConfig({ ...ok, tenantId: '  acme-t1 ' }).tenantId, 'acme-t1');
  for (const bad of ['acme t1', 'acme&calc', 'acme"x', 'acme|x', '-acme', 'acme_t1', 'a'.repeat(129)]) {
    assert.throws(() => validateConfig({ ...ok, tenantId: bad }), /tenantId/, bad);
  }
  // A blank tenant id is the project pool, which only babli may use.
  assert.throws(() => validateConfig({ ...ok, tenantId: '   ' }), /project pool/);
  assert.equal(validateConfig({ ...ok, businessId: 'babli', tenantId: ' ' }, 'babli').tenantId, '');
  const root = tempRoot({ acme: { ...ok, tenantId: 'acme-t1 ' } });
  assert.ok(planBuild('acme', { root })[0].args.includes('--dart-define=TENANT_ID=acme-t1'));
});

test('a config saved with a UTF-8 BOM (PowerShell 5.1 Set-Content -Encoding utf8) is read', () => {
  const root = tempRoot({});
  const config = { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' };
  const BOM = String.fromCharCode(0xfeff);
  writeFileSync(join(root, 'businesses', 'acme.json'), `${BOM}${JSON.stringify(config, null, 2)}`);
  assert.deepEqual(loadConfig('acme', root), config);
});

test('every APK build is kept under its own name in build/outputs', () => {
  const root = tempRoot({ acme: { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' } });
  const outputs = [
    ...planBuild('babli'), ...planBuild('acme', { root, mode: 'debug' }), ...planBuild('superadmin'),
  ].map((step) => step.output?.to ?? null);
  assert.deepEqual(outputs, [
    join('build', 'outputs', 'babli-release.apk'),
    join('build', 'outputs', 'acme-debug.apk'),
    join('build', 'outputs', 'superadmin-release.apk'),
    null, // the Super Admin web build stays in build/web
  ]);
  assert.equal(planBuild('acme', { root, mode: 'debug' })[0].output.from, join('build', 'app', 'outputs', 'flutter-apk', 'app-debug.apk'));
  assert.match(describe(planBuild('babli')[0]), /babli-release\.apk/);

  // After a successful build the shared app-<mode>.apk is copied to its own name.
  const [step] = planBuild('acme', { root });
  mkdirSync(join(root, 'build', 'app', 'outputs', 'flutter-apk'), { recursive: true });
  writeFileSync(join(root, step.output.from), 'acme apk');
  assert.equal(keepOutput(step, root), join(root, 'build', 'outputs', 'acme-release.apk'));
  writeFileSync(join(root, step.output.from), 'superadmin apk'); // the next build overwrites the shared file
  assert.equal(readFileSync(join(root, 'build', 'outputs', 'acme-release.apk'), 'utf8'), 'acme apk');
  assert.throws(() => keepOutput({ ...step, output: { ...step.output, from: 'nope.apk' } }, root), /not found/);
});
