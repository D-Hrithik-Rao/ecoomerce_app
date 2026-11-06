import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';

import { hasAdminClaim, type Claims } from '../lib/claims';

/** What the guard needs to know about the caller's Firebase Authentication account. */
export interface CallerAccount {
  disabled: boolean;
  customClaims?: Claims | null;
  /** UserRecord.tokensValidAfterTime (UTC string); set by revokeRefreshTokens. */
  tokensValidAfterTime?: string | null;
}

/** Data sources of the guard, injectable for unit tests. */
export interface AdminGuardDeps {
  /** The caller's account, re-read from Firebase Authentication; null when it no longer exists. */
  getAccount(uid: string): Promise<CallerAccount | null>;
  /** `role` of Users/{uid}; undefined when the profile does not exist. */
  getProfileRole(uid: string): Promise<unknown>;
}

export interface AdminCaller {
  uid: string;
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

/** Checks the freshly read account of a caller; null when it may act as an admin (role still to check). */
export function checkCallerAccount(account: CallerAccount | null, authTime: unknown): GuardFailure | null {
  if (!account) return { code: 'unauthenticated', message: MESSAGES.accountMissing };
  if (account.disabled) return { code: 'permission-denied', message: MESSAGES.accountDisabled };
  if (isTokenStale(authTime, account.tokensValidAfterTime)) {
    return { code: 'unauthenticated', message: MESSAGES.sessionExpired };
  }
  if (!hasAdminClaim(account.customClaims)) return { code: 'permission-denied', message: MESSAGES.onlyAdmins };
  return null;
}

/**
 * Builds assertAdmin. An admin is, as in firestore.rules, an account with
 * the custom claim `admin: true` AND `role: 'admin'` on Users/{uid}. The
 * claim is read fresh from Firebase Authentication (not from the possibly
 * hour-old ID token), and the call is refused when the account is disabled
 * or the token predates a revocation.
 */
export function createAdminGuard(deps: AdminGuardDeps) {
  return async function assertAdmin(request: Pick<CallableRequest<unknown>, 'auth'>): Promise<AdminCaller> {
    const auth = request.auth;
    if (!auth || typeof auth.uid !== 'string' || auth.uid.length === 0) {
      throw new HttpsError('unauthenticated', MESSAGES.signIn);
    }
    const [account, role] = await Promise.all([deps.getAccount(auth.uid), deps.getProfileRole(auth.uid)]);
    const failure = checkCallerAccount(account, auth.token?.auth_time);
    if (failure) throw new HttpsError(failure.code, failure.message);
    if (role !== 'admin') throw new HttpsError('permission-denied', MESSAGES.onlyAdmins);
    return { uid: auth.uid };
  };
}
