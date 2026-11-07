// Plan-then-apply writer for documents the tools create or copy. Used by
// `seed`, `tenant create` and tool/migrate_tenant so every re-run is safe:
//
//   kind 'copy'       the target must equal `data` exactly. Missing -> create;
//                     identical -> skip; different -> reported, overwritten
//                     (full set) only with force.
//   kind 'bootstrap'  only the keys of `data` (minus `ignore`) are compared.
//                     Missing -> create; different -> reported, merged only
//                     with force (createdAt and other fields are kept).
//   kind 'ifAbsent'   created when missing, never compared or overwritten.
//
// markDeleted() gives a missing target the status 'deleted' when an earlier
// run is known to have copied it (tool/migrate_tenant's ledger). The new app
// deleted it on purpose, so it is skipped and never created again.
//
// `stamps.create` / `stamps.update` name fields set to the server time when
// the document is created / overwritten.

import { FieldValue } from 'firebase-admin/firestore';

import { differingFields, firestoreEqual } from './firestore-values.js';

const READ_CHUNK = 100;
const WRITE_CHUNK = 400;

/**
 * @typedef {{path: string, data: object, kind: 'copy'|'bootstrap'|'ifAbsent', label?: string,
 *   ignore?: string[], stamps?: {create?: string[], update?: string[]}}} SyncItem
 * @typedef {SyncItem & {status: 'missing'|'identical'|'different'|'present'|'deleted', diff: string[]}} PlannedItem
 */

function compare(item, existing) {
  if (item.kind === 'ifAbsent') return { status: 'present', diff: [] };
  if (item.kind === 'copy') {
    return firestoreEqual(existing, item.data)
      ? { status: 'identical', diff: [] }
      : { status: 'different', diff: differingFields(existing, item.data) };
  }
  const ignore = new Set(item.ignore ?? []);
  const diff = Object.keys(item.data).filter((key) => !ignore.has(key) && !firestoreEqual(existing[key], item.data[key])).sort();
  return diff.length === 0 ? { status: 'identical', diff } : { status: 'different', diff };
}

/** Reads every target and classifies it. Nothing is written. */
export async function planSync(db, items) {
  const planned = [];
  for (let i = 0; i < items.length; i += READ_CHUNK) {
    const chunk = items.slice(i, i + READ_CHUNK);
    const snapshots = await db.getAll(...chunk.map((item) => db.doc(item.path)));
    chunk.forEach((item, index) => {
      const snapshot = snapshots[index];
      planned.push({ ...item, ...(snapshot.exists ? compare(item, snapshot.data()) : { status: 'missing', diff: [] }) });
    });
  }
  return planned;
}

/**
 * Planned items whose missing target is in [knownPaths] (copied by an earlier
 * run, so deleted since then) get the status 'deleted', which is skipped.
 * @param {Set<string>} knownPaths
 */
export function markDeleted(planned, knownPaths) {
  return planned.map((item) => (item.status === 'missing' && knownPaths.has(item.path) ? { ...item, status: 'deleted' } : item));
}

function stamped(data, fields) {
  const out = { ...data };
  for (const field of fields ?? []) out[field] = FieldValue.serverTimestamp();
  return out;
}

/** What applySync would do with this item: 'create', 'overwrite', 'merge' or 'skip'. */
export function actionFor(item, { force }) {
  if (item.status === 'missing') return 'create';
  if (item.status === 'different' && force) return item.kind === 'copy' ? 'overwrite' : 'merge';
  return 'skip';
}

/**
 * Writes the planned items (batches of 400). Missing documents are created
 * with create(), so a document written meanwhile by someone else is never
 * replaced silently: the batch fails and the run can be repeated.
 * @param {(() => void)} [beforeWrite] called before each batch (project guard)
 */
export async function applySync(db, planned, { force = false, beforeWrite } = {}) {
  const writes = planned.map((item) => ({ item, action: actionFor(item, { force }) })).filter((entry) => entry.action !== 'skip');
  for (let i = 0; i < writes.length; i += WRITE_CHUNK) {
    beforeWrite?.();
    const batch = db.batch();
    for (const { item, action } of writes.slice(i, i + WRITE_CHUNK)) {
      const ref = db.doc(item.path);
      if (action === 'create') batch.create(ref, stamped(item.data, item.stamps?.create));
      else if (action === 'overwrite') batch.set(ref, stamped(item.data, item.stamps?.update));
      else {
        const ignore = new Set(item.ignore ?? []);
        const patch = Object.fromEntries(Object.entries(item.data).filter(([key]) => !ignore.has(key)));
        batch.set(ref, stamped(patch, item.stamps?.update), { merge: true });
      }
    }
    await batch.commit();
  }
  return summarize(planned, { force, applied: true });
}

/**
 * Counts per label: {total, created, identical, different, overwritten, present, deleted}.
 * Without `applied`, "created" and "overwritten" are what a run would do.
 */
export function summarize(planned, { force = false } = {}) {
  const byLabel = {};
  for (const item of planned) {
    const label = item.label ?? item.path.split('/').slice(0, -1).join('/');
    const row = (byLabel[label] ??= { total: 0, created: 0, identical: 0, different: 0, overwritten: 0, present: 0, deleted: 0 });
    row.total += 1;
    if (item.status === 'missing') row.created += 1;
    else if (item.status === 'identical') row.identical += 1;
    else if (item.status === 'present') row.present += 1;
    else if (item.status === 'deleted') row.deleted += 1;
    else {
      row.different += 1;
      if (force) row.overwritten += 1;
    }
  }
  return byLabel;
}

/** Report lines for differing targets (paths and field names only, never values). */
export function differenceLines(planned, { force = false, limit = 50 } = {}) {
  const different = planned.filter((item) => item.status === 'different');
  const lines = different.slice(0, limit).map((item) => `${item.path}: differs in ${item.diff.join(', ') || '(field types)'}${force ? ' -> overwritten (--force)' : ' -> kept (use --force to overwrite)'}`);
  if (different.length > limit) lines.push(`... and ${different.length - limit} more`);
  return lines;
}
