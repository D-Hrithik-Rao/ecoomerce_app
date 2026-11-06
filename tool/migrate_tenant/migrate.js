#!/usr/bin/env node
// Babli migration (multi-business v1, free Spark plan): copies today's
// single-store data into Businesses/babli and, with --tenant-id, the sign-in
// accounts into Babli's tenant. Dry run by default; --apply writes.
//
//   node migrate.js --project <id>                    dry run + backup
//   node migrate.js --project <id> --apply            migrate
//   node migrate.js purge-legacy --project <id>       (30 days later) delete the old data
//
// Reuses tool/admin (its firebase-admin install and its safety checks): run
// "npm install --omit=dev" in ..\admin first. See README.md.

import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const adminDir = path.resolve(here, '..', 'admin');

const nodeMajor = Number(process.versions.node.split('.')[0]);
if (nodeMajor < 22) {
  console.error(`Error: Node.js 22 or newer is needed (this is Node.js ${process.versions.node}).`);
  process.exit(2);
}
if (!existsSync(path.join(adminDir, 'node_modules', 'firebase-admin'))) {
  console.error(`Error: this tool uses the packages of tool/admin, which are not installed. Run "npm install --omit=dev" in ${adminDir} first.`);
  process.exit(2);
}

const { main } = await import('./src/cli.js');
const exitCode = await main({
  argv: process.argv.slice(2),
  env: process.env,
  stdout: process.stdout,
  stderr: process.stderr,
  projectRoot: path.resolve(here, '..', '..'),
});

process.exitCode = exitCode;
setTimeout(() => process.exit(exitCode), 5_000).unref();
