#!/usr/bin/env node
// Babli Fashions: make the first store admin (and later add, remove or list
// admins) with the Firebase Admin SDK.
//
//   node set-admin.js --project hrecom-cf66a --email you@example.com            grant
//   node set-admin.js --project hrecom-cf66a --email you@example.com --create   create + grant
//   node set-admin.js --project hrecom-cf66a --email you@example.com --revoke   remove
//   node set-admin.js --project hrecom-cf66a --list                             list
//
// Admin = custom claim `admin: true` AND Users/{uid}.role == 'admin' (both are
// required by firestore.rules). See README.md for the full Windows walkthrough,
// credentials handling and exit codes; node set-admin.js --help for a summary.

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
