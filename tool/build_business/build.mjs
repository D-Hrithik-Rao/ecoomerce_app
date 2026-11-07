#!/usr/bin/env node
// Per-business builds of the store app, and the Super Admin app.
//
//   node tool/build_business/build.mjs <businessId>          print the build command
//   node tool/build_business/build.mjs <businessId> --run    run it
//   node tool/build_business/build.mjs superadmin [--web] [--run]
//
// Reads businesses/<businessId>.json:
//   { "businessId", "tenantId", "appName", "androidApplicationId" }
// and passes --dart-define=BUSINESS_ID / TENANT_ID plus the Gradle
// properties appId and appName (as ORG_GRADLE_PROJECT_* environment
// variables, read by android/app/build.gradle.kts). No dependencies.

import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');

export const SUPER_ADMIN = Object.freeze({
  target: 'lib/main_super_admin.dart',
  appId: 'com.hr.com.superadmin',
  appName: 'Super Admin',
});

const BUSINESS_ID = /^[a-z][a-z0-9-]{2,29}$/;
const ANDROID_ID = /^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$/;
// Same shape as tool/admin/src/platform-model.js TENANT_ID.
const TENANT_ID = /^[A-Za-z0-9][A-Za-z0-9-]{0,127}$/;

export class BuildError extends Error {}

/** Checks a businesses/<bid>.json object; returns it normalised. */
export function validateConfig(config, expectedId) {
  if (config === null || typeof config !== 'object' || Array.isArray(config)) {
    throw new BuildError('The config must be a JSON object.');
  }
  const { businessId, tenantId: rawTenantId = '', appName, androidApplicationId } = config;
  if (typeof businessId !== 'string' || !BUSINESS_ID.test(businessId)) {
    throw new BuildError(`businessId "${businessId}" must match ${BUSINESS_ID}.`);
  }
  if (expectedId && businessId !== expectedId) {
    throw new BuildError(`businesses/${expectedId}.json has businessId "${businessId}"; they must match.`);
  }
  if (typeof rawTenantId !== 'string') {
    throw new BuildError('tenantId must be a string (empty for the project pool).');
  }
  // Pasted ids often carry spaces; the value also ends up on a cmd.exe command line on Windows.
  const tenantId = rawTenantId.trim();
  if (tenantId !== '' && !TENANT_ID.test(tenantId)) {
    throw new BuildError(`tenantId "${tenantId}" is not an Identity Platform tenant id (letters, digits and '-', ` +
      'at most 128 characters, not starting with \'-\'). Copy it from Super Admin app > business > Profile.');
  }
  if (tenantId === '' && businessId !== 'babli') {
    throw new BuildError(`tenantId is empty: only "babli" may use the project pool. Create a tenant with\n` +
      `  node tool/admin/admin.js tenant create ${businessId} --project <project-id>`);
  }
  if (typeof appName !== 'string' || appName.trim() === '' || appName.length > 50) {
    throw new BuildError('appName must be 1-50 characters.');
  }
  if (typeof androidApplicationId !== 'string' || !ANDROID_ID.test(androidApplicationId)) {
    throw new BuildError(`androidApplicationId "${androidApplicationId}" is not a valid Android application id.`);
  }
  return { businessId, tenantId, appName: appName.trim(), androidApplicationId };
}

export function loadConfig(businessId, root = ROOT) {
  if (!BUSINESS_ID.test(businessId)) throw new BuildError(`"${businessId}" is not a valid business id.`);
  const file = join(root, 'businesses', `${businessId}.json`);
  if (!existsSync(file)) throw new BuildError(`Missing ${file}. Copy businesses/babli.json and edit it.`);
  let parsed;
  try {
    // Strip a UTF-8 BOM (PowerShell 5.1 Set-Content/Out-File -Encoding utf8, some editors).
    parsed = JSON.parse(readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
  } catch (e) {
    throw new BuildError(`${file} is not valid JSON: ${e.message}`);
  }
  return validateConfig(parsed, businessId);
}

/**
 * Every `flutter build apk` writes the same build/app/outputs/flutter-apk/app-<mode>.apk,
 * so each APK step copies it to build/outputs/<name>-<mode>.apk (paths relative to the root).
 */
function apkOutput(name, mode) {
  return {
    from: join('build', 'app', 'outputs', 'flutter-apk', `app-${mode}.apk`),
    to: join('build', 'outputs', `${name}-${mode}.apk`),
  };
}

/**
 * The commands to run: [{ label, args, env, output? }] where args are flutter
 * arguments, env the extra environment variables and output the APK copy
 * ({from, to}, see apkOutput) made after a successful build.
 */
export function planBuild(name, { web = false, mode = 'release', root = ROOT } = {}) {
  const modeFlag = `--${mode}`;
  if (name === 'superadmin') {
    const steps = [{
      label: 'Super Admin app (Android)',
      args: ['build', 'apk', modeFlag, '-t', SUPER_ADMIN.target],
      env: { ORG_GRADLE_PROJECT_appId: SUPER_ADMIN.appId, ORG_GRADLE_PROJECT_appName: SUPER_ADMIN.appName },
      output: apkOutput('superadmin', mode),
    }];
    const webStep = { label: 'Super Admin app (web)', args: ['build', 'web', modeFlag, '-t', SUPER_ADMIN.target], env: {} };
    return web ? [webStep] : [...steps, webStep];
  }
  const c = loadConfig(name, root);
  return [{
    label: `${c.appName} (${c.businessId})`,
    args: [
      'build', 'apk', modeFlag,
      `--dart-define=BUSINESS_ID=${c.businessId}`,
      `--dart-define=TENANT_ID=${c.tenantId}`,
    ],
    env: { ORG_GRADLE_PROJECT_appId: c.androidApplicationId, ORG_GRADLE_PROJECT_appName: c.appName },
    output: apkOutput(c.businessId, mode),
  }];
}

/** Copies the step's shared APK to its own name; returns the absolute path of the copy. */
export function keepOutput(step, root = ROOT) {
  const from = join(root, step.output.from);
  const to = join(root, step.output.to);
  if (!existsSync(from)) throw new BuildError(`Build output ${from} not found.`);
  mkdirSync(dirname(to), { recursive: true });
  copyFileSync(from, to);
  return to;
}

const quotePs = (v) => `'${String(v).replace(/'/g, "''")}'`;
const quoteSh = (v) => (/^[\w./=:@-]+$/.test(v) ? v : `'${String(v).replace(/'/g, `'\\''`)}'`);

/** Copy-paste text for PowerShell and for bash. */
export function describe(step) {
  const envPs = Object.entries(step.env).map(([k, v]) => `$env:${k} = ${quotePs(v)}`);
  const envSh = Object.entries(step.env).map(([k, v]) => `${k}=${quoteSh(v)}`);
  const flutter = ['flutter', ...step.args];
  return [
    `# ${step.label}`,
    '# PowerShell:',
    ...envPs,
    `${flutter.map((a) => (a.includes(' ') || a.endsWith('=') ? quotePs(a) : a)).join(' ')}`,
    ...(envPs.length ? [`Remove-Item ${Object.keys(step.env).map((k) => `Env:${k}`).join(', ')}`] : []),
    '# bash:',
    `${[...envSh, ...flutter.map(quoteSh)].join(' ')}`,
    ...(step.output ? [`# With --run the APK is then copied to ${step.output.to}`] : []),
  ].join('\n');
}

function parseArgs(argv) {
  const opts = { name: '', run: false, web: false, mode: 'release', help: false };
  for (const a of argv) {
    if (a === '--run') opts.run = true;
    else if (a === '--web') opts.web = true;
    else if (a === '--debug' || a === '--profile' || a === '--release') opts.mode = a.slice(2);
    else if (a === '-h' || a === '--help') opts.help = true;
    else if (a.startsWith('-')) throw new BuildError(`Unknown option ${a}`);
    else if (!opts.name) opts.name = a;
    else throw new BuildError(`Unexpected argument ${a}`);
  }
  return opts;
}

const USAGE = `Usage:
  node tool/build_business/build.mjs <businessId> [--run] [--debug|--profile|--release]
  node tool/build_business/build.mjs superadmin [--web] [--run]

Without --run the commands are only printed. See tool/build_business/README.md.`;

export function main(argv = process.argv.slice(2)) {
  let opts;
  try {
    opts = parseArgs(argv);
    if (opts.help || !opts.name) {
      console.log(USAGE);
      return opts.help ? 0 : 1;
    }
    const steps = planBuild(opts.name, { web: opts.web, mode: opts.mode });
    for (const step of steps) {
      console.log(describe(step));
      console.log('');
      if (!opts.run) continue;
      console.log(`> Running: flutter ${step.args.join(' ')}`);
      const result = spawnSync('flutter', step.args, {
        cwd: ROOT,
        stdio: 'inherit',
        env: { ...process.env, ...step.env },
        // flutter is a .bat file on Windows.
        shell: process.platform === 'win32',
      });
      if (result.error) throw new BuildError(`Could not start flutter: ${result.error.message}`);
      if (result.status !== 0) return result.status ?? 1;
      if (step.output) console.log(`> APK: ${keepOutput(step)}`);
    }
    if (!opts.run) console.log('(Printed only. Add --run to build.)');
    return 0;
  } catch (e) {
    if (e instanceof BuildError) {
      console.error(`Error: ${e.message}`);
      return 2;
    }
    throw e;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  process.exitCode = main();
}
