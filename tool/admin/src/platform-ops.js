// Platform (multi-business, Spark mode) commands of admin.js:
//   super-admin grant | revoke | list, tenant create | list, seed.
//
// Every function receives a session from cli.js ({app, auth, db, project,
// target, io, principal}). Writes only happen after assertProjectBeforeWrite().
// Roles come from documents (PlatformAdmins/{uid}.active); no custom claims.

import { FieldValue, Timestamp } from 'firebase-admin/firestore';

import { applySync, differenceLines, planSync, summarize } from './doc-sync.js';
import { CliError, ExitCode, redact } from './errors.js';
import { assertProjectBeforeWrite, findAccount, formatTime, getUsersByUid } from './operations.js';
import {
  BUSINESSES,
  DEFAULT_TENANT_KEY,
  INTEGRATION_CATALOG,
  PLATFORM_ADMINS,
  PLATFORM_AUDIT_LOG,
  PLATFORM_SETTINGS,
  TENANTS,
  TOOL_ACTOR,
  businessDoc,
  codIntegration,
  defaultBranding,
  defaultPlatformDefaults,
  integrationCatalog,
  publicProfile,
  storeSettings,
  tenantDisplayName,
  tenantKey,
} from './platform-model.js';

/** Spark (no billing) allows this many Identity Platform tenants. */
export const SPARK_TENANT_LIMIT = 2;

// ---------------------------------------------------------------------------
//  Shared helpers
// ---------------------------------------------------------------------------

function printPlan(io, lines, dryRun) {
  io.info('');
  io.info(dryRun ? 'Would change (dry run, nothing is written):' : 'Changes:');
  for (const line of lines) io.info(`  - ${line}`);
  if (dryRun) {
    io.info('');
    io.info('Dry run: nothing was changed. Run the same command without --dry-run to apply it.');
  }
}

function table(io, header, rows) {
  const widths = header.map((title, column) => Math.max(title.length, ...rows.map((row) => String(row[column]).length)));
  const line = (cells) => `  ${cells.map((cell, column) => String(cell).padEnd(widths[column])).join('  ')}`.trimEnd();
  io.info(line(header));
  for (const row of rows) io.info(line(row));
}

/** Best effort: an append-only PlatformAuditLog entry (spec §3.1 shape). */
export async function writePlatformAudit(session, { action, businessId, target, details }) {
  try {
    await session.db.collection(PLATFORM_AUDIT_LOG).add({
      action,
      actorUid: null,
      actorRole: 'system',
      ...(businessId ? { businessId } : {}),
      target,
      details: { ...details, actor: 'tool/admin', actorPrincipal: session.principal },
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    session.io.warn(`The change was made, but the PlatformAuditLog entry could not be written (${redact(error?.message ?? error)}).`);
  }
}

/** Prints a per-collection summary of a planned or applied sync. */
export function printSyncSummary(io, planned, { force, dryRun }) {
  const summary = Object.entries(summarize(planned, { force }));
  const anyDeleted = summary.some(([, row]) => row.deleted > 0);
  const rows = summary.map(([label, row]) => [
    label, row.total, row.created, row.identical + row.present, row.different, row.overwritten, ...(anyDeleted ? [row.deleted] : []),
  ]);
  if (rows.length === 0) return;
  io.info('');
  io.info(dryRun ? 'Plan (dry run):' : 'Result:');
  table(io, ['TARGET', 'DOCS', dryRun ? 'TO CREATE' : 'CREATED', 'UNCHANGED', 'DIFFERENT', dryRun ? 'TO OVERWRITE' : 'OVERWRITTEN',
    ...(anyDeleted ? ['DELETED IN APP (kept deleted)'] : [])], rows);
  const diffs = differenceLines(planned, { force });
  if (diffs.length > 0) {
    io.info('');
    io.info('Targets that differ:');
    for (const line of diffs) io.info(`  - ${line}`);
  }
}

// ---------------------------------------------------------------------------
//  Platform and business bootstrap documents (seed, migrate_tenant)
// ---------------------------------------------------------------------------

/** IntegrationCatalog and PlatformSettings, created only when absent. */
export function platformBootstrapItems() {
  const items = Object.entries(integrationCatalog()).map(([id, data]) => ({
    path: `${INTEGRATION_CATALOG}/${id}`, data, kind: 'ifAbsent', label: INTEGRATION_CATALOG,
  }));
  items.push({
    path: `${PLATFORM_SETTINGS}/branding`, data: defaultBranding(), kind: 'ifAbsent', label: PLATFORM_SETTINGS,
    stamps: { create: ['updatedAt'] },
  });
  items.push({ path: `${PLATFORM_SETTINGS}/defaults`, data: defaultPlatformDefaults(), kind: 'ifAbsent', label: PLATFORM_SETTINGS });
  return items;
}

/**
 * Businesses/{bid} (only businessId and tenantId are compared, and only they
 * are changed with --force, so a Super Admin's later edits or a lock are never
 * undone), plus Public/profile, Settings/store and Integrations/cod (created
 * when absent, never overwritten) and the Tenants/{key} mapping.
 */
export function businessBootstrapItems({ businessId, name, tenantId, shippingFee = 99, cod = { allowed: true, enabled: true } }) {
  const business = businessDoc({ businessId, name, tenantId });
  const base = `${BUSINESSES}/${businessId}`;
  return [
    {
      path: base, data: business, kind: 'bootstrap', label: BUSINESSES,
      ignore: Object.keys(business).filter((key) => key !== 'businessId' && key !== 'tenantId'),
      stamps: { create: ['createdAt', 'updatedAt'], update: ['updatedAt'] },
    },
    { path: `${base}/Public/profile`, data: publicProfile(business), kind: 'ifAbsent', label: `${base}/Public` },
    { path: `${base}/Settings/store`, data: storeSettings({ shippingFee }), kind: 'ifAbsent', label: `${base}/Settings`, stamps: { create: ['updatedAt'] } },
    { path: `${base}/Integrations/cod`, data: codIntegration(cod), kind: 'ifAbsent', label: `${base}/Integrations`, stamps: { create: ['updatedAt'] } },
    { path: `${TENANTS}/${tenantKey(tenantId)}`, data: { businessId }, kind: 'bootstrap', label: TENANTS },
  ];
}

/** Refuses when Tenants/{key} already maps the tenant (or the '' slot) to another business. */
export async function assertTenantSlotFree(db, tenantId, businessId) {
  const key = tenantKey(tenantId);
  const snapshot = await db.collection(TENANTS).doc(key).get();
  const owner = snapshot.exists ? snapshot.get('businessId') : null;
  if (owner && owner !== businessId) {
    throw new CliError(ExitCode.REFUSED,
      key === DEFAULT_TENANT_KEY
        ? `The project-pool slot (tenantId '') is already reserved for business "${owner}" (Tenants/_default). Only one business can use it. Nothing changed.`
        : `Tenant "${tenantId}" already belongs to business "${owner}" (Tenants/${key}). Nothing changed.`,
      { hint: key === DEFAULT_TENANT_KEY ? 'Give this business its own tenant: node admin.js tenant create <businessId>, then use --tenant-id.' : 'Use another tenant id.' });
  }
}

// ---------------------------------------------------------------------------
//  super-admin grant | revoke | list
// ---------------------------------------------------------------------------

function printAccount(io, user, adminDoc) {
  io.info('Account (project level, no tenant)');
  io.info(`  Email          ${user.email ?? '(no email)'}`);
  io.info(`  UID            ${user.uid}`);
  io.info(`  Created        ${formatTime(user.metadata?.creationTime)}`);
  io.info(`  Last sign-in   ${formatTime(user.metadata?.lastSignInTime)}`);
  io.info(`  Sign-in        ${user.disabled ? 'DISABLED' : 'enabled'}`);
  const state = !adminDoc ? 'no PlatformAdmins document' : adminDoc.active === true ? 'active Super Admin' : 'inactive (revoked earlier)';
  io.info(`  Super Admin    ${state}`);
}

async function activeSuperAdminIds(db) {
  const snapshot = await db.collection(PLATFORM_ADMINS).where('active', '==', true).get();
  return snapshot.docs.map((doc) => doc.id);
}

export async function runSuperAdminGrant(session, args) {
  const { auth, db, io } = session;
  const user = await findAccount(auth, { email: args.email });
  if (!user) {
    throw new CliError(ExitCode.USER_NOT_FOUND,
      `No project-level sign-in account with the email ${args.email} exists in "${session.project}". Nothing changed.`,
      { hint: 'Create it first in Firebase console > Authentication > Users > Add user (at project level, not inside a tenant), then run again.' });
  }
  const ref = db.collection(PLATFORM_ADMINS).doc(user.uid);
  const snapshot = await ref.get();
  const existing = snapshot.exists ? snapshot.data() : null;
  printAccount(io, user, existing);
  if (user.disabled) {
    throw new CliError(ExitCode.REFUSED, `The sign-in account ${user.email} is disabled. Nothing changed.`,
      { hint: 'Enable it in Firebase console > Authentication > Users, then run again.' });
  }
  if (existing?.active === true) {
    io.info('');
    io.info(`${user.email} is already an active Super Admin. Nothing changed.`);
    return { changed: false };
  }

  // The business on the project pool (Babli, tenantId '') shares this account
  // pool. The store app sends any account with a PlatformAdmins record to
  // "Use the Super Admin app" (as admin AND as shopper), and the rules never
  // let it be that business's admin. So an admin of that business (in v1, or
  // a legacy admin who will be migrated as one) is refused, and a shopper
  // profile needs --force: the account can no longer use that store app.
  const poolMapping = await db.collection(TENANTS).doc(DEFAULT_TENANT_KEY).get();
  const poolBusinessId = poolMapping.get('businessId') || 'babli';
  const [legacyProfile, babliProfile] = await Promise.all([
    db.collection('Users').doc(user.uid).get(),
    db.doc(`${BUSINESSES}/${poolBusinessId}/Users/${user.uid}`).get(),
  ]);
  const legacyAdmin = legacyProfile.get('role') === 'admin' || user.customClaims?.admin === true;
  if (babliProfile.get('role') === 'admin' || legacyAdmin) {
    throw new CliError(ExitCode.REFUSED,
      `${user.email} is ${legacyAdmin ? 'a legacy store admin' : 'an admin'} of business "${poolBusinessId}", which uses the project-level pool. `
        + `As a Super Admin it would be locked out of the ${poolBusinessId} app ("Use the Super Admin app") and could not be its admin. Nothing changed.`,
      { hint: `Use a separate email for the Super Admin. To remove this admin first: the Super Admin app (Admins & keys)${legacyAdmin ? ', or node set-admin.js --email <email> --revoke for the legacy claim' : ''}.` });
  }
  if (legacyProfile.exists || babliProfile.exists) {
    if (!args.force) {
      throw new CliError(ExitCode.REFUSED,
        `${user.email} has a ${poolBusinessId} shopper profile (that store uses the project-level pool). Once it is a Super Admin, the ${poolBusinessId} app blocks it with "Use the Super Admin app": it can no longer shop there. Nothing changed.`,
        { hint: 'Use a separate email for the Super Admin (recommended), or add --force to accept losing that shopper account.' });
    }
    io.warn(`--force: ${user.email} can no longer use the ${poolBusinessId} app once it is a Super Admin.`);
  }

  printPlan(io, [existing
    ? `set ${PLATFORM_ADMINS}/${user.uid}.active = true (reactivate)`
    : `create ${PLATFORM_ADMINS}/${user.uid} {active: true, email, createdAt, createdBy: '${TOOL_ACTOR}'}`], args.dryRun);
  if (args.dryRun) return { changed: false, dryRun: true };

  assertProjectBeforeWrite(session);
  await db.runTransaction(async (tx) => {
    const current = await tx.get(ref);
    if (!current.exists) {
      tx.create(ref, { active: true, email: user.email, createdAt: FieldValue.serverTimestamp(), createdBy: TOOL_ACTOR });
    } else if (current.get('active') !== true) {
      tx.update(ref, { active: true, email: user.email, reactivatedAt: FieldValue.serverTimestamp(), reactivatedBy: TOOL_ACTOR });
    }
  });
  await writePlatformAudit(session, {
    action: 'grantSuperAdmin', target: { type: 'platformAdmin', id: user.uid }, details: { email: user.email, reactivated: Boolean(existing) },
  });
  io.info('');
  io.info(`Done: ${user.email} is now a Super Admin of ${session.project}.`);
  io.info('Sign in to the Super Admin app with this account (no custom claims are needed; the PlatformAdmins document is the authority).');
  return { changed: true };
}

export async function runSuperAdminRevoke(session, args) {
  const { auth, db, io } = session;
  const user = await findAccount(auth, { email: args.email });
  let uid = user?.uid ?? null;
  if (!uid) {
    const byEmail = await db.collection(PLATFORM_ADMINS).where('email', '==', args.email).get();
    if (byEmail.size > 1) {
      throw new CliError(ExitCode.REFUSED, `Several PlatformAdmins documents have the email ${args.email}; fix them in the Firebase console. Nothing changed.`);
    }
    uid = byEmail.docs[0]?.id ?? null;
  }
  const ref = uid ? db.collection(PLATFORM_ADMINS).doc(uid) : null;
  const snapshot = ref ? await ref.get() : null;
  if (!snapshot?.exists) {
    throw new CliError(ExitCode.USER_NOT_FOUND, `${args.email} is not a Super Admin of "${session.project}" (no PlatformAdmins document). Nothing changed.`,
      { hint: `node admin.js super-admin list --project ${session.project} shows every Super Admin.` });
  }
  if (user) printAccount(io, user, snapshot.data());
  else io.info(`PlatformAdmins/${uid} (${args.email}): the sign-in account no longer exists.`);
  if (snapshot.get('active') !== true) {
    io.info('');
    io.info(`${args.email} is not an active Super Admin. Nothing changed.`);
    return { changed: false };
  }
  const others = (await activeSuperAdminIds(db)).filter((id) => id !== uid);
  if (others.length === 0) {
    throw new CliError(ExitCode.REFUSED,
      `${args.email} is the last active Super Admin of ${session.project}. Removing it would leave nobody who can manage businesses. Nothing changed.`,
      { hint: 'Make another account a Super Admin first (super-admin grant <email>), then revoke this one.' });
  }
  printPlan(io, [`set ${PLATFORM_ADMINS}/${uid}.active = false (the document is kept as a record)`], args.dryRun);
  if (args.dryRun) return { changed: false, dryRun: true };

  assertProjectBeforeWrite(session);
  await db.runTransaction(async (tx) => {
    const active = await tx.get(db.collection(PLATFORM_ADMINS).where('active', '==', true));
    if (!active.docs.some((doc) => doc.id !== uid)) {
      throw new CliError(ExitCode.REFUSED, `${args.email} became the last active Super Admin meanwhile. Nothing changed.`);
    }
    tx.update(ref, { active: false, revokedAt: FieldValue.serverTimestamp(), revokedBy: TOOL_ACTOR });
  });
  await writePlatformAudit(session, { action: 'revokeSuperAdmin', target: { type: 'platformAdmin', id: uid }, details: { email: args.email } });
  io.info('');
  io.info(`Done: ${args.email} is no longer a Super Admin of ${session.project}. The rules deny Super Admin access at once.`);
  return { changed: true };
}

export async function collectSuperAdmins(session) {
  const snapshot = await session.db.collection(PLATFORM_ADMINS).get();
  const users = await getUsersByUid(session.auth, snapshot.docs.map((doc) => doc.id));
  return snapshot.docs.map((doc) => {
    const data = doc.data();
    const user = users.get(doc.id);
    const created = data.createdAt instanceof Timestamp ? data.createdAt.toDate().toISOString() : null;
    return {
      uid: doc.id,
      email: user?.email ?? data.email ?? null,
      active: data.active === true,
      signIn: user ? (user.disabled ? 'disabled' : 'enabled') : 'missing',
      createdAt: created,
      createdBy: data.createdBy ?? null,
    };
  }).sort((a, b) => Number(b.active) - Number(a.active) || String(a.email).localeCompare(String(b.email)));
}

export async function runSuperAdminList(session, args) {
  const { io } = session;
  const admins = await collectSuperAdmins(session);
  const activeCount = admins.filter((admin) => admin.active).length;
  if (args.json) {
    io.data(JSON.stringify({ project: session.project, target: session.target.emulator ? 'emulators' : 'live', activeCount, admins }, null, 2));
    return admins;
  }
  if (admins.length === 0) {
    io.info('No Super Admin yet.');
    io.info(`Make one with: node admin.js super-admin grant you@example.com --project ${session.project}`);
    return admins;
  }
  table(io, ['EMAIL', 'UID', 'ACTIVE', 'SIGN-IN', 'CREATED'], admins.map((admin) => [
    admin.email ?? '(no email)', admin.uid, admin.active ? 'yes' : 'no', admin.signIn, admin.createdAt ? formatTime(admin.createdAt) : '-',
  ]));
  io.info('');
  io.info(`${activeCount} active Super Admin(s).`);
  return admins;
}

// ---------------------------------------------------------------------------
//  tenant create | list
// ---------------------------------------------------------------------------

export function printTenantGuidance(io) {
  io.info('Before creating tenants:');
  io.info('  - Identity Platform must be enabled, with multi-tenancy turned on: Google Cloud console >');
  io.info('    Identity Platform > Settings > Security > "Allow tenants". (Firebase console > Authentication >');
  io.info('    Settings can upgrade the project to Identity Platform; it stays on the free tier.)');
  io.info(`  - The free (Spark) plan allows only ${SPARK_TENANT_LIMIT} tenants. Babli uses the project pool (tenantId ''),`);
  io.info(`    so at most ${SPARK_TENANT_LIMIT + 1} businesses can have separate shopper accounts until the project moves to Blaze.`);
  io.info('');
}

/**
 * A friendly CliError for tenant-management failures (Identity Platform not
 * enabled, the tenant quota, billing), or null when the error is something else.
 */
export function mapTenantError(error) {
  const code = String(error?.code ?? error?.errorInfo?.code ?? '');
  const message = String(error?.message ?? '');
  const text = `${code} ${message}`;
  if (/quota|limit.?exceeded|TENANT_LIMIT|too many tenants|maximum number of tenants/i.test(text)) {
    return new CliError(ExitCode.REFUSED,
      `The tenant limit of this project is reached (the free Spark plan allows ${SPARK_TENANT_LIMIT} tenants). No tenant was created.`,
      { hint: 'Reuse an unused tenant (node admin.js tenant list), delete one in Google Cloud console > Identity Platform > Tenants, or move the project to Blaze.', cause: error });
  }
  if (/billing/i.test(text)) {
    return new CliError(ExitCode.REFUSED,
      'Google refused because this needs a billing account (Blaze). No tenant was created.',
      { hint: `On the free plan, keep to ${SPARK_TENANT_LIMIT} tenants, and make sure Identity Platform is enabled on its free tier.`, cause: error });
  }
  if (/multi.?tenan|identity.?platform|operation-not-allowed|OPERATION_NOT_ALLOWED|configuration-not-found|CONFIGURATION_NOT_FOUND|not enabled|has not been used/i.test(text)) {
    return new CliError(ExitCode.REFUSED,
      'Identity Platform with multi-tenancy is not enabled for this project, so tenants cannot be managed. Nothing changed.',
      { hint: 'Enable Identity Platform (Google Cloud console > Identity Platform), then Settings > Security > Allow tenants, and run again.', cause: error });
  }
  return null;
}

async function listAllTenants(auth) {
  const tenants = [];
  let pageToken;
  do {
    const page = await auth.tenantManager().listTenants(100, pageToken);
    tenants.push(...page.tenants);
    pageToken = page.pageToken;
  } while (pageToken);
  return tenants;
}

async function withTenantErrors(promise) {
  try {
    return await promise;
  } catch (error) {
    throw mapTenantError(error) ?? error;
  }
}

export async function runTenantCreate(session, args) {
  const { auth, db, io } = session;
  const businessId = args.businessId;
  const displayName = tenantDisplayName(businessId);
  printTenantGuidance(io);

  const [businessSnap, mapped] = await Promise.all([
    db.collection(BUSINESSES).doc(businessId).get(),
    db.collection(TENANTS).where('businessId', '==', businessId).get(),
  ]);
  const business = businessSnap.exists ? businessSnap.data() : null;
  const mappedTenant = mapped.docs.find((doc) => doc.id !== DEFAULT_TENANT_KEY);
  const existingTenantId = business?.tenantId || mappedTenant?.id || '';
  if (existingTenantId) {
    io.info(`Business "${businessId}" already has the tenant "${existingTenantId}". Nothing changed.`);
    return { changed: false, tenantId: existingTenantId };
  }
  if (business && !args.force) {
    throw new CliError(ExitCode.REFUSED,
      `Business "${businessId}" exists and uses the project-level pool (tenantId ''). Moving it to a new tenant would cut off its current shopper logins. Nothing changed.`,
      { hint: 'Add --force only together with moving the logins: create the tenant with --force, then run tool/migrate_tenant with --tenant-id <new id>.' });
  }

  const tenants = await withTenantErrors(listAllTenants(auth));
  if (tenants.length >= SPARK_TENANT_LIMIT) {
    io.warn(`This project already has ${tenants.length} tenant(s). The free Spark plan allows ${SPARK_TENANT_LIMIT}; Google may refuse another one.`);
  }

  const changes = [
    `create the Identity Platform tenant "${displayName}" (email/password sign-in enabled)`,
    `create ${TENANTS}/<new tenant id> {businessId: '${businessId}'}`,
  ];
  // A business leaving the project pool also gives up the pool slot.
  const poolSlot = business ? mapped.docs.find((doc) => doc.id === DEFAULT_TENANT_KEY) : null;
  if (business) changes.push(`set ${BUSINESSES}/${businessId}.tenantId = <new tenant id> (--force)`);
  if (poolSlot) changes.push(`delete ${TENANTS}/${DEFAULT_TENANT_KEY} (the project pool is no longer used by "${businessId}")`);
  if (!business) changes.push(`${BUSINESSES}/${businessId} does not exist yet: the Super Admin app (or migrate_tenant) uses the new tenant id when it creates it`);
  printPlan(io, changes, args.dryRun);
  if (args.dryRun) return { changed: false, dryRun: true };

  assertProjectBeforeWrite(session);
  const tenant = await withTenantErrors(auth.tenantManager().createTenant({
    displayName,
    emailSignInConfig: { enabled: true, passwordRequired: true },
  }));
  try {
    assertProjectBeforeWrite(session);
    const batch = db.batch();
    batch.create(db.collection(TENANTS).doc(tenant.tenantId), { businessId });
    if (business) {
      batch.update(db.collection(BUSINESSES).doc(businessId), {
        tenantId: tenant.tenantId, updatedAt: FieldValue.serverTimestamp(), updatedBy: TOOL_ACTOR,
      });
    }
    if (poolSlot) batch.delete(db.collection(TENANTS).doc(DEFAULT_TENANT_KEY));
    await batch.commit();
  } catch (error) {
    io.error(`The tenant "${tenant.tenantId}" was created, but the Firestore documents could not be written.`);
    io.error(`Write ${TENANTS}/${tenant.tenantId} = {businessId: "${businessId}"} in the Firebase console, or paste the tenant id into the Super Admin app.`);
    throw error;
  }
  await writePlatformAudit(session, {
    action: 'createTenant', businessId, target: { type: 'tenant', id: tenant.tenantId }, details: { displayName, businessExisted: Boolean(business) },
  });
  io.info('');
  io.info(`Done: tenant "${tenant.tenantId}" (${displayName}) belongs to business "${businessId}".`);
  io.info(`Use it in the business build config (TENANT_ID=${tenant.tenantId}) and in the Super Admin app.`);
  return { changed: true, tenantId: tenant.tenantId, displayName };
}

export async function collectTenants(session) {
  const { auth, db } = session;
  const [tenants, mappings] = await Promise.all([withTenantErrors(listAllTenants(auth)), db.collection(TENANTS).get()]);
  const owner = new Map(mappings.docs.map((doc) => [doc.id, doc.get('businessId') ?? null]));
  const rows = tenants.map((tenant) => ({
    tenantId: tenant.tenantId,
    displayName: tenant.displayName ?? '',
    emailPassword: Boolean(tenant.emailSignInConfig?.enabled),
    businessId: owner.get(tenant.tenantId) ?? null,
  }));
  if (owner.has(DEFAULT_TENANT_KEY)) {
    rows.unshift({ tenantId: '', displayName: '(project pool)', emailPassword: true, businessId: owner.get(DEFAULT_TENANT_KEY) });
  }
  const orphanMappings = [...owner.keys()].filter((key) => key !== DEFAULT_TENANT_KEY && !tenants.some((tenant) => tenant.tenantId === key));
  const result = { tenants: rows, tenantCount: tenants.length, limit: SPARK_TENANT_LIMIT, orphanMappings };
  return { ...result, warnings: tenantWarnings(result) };
}

/**
 * Plain-language problems with tenants (for tenant list): a tenant made in the
 * Google Cloud console without the Email/Password provider (key activation and
 * shopper sign-up then fail with auth/operation-not-allowed, which the apps can
 * only report as a generic error), a tenant no business is mapped to, and a
 * Tenants mapping whose tenant no longer exists.
 */
export function tenantWarnings({ tenants = [], orphanMappings = [] }) {
  const warnings = [];
  for (const row of tenants) {
    if (!row.tenantId) continue; // the project pool ('') is not a tenant
    if (!row.emailPassword) {
      warnings.push(`Tenant "${row.tenantId}" has Email/Password sign-in turned off. `
        + 'The business admin cannot activate a licence key and shoppers cannot sign up or sign in '
        + '(Firebase answers auth/operation-not-allowed, which the apps may show only as a generic error). '
        + `Turn it on: Google Cloud console > Identity Platform > Tenants > ${row.tenantId} > Providers > `
        + 'Add a provider > Email / Password (enabled, password required). Tenants made with tenant create have it already.');
    }
    if (!row.businessId) {
      warnings.push(`Tenant "${row.tenantId}" is not mapped to a business (no ${TENANTS}/${row.tenantId}). `
        + 'Enter it as the Tenant id when you create the business in the Super Admin app (or change it in Profile & branding): '
        + `the app then writes ${TENANTS}/${row.tenantId} itself. If a business already uses this id, write `
        + `${TENANTS}/${row.tenantId} = {businessId: "<that business id>"} in the Firebase console (the tools and, after a Blaze upgrade, the Cloud Functions read it).`);
    }
  }
  for (const key of orphanMappings) warnings.push(`${TENANTS}/${key} maps a tenant that does not exist.`);
  return warnings;
}

export async function runTenantList(session, args) {
  const { io } = session;
  const result = await collectTenants(session);
  if (args.json) {
    io.data(JSON.stringify({ project: session.project, ...result }, null, 2));
    return result;
  }
  if (result.tenants.length === 0) {
    io.info('No tenants and no Tenants mappings yet.');
  } else {
    table(io, ['TENANT ID', 'DISPLAY NAME', 'EMAIL/PASSWORD', 'BUSINESS'], result.tenants.map((row) => [
      row.tenantId || "''", row.displayName, row.emailPassword ? 'enabled' : 'disabled', row.businessId ?? '(not mapped)',
    ]));
  }
  io.info('');
  io.info(`${result.tenantCount} of ${SPARK_TENANT_LIMIT} tenant(s) used on the free Spark plan.`);
  for (const warning of result.warnings) io.warn(warning);
  return result;
}

// ---------------------------------------------------------------------------
//  seed --business <bid> [--tenant-id <id>]
// ---------------------------------------------------------------------------

const SEED_DATE = Timestamp.fromDate(new Date('2026-01-01T00:00:00Z'));
const img = (id) => `https://picsum.photos/seed/${id}/600/600`;
const COLORS = [
  { title: 'Black', rgb: [0, 0, 0] },
  { title: 'White', rgb: [255, 255, 255] },
  { title: 'Blue', rgb: [33, 97, 190] },
];

/** Demo catalog (categories, products, one banner) in today's document shapes. */
export function demoCatalog(businessId) {
  const categories = [
    { categoryId: 'men', title: 'Men' },
    { categoryId: 'women', title: 'Women' },
    { categoryId: 'shoes', title: 'Shoes' },
    { categoryId: 'bags', title: 'Bags' },
  ].map((category) => ({ ...category, image: img(`${businessId}-${category.categoryId}`) }));
  const products = [
    ['p1', 'Classic T-Shirt', 'men', 999, 699, 45, 1, 'MEN-TS-001'],
    ['p2', 'Denim Jacket', 'men', 3499, 0, 25, 1, 'MEN-JK-001'],
    ['p3', 'Summer Dress', 'women', 2199, 1599, 60, 2, 'WOM-DR-001'],
    ['p4', 'Knit Sweater', 'women', 2799, 0, 12, 2, 'WOM-SW-001'],
    ['p5', 'Running Sneakers', 'shoes', 4999, 3299, 80, 1, 'SHO-RN-001'],
    ['p6', 'Leather Tote', 'bags', 5499, 0, 30, 2, 'BAG-TT-001'],
  ].map(([productId, title, categoryId, price, discountedPrice, salesNumber, gender, sku]) => ({
    productId, title, categoryId, price, discountedPrice, salesNumber, gender, sku,
    createdDate: SEED_DATE,
    images: [img(`${businessId}-${productId}a`), img(`${businessId}-${productId}b`)],
    sizes: ['S', 'M', 'L', 'XL'],
    colors: COLORS,
    stock: 50,
    archived: false,
    description: `${title} (demo product).`,
  }));
  const banners = [{
    bannerId: 'welcome', title: 'New season', subtitle: 'Fresh styles for every day', buttonText: 'Shop now',
    image: img(`${businessId}-banner`), categoryId: 'women', active: true, order: 0, createdAt: SEED_DATE,
  }];
  return { categories, products, banners };
}

export function seedItems({ businessId, tenantId }) {
  const name = businessId === 'babli' ? 'Babli Fashions' : `${businessId.charAt(0).toUpperCase()}${businessId.slice(1)} Demo Store`;
  const base = `${BUSINESSES}/${businessId}`;
  const catalog = demoCatalog(businessId);
  return [
    ...platformBootstrapItems(),
    ...businessBootstrapItems({ businessId, name, tenantId }),
    ...catalog.categories.map((data) => ({ path: `${base}/Categories/${data.categoryId}`, data, kind: 'copy', label: `${base}/Categories` })),
    ...catalog.products.map((data) => ({ path: `${base}/Products/${data.productId}`, data, kind: 'copy', label: `${base}/Products` })),
    ...catalog.banners.map((data) => ({ path: `${base}/Banners/${data.bannerId}`, data, kind: 'copy', label: `${base}/Banners` })),
  ];
}

export async function runSeed(session, args) {
  const { auth, db, io, target } = session;
  const { businessId, tenantId } = args;
  if (!target.emulator && !args.allowLive) {
    throw new CliError(ExitCode.REFUSED,
      `seed writes demo products into "${session.project}", which is not on the emulators. Nothing changed.`,
      { hint: 'Use the emulators, or add --allow-live if you really want demo data in this project.' });
  }
  if (!tenantId && businessId !== 'babli') {
    throw new CliError(ExitCode.REFUSED,
      `Only "babli" may use the project-level pool (tenantId ''). Give "${businessId}" a tenant with --tenant-id. Nothing changed.`,
      { hint: 'Create one with: node admin.js tenant create <businessId>.' });
  }
  await assertTenantSlotFree(db, tenantId, businessId);
  if (tenantId) {
    try {
      await auth.tenantManager().getTenant(tenantId);
    } catch (error) {
      if (error?.code !== 'auth/tenant-not-found') throw mapTenantError(error) ?? error;
      io.warn(`No Identity Platform tenant "${tenantId}" exists in ${session.project}. The documents are still written (demo use), but sign-in to this business will fail until the tenant exists.`);
    }
  }

  io.info(`Seeding business "${businessId}" (tenantId ${tenantId ? `"${tenantId}"` : "'' (project pool)"}).`);
  const planned = await planSync(db, seedItems({ businessId, tenantId }));
  printSyncSummary(io, planned, { force: args.force, dryRun: args.dryRun });
  if (args.dryRun) {
    io.info('');
    io.info('Dry run: nothing was changed.');
    return { planned };
  }
  await applySync(db, planned, { force: args.force, beforeWrite: () => assertProjectBeforeWrite(session) });
  io.info('');
  io.info(`Done: business "${businessId}" is seeded. Re-running changes nothing${args.force ? '' : '; differing documents are kept unless --force'}.`);
  return { planned };
}
