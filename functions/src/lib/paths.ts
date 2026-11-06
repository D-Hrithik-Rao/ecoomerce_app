/**
 * Every Firestore path the functions use, in one place. Mirrors
 * `FirestorePaths` in lib/core/firestore/firestore_paths.dart (the
 * business-scoped layout of MULTI_BUSINESS_SPEC.md §3); keep the two in sync.
 *
 * All values are slash-separated paths for `Firestore.collection` and
 * `Firestore.doc`. Ids must already be valid document ids.
 */

/** Collection ids, named exactly as in the Flutter app. */
export const COLLECTION_IDS = {
  businesses: 'Businesses',
  users: 'Users',
  cart: 'Cart',
  favorites: 'Favorites',
  orders: 'Orders',
  products: 'Products',
  categories: 'Categories',
  banners: 'Banners',
  orderAudits: 'OrderAudits',
  auditLog: 'AuditLog',
  admins: 'Admins',
  tenants: 'Tenants',
  platformAdmins: 'PlatformAdmins',
  platformAuditLog: 'PlatformAuditLog',
} as const;

/** `Tenants/{key}` id of the project-level pool (tenantId ''). */
export const DEFAULT_TENANT_KEY = '_default';

/** The `Tenants/{key}` id of a token tenant: the tenant id, or `_default` for ''. */
export function tenantKey(tenantId: string): string {
  return tenantId === '' ? DEFAULT_TENANT_KEY : tenantId;
}

/** Platform-level paths (spec §3.1). */
export const platformPaths = {
  /** `Tenants/{tenantKey}`; see tenantKey(tenantId). */
  tenant: (key: string) => `${COLLECTION_IDS.tenants}/${key}`,
  platformAdmin: (uid: string) => `${COLLECTION_IDS.platformAdmins}/${uid}`,
  platformAuditLog: COLLECTION_IDS.platformAuditLog,
} as const;

/** Paths of one business `Businesses/{bid}` (spec §3.2). */
export class BusinessPaths {
  constructor(readonly businessId: string) {}

  get businessDoc(): string {
    return `${COLLECTION_IDS.businesses}/${this.businessId}`;
  }

  get products(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.products}`;
  }

  product(productId: string): string {
    return `${this.products}/${productId}`;
  }

  get users(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.users}`;
  }

  user(uid: string): string {
    return `${this.users}/${uid}`;
  }

  cart(uid: string): string {
    return `${this.user(uid)}/${COLLECTION_IDS.cart}`;
  }

  favorites(uid: string): string {
    return `${this.user(uid)}/${COLLECTION_IDS.favorites}`;
  }

  /** Every order of the business; a shopper's orders carry `userId`. */
  get orders(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.orders}`;
  }

  order(orderId: string): string {
    return `${this.orders}/${orderId}`;
  }

  get orderAudits(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.orderAudits}`;
  }

  orderAudit(orderId: string): string {
    return `${this.orderAudits}/${orderId}`;
  }

  /** Append-only audit entries of admin actions. */
  get auditLog(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.auditLog}`;
  }

  get admins(): string {
    return `${this.businessDoc}/${COLLECTION_IDS.admins}`;
  }

  admin(uid: string): string {
    return `${this.admins}/${uid}`;
  }
}

/** Paths of business [businessId]. */
export function businessPaths(businessId: string): BusinessPaths {
  return new BusinessPaths(businessId);
}

/** Trigger path of onOrderCreated (path parameters businessId and orderId). */
export const ORDER_TRIGGER_DOCUMENT = `${COLLECTION_IDS.businesses}/{businessId}/${COLLECTION_IDS.orders}/{orderId}`;
