/**
 * Babli Fashions admin Cloud Functions (2nd gen).
 *
 * Callables (region REGION in src/config.ts, called by the Flutter admin
 * dashboard; every one requires an admin: claim `admin: true` AND
 * Users/{uid}.role == 'admin'):
 *   setAdminRole({uid, admin})            -> {uid, admin}
 *   setUserAccountStatus({uid, status})   -> {uid, status, authDisabled}
 *   deleteUserAccount({uid})              -> {uid, authDeleted, profileDeleted, ordersRetained}
 *
 * Firestore trigger:
 *   onOrderCreated  Users/{userId}/Orders/{orderId}: stamps code, status,
 *                   orderStatus, userId, createdAt and writes the price check
 *                   to OrderAudits/{orderId}.
 */
export { setAdminRole } from './callables/setAdminRole';
export { setUserAccountStatus } from './callables/setUserAccountStatus';
export { deleteUserAccount } from './callables/deleteUserAccount';
export { onOrderCreated } from './triggers/onOrderCreated';
