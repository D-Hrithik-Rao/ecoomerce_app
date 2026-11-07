import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';

import { tenantKey } from '../lib/paths';
import { tenantOfToken } from '../lib/tenantAuth';

/** What the guard needs to know about the caller's Firebase Authentication account. */
export interface CallerAccount {
  disabled: boolean;
  /** UserRecord.tokensValidAfterTime (UTC string); set by revokeRefreshTokens. */
  tokensValidAfterTime?: string | null;
}

/** The fields of `Businesses/{bid}` the guard reads. */
export interface BusinessInfo {
  tenantId?: unknown;
  status?: unknown;
}

/** Data sources of the guard, injectable for unit tests. */
export interface BusinessAdminGuardDeps {
  /** `businessId` of `Tenants/{tenantKey}`; null/undefined when there is no mapping. */
  getTenantBusiness(tenantKey: string): Promise<unknown>;
  /**
   * Ids of the businesses whose `tenantId` equals [tenantId] (a real tenant,
   * never ''); at most two are needed to tell "exactly one" from "ambiguous".
   */
  findBusinessesByTenant(tenantId: string): Promise<string[]>;
  /** `Businesses/{bid}`; null when it does not exist. */
  getBusiness(businessId: string): Promise<BusinessInfo | null>;
  /** `role` of `Businesses/{bid}/Users/{uid}`; undefined when the profile does not exist. */
  getProfileRole(businessId: string, uid: string): Promise<unknown>;
  /** The caller's account, re-read from the business's Auth pool; null when it no longer exists. */
  getAccount(tenantId: string, uid: string): Promise<CallerAccount | null>;
}

/** The verified caller: its uid, its business (from its token tenant) and that tenant. */
export interface BusinessAdminCaller {
  uid: string;
  bid: string;
  tenantId: string;
}

export interface GuardOptions {
  /** Also require `Businesses/{bid}.status == 'active'` (every admin write, as in firestore.rules). */
  write?: boolean;
}

export interface GuardFailure {
  code: 'unauthenticated' | 'permission-denied';
  message: string;
}

export const MESSAGES = {
  signIn: 'Sign in with an admin account to do this.',
  accountMissing: 'Your account no longer exists. Sign in again.',
  accountDisabled: 'Your account is disabled.',
  sessionExpired: 'Your session has expired. Sign in again.',
  onlyAdmins: 'Only admins can do this.',
  businessLocked: 'This store is locked, so admin changes are paused. Contact the platform administrator.',
} as const;

/**
 * True when the ID token was issued before the account's tokens were revoked
 * (auth_time older than tokensValidAfterTime), the same rule
 * verifyIdToken(token, true) applies. A token without a numeric auth_time,
 * or an unreadable tokensValidAfterTime, counts as stale (fail closed).
 */
export function isTokenStale(authTime: unknown, tokensValidAfterTime: string | null | undefined): boolean {
  if (typeof authTime !== 'number' || !Number.isFinite(authTime)) return true;
  if (!tokensValidAfterTime) return false;
  const validAfterMs = Date.parse(tokensValidAfterTime);
  if (Number.isNaN(validAfterMs)) return true;
  return authTime * 1000 < validAfterMs;
}

/** Checks the freshly read account of a caller; null when it may act (the role is checked separately). */
export function checkCallerAccount(account: CallerAccount | null, authTime: unknown): GuardFailure | null {
  if (!account) return { code: 'unauthenticated', message: MESSAGES.accountMissing };
  if (account.disabled) return { code: 'permission-denied', message: MESSAGES.accountDisabled };
  if (isTokenStale(authTime, account.tokensValidAfterTime)) {
    return { code: 'unauthenticated', message: MESSAGES.sessionExpired };
  }
  return null;
}

/** `status` of a business doc, 'active' when absent (firestore.rules: get('status', 'active')). */
export function businessStatus(business: BusinessInfo): unknown {
  return business.status === undefined ? 'active' : business.status;
}

/** The business of a token tenant (see createBusinessAdminGuard); throws permission-denied when there is none. */
async function resolveBusiness(
  deps: BusinessAdminGuardDeps,
  tenantId: string,
): Promise<{ bid: string; business: BusinessInfo }> {
  const mapped = await deps.getTenantBusiness(tenantKey(tenantId));
  if (typeof mapped === 'string' && mapped.length > 0) {
    const business = await deps.getBusiness(mapped);
    if (business && business.tenantId === tenantId) return { bid: mapped, business };
  }
  if (tenantId !== '') {
    const found = await deps.findBusinessesByTenant(tenantId);
    if (found.length === 1 && typeof found[0] === 'string' && found[0].length > 0) {
      const business = await deps.getBusiness(found[0]);
      if (business && business.tenantId === tenantId) return { bid: found[0], business };
    }
  }
  throw new HttpsError('permission-denied', MESSAGES.onlyAdmins);
}

/**
 * Builds assertBusinessAdmin (MULTI_BUSINESS_SPEC.md §0 and §5). Roles come
 * from documents, as in firestore.rules (Spark mode; custom claims are
 * ignored). The caller is an admin of business `bid` when:
 * - `bid` comes from the token's tenant, never from the request data:
 *   `Tenants/{token tenant or _default}.businessId` when that mapping names
 *   a business whose tenantId is the token's tenant. Otherwise, for a real
 *   tenant only, the single business whose `tenantId` is the token's tenant
 *   (the Super Admin app writes only Businesses/{bid}.tenantId, for example
 *   for a tenant made in the Google Cloud console, and Tenants/* is
 *   tool-only). No match or several matches are refused. The project pool
 *   ('') always needs Tenants/_default, as in firestore.rules;
 * - `Businesses/{bid}.tenantId` equals the token's tenant;
 * - `Businesses/{bid}/Users/{uid}.role == 'admin'`;
 * - the account, re-read from the business's Auth pool, exists, is enabled
 *   and the token predates no revocation;
 * - with `{write: true}`, the business is active (not locked).
 */
export function createBusinessAdminGuard(deps: BusinessAdminGuardDeps) {
  return async function assertBusinessAdmin(
    request: Pick<CallableRequest<unknown>, 'auth'>,
    options: GuardOptions = {},
  ): Promise<BusinessAdminCaller> {
    const auth = request.auth;
    if (!auth || typeof auth.uid !== 'string' || auth.uid.length === 0) {
      throw new HttpsError('unauthenticated', MESSAGES.signIn);
    }
    const tenantId = tenantOfToken(auth.token);
    const { bid, business } = await resolveBusiness(deps, tenantId);

    const [account, role] = await Promise.all([deps.getAccount(tenantId, auth.uid), deps.getProfileRole(bid, auth.uid)]);
    const failure = checkCallerAccount(account, auth.token?.auth_time);
    if (failure) throw new HttpsError(failure.code, failure.message);
    if (role !== 'admin') throw new HttpsError('permission-denied', MESSAGES.onlyAdmins);
    if (options.write && businessStatus(business) !== 'active') {
      throw new HttpsError('permission-denied', MESSAGES.businessLocked);
    }
    return { uid: auth.uid, bid, tenantId };
  };
}
