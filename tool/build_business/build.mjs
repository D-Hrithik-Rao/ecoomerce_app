#!/usr/bin/env node
// Per-business builds of the store app, and the Super Admin app.
//
//   node tool/build_business/build.mjs <businessId>          print the build command
//   node tool/build_business/build.mjs <businessId> --run    run it
//   node tool/build_business/build.mjs superadmin [--web] [--run]
//   add --aab for a Play Store app bundle instead of an APK
//
// Reads businesses/<businessId>.json:
//   { "businessId", "tenantId", "appName", "androidApplicationId" }
// and passes --dart-define=BUSINESS_ID / TENANT_ID / APP_NAME plus the Gradle
// properties appId and appName (as ORG_GRADLE_PROJECT_* environment
// variables, read by android/app/build.gradle.kts). Files in
// businesses/<businessId>/res (launcher icons, splash) replace the shared
// Android resources for that build only. No dependencies.

import { spawnSync } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');

export const SUPER_ADMIN = Object.freeze({
  target: 'lib/main_super_admin.dart',
  appId: 'com.hr.com.superadmin',
  appName: 'Super Admin',
});

/** Shared Android resources (launcher icons, splash) a business may replace. */
export const ANDROID_RES = join('android', 'app', 'src', 'main', 'res');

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
  // It is passed as --dart-define=APP_NAME=...; on Windows through cmd.exe, where " and % can not be quoted safely.
  if (/["%\r\n]/.test(appName)) {
    throw new BuildError('appName may not contain double quotes, % or line breaks.');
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
    parsed = JSON.parse(readFileSync(file, 'utf8').replace(/^﻿/, ''));
  } catch (e) {
    throw new BuildError(`${file} is not valid JSON: ${e.message}`);
  }
  return validateConfig(parsed, businessId);
}

/**
 * Every `flutter build apk` writes the same build/app/outputs/flutter-apk/app-<mode>.apk
 * (`flutter build appbundle`: build/app/outputs/bundle/<mode>/app-<mode>.aab), so each
 * Android step copies it to build/outputs/<name>-<mode>.apk|aab (paths relative to the root).
 */
function androidOutput(name, mode, aab) {
  return aab
    ? { from: join('build', 'app', 'outputs', 'bundle', mode, `app-${mode}.aab`), to: join('build', 'outputs', `${name}-${mode}.aab`) }
    : { from: join('build', 'app', 'outputs', 'flutter-apk', `app-${mode}.apk`), to: join('build', 'outputs', `${name}-${mode}.apk`) };
}

/**
 * The commands to run: [{ label, args, env, output?, resources? }] where args are
 * flutter arguments, env the extra environment variables, output the APK / app
 * bundle copy ({from, to}, see androidOutput) made after a successful build and
 * resources the business's resource overlay (see resourceOverlay).
 */
export function planBuild(name, { web = false, mode = 'release', aab = false, root = ROOT } = {}) {
  const modeFlag = `--${mode}`;
  const kind = aab ? 'appbundle' : 'apk';
  if (name === 'superadmin') {
    const steps = [{
      label: 'Super Admin app (Android)',
      args: ['build', kind, modeFlag, '-t', SUPER_ADMIN.target],
      env: { ORG_GRADLE_PROJECT_appId: SUPER_ADMIN.appId, ORG_GRADLE_PROJECT_appName: SUPER_ADMIN.appName },
      output: androidOutput('superadmin', mode, aab),
    }];
    const webStep = { label: 'Super Admin app (web)', args: ['build', 'web', modeFlag, '-t', SUPER_ADMIN.target], env: {} };
    return web ? [webStep] : [...steps, webStep];
  }
  const c = loadConfig(name, root);
  return [{
    label: `${c.appName} (${c.businessId})`,
    args: [
      'build', kind, modeFlag,
      `--dart-define=BUSINESS_ID=${c.businessId}`,
      `--dart-define=TENANT_ID=${c.tenantId}`,
      // The store app's fallback business name (before Public/profile is read).
      `--dart-define=APP_NAME=${c.appName}`,
    ],
    env: { ORG_GRADLE_PROJECT_appId: c.androidApplicationId, ORG_GRADLE_PROJECT_appName: c.appName },
    output: androidOutput(c.businessId, mode, aab),
    resources: resourceOverlay(c.businessId, root),
  }];
}

function filesUnder(dir) {
  const out = [];
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) out.push(...filesUnder(full));
    else out.push(full);
  }
  return out;
}

/**
 * businesses/<bid>/res/** (e.g. mipmap-hdpi/ic_launcher.png, drawable/launch_background.xml)
 * laid over android/app/src/main/res for this business's build only:
 * [{from, to}] relative to the root, empty when the business has no res folder.
 */
export function resourceOverlay(businessId, root = ROOT) {
  const base = join('businesses', businessId, 'res');
  const dir = join(root, base);
  if (!existsSync(dir)) return [];
  return filesUnder(dir).map((file) => {
    const rel = relative(dir, file);
    return { from: join(base, rel), to: join(ANDROID_RES, rel) };
  }).sort((a, b) => a.to.localeCompare(b.to));
}

/**
 * Copies the overlay files in and returns a function that puts the shared
 * files back exactly as they were (files the overlay added are removed).
 */
export function applyOverlay(overlay, root = ROOT) {
  const saved = overlay.map(({ to }) => {
    const target = join(root, to);
    return { target, before: existsSync(target) ? readFileSync(target) : null };
  });
  const restore = () => {
    for (const { target, before } of saved) {
      if (before === null) rmSync(target, { force: true });
      else writeFileSync(target, before);
    }
  };
  try {
    for (const { from, to } of overlay) {
      mkdirSync(dirname(join(root, to)), { recursive: true });
      copyFileSync(join(root, from), join(root, to));
    }
  } catch (e) {
    restore();
    throw e;
  }
  return restore;
}

/**
 * True when android/key.properties exists (the Play upload key, see README):
 * without it a release build is signed with the debug key.
 */
export function hasReleaseSigning(root = ROOT) {
  return existsSync(join(root, 'android', 'key.properties'));
}

/** Copies the step's shared APK / app bundle to its own name; returns the absolute path of the copy. */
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
const outputKind = (step) => (step.output.to.endsWith('.aab') ? 'app bundle' : 'APK');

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
    ...(step.output ? [`# With --run the ${outputKind(step)} is then copied to ${step.output.to}`] : []),
    ...(step.resources?.length
      ? [`# With --run ${step.resources.length} file(s) from businesses/<id>/res replace ${ANDROID_RES} during the build, then are restored`]
      : []),
  ].join('\n');
}

function parseArgs(argv) {
  const opts = { name: '', run: false, web: false, aab: false, mode: 'release', help: false };
  for (const a of argv) {
    if (a === '--run') opts.run = true;
    else if (a === '--web') opts.web = true;
    else if (a === '--aab') opts.aab = true;
    else if (a === '--debug' || a === '--profile' || a === '--release') opts.mode = a.slice(2);
    else if (a === '-h' || a === '--help') opts.help = true;
    else if (a.startsWith('-')) throw new BuildError(`Unknown option ${a}`);
    else if (!opts.name) opts.name = a;
    else throw new BuildError(`Unexpected argument ${a}`);
  }
  return opts;
}

const USAGE = `Usage:
  node tool/build_business/build.mjs <businessId> [--run] [--aab] [--debug|--profile|--release]
  node tool/build_business/build.mjs superadmin [--web] [--aab] [--run]

  --aab   a Play Store app bundle (build/outputs/<name>-<mode>.aab) instead of an APK

Without --run the commands are only printed. See tool/build_business/README.md.`;

/** [arg] for cmd.exe: wrapped in double quotes when it has spaces or cmd metacharacters. */
export function windowsArg(arg) {
  return /[\s&|<>^()]/.test(arg) ? `"${arg}"` : arg;
}

/** Runs flutter for one step, with the business's resource overlay in place meanwhile. */
function runStep(step, name) {
  const restore = step.resources?.length ? applyOverlay(step.resources) : null;
  try {
    if (restore) console.log(`> Using ${step.resources.length} resource file(s) from businesses/${name}/res`);
    console.log(`> Running: flutter ${step.args.join(' ')}`);
    // shell:true (flutter is a .bat on Windows) joins the arguments unquoted, so an
    // argument with spaces (APP_NAME=Babli Fashions) is wrapped in double quotes.
    const args = process.platform === 'win32' ? step.args.map(windowsArg) : step.args;
    return spawnSync('flutter', args, {
      cwd: ROOT,
      stdio: 'inherit',
      env: { ...process.env, ...step.env },
      // flutter is a .bat file on Windows.
      shell: process.platform === 'win32',
    });
  } finally {
    if (restore) {
      restore();
      console.log(`> Restored ${ANDROID_RES}`);
    }
  }
}

export function main(argv = process.argv.slice(2)) {
  let opts;
  try {
    opts = parseArgs(argv);
    if (opts.help || !opts.name) {
      console.log(USAGE);
      return opts.help ? 0 : 1;
    }
    if (opts.web && opts.aab) throw new BuildError('--aab is for Android builds; leave out --web.');
    const steps = planBuild(opts.name, { web: opts.web, mode: opts.mode, aab: opts.aab });
    if (opts.mode === 'release' && steps.some((s) => s.output) && !hasReleaseSigning()) {
      console.warn('Warning: android/key.properties is missing, so release builds are signed with the DEBUG key. '
        + 'Fine for testing; Google Play needs your upload key (tool/build_business/README.md, "Publishing on Google Play").');
      console.log('');
    }
    for (const step of steps) {
      console.log(describe(step));
      console.log('');
      if (!opts.run) continue;
      const result = runStep(step, opts.name);
      if (result.error) throw new BuildError(`Could not start flutter: ${result.error.message}`);
      if (result.status !== 0) return result.status ?? 1;
      if (step.output) console.log(`> ${outputKind(step) === 'APK' ? 'APK' : 'App bundle'}: ${keepOutput(step)}`);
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
