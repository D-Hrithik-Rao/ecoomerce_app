/** Longest name firestore.rules accept (validName). */
export const MAX_NAME_LENGTH = 256;

/** Names used when an admin profile has to be created and the account has no display name. */
export const ADMIN_NAME_FALLBACK = { firstName: 'Store', lastName: 'Admin' } as const;

/** Names used when a customer profile has to be created and the account has no display name. */
export const CUSTOMER_NAME_FALLBACK = { firstName: 'Customer', lastName: '' } as const;

/** The parts of a Firebase Authentication user a new profile is built from. */
export interface AccountIdentity {
  uid: string;
  email?: string | null;
  displayName?: string | null;
}

/**
 * The signup profile shape the customer app reads with strict casts
 * (UserModel.fromMap): {firstName, lastName, email, gender, age, image, userId}.
 */
export interface UserProfile {
  firstName: string;
  lastName: string;
  email: string;
  gender: 1 | 2;
  age: string;
  image: string | null;
  userId: string;
}

/** "Jane Q Doe" -> {firstName: "Jane", lastName: "Q Doe"}; empty parts use [fallback]. */
export function splitDisplayName(
  displayName: string | null | undefined,
  fallback: { firstName: string; lastName: string },
): { firstName: string; lastName: string } {
  const parts = (displayName ?? '').trim().split(/\s+/).filter((part) => part.length > 0);
  const firstName = parts[0] ?? fallback.firstName;
  const lastName = parts.length > 1 ? parts.slice(1).join(' ') : fallback.lastName;
  return {
    firstName: firstName.slice(0, MAX_NAME_LENGTH),
    lastName: lastName.slice(0, MAX_NAME_LENGTH),
  };
}

/**
 * A complete profile for an account that has none, so the customer app's
 * strict profile reader never meets a partial document: names from the
 * display name (or [fallback]), gender 1, age '' and image null.
 */
export function buildDefaultProfile(
  user: AccountIdentity,
  fallback: { firstName: string; lastName: string },
): UserProfile {
  return {
    ...splitDisplayName(user.displayName, fallback),
    email: user.email ?? '',
    gender: 1,
    age: '',
    image: null,
    userId: user.uid,
  };
}

/**
 * The document deleteUserAccount leaves at Businesses/{bid}/Users/{uid}: no personal data,
 * only the uid, the 'deleted' status and who deleted it when.
 */
export function buildTombstone<T>(uid: string, deletedBy: string, deletedAt: T): {
  userId: string;
  accountStatus: 'deleted';
  deletedAt: T;
  deletedBy: string;
} {
  return { userId: uid, accountStatus: 'deleted', deletedAt, deletedBy };
}

/** A deleted-account tombstone (AdminUserModel.isTombstone). */
export function isTombstone(profile: Record<string, unknown> | null | undefined): boolean {
  return profile?.accountStatus === 'deleted';
}

/**
 * True when the business profile holds the admin role (`role: 'admin'`, the
 * authority in Spark mode; custom claims are ignored). Status changes and
 * deletion refuse admins: the Super Admin removes the role first.
 */
export function isAdminProfile(profile: Record<string, unknown> | null | undefined): boolean {
  return profile?.role === 'admin';
}
