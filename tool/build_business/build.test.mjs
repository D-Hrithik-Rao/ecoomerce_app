// node --test tool/build_business/build.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { BuildError, describe, planBuild, validateConfig } from './build.mjs';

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
