/**
 * Deployment settings shared by every function.
 */

/**
 * Region of the callable functions.
 *
 * MUST match `AdminConfig.functionsRegion` in
 * lib/core/constants/admin_config.dart: the Flutter admin dashboard calls the
 * callables in that region, and a function missing from it looks like
 * "Cloud Functions not deployed" to the app.
 */
export const REGION = 'us-central1';

/**
 * Region of the onOrderCreated Firestore trigger.
 *
 * 2nd gen Firestore triggers should run in the same location as the Firestore
 * database (us-central1 works for a database in us-central1 or nam5). If the
 * database is elsewhere, either change REGION here and in admin_config.dart,
 * or set only this value to the database's region; see README.md.
 */
export const TRIGGER_REGION: string = REGION;

/**
 * Optional dedicated runtime service account, for example
 * 'babli-admin-functions@hrecom-cf66a.iam.gserviceaccount.com'. Create it
 * first (README.md, "Service account"); undefined uses the default compute
 * service account.
 */
export const SERVICE_ACCOUNT: string | undefined = undefined;

/** Upper bound on concurrently running instances per function (cost guard). */
export const MAX_INSTANCES = 10;

/** Firestore collections, named exactly as in the Flutter app. */
export const COLLECTIONS = {
  users: 'Users',
  orders: 'Orders',
  cart: 'Cart',
  favorites: 'Favorites',
  products: 'Products',
  orderAudits: 'OrderAudits',
  adminAuditLog: 'AdminAuditLog',
} as const;

const serviceAccountOption = SERVICE_ACCOUNT ? { serviceAccount: SERVICE_ACCOUNT } : {};

/** Runtime options of the callable functions. */
export const CALLABLE_OPTIONS = {
  region: REGION,
  maxInstances: MAX_INSTANCES,
  memory: '256MiB',
  timeoutSeconds: 60,
  ...serviceAccountOption,
} as const;

/** Runtime options of the Firestore trigger. Retries stay off. */
export const TRIGGER_OPTIONS = {
  region: TRIGGER_REGION,
  maxInstances: MAX_INSTANCES,
  memory: '256MiB',
  timeoutSeconds: 120,
  retry: false,
  ...serviceAccountOption,
} as const;
