import type { Auth, TenantAwareAuth } from 'firebase-admin/auth';

import { adminAuth } from '../firebase';

/** The user-management methods the functions call, shared by Auth and TenantAwareAuth. */
export type UserAuth = Pick<Auth | TenantAwareAuth, 'getUser' | 'updateUser' | 'deleteUser' | 'revokeRefreshTokens' | 'setCustomUserClaims'>;

/**
 * The Auth instance of a business's sign-in pool (MULTI_BUSINESS_SPEC.md §2):
 * `getAuth().tenantManager().authForTenant(tenantId)` for a business tenant,
 * `getAuth()` (the project-level pool) when [tenantId] is '' (legacy Babli).
 * Every user operation for a business admin or shopper goes through this.
 */
export function authFor(tenantId: string, base: Auth = adminAuth()): UserAuth {
  return tenantId !== '' ? base.tenantManager().authForTenant(tenantId) : base;
}

/** The tenant of an ID token (`firebase.tenant`), '' for project-level users. */
export function tenantOfToken(token: unknown): string {
  if (typeof token !== 'object' || token === null) return '';
  const firebase = (token as { firebase?: { tenant?: unknown } }).firebase;
  return typeof firebase?.tenant === 'string' ? firebase.tenant : '';
}
