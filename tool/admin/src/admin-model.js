// Pure helpers for the admin role: custom claims, the Users/{uid} role
// mirror and the profile the customer app needs. Same definitions as
// firestore.rules and functions/src/lib (claims.ts, profile.ts).

export const USERS_COLLECTION = 'Users';
export const AUDIT_COLLECTION = 'AdminAuditLog';
export const ADMIN_ROLE = 'admin';

/** Firebase rejects custom claims whose JSON is larger than 1000 bytes. */
export const MAX_CLAIMS_BYTES = 1000;
/** Longest name firestore.rules accept (validName). */
export const MAX_NAME_LENGTH = 256;
/** Names for a profile created for an account without a display name (as setAdminRole does). */
export const ADMIN_NAME_FALLBACK = Object.freeze({ firstName: 'Store', lastName: 'Admin' });

/** True only for the exact claim `admin: true` (the test firestore.rules and the app use). */
export function hasAdminClaim(claims) {
  return claims?.admin === true;
}

/** The existing claims plus `admin: true`. The input is not modified. */
export function withAdminClaim(claims) {
  return { ...(claims ?? {}), admin: true };
}

/** The existing claims without `admin`; null (clears all claims) when nothing else is left. */
export function withoutAdminClaim(claims) {
  const { admin: _removed, ...rest } = claims ?? {};
  return Object.keys(rest).length > 0 ? rest : null;
}

/** Size of the claims as Firebase measures it (UTF-8 JSON). */
export function claimsBytes(claims) {
  return Buffer.byteLength(JSON.stringify(claims ?? {}), 'utf8');
}

/** Names of the claims other than `admin` (values are never printed). */
export function otherClaimNames(claims) {
  return Object.keys(claims ?? {}).filter((name) => name !== 'admin').sort();
}

/** True when Users/{uid} carries the server-written role mirror. */
export function hasRoleMirror(profile) {
  return profile?.role === ADMIN_ROLE;
}

/** The `{userId, accountStatus: 'deleted', ...}` document deleteUserAccount leaves behind. */
export function isTombstone(profile) {
  return profile?.accountStatus === 'deleted';
}

/**
 * The profile's accountStatus when it is anything but active (missing counts
 * as active), else null. Such accounts are not made admins: admins cannot
 * change an admin's status afterwards, so it could only be fixed in the console.
 */
export function blockingAccountStatus(profile) {
  const status = profile?.accountStatus;
  if (status === undefined || status === null || status === 'active') return null;
  return typeof status === 'string' ? status : JSON.stringify(status);
}

/** "Jane Q Doe" -> {firstName: "Jane", lastName: "Q Doe"}; empty parts use [fallback]. */
export function splitDisplayName(displayName, fallback = ADMIN_NAME_FALLBACK) {
  const parts = String(displayName ?? '').trim().split(/\s+/).filter((part) => part.length > 0);
  const firstName = parts[0] ?? fallback.firstName;
  const lastName = parts.length > 1 ? parts.slice(1).join(' ') : fallback.lastName;
  return {
    firstName: firstName.slice(0, MAX_NAME_LENGTH),
    lastName: lastName.slice(0, MAX_NAME_LENGTH),
  };
}

/**
 * A complete Users/{uid} profile with the role mirror, for an account that
 * has none. The customer app reads profiles strictly (UserModel.fromMap), so
 * every signup field is present: {firstName, lastName, email, gender: 1,
 * age: '', image: null, userId, role: 'admin'}.
 * @param {{uid: string, email?: string|null, displayName?: string|null}} user
 */
export function buildAdminProfile(user) {
  return {
    ...splitDisplayName(user.displayName),
    email: user.email ?? '',
    gender: 1,
    age: '',
    image: null,
    userId: user.uid,
    role: ADMIN_ROLE,
  };
}

/**
 * State of an account that holds some part of the admin role (for --list).
 * Only 'ok' is a working admin: the rules need the claim AND the role mirror.
 */
export function adminState({ claim, role, authUser, disabled }) {
  if (claim && role && authUser && !disabled) return 'ok';
  if (role && !authUser) return 'no sign-in account';
  if (claim && role && disabled) return 'sign-in disabled';
  if (claim && !role) return 'role mirror missing';
  if (role && !claim) return 'claim missing';
  return 'not admin';
}
