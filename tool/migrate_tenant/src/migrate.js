// The Babli migration: preflight and backup, business documents, data copy,
// admins, optional sign-in accounts into a tenant, verification and the
// MigrationRuns record. Safe to re-run: identical targets are skipped,
// differing ones are reported (overwritten only with --force, after a backup
// of what is replaced), documents an earlier run copied and the new app then
// deleted stay deleted (the run's CopiedPaths ledger), and the source is
// never deleted (that is purge-legacy, much later).

import { randomBytes } from 'node:crypto';

import { actionFor, applySync, markDeleted, planSync, summarize } from '../../admin/src/doc-sync.js';
import { CliError, ExitCode } from '../../admin/src/errors.js';
import { assertProjectBeforeWrite } from '../../admin/src/operations.js';
import {
  BUSINESSES, DEFAULT_TENANT_KEY, MIGRATION_RUNS, PLATFORM_ADMINS, TENANTS, TOOL_ACTOR, tenantKey,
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
import { importAccounts, planAuthImport, unusableHashUsers } from './auth-import.js';
import { checkBackupRoot, defaultBackupRoot, writeBackup, writeReplacedTargets } from './backup.js';
import {
  BUSINESS_ID, BUSINESS_NAME, DEFAULT_SHIPPING_FEE, classifyLegacyAdmins, clashingOrderIds, copiedPaths, planCopy, sourceCounts, verifyPlanned,
} from './plan.js';
import {
  accountForBackup, existingBusinessUsers, existingOrderOwners, ledgerPaths, listAllUsers, platformAdminUids, readSource,
  removedAdminUids, unknownRootCollections, writeLedger,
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

/** Reads the current data of planned items in chunks of 100 ([{path, data}], existing documents only). */
async function currentTargets(db, items) {
  const found = [];
  for (let i = 0; i < items.length; i += 100) {
    const chunk = items.slice(i, i + 100);
    const snapshots = await db.getAll(...chunk.map((item) => db.doc(item.path)));
    snapshots.forEach((snapshot, index) => { if (snapshot.exists) found.push({ path: chunk[index].path, data: snapshot.data() }); });
  }
  return found;
}

const quoted = (tenantId) => (tenantId ? `"${tenantId}"` : "'' (project pool)");

/**
 * Runs the migration. Returns a summary object (also used by the tests).
 * @param {{projectRoot: string, now?: Date}} context
 */
export async function runMigrate(session, args, { projectRoot, now = new Date() }) {
  const { auth, db, io } = session;
  const runId = makeRunId(now);
  const tenantId = args.tenantId;
  const tenantAuth = tenantId ? auth.tenantManager().authForTenant(tenantId) : null;
  const businessPath = `${BUSINESSES}/${BUSINESS_ID}`;

  io.info(`Run ${runId}: business "${BUSINESS_ID}", tenantId ${tenantId ? `"${tenantId}"` : "'' (project-level pool, Spark legacy mode)"}`);
  io.info('');

  // 1. Preflight.
  await assertTenantSlotFree(db, tenantId, BUSINESS_ID);
  if (tenantId) await ensureTenantExists(auth, tenantId);

  // The tenant of an existing business changes only on purpose (--switch-tenant).
  const businessSnap = await db.doc(businessPath).get();
  const storedTenantId = businessSnap.exists ? String(businessSnap.get('tenantId') ?? '') : null;
  const switchTenant = storedTenantId !== null && storedTenantId !== tenantId;
  if (switchTenant && !args.switchTenant) {
    throw new CliError(ExitCode.REFUSED,
      `${businessPath} uses tenantId ${quoted(storedTenantId)}, but this run is for tenantId ${quoted(tenantId)}. Nothing changed.`,
      { hint: tenantId
        ? 'To move Babli into this tenant, run node ..\\admin\\admin.js tenant create babli --force first (it sets the tenant id), or add --switch-tenant. Otherwise use the stored tenant id.'
        : `Add --tenant-id ${storedTenantId} to migrate into Babli's tenant, or --switch-tenant to move Babli back to the project pool.` });
  }
  const poolSlot = await db.collection(TENANTS).doc(DEFAULT_TENANT_KEY).get();
  const freePoolSlot = Boolean(tenantId) && poolSlot.get('businessId') === BUSINESS_ID;

  const extraAdmins = await resolveAdminEmails(session, args.adminEmails);
  const platformAdmins = await platformAdminUids(db);
  // On the project pool a Super Admin token would pass the business's admin check.
  const blockedAdmins = tenantId ? new Set() : platformAdmins;
  for (const [uid, account] of extraAdmins) {
    if (blockedAdmins.has(uid)) {
      throw new CliError(ExitCode.REFUSED,
        `--admin-email ${account.email}: this account is a Super Admin (PlatformAdmins/${uid}). On the project pool it may not also be an admin of ${BUSINESS_ID}: it would then read the shoppers' data. Nothing changed.`,
        { hint: 'Use a separate account for the business admin.' });
    }
  }

  const source = await readSource(db);
  const counts = sourceCounts(source);
  printCounts(io, 'Source (today\'s single-store data):', counts);
  const unknown = await unknownRootCollections(db);
  if (unknown.length > 0) io.warn(`Not migrated (unknown root collections, left as they are): ${unknown.join(', ')}`);

  // Legacy admins need the admin claim AND the role (the old rules); the role alone is not trusted.
  const poolUsers = await listAllUsers(auth);
  const legacy = classifyLegacyAdmins(source.users, new Map(poolUsers.map((user) => [user.uid, user])));

  let superAdmins = new Set();
  let authPlan = null;
  if (tenantId) {
    superAdmins = await activeSuperAdminUids(db);
    io.info(`  Sign-in accounts in the project pool: ${poolUsers.length} (Super Admins stay there: ${superAdmins.size})`);
    const candidates = poolUsers.filter((user) => !superAdmins.has(user.uid)).map((user) => user.uid);
    const existing = await existingTenantUids(tenantAuth, candidates);
    authPlan = planAuthImport(poolUsers, { excludeUids: superAdmins, existingInTenant: existing, withHash: Boolean(args.hash) });
    const noHash = args.hash ? unusableHashUsers(authPlan.toImport) : [];
    if (noHash.length > 0) {
      throw new CliError(ExitCode.REFUSED,
        `${noHash.length} password account(s) came without a readable password hash (e.g. ${noHash.slice(0, 3).map((user) => user.email ?? user.uid).join(', ')}): the credential may not read password hashes. Importing them would break their passwords. Nothing changed.`,
        { hint: 'Use a service-account key (tool/admin README, Option A) for this run, or leave out the hash parameters: then the accounts are imported without passwords and listed for a password reset.' });
    }
  }

  const backupRoot = checkBackupRoot(args.backupDir ?? defaultBackupRoot(), { projectRoot });
  const backupDir = writeBackup({
    root: backupRoot, project: session.project, runId, source, purpose: args.dryRun ? 'migrate (dry run)' : 'migrate',
    authUsers: tenantId ? poolUsers.map(accountForBackup) : null,
  });
  io.info('');
  io.info(`Backup written to ${backupDir}`);

  // 2-4. Business documents, data copy and admins.
  const clashIds = [...clashingOrderIds(source.orders).keys()];
  const owners = await existingOrderOwners(db, BUSINESS_ID, clashIds);
  const profileUids = new Set([...source.users.map((doc) => doc.id), ...extraAdmins.keys()]);
  const existingUsers = await existingBusinessUsers(db, BUSINESS_ID, profileUids);
  const removedAdmins = await removedAdminUids(db, BUSINESS_ID);
  const copy = planCopy(source, {
    businessId: BUSINESS_ID, existingOwners: owners, extraAdmins, existingUsers, removedAdmins, legacyAdmins: legacy.admins, blockedAdmins,
  });
  // The tenant id is never part of the generic sync: it changes only through the explicit switch below.
  const businessItems = businessBootstrapItems({ businessId: BUSINESS_ID, name: BUSINESS_NAME, tenantId, shippingFee: DEFAULT_SHIPPING_FEE })
    .map((item) => (item.path === businessPath ? { ...item, ignore: [...(item.ignore ?? []), 'tenantId'] } : item));
  const items = [...platformBootstrapItems(), ...businessItems, ...copy.items];
  const known = await ledgerPaths(db, BUSINESS_ID);
  const planned = markDeleted(await planSync(db, items), known);
  printSyncSummary(io, planned, { force: args.force, dryRun: args.dryRun });

  const deleted = planned.filter((item) => item.status === 'deleted');
  if (deleted.length > 0) {
    io.info('');
    io.info(`Copied by an earlier run and deleted in the new app since (${deleted.length}), not copied again:`);
    for (const item of deleted.slice(0, 20)) io.info(`  - ${item.path}`);
    if (deleted.length > 20) io.info(`  ... and ${deleted.length - 20} more`);
  }
  if (switchTenant) {
    io.info('');
    io.info(`Tenant switch (--switch-tenant): ${businessPath}.tenantId ${quoted(storedTenantId)} -> ${quoted(tenantId)}.`);
  }
  if (freePoolSlot) io.info(`${TENANTS}/${DEFAULT_TENANT_KEY} (the project pool) is freed: ${BUSINESS_ID} now uses tenant "${tenantId}".`);

  if (copy.renamed.length > 0) {
    io.info('');
    io.info(`Order id clashes between different users (${copy.renamed.length}), renamed to {orderId}_{uid}:`);
    for (const clash of copy.renamed) io.info(`  - Users/${clash.uid}/Orders/${clash.orderId} -> ${BUSINESSES}/${BUSINESS_ID}/Orders/${clash.targetId} (the id stays with ${clash.keptBy})`);
  }
  for (const fixed of copy.ownerFixed) {
    io.warn(`Users/${fixed.uid}/Orders/${fixed.orderId} holds userId ${JSON.stringify(fixed.storedUserId)}; its copy uses the path owner ${fixed.uid}.`);
  }
  io.info('');
  io.info(copy.admins.length > 0 ? `Admins of ${BUSINESS_ID} (role 'admin' + Admins/{uid}, keyId 'migrated'):` : `No admins found: activate one later with an admin key, or re-run with --admin-email.`);
  for (const admin of copy.admins) io.info(`  - ${admin.email || '(no email)'} (${admin.uid}, ${admin.source})`);
  for (const entry of legacy.roleOnly) {
    if (extraAdmins.has(entry.uid)) continue;
    io.warn(`Users/${entry.uid} (${entry.email ?? 'no email'}) has role 'admin' but ${entry.reason}, so it was not an admin under the old rules. It is not made an admin (new profiles get role ''). Use --admin-email if it should be one.`);
  }
  for (const entry of legacy.claimOnly) {
    if (extraAdmins.has(entry.uid)) continue;
    io.warn(`${entry.email ?? '(no email)'} (${entry.uid}) has the admin claim but no Users role 'admin', so it was not an admin under the old rules. It is not made an admin. Use --admin-email if it should be one.`);
  }
  for (const kept of copy.rolesKept) {
    io.warn(`${BUSINESSES}/${BUSINESS_ID}/Users/${kept.uid} is not made an admin: ${kept.reason}; its role stays ${JSON.stringify(kept.role ?? '(none)')}. Use an admin key to make them an admin again.`);
  }

  // 5 (plan). Sign-in accounts into the tenant.
  if (authPlan) {
    io.info('');
    io.info(`Sign-in accounts -> tenant "${tenantId}": ${authPlan.toImport.length} to import, ${authPlan.alreadyInTenant.length} already there (never imported again), ${authPlan.excluded.length} Super Admin(s) left at project level.`);
    io.info(args.hash ? '  Passwords: carried over with the Firebase SCRYPT parameters.' : '  Passwords: NOT carried over (no --hash-key etc.).');
    if (authPlan.needReset.length > 0) {
      io.info(`  These ${authPlan.needReset.length} account(s) must reset their password ("Forgot password" in the app):`);
      for (const user of authPlan.needReset) io.info(`    - ${user.email ?? '(no email)'} (${user.uid})`);
    }
  }

  const summary = {
    runId, backupDir, counts, renamed: copy.renamed, admins: copy.admins, rolesKept: copy.rolesKept, ownerFixed: copy.ownerFixed,
    legacyRoleOnly: legacy.roleOnly, legacyClaimOnly: legacy.claimOnly, planned, results: summarize(planned, { force: args.force }), authPlan,
  };
  if (args.dryRun) {
    io.info('');
    io.info('Dry run: nothing was written to Firebase. Run again with --apply to migrate.');
    return summary;
  }

  // Apply. What --force replaces is backed up first: after go-live it may be the only copy of the new app's changes.
  assertProjectBeforeWrite(session);
  const replacing = planned.filter((item) => ['overwrite', 'merge'].includes(actionFor(item, { force: args.force })));
  let replacedFile = null;
  if (replacing.length > 0) {
    replacedFile = writeReplacedTargets(backupDir, await currentTargets(db, replacing));
    io.info('');
    io.info(`The ${replacing.length} target document(s) --force replaces are backed up in ${replacedFile}`);
  }
  await applySync(db, planned, { force: args.force, beforeWrite: () => assertProjectBeforeWrite(session) });
  if (switchTenant || freePoolSlot) {
    assertProjectBeforeWrite(session);
    const batch = db.batch();
    if (switchTenant) batch.update(db.doc(businessPath), { tenantId, updatedAt: FieldValue.serverTimestamp(), updatedBy: TOOL_ACTOR });
    if (freePoolSlot) batch.delete(db.collection(TENANTS).doc(DEFAULT_TENANT_KEY));
    await batch.commit();
  }
  let authResult = null;
  if (authPlan && authPlan.toImport.length > 0) {
    authResult = await importAccounts(tenantAuth, authPlan.toImport, { hash: args.hash, beforeWrite: () => assertProjectBeforeWrite(session) });
    io.info('');
    io.info(`Imported ${authResult.imported} sign-in account(s) into tenant "${tenantId}".`);
    for (const failure of authResult.failures) io.warn(`Account ${failure.uid} was not imported: ${failure.message}`);
  }

  // 6. Verify.
  const replanned = markDeleted(await planSync(db, copy.items), known);
  const verification = verifyPlanned(replanned, copy.expected);
  const totals = await targetTotals(db, Object.keys(copy.expected));
  const authOk = !authResult || authResult.failures.length === 0;
  const [businessNow, mappingNow] = await Promise.all([db.doc(businessPath).get(), db.collection(TENANTS).doc(tenantKey(tenantId)).get()]);
  const tenantOk = String(businessNow.get('tenantId') ?? '') === tenantId && mappingNow.get('businessId') === BUSINESS_ID;
  const ok = verification.ok && authOk && tenantOk;
  io.info('');
  io.info('Verification (every source document has its copy):');
  table(io, ['TARGET', 'SOURCE', 'COPIED', 'IDENTICAL', 'DIFFERENT', 'MISSING', 'DELETED IN APP', 'TARGET TOTAL'],
    Object.entries(verification.byLabel).map(([label, row]) => [
      label, row.source, row.target, row.identical, row.different, row.missing, row.deleted, totals[label] ?? '-',
    ]));
  for (const [label, total] of Object.entries(totals)) {
    const expected = verification.byLabel[label]?.target ?? 0;
    if (total > expected) io.info(`  Note: ${label} has ${total - expected} more document(s) than the copied source (written by the new app).`);
  }
  if (!tenantOk) {
    io.error(`${businessPath}.tenantId is ${quoted(String(businessNow.get('tenantId') ?? ''))} and ${TENANTS}/${tenantKey(tenantId)} names ${JSON.stringify(mappingNow.get('businessId') ?? null)}; this run expected ${quoted(tenantId)} -> ${BUSINESS_ID}.`);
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
    tenantSwitched: switchTenant ? { from: storedTenantId, to: tenantId } : null,
    poolSlotFreed: freePoolSlot,
    tenantOk,
    startedAt: Timestamp.fromDate(now),
    finishedAt: FieldValue.serverTimestamp(),
    sourceCounts: counts,
    results: summary.results,
    verification: verification.byLabel,
    renamedOrders: copy.renamed,
    ownerFixedOrders: copy.ownerFixed,
    admins: copy.admins,
    rolesKept: copy.rolesKept,
    legacyRoleOnly: legacy.roleOnly,
    legacyClaimOnly: legacy.claimOnly,
    replacedTargets: replacing.length,
    replacedTargetsFile: replacedFile,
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
  // The ledger: every target that has its copy now. Later runs never create these again once deleted.
  await writeLedger(db, runId, BUSINESS_ID, copiedPaths(replanned), { beforeWrite: () => assertProjectBeforeWrite(session) });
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
      `Migration run ${runId} finished, but the verification found missing copies, failed account imports or a wrong tenant mapping (recorded in ${MIGRATION_RUNS}/${runId}).`,
      { hint: 'Run the same command again; it only writes what is still missing.' });
  }
  io.info(`Done: migration run ${runId} succeeded (${MIGRATION_RUNS}/${runId}). The old data is untouched.`);
  io.info('Re-run it after go-live to catch late changes (documents deleted in the new app stay deleted). purge-legacy can delete the old data 30 days after a successful run.');
  return summary;
}
