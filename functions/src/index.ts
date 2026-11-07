/**
 * Multi-business admin Cloud Functions (2nd gen).
 *
 * NOT DEPLOYED in v1: the platform runs on the free Spark plan
 * (MULTI_BUSINESS_SPEC.md §0) and nothing in the apps depends on these.
 * They are kept compiling and tested for a later Blaze upgrade; the apps
 * use them only when built with FUNCTIONS_ENABLED=true.
 *
 * Callables (region REGION in src/config.ts). The caller must be an admin
 * of the business its token tenant maps to (Tenants/{tenantId or _default},
 * or else the single business with that tenantId; see adminGuard.ts):
 * Businesses/{bid}/Users/{uid}.role == 'admin', token tenant ==
 * Businesses/{bid}.tenantId, and the business active.
 *   setUserAccountStatus({uid, status})   -> {uid, status, authDisabled}
 *   deleteUserAccount({uid})              -> {uid, authDeleted, profileDeleted, ordersRetained}
 *
 * Firestore trigger:
 *   onOrderCreated  Businesses/{businessId}/Orders/{orderId}: fills any
 *                   backend field checkout left out (normally none) and
 *                   writes the price check to
 *                   Businesses/{businessId}/OrderAudits/{orderId}.
 */
export { setUserAccountStatus } from './callables/setUserAccountStatus';
export { deleteUserAccount } from './callables/deleteUserAccount';
export { onOrderCreated } from './triggers/onOrderCreated';
