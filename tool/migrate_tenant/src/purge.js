// purge-legacy: deletes today's top-level store data (Categories, Products,
// Banners, Users with Cart/Favorites/Orders, OrderAudits, AdminAuditLog),
// but only when
//   - a successful migration run finished at least --min-age-days ago, and
//   - every legacy document still has its copy under Businesses/babli, or
//     had one that the new app deleted since (the runs' CopiedPaths ledger);
//     otherwise re-run the migration first, and
//   - a fresh backup has been written.
// Without --apply it only shows what would be deleted.

import { markDeleted, planSync } from '../../admin/src/doc-sync.js';
import { CliError, ExitCode } from '../../admin/src/errors.js';
import { assertProjectBeforeWrite } from '../../admin/src/operations.js';
import { MIGRATION_RUNS } from '../../admin/src/platform-model.js';
import { writePlatformAudit } from '../../admin/src/platform-ops.js';
import { FieldValue, Timestamp } from '../../admin/src/sdk.js';
import { checkBackupRoot, defaultBackupRoot, writeBackup } from './backup.js';
import { makeRunId, printCounts } from './migrate.js';
import { BUSINESS_ID, LEGACY_COLLECTIONS, clashingOrderIds, planCopy, sourceCounts } from './plan.js';
import { existingOrderOwners, ledgerPaths, readSource } from './source.js';

const DAY_MS = 24 * 60 * 60 * 1000;

function finishedMillis(data) {
  return data.finishedAt instanceof Timestamp ? data.finishedAt.toMillis() : null;
}

/** The newest successful migrate run, and whether it is old enough. Pure apart from the input. */
export function eligibleRun(runs, { now, minAgeDays }) {
  const successful = runs
    .filter((run) => run.data.kind === 'migrate' && run.data.status === 'success' && finishedMillis(run.data) !== null)
    .sort((a, b) => finishedMillis(b.data) - finishedMillis(a.data));
  const latest = successful[0] ?? null;
  const cutoff = now.getTime() - minAgeDays * DAY_MS;
  const oldEnough = successful.find((run) => finishedMillis(run.data) <= cutoff) ?? null;
  return { latest, eligible: oldEnough, cutoff };
}

export async function runPurge(session, args, { projectRoot, now = new Date() }) {
  const { db, io } = session;
  const runs = (await db.collection(MIGRATION_RUNS).where('status', '==', 'success').get())
    .docs.map((doc) => ({ id: doc.id, data: doc.data() }));
  const { latest, eligible } = eligibleRun(runs, { now, minAgeDays: args.minAgeDays });
  if (!latest) {
    throw new CliError(ExitCode.REFUSED, `No successful migration run is recorded in ${MIGRATION_RUNS}, so the old data is kept. Nothing was deleted.`,
      { hint: 'Run the migration with --apply first.' });
  }
  if (!eligible) {
    const finished = new Date(finishedMillis(latest.data));
    const allowed = new Date(finished.getTime() + args.minAgeDays * DAY_MS);
    throw new CliError(ExitCode.REFUSED,
      `The last successful migration run (${latest.id}) finished on ${finished.toISOString().slice(0, 10)}; purge-legacy waits ${args.minAgeDays} day(s), until ${allowed.toISOString().slice(0, 10)}. Nothing was deleted.`);
  }
  io.info(`Based on migration run ${eligible.id} (finished ${new Date(finishedMillis(eligible.data)).toISOString().slice(0, 10)}).`);

  const source = await readSource(db);
  const counts = sourceCounts(source);
  printCounts(io, 'Old data that would be deleted:', counts);
  const total = Object.values(counts).reduce((sum, count) => sum + count, 0);
  if (total === 0) {
    io.info('');
    io.info('There is no old data left. Nothing to do.');
    return { deleted: false, counts };
  }

  // Every legacy document must have its copy (late changes need a re-run first). A copy
  // that an earlier run made and the new app deleted since counts: it was deleted on purpose.
  const owners = await existingOrderOwners(db, BUSINESS_ID, clashingOrderIds(source.orders).keys());
  const copy = planCopy(source, { businessId: BUSINESS_ID, existingOwners: owners });
  const known = await ledgerPaths(db, BUSINESS_ID);
  const planned = markDeleted(await planSync(db, copy.items.filter((item) => item.kind === 'copy')), known);
  const missing = planned.filter((item) => item.status === 'missing');
  const deletedInApp = planned.filter((item) => item.status === 'deleted').length;
  if (missing.length > 0) {
    throw new CliError(ExitCode.REFUSED,
      `${missing.length} old document(s) have no copy under Businesses/${BUSINESS_ID} (e.g. ${missing.slice(0, 3).map((item) => item.path).join(', ')}). Nothing was deleted.`,
      { hint: 'Run the migration again with --apply to copy them, then purge.' });
  }

  if (deletedInApp > 0) {
    io.info('');
    io.info(`${deletedInApp} old document(s) were copied and later deleted in the new app; their old versions are deleted too.`);
  }

  const runId = makeRunId(now);
  const backupDir = writeBackup({
    root: checkBackupRoot(args.backupDir ?? defaultBackupRoot(), { projectRoot }), project: session.project, runId, source,
    purpose: args.dryRun ? 'purge-legacy (dry run)' : 'purge-legacy',
  });
  io.info('');
  io.info(`Backup written to ${backupDir}`);

  if (args.dryRun) {
    io.info('');
    io.info('Dry run: nothing was deleted. Run again with --apply to delete the old data.');
    return { deleted: false, counts, backupDir };
  }

  for (const name of LEGACY_COLLECTIONS) {
    assertProjectBeforeWrite(session);
    await db.recursiveDelete(db.collection(name));
  }
  await db.collection(MIGRATION_RUNS).doc(runId).set({
    kind: 'purge', runId, businessId: BUSINESS_ID, status: 'success', basedOnRun: eligible.id,
    deletedCounts: counts, deletedInApp, backupDir, startedAt: Timestamp.fromDate(now), finishedAt: FieldValue.serverTimestamp(),
    actor: 'tool/migrate_tenant', actorPrincipal: session.principal,
  });
  await writePlatformAudit(session, {
    action: 'purgeLegacyData', businessId: BUSINESS_ID, target: { type: 'business', id: BUSINESS_ID }, details: { runId, basedOnRun: eligible.id, counts },
  });
  io.info('');
  io.info(`Done: the old top-level data is deleted (${MIGRATION_RUNS}/${runId}). The backup stays in ${backupDir}.`);
  return { deleted: true, counts, backupDir };
}
