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

/** The order as stored under Businesses/{bid}/Orders: today's fields plus the v1 keys when missing. */
export function migratedOrder(data, uid, { businessId = BUSINESS_ID, shippingFee = DEFAULT_SHIPPING_FEE } = {}) {
  const out = { ...data };
  if (typeof out.userId !== 'string' || out.userId === '') out.userId = uid;
  out.businessId = businessId;
  if (typeof out.paymentMethod !== 'string' || out.paymentMethod === '') out.paymentMethod = 'cod';
  if (typeof out.shippingFee !== 'number') out.shippingFee = shippingFee;
  if (typeof out.codCharge !== 'number') out.codCharge = 0;
  return out;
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

/** [data] with `role` set to [role], or without `role` when it is undefined. */
function withRole(data, role) {
  const { role: _ignored, ...rest } = data;
  return role === undefined ? rest : { ...rest, role };
}

/**
 * Every target document of the data copy, plus the Admins registry.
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
 *   existingUsers?: Map<string, {role: unknown}>, removedAdmins?: Set<string>}} options
 *   extraAdmins: uid -> account for each --admin-email
 *   existingUsers: uid -> {role} of each existing target Users document (role undefined when absent)
 *   removedAdmins: uids whose target Admins/{uid} has status 'removed'
 * @returns {{items: object[], renamed: object[], admins: object[], rolesKept: object[], expected: Record<string, number>}}
 */
export function planCopy(source, {
  businessId = BUSINESS_ID, existingOwners = new Map(), extraAdmins = new Map(),
  existingUsers = new Map(), removedAdmins = new Set(),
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
    const wanted = makeAdmin ? { ...profile, role: ADMIN_ROLE } : profile;
    let data = wanted;
    const existing = existingUsers.get(uid);
    if (existing) {
      data = withRole(wanted, existing.role);
    } else if (removedAdmins.has(uid) && wanted.role === ADMIN_ROLE) {
      data = { ...wanted, role: '' };
    }
    if (wanted.role === ADMIN_ROLE && data.role !== ADMIN_ROLE) {
      rolesKept.push({
        uid,
        role: data.role ?? null,
        reason: existing ? 'existing profile (roles are never changed by a re-run)' : 'removed admin',
      });
    }
    add(`${base}/Users`, `${base}/Users/${uid}`, data);
    // Registry entries only for admins the source or --admin-email names, who are still admins.
    if (wanted.role === ADMIN_ROLE && data.role === ADMIN_ROLE && !removedAdmins.has(uid)) {
      const email = typeof data.email === 'string' && data.email ? data.email : (extraAdmins.get(uid)?.email ?? '');
      const wasAdmin = sourceProfiles.get(uid)?.role === ADMIN_ROLE;
      admins.push({ uid, email, source: wasAdmin ? 'existing admin' : '--admin-email' });
      items.push({
        path: `${base}/Admins/${uid}`,
        data: adminRegistryDoc({ uid, email, name: profileName(data), keyId: MIGRATED_KEY_ID }),
        kind: 'bootstrap',
        label: `${base}/Admins`,
        stamps: { create: ['activatedAt'] },
      });
    }
  }

  for (const doc of source.carts) add(`${base}/Users/*/Cart`, `${base}/Users/${doc.uid}/Cart/${doc.id}`, doc.data);
  for (const doc of source.favorites) add(`${base}/Users/*/Favorites`, `${base}/Users/${doc.uid}/Favorites/${doc.id}`, doc.data);

  for (const doc of source.orders) {
    const targetId = targetIds.get(`${doc.uid}/${doc.id}`);
    add(`${base}/Orders`, `${base}/Orders/${targetId}`, migratedOrder(doc.data, doc.uid, { businessId }));
  }

  return { items, renamed, admins, rolesKept, expected };
}

/**
 * Verification: every planned copy target exists (and, per label, how many
 * are identical or differ). `ok` is false when any target is missing.
 */
export function verifyPlanned(planned, sourceCountByLabel) {
  const byLabel = {};
  for (const item of planned) {
    if (item.kind !== 'copy') continue;
    const row = (byLabel[item.label] ??= { source: 0, target: 0, identical: 0, different: 0, missing: 0 });
    row.source += 1;
    if (item.status === 'missing') row.missing += 1;
    else {
      row.target += 1;
      if (item.status === 'identical') row.identical += 1;
      else row.different += 1;
    }
  }
  for (const [label, count] of Object.entries(sourceCountByLabel ?? {})) {
    byLabel[label] ??= { source: 0, target: 0, identical: 0, different: 0, missing: 0 };
    if (byLabel[label].source !== count) byLabel[label].countMismatch = true;
  }
  const ok = Object.values(byLabel).every((row) => row.missing === 0 && row.source === row.target && !row.countMismatch);
  return { ok, byLabel };
}
