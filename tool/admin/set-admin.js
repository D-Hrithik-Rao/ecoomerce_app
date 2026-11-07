#!/usr/bin/env node
// Babli Fashions: LEGACY single-store admins (custom claim `admin: true` AND
// root Users/{uid}.role == 'admin') with the Firebase Admin SDK.
//
//   node set-admin.js --project hrecom-cf66a --list                                       list (read-only)
//   node set-admin.js --project hrecom-cf66a --email you@example.com --revoke             remove
//   node set-admin.js --project hrecom-cf66a --email you@example.com --legacy             grant (pre-v1 app only)
//   node set-admin.js --project hrecom-cf66a --email you@example.com --create --legacy    create + grant (pre-v1 only)
//
// The multi-business app (v1) ignores both: business admins come from licence
// keys (Super Admin app) or tool/migrate_tenant --admin-email, so grant and
// --create refuse without --legacy. See README.md.

import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));

const nodeMajor = Number(process.versions.node.split('.')[0]);
if (nodeMajor < 22) {
  console.error(`Error: Node.js 22 or newer is needed (this is Node.js ${process.versions.node}). Install the current LTS from https://nodejs.org and open a new terminal.`);
  process.exit(2);
}

let main;
try {
  ({ main } = await import('./src/cli.js'));
} catch (error) {
  if (error?.code === 'ERR_MODULE_NOT_FOUND' && /firebase-admin/.test(String(error.message))) {
    console.error(`Error: the tool's packages are not installed. Run "npm install --omit=dev" in ${here} first.`);
    process.exit(2);
  }
  throw error;
}

const exitCode = await main({
  argv: process.argv.slice(2),
  env: process.env,
  stdin: process.stdin,
  stdout: process.stdout,
  stderr: process.stderr,
  // The Flutter project folder (tool/admin/../..): a key file must not live in it.
  projectRoot: path.resolve(here, '..', '..'),
});

process.exitCode = exitCode;
// Do not let a lingering network handle keep the process alive.
setTimeout(() => process.exit(exitCode), 5_000).unref();
