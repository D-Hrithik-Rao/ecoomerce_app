#!/usr/bin/env node
// Platform admin tool (multi-business, free Spark plan), Firebase Admin SDK:
//
//   node admin.js super-admin grant <email>  --project <id> [--dry-run]
//   node admin.js super-admin revoke <email> --project <id> [--dry-run]
//   node admin.js super-admin list           --project <id> [--json]
//   node admin.js tenant create <businessId> --project <id> [--dry-run] [--force]
//   node admin.js tenant list                --project <id> [--json]
//   node admin.js seed --business <bid> [--tenant-id <id>] --project <id> [--dry-run] [--force]
//
// The legacy single-store commands of set-admin.js (--email, --revoke, --list)
// work here too. Same project guard, credentials and exit codes: see README.md.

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
  projectRoot: path.resolve(here, '..', '..'),
});

process.exitCode = exitCode;
setTimeout(() => process.exit(exitCode), 5_000).unref();
