// The Babli migration: preflight and backup, business documents, data copy,
// admins, optional sign-in accounts into a tenant, verification and the
// MigrationRuns record. Safe to re-run: identical targets are skipped,
// differing ones are reported (overwritten only with --force), and the
// source is never deleted (that is purge-legacy, much later).

import { randomBytes } from 'node:crypto';

import { applySync, planSync, summarize } from '../../admin/src/doc-sync.js';
import { CliError, ExitCode } from '../../admin/src/errors.js';
import { assertProjectBeforeWrite } from '../../admin/src/operations.js';
import {
  BUSINESSES, MIGRATION_RUNS, PLATFORM_ADMINS, TENANTS, tenantKey,
} from '../../admin/src/platform-model.js';
import {
  assertTenantSlotFree,
  businessBootstrapItems,
  mapTenantError,
  platformBootstrapItems,
  printSyncSummary,
  writePlatformAudit,
} from '../../admin/src/platform-ops.js';
import { FieldValue, Timestamp } from '../../admin/src/sdk.js';
import { importAccounts, planAuthImport } from './auth-import.js';
import { checkBackupRoot, defaultBackupRoot, writeBackup } from './backup.js';
import {
  BUSINESS_ID, BUSINESS_NAME, DEFAULT_SHIPPING_FEE, clashingOrderIds, planCopy, sourceCounts, verifyPlanned,
} from './plan.js';
import {
  accountForBackup, existingBusinessUsers, existingOrderOwners, listAllUsers, readSource, removedAdminUids, unknownRootCollections,
} from './source.js';

/** "20261106-142233-a1b2": sortable, unique enough for one operator. */
export function makeRunId(now = new Date()) {
  const stamp = now.toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
  return `${stamp}-${randomBytes(2).toString('hex')}`;
}

function table(io, header, rows) {
  const widths = header.map((title, column) => Math.max(title.length, ...rows.map((row) => String(row[column]).length)));
  const line = (cells) => `  ${cells.map((cell, column) => String(cell).padEnd(widths[column])).join('  ')}`.trimEnd();
  io.info(line(header));
  for (const row of rows) io.info(line(row));
}

export function printCounts(io, title, counts) {
  io.info(title);
  table(io, ['COLLECTION', 'DOCS'], Object.entries(counts).map(([name, count]) => [name, count]));
}

/** uid -> {email, displayName} for each --admin-email (project-level account, else a legacy profile). */
async function resolveAdminEmails(session, emails) {
  const { auth, db } = session;
  const found = new Map();
  for (const email of emails) {
    let account = null;
    try {
      const user = await auth.getUserByEmail(email);
      account = { uid: user.uid, email: user.email ?? email, displayName: user.displayName ?? null };
    } catch (error) {
      if (error?.code !== 'auth/user-not-found') throw error;
      const profiles = await db.collection('Users').where('email', '==', email).limit(2).get();
      if (profiles.size === 1) account = { uid: profiles.docs[0].id, email, displayName: null };
    }
    if (!account) {
      throw new CliError(ExitCode.USER_NOT_FOUND, `--admin-email ${email}: no sign-in account or Users profile with this email exists. Nothing changed.`);
    }
    found.set(account.uid, { email: account.email, displayName: account.displayName });
  }
  return found;
}

/** Refuses an unknown tenant (the Auth emulator creates any tenant on access, so this is unit-tested with a fake). */
export async function ensureTenantExists(auth, tenantId) {
  try {
    await auth.tenantManager().getTenant(tenantId);
  } catch (error) {
    if (error?.code === 'auth/tenant-not-found') {
      throw new CliError(ExitCode.REFUSED, `The tenant "${tenantId}" does not exist in this project. Nothing changed.`,
        { hint: 'Create it with: node ..\\admin\\admin.js tenant create babli --project <id>, then use the printed tenant id.' });
    }
    throw mapTenantError(error) ?? error;
  }
}

async function activeSuperAdminUids(db) {
  const snapshot = await db.collection(PLATFORM_ADMINS).where('active', '==', true).get();
  return new Set(snapshot.docs.map((doc) => doc.id));
}

async function existingTenantUids(tenantAuth, uids) {
  const found = new Set();
  for (let i = 0; i < uids.length; i += 100) {
    const result = await tenantAuth.getUsers(uids.slice(i, i + 100).map((uid) => ({ uid })));
    for (const user of result.users) found.add(user.uid);
  }
  return found;
}

/** Total docs of each real (non-wildcard) target collection. */
async function targetTotals(db, labels) {
  const totals = {};
  for (const label of labels) {
    if (label.includes('*')) continue;
    const snapshot = await db.collection(label).count().get();
    totals[label] = snapshot.data().count;
  }
  return totals;
}

/**
 * Runs the migration. Returns a summary object (also used by the tests).
 * @param {{projectRoot: string, now?: Date}} context
 */
export async function runMigrate(session, args, { projectRoot, now = new Date() }) {
  const { auth, db, io } = session;
  const runId = makeRunId(now);
  const tenantId = args.tenantId;
  const tenantAuth = tenantId ? auth.tenantManager().authForTenant(tenantId) : null;

  io.info(`Run ${runId}: business "${BUSINESS_ID}", tenantId ${tenantId ? `"${tenantId}"` : "'' (project-level pool, Spark legacy mode)"}`);
  io.info('');

  // 1. Preflight.
  await assertTenantSlotFree(db, tenantId, BUSINESS_ID);
  if (tenantId) await ensureTenantExists(auth, tenantId);
  const extraAdmins = await resolveAdminEmails(session, args.adminEmails);
  const source = await readSource(db);
  const counts = sourceCounts(source);
  printCounts(io, 'Source (today\'s single-store data):', counts);
  const unknown = await unknownRootCollections(db);
  if (unknown.length > 0) io.warn(`Not migrated (unknown root collections, left as they are): ${unknown.join(', ')}`);

  let projectUsers = null;
  let superAdmins = new Set();
  if (tenantId) {
    projectUsers = await listAllUsers(auth);
    superAdmins = await activeSuperAdminUids(db);
    io.info(`  Sign-in accounts in the project pool: ${projectUsers.length} (Super Admins stay there: ${superAdmins.size})`);
  }

  const backupRoot = checkBackupRoot(args.backupDir ?? defaultBackupRoot(), { projectRoot });
  const backupDir = writeBackup({
    root: backupRoot, project: session.project, runId, source, purpose: args.dryRun ? 'migrate (dry run)' : 'migrate',
    authUsers: projectUsers ? projectUsers.map(accountForBackup) : null,
  });
  io.info('');
  io.info(`Backup written to ${backupDir}`);

  // 2-4. Business documents, data copy and admins.
  const clashIds = [...clashingOrderIds(source.orders).keys()];
  const owners = await existingOrderOwners(db, BUSINESS_ID, clashIds);
  const profileUids = new Set([...source.users.map((doc) => doc.id), ...extraAdmins.keys()]);
  const existingUsers = await existingBusinessUsers(db, BUSINESS_ID, profileUids);
  const removedAdmins = await removedAdminUids(db, BUSINESS_ID);
  const copy = planCopy(source, { businessId: BUSINESS_ID, existingOwners: owners, extraAdmins, existingUsers, removedAdmins });
  const items = [
    ...platformBootstrapItems(),
    ...businessBootstrapItems({ businessId: BUSINESS_ID, name: BUSINESS_NAME, tenantId, shippingFee: DEFAULT_SHIPPING_FEE }),
    ...copy.items,
  ];
  const planned = await planSync(db, items);
  printSyncSummary(io, planned, { force: args.force, dryRun: args.dryRun });

  if (copy.renamed.length > 0) {
    io.info('');
    io.info(`Order id clashes between different users (${copy.renamed.length}), renamed to {orderId}_{uid}:`);
    for (const clash of copy.renamed) io.info(`  - Users/${clash.uid}/Orders/${clash.orderId} -> ${BUSINESSES}/${BUSINESS_ID}/Orders/${clash.targetId} (the id stays with ${clash.keptBy})`);
  }
  io.info('');
  io.info(copy.admins.length > 0 ? `Admins of ${BUSINESS_ID} (role 'admin' + Admins/{uid}, keyId 'migrated'):` : `No admins found: activate one later with an admin key, or re-run with --admin-email.`);
  for (const admin of copy.admins) io.info(`  - ${admin.email || '(no email)'} (${admin.uid}, ${admin.source})`);
  for (const kept of copy.rolesKept) {
    io.warn(`${BUSINESSES}/${BUSINESS_ID}/Users/${kept.uid} is not made an admin: ${kept.reason}; its role stays ${JSON.stringify(kept.role ?? '(none)')}. Use an admin key to make them an admin again.`);
  }

  // 5 (plan). Sign-in accounts into the tenant.
  let authPlan = null;
  if (tenantId) {
    const candidates = projectUsers.filter((user) => !superAdmins.has(user.uid)).map((user) => user.uid);
    const existing = await existingTenantUids(tenantAuth, candidates);
    authPlan = planAuthImport(projectUsers, { excludeUids: superAdmins, existingInTenant: existing, force: args.force, withHash: Boolean(args.hash) });
    io.info('');
    io.info(`Sign-in accounts -> tenant "${tenantId}": ${authPlan.toImport.length} to import, ${authPlan.alreadyInTenant.length} already there${args.force ? ' (re-imported, --force)' : ''}, ${authPlan.excluded.length} Super Admin(s) left at project level.`);
    io.info(args.hash ? '  Passwords: carried over with the Firebase SCRYPT parameters.' : '  Passwords: NOT carried over (no --hash-key etc.).');
    if (authPlan.needReset.length > 0) {
      io.info(`  These ${authPlan.needReset.length} account(s) must reset their password ("Forgot password" in the app):`);
      for (const user of authPlan.needReset) io.info(`    - ${user.email ?? '(no email)'} (${user.uid})`);
    }
  }

  const summary = {
    runId, backupDir, counts, renamed: copy.renamed, admins: copy.admins, rolesKept: copy.rolesKept, planned,
    results: summarize(planned, { force: args.force }), authPlan,
  };
  if (args.dryRun) {
    io.info('');
    io.info('Dry run: nothing was written to Firebase. Run again with --apply to migrate.');
    return summary;
  }

  // Apply.
  assertProjectBeforeWrite(session);
  await applySync(db, planned, { force: args.force, beforeWrite: () => assertProjectBeforeWrite(session) });
  let authResult = null;
  if (authPlan && authPlan.toImport.length > 0) {
    authResult = await importAccounts(tenantAuth, authPlan.toImport, { hash: args.hash, beforeWrite: () => assertProjectBeforeWrite(session) });
    io.info('');
    io.info(`Imported ${authResult.imported} sign-in account(s) into tenant "${tenantId}".`);
    for (const failure of authResult.failures) io.warn(`Account ${failure.uid} was not imported: ${failure.message}`);
  }

  // 6. Verify.
  const replanned = await planSync(db, copy.items);
  const verification = verifyPlanned(replanned, copy.expected);
  const totals = await targetTotals(db, Object.keys(copy.expected));
  const authOk = !authResult || authResult.failures.length === 0;
  const ok = verification.ok && authOk;
  io.info('');
  io.info('Verification (every source document has its copy):');
  table(io, ['TARGET', 'SOURCE', 'COPIED', 'IDENTICAL', 'DIFFERENT', 'MISSING', 'TARGET TOTAL'],
    Object.entries(verification.byLabel).map(([label, row]) => [
      label, row.source, row.target, row.identical, row.different, row.missing, totals[label] ?? '-',
    ]));
  for (const [label, total] of Object.entries(totals)) {
    const expected = verification.byLabel[label]?.source ?? 0;
    if (total > expected) io.info(`  Note: ${label} has ${total - expected} more document(s) than the source (written by the new app).`);
  }

  const status = ok ? 'success' : 'mismatch';
  assertProjectBeforeWrite(session);
  await db.collection(MIGRATION_RUNS).doc(runId).set({
    kind: 'migrate',
    runId,
    businessId: BUSINESS_ID,
    tenantId,
    tenantKey: tenantKey(tenantId),
    status,
    force: args.force,
    startedAt: Timestamp.fromDate(now),
    finishedAt: FieldValue.serverTimestamp(),
    sourceCounts: counts,
    results: summary.results,
    verification: verification.byLabel,
    renamedOrders: copy.renamed,
    admins: copy.admins,
    rolesKept: copy.rolesKept,
    auth: authPlan ? {
      imported: authResult?.imported ?? 0,
      failures: authResult?.failures ?? [],
      alreadyInTenant: authPlan.alreadyInTenant.length,
      superAdminsExcluded: authPlan.excluded.length,
      passwordsCarried: Boolean(args.hash),
      needPasswordReset: authPlan.needReset,
    } : null,
    backupDir,
    actor: 'tool/migrate_tenant',
    actorPrincipal: session.principal,
  });
  await writePlatformAudit(session, {
    action: 'migrateBusiness', businessId: BUSINESS_ID, target: { type: 'business', id: BUSINESS_ID },
    details: { runId, status, tenantId, mapping: `${TENANTS}/${tenantKey(tenantId)}` },
  });
  summary.verification = verification;
  summary.status = status;
  summary.authResult = authResult;
  io.info('');
  if (!ok) {
    throw new CliError(ExitCode.UNEXPECTED,
      `Migration run ${runId} finished, but the verification found missing copies or failed account imports (recorded in ${MIGRATION_RUNS}/${runId}).`,
      { hint: 'Run the same command again; it only writes what is still missing.' });
  }
  io.info(`Done: migration run ${runId} succeeded (${MIGRATION_RUNS}/${runId}). The old data is untouched.`);
  io.info('Re-run it after go-live to catch late changes. purge-legacy can delete the old data 30 days after a successful run.');
  return summary;
}
