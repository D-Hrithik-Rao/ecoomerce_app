// JSON backup of the legacy data, written to a folder outside the project
// and outside any git working tree (on the owner's PC D:\ itself is one).

import { mkdirSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { findGitWorkTree, isInside } from '../../admin/src/environment.js';
import { CliError, ExitCode } from '../../admin/src/errors.js';
import { toJsonValue } from '../../admin/src/firestore-values.js';
import { FLAT_COLLECTIONS, sourceCounts } from './plan.js';

export function defaultBackupRoot() {
  return path.join(os.homedir(), 'babli-migration-backups');
}

/** Refuses a backup folder inside the project or inside a git working tree. */
export function checkBackupRoot(root, { projectRoot, exists } = {}) {
  const resolved = path.resolve(root);
  if (projectRoot && isInside(resolved, path.resolve(projectRoot))) {
    throw new CliError(ExitCode.USAGE, `The backup folder ${resolved} is inside the project folder. Customer data must not end up in the repository.`,
      { hint: 'Use --backup-dir with a folder in your user profile, e.g. C:\\Users\\<you>\\babli-migration-backups.' });
  }
  const gitRoot = findGitWorkTree(resolved, exists);
  if (gitRoot) {
    throw new CliError(ExitCode.USAGE, `The backup folder ${resolved} is inside the git working tree ${gitRoot}; a "git add" there would pick up customer data.`,
      { hint: 'Use --backup-dir with a folder outside it, e.g. C:\\Users\\<you>\\babli-migration-backups.' });
  }
  return resolved;
}

const docs = (list) => list.map((doc) => ({ id: doc.id, ...(doc.uid ? { uid: doc.uid } : {}), data: toJsonValue(doc.data) }));

/**
 * Writes one JSON file per legacy collection (plus auth-users.json when given)
 * and a manifest. Returns the folder.
 */
export function writeBackup({ root, project, runId, source, authUsers = null, purpose }) {
  const dir = path.join(root, `${project}-${runId}`);
  mkdirSync(dir, { recursive: true });
  const write = (name, value) => writeFileSync(path.join(dir, name), `${JSON.stringify(value, null, 2)}\n`, 'utf8');
  for (const name of Object.keys(FLAT_COLLECTIONS)) write(`${name}.json`, docs(source.flat[name] ?? []));
  write('Users.json', docs(source.users));
  write('Users_Cart.json', docs(source.carts));
  write('Users_Favorites.json', docs(source.favorites));
  write('Users_Orders.json', docs(source.orders));
  if (authUsers) write('auth-users.json', authUsers);
  write('manifest.json', {
    project, runId, purpose, createdAt: new Date().toISOString(), counts: sourceCounts(source),
    authUsers: authUsers ? authUsers.length : null,
    note: 'Typed values are stored as {"__type": "timestamp" | "geopoint" | "reference" | "bytes", ...}. Password hashes are never written.',
  });
  return dir;
}

/** File (in a run's backup folder) with the target documents --force replaces. */
export const REPLACED_TARGETS_FILE = 'targets-replaced.json';

/**
 * Writes the current target documents that a --force run is about to
 * overwrite or merge ([{path, data}]), so changes made in the new app since
 * the last run can be restored by hand. Returns the file path.
 */
export function writeReplacedTargets(dir, targets) {
  const file = path.join(dir, REPLACED_TARGETS_FILE);
  writeFileSync(file, `${JSON.stringify(targets.map((target) => ({ path: target.path, data: toJsonValue(target.data) })), null, 2)}\n`, 'utf8');
  return file;
}
