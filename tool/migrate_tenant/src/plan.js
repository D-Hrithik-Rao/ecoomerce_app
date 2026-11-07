// Pure planning of the Babli migration: today's single-store data in,
// target documents under Businesses/{bid} out. No Firebase calls here, so
// every rule (order stamping, id clashes, admins) is unit-tested directly.

import { ADMIN_ROLE, buildAdminProfile } from '../../admin/src/admin-model.js';
import { adminRegistryDoc, profileName } from '../../admin/src/platform-model.js';

export const BUSINESS_ID = 'babli';
export const BUSINESS_NAME = 'Babli Fashions';
export const DEFAULT_SHIPPING_FEE = 99;
export const MIGRATED_KEY_ID = 'migrated';

/** Legacy top-level collections copied 1:1 (source -> target collection id). */
export const FLAT_COLLECTIONS = Object.freeze({
  Categories: 'Categories',
  Products: 'Products',
  Banners: 'Banners',
  OrderAudits: 'OrderAudits',
  AdminAuditLog: 'AuditLog',
});

/** Legacy collections purge-legacy deletes (Users recursively, with Cart, Favorites, Orders). */
export const LEGACY_COLLECTIONS = Object.freeze([...Object.keys(FLAT_COLLECTIONS), 'Users']);

/** Collections at the root that stay where they are (not legacy store data). */
export const KNOWN_ROOT_COLLECTIONS = Object.freeze([
  ...LEGACY_COLLECTIONS, 'Ages', 'Businesses', 'PlatformAdmins', 'PlatformSettings', 'PlatformAuditLog',
  'PlatformCounters', 'IntegrationCatalog', 'Tenants', 'MigrationRuns',
]);

/**
 * @typedef {{id: string, data: object}} Doc
 * @typedef {{uid: string, id: string, data: object}} UserDoc
 * @typedef {{flat: Record<string, Doc[]>, users: Doc[], carts: UserDoc[], favorites: UserDoc[], orders: UserDoc[]}} Source
 */

/** Source counts per legacy collection. */
export function sourceCounts(source) {
  const counts = {};
  for (const name of Object.keys(FLAT_COLLECTIONS)) counts[name] = source.flat[name]?.length ?? 0;
  counts.Users = source.users.length;
  counts['Users/*/Cart'] = source.carts.length;
  counts['Users/*/Favorites'] = source.favorites.length;
  counts['Users/*/Orders'] = source.orders.length;
  return counts;
}

/** Order ids used by more than one user: Map orderId -> sorted uids. */
export function clashingOrderIds(orders) {
  const owners = new Map();
  for (const order of orders) {
    if (!owners.has(order.id)) owners.set(order.id, new Set());
    owners.get(order.id).add(order.uid);
  }
  const clashes = new Map();
  for (const [orderId, uids] of owners) if (uids.size > 1) clashes.set(orderId, [...uids].sort());
  return clashes;
}

/**
 * Target id of each order. For an id used by several users, the user whose
 * order is already at Orders/{id} (from an earlier run) keeps it, else the
 * smallest uid; every other one becomes `{id}_{uid}`. Deterministic, so a
 * re-run makes the same choice.
 * @param {Map<string, string|null>} existingOwners orderId -> userId of Businesses/{bid}/Orders/{orderId}
 */
export function assignOrderIds(orders, existingOwners = new Map()) {
  const clashes = clashingOrderIds(orders);
  const renamed = [];
  const targetIds = new Map();
  for (const order of orders) {
    const key = `${order.uid}/${order.id}`;
    const group = clashes.get(order.id);
    if (!group) {
      targetIds.set(key, order.id);
      continue;
    }
    const existing = existingOwners.get(order.id);
    const keeper = existing && group.includes(existing) ? existing : group[0];
    if (order.uid === keeper) {
      targetIds.set(key, order.id);
    } else {
      const targetId = `${order.id}_${order.uid}`;
      targetIds.set(key, targetId);
      renamed.push({ orderId: order.id, uid: order.uid, targetId, keptBy: keeper });
    }
  }
  return { targetIds, renamed };
}

/**
 * The order as stored under Businesses/{bid}/Orders: today's fields plus the
 * v1 keys when missing. `userId` is always the owner from the legacy path
 * (Users/{uid}/Orders): shopper read access follows it, and legacy orders
 * never had one, so a different stored value can only be a hand edit.
 */
export function migratedOrder(data, uid, { businessId = BUSINESS_ID, shippingFee = DEFAULT_SHIPPING_FEE } = {}) {
  const out = { ...data };
  out.userId = uid;
  out.businessId = businessId;
  if (typeof out.paymentMethod !== 'string' || out.paymentMethod === '') out.paymentMethod = 'cod';
  if (typeof out.shippingFee !== 'number') out.shippingFee = shippingFee;
  if (typeof out.codCharge !== 'number') out.codCharge = 0;
  // The admin dashboard counts orders by the stored `status` (count()
  // aggregates), so a legacy order without one gets the stage the app
  // shows for it (OrderStageFlow.resolve), and the rules' transitions start
  // from the real stage.
  if (!ORDER_STAGES.includes(out.status)) out.status = resolveOrderStage(out.status, out.orderStatus);
  return out;
}

/** OrderStage values (lib/domain/order/entities/order_stage.dart). */
export const ORDER_STAGES = Object.freeze(['placed', 'confirmed', 'shipped', 'delivered', 'cancelled']);
const ORDER_STEPS = ['placed', 'confirmed', 'shipped', 'delivered'];

/** OrderStageFlow.stageForTitle: "Order Confirmed" -> 'confirmed', or null. */
export function stageForTitle(title) {
  const lower = String(title).toLowerCase();
  if (lower.includes('cancel')) return 'cancelled';
  if (lower.includes('deliver')) return 'delivered';
  if (lower.includes('ship')) return 'shipped';
  if (lower.includes('confirm') || lower.includes('process')) return 'confirmed';
  if (lower.includes('place')) return 'placed';
  return null;
}

/**
 * OrderStageFlow.resolve (lib/domain/order/order_stage_flow.dart): a valid
 * `status`; otherwise the latest done step of the `orderStatus` timeline
 * (any done "Cancelled" step wins); otherwise 'placed'. Keep the two in sync.
 */
export function resolveOrderStage(status, timeline) {
  if (ORDER_STAGES.includes(status)) return status;
  let latest = null;
  for (const entry of Array.isArray(timeline) ? timeline : []) {
    if (entry === null || typeof entry !== 'object' || entry.done !== true) continue;
    const stage = stageForTitle(entry.title ?? '');
    if (stage === null) continue;
    if (stage === 'cancelled') return 'cancelled';
    if (latest === null || ORDER_STEPS.indexOf(stage) > ORDER_STEPS.indexOf(latest)) latest = stage;
  }
  return latest ?? 'placed';
}

const LEGACY_ORDER_PATH = /^Users\/([^/]+)\/Orders\/([^/]+)$/;

/**
 * An OrderAudits document as stored under Businesses/{bid}/OrderAudits: its
 * `orderPath` (legacy `Users/{uid}/Orders/{oid}`) points at the order's new
 * place `Businesses/{bid}/Orders/{targetId}`, following the clash renames.
 * Any other orderPath (already migrated, missing, unexpected) is kept.
 * @param {Map<string, string>} targetIds `${uid}/${orderId}` -> target order id (assignOrderIds)
 */
export function migratedAudit(data, targetIds, { businessId = BUSINESS_ID } = {}) {
  const match = typeof data?.orderPath === 'string' ? LEGACY_ORDER_PATH.exec(data.orderPath) : null;
  if (!match) return data;
  const [, uid, orderId] = match;
  const targetId = targetIds.get(`${uid}/${orderId}`) ?? orderId;
  return { ...data, orderPath: `Businesses/${businessId}/Orders/${targetId}` };
}

/**
 * Who really was a Babli admin under the legacy rules: an account needed BOTH
 * the custom claim `admin: true` AND `Users/{uid}.role == 'admin'`. The role
 * alone never made anyone an admin (it may have been written while the
 * database was open, or left behind by a half-finished revoke).
 *
 * @param {{id: string, data: object}[]} users legacy Users profiles
 * @param {Map<string, object>} accounts uid -> project-pool UserRecord
 * @returns {{admins: Set<string>, roleOnly: {uid: string, email: string|null, reason: string}[], claimOnly: {uid: string, email: string|null}[]}}
 *   admins: claim + role + an enabled sign-in account; roleOnly: role 'admin'
 *   that is not a real admin (with the reason); claimOnly: claim without the role.
 */
export function classifyLegacyAdmins(users, accounts) {
  const admins = new Set();
  const roleOnly = [];
  const roleAdmins = new Set();
  for (const { id: uid, data } of users) {
    if (data?.role !== ADMIN_ROLE) continue;
    roleAdmins.add(uid);
    const account = accounts.get(uid);
    const email = account?.email ?? (typeof data.email === 'string' ? data.email : null);
    let reason = null;
    if (!account) reason = 'no sign-in account';
    else if (account.customClaims?.admin !== true) reason = 'no admin claim';
    else if (account.disabled) reason = 'sign-in disabled';
    if (reason) roleOnly.push({ uid, email, reason });
    else admins.add(uid);
  }
  const claimOnly = [...accounts.values()]
    .filter((account) => account.customClaims?.admin === true && !roleAdmins.has(account.uid))
    .map((account) => ({ uid: account.uid, email: account.email ?? null }))
    .sort((a, b) => a.uid.localeCompare(b.uid));
  return { admins, roleOnly: roleOnly.sort((a, b) => a.uid.localeCompare(b.uid)), claimOnly };
}

/** [data] with `role` set to [role], or without `role` when it is undefined. */
function withRole(data, role) {
  const { role: _ignored, ...rest } = data;
  return role === undefined ? rest : { ...rest, role };
}

/**
 * Every target document of the data copy, plus the Admins registry.
 *
 * Only real legacy admins ([legacyAdmins], see classifyLegacyAdmins) and
 * each --admin-email become admins. A source profile with role 'admin' that
 * is not a real legacy admin is copied with role ''. [blockedAdmins] (the
 * Super Admins, in project-pool mode) never get the admin role on a new
 * profile: they would then read the business's shoppers.
 *
 * Roles are never taken back from the new app: when the target
 * Businesses/{bid}/Users/{uid} already exists ([existingUsers]), the planned
 * copy carries the target's own `role` (or none), so neither the comparison
 * nor a --force overwrite changes it. An admin removed by the Super Admin
 * (role '') keeps role ''. Admins whose Businesses/{bid}/Admins/{uid} is
 * `status: 'removed'` ([removedAdmins]) get no registry entry and, for a new
 * profile, no admin role.
 *
 * @param {Source} source
 * @param {{businessId?: string, existingOwners?: Map<string, string|null>,
 *   extraAdmins?: Map<string, {email: string|null, displayName?: string|null}>,
 *   existingUsers?: Map<string, {role: unknown}>, removedAdmins?: Set<string>,
 *   legacyAdmins?: Set<string>, blockedAdmins?: Set<string>}} options
 *   extraAdmins: uid -> account for each --admin-email
 *   existingUsers: uid -> {role} of each existing target Users document (role undefined when absent)
 *   removedAdmins: uids whose target Admins/{uid} has status 'removed'
 *   legacyAdmins: uids that were real legacy admins (claim + role + enabled sign-in)
 *   blockedAdmins: uids that may not become admins (Super Admins on the project pool)
 * @returns {{items: object[], renamed: object[], admins: object[], rolesKept: object[], ownerFixed: object[], expected: Record<string, number>}}
 *   ownerFixed: source orders whose stored userId differed from their path owner
 */
export function planCopy(source, {
  businessId = BUSINESS_ID, existingOwners = new Map(), extraAdmins = new Map(),
  existingUsers = new Map(), removedAdmins = new Set(), legacyAdmins = new Set(), blockedAdmins = new Set(),
} = {}) {
  const base = `Businesses/${businessId}`;
  const items = [];
  const expected = {};
  const add = (label, path, data) => {
    items.push({ path, data, kind: 'copy', label });
    expected[label] = (expected[label] ?? 0) + 1;
  };

  const { targetIds, renamed } = assignOrderIds(source.orders, existingOwners);

  for (const [from, to] of Object.entries(FLAT_COLLECTIONS)) {
    for (const doc of source.flat[from] ?? []) {
      const data = from === 'OrderAudits' ? migratedAudit(doc.data, targetIds, { businessId }) : doc.data;
      add(`${base}/${to}`, `${base}/${to}/${doc.id}`, data);
    }
  }

  const admins = [];
  const rolesKept = [];
  const sourceProfiles = new Map(source.users.map((doc) => [doc.id, doc.data]));
  const profiles = new Map(sourceProfiles);
  for (const [uid, account] of extraAdmins) {
    if (!profiles.has(uid)) profiles.set(uid, { ...buildAdminProfile({ uid, email: account.email, displayName: account.displayName }), role: ADMIN_ROLE });
  }
  for (const [uid, profile] of [...profiles].sort(([a], [b]) => a.localeCompare(b))) {
    const makeAdmin = extraAdmins.has(uid);
    const wasAdmin = sourceProfiles.get(uid)?.role === ADMIN_ROLE && legacyAdmins.has(uid);
    let wanted = profile;
    if (makeAdmin || wasAdmin) wanted = { ...profile, role: ADMIN_ROLE };
    else if (profile.role === ADMIN_ROLE) wanted = { ...profile, role: '' }; // the role alone was never an admin
    let data = wanted;
    const existing = existingUsers.get(uid);
    let reason = null;
    if (existing) {
      data = withRole(wanted, existing.role);
      reason = 'existing profile (roles are never changed by a re-run)';
    } else if (removedAdmins.has(uid) && wanted.role === ADMIN_ROLE) {
      data = { ...wanted, role: '' };
      reason = 'removed admin';
    } else if (blockedAdmins.has(uid) && wanted.role === ADMIN_ROLE) {
      data = { ...wanted, role: '' };
      reason = 'Super Admin account (a Super Admin may not be an admin of the project-pool business)';
    }
    if (wanted.role === ADMIN_ROLE && data.role !== ADMIN_ROLE) {
      rolesKept.push({ uid, role: data.role ?? null, reason });
    }
    add(`${base}/Users`, `${base}/Users/${uid}`, data);
    // Registry entries only for admins the source or --admin-email names, who are still admins.
    // Created when absent, never merged: a later key activation's record (keyId, email) is kept.
    if (wanted.role === ADMIN_ROLE && data.role === ADMIN_ROLE && !removedAdmins.has(uid)) {
      const email = typeof data.email === 'string' && data.email ? data.email : (extraAdmins.get(uid)?.email ?? '');
      admins.push({ uid, email, source: wasAdmin ? 'existing admin' : '--admin-email' });
      items.push({
        path: `${base}/Admins/${uid}`,
        data: adminRegistryDoc({ uid, email, name: profileName(data), keyId: MIGRATED_KEY_ID }),
        kind: 'ifAbsent',
        label: `${base}/Admins`,
        stamps: { create: ['activatedAt'] },
      });
    }
  }

  for (const doc of source.carts) add(`${base}/Users/*/Cart`, `${base}/Users/${doc.uid}/Cart/${doc.id}`, doc.data);
  for (const doc of source.favorites) add(`${base}/Users/*/Favorites`, `${base}/Users/${doc.uid}/Favorites/${doc.id}`, doc.data);

  const ownerFixed = [];
  for (const doc of source.orders) {
    const targetId = targetIds.get(`${doc.uid}/${doc.id}`);
    const stored = doc.data?.userId;
    if (stored !== undefined && stored !== null && stored !== doc.uid) {
      ownerFixed.push({ orderId: doc.id, uid: doc.uid, storedUserId: String(stored).slice(0, 128), targetId });
    }
    add(`${base}/Orders`, `${base}/Orders/${targetId}`, migratedOrder(doc.data, doc.uid, { businessId }));
  }

  return { items, renamed, admins, rolesKept, ownerFixed, expected };
}

/**
 * Verification: every planned copy target exists, or was copied by an earlier
 * run and deleted in the new app since (status 'deleted', see markDeleted),
 * and, per label, how many are identical or differ. `ok` is false when any
 * target is missing.
 */
export function verifyPlanned(planned, sourceCountByLabel) {
  const byLabel = {};
  const emptyRow = () => ({ source: 0, target: 0, identical: 0, different: 0, missing: 0, deleted: 0 });
  for (const item of planned) {
    if (item.kind !== 'copy') continue;
    const row = (byLabel[item.label] ??= emptyRow());
    row.source += 1;
    if (item.status === 'missing') row.missing += 1;
    else if (item.status === 'deleted') row.deleted += 1;
    else {
      row.target += 1;
      if (item.status === 'identical') row.identical += 1;
      else row.different += 1;
    }
  }
  for (const [label, count] of Object.entries(sourceCountByLabel ?? {})) {
    byLabel[label] ??= emptyRow();
    if (byLabel[label].source !== count) byLabel[label].countMismatch = true;
  }
  const ok = Object.values(byLabel).every((row) => row.missing === 0 && row.source === row.target + row.deleted && !row.countMismatch);
  return { ok, byLabel };
}

/**
 * Target paths that have their copy now (identical, different, or deleted in
 * the new app after an earlier copy): the ledger a successful run records, so
 * later runs never create them again.
 */
export function copiedPaths(planned) {
  return planned.filter((item) => item.kind === 'copy' && item.status !== 'missing').map((item) => item.path).sort();
}
