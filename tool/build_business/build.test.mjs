// node --test tool/build_business/build.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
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
    '--dart-define=APP_NAME=Babli Fashions',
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
  assert.ok(step.args.includes('--dart-define=APP_NAME=Acme'));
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

// coverage-release-build-gaps
test('--aab builds a Play Store app bundle and keeps it under its own name', () => {
  const root = tempRoot({ acme: { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' } });
  const [step] = planBuild('acme', { root, aab: true });
  assert.deepEqual(step.args.slice(0, 3), ['build', 'appbundle', '--release']);
  assert.deepEqual(step.output, {
    from: join('build', 'app', 'outputs', 'bundle', 'release', 'app-release.aab'),
    to: join('build', 'outputs', 'acme-release.aab'),
  });
  assert.match(describe(step), /app bundle is then copied to .*acme-release\.aab/);
  const [sa, web] = planBuild('superadmin', { aab: true });
  assert.deepEqual(sa.args.slice(0, 2), ['build', 'appbundle']);
  assert.equal(sa.output.to, join('build', 'outputs', 'superadmin-release.aab'));
  assert.deepEqual(web.args.slice(0, 2), ['build', 'web']);
  assert.equal(build.main(['superadmin', '--web', '--aab']), 2);
});

test('businesses/<bid>/res replaces the shared Android resources during the build only', () => {
  const root = tempRoot({ acme: { businessId: 'acme', tenantId: 'acme-t1', appName: 'Acme', androidApplicationId: 'com.example.acme' } });
  assert.deepEqual(build.resourceOverlay('acme', root), []);
  const res = join(root, build.ANDROID_RES);
  mkdirSync(join(res, 'mipmap-hdpi'), { recursive: true });
  writeFileSync(join(res, 'mipmap-hdpi', 'ic_launcher.png'), 'babli icon');
  mkdirSync(join(root, 'businesses', 'acme', 'res', 'mipmap-hdpi'), { recursive: true });
  mkdirSync(join(root, 'businesses', 'acme', 'res', 'mipmap-xxhdpi'), { recursive: true });
  writeFileSync(join(root, 'businesses', 'acme', 'res', 'mipmap-hdpi', 'ic_launcher.png'), 'acme icon');
  writeFileSync(join(root, 'businesses', 'acme', 'res', 'mipmap-xxhdpi', 'ic_launcher.png'), 'acme xx icon');

  const [step] = planBuild('acme', { root });
  assert.deepEqual(step.resources.map((r) => r.to), [
    join(build.ANDROID_RES, 'mipmap-hdpi', 'ic_launcher.png'),
    join(build.ANDROID_RES, 'mipmap-xxhdpi', 'ic_launcher.png'),
  ]);
  assert.match(describe(step), /2 file\(s\) from businesses\/<id>\/res replace/);
  const restore = build.applyOverlay(step.resources, root);
  assert.equal(readFileSync(join(res, 'mipmap-hdpi', 'ic_launcher.png'), 'utf8'), 'acme icon');
  assert.equal(readFileSync(join(res, 'mipmap-xxhdpi', 'ic_launcher.png'), 'utf8'), 'acme xx icon');
  restore();
  assert.equal(readFileSync(join(res, 'mipmap-hdpi', 'ic_launcher.png'), 'utf8'), 'babli icon');
  assert.equal(existsSync(join(res, 'mipmap-xxhdpi', 'ic_launcher.png')), false, 'files the overlay added are removed');
  // Babli (no res folder) keeps the shared resources.
  assert.deepEqual(planBuild('babli')[0].resources, []);
});

test('release signing is detected from android/key.properties', () => {
  const root = tempRoot({});
  assert.equal(build.hasReleaseSigning(root), false);
  mkdirSync(join(root, 'android'), { recursive: true });
  writeFileSync(join(root, 'android', 'key.properties'), 'storeFile=x');
  assert.equal(build.hasReleaseSigning(root), true);
});

test('APP_NAME is passed as a dart define; on Windows arguments with spaces are quoted for cmd.exe', () => {
  const [step] = planBuild('babli');
  assert.ok(step.args.includes('--dart-define=APP_NAME=Babli Fashions'));
  assert.equal(build.windowsArg('--dart-define=APP_NAME=Babli Fashions'), '"--dart-define=APP_NAME=Babli Fashions"');
  assert.equal(build.windowsArg('--dart-define=APP_NAME=Tom&Co'), '"--dart-define=APP_NAME=Tom&Co"');
  assert.equal(build.windowsArg('--release'), '--release');
  const base = { businessId: 'acme', tenantId: 'acme-t1', androidApplicationId: 'com.example.acme' };
  for (const appName of ['Acme "Best"', '100% Cotton', 'Two\nLines']) {
    assert.throws(() => validateConfig({ ...base, appName }), /double quotes, % or line breaks/);
  }
  assert.equal(validateConfig({ ...base, appName: 'Tom & Co (Pune)' }).appName, 'Tom & Co (Pune)');
});
