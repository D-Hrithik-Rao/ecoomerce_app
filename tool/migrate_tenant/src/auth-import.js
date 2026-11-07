// Copying the project-level sign-in accounts into Babli's tenant with the
// same uids (only when --tenant-id is given). Password hashes are carried over
// when the Firebase SCRYPT parameters are supplied; otherwise the accounts
// are imported without passwords and listed for a password reset.

const IMPORT_CHUNK = 1000;
const SKIPPED_PROVIDERS = new Set(['password', 'phone']);

/**
 * What listUsers returns instead of the hash and salt when the credential may
 * not read password hashes: base64 of "REDACTED".
 */
export const REDACTED_HASH = 'UkVEQUNURUQ=';

function hasPasswordSignIn(user) {
  return Boolean(user.passwordHash) || (user.providerData ?? []).some((provider) => provider.providerId === 'password');
}

/** True when the account carries a real password hash and salt (not empty, not the redacted placeholder). */
export function hasUsableHash(user) {
  const usable = (value) => typeof value === 'string' && value !== '' && value !== REDACTED_HASH;
  return usable(user.passwordHash) && usable(user.passwordSalt);
}

/** Password accounts whose hash cannot be carried over (redacted or missing hash or salt). */
export function unusableHashUsers(users) {
  return users.filter((user) => hasPasswordSignIn(user) && !hasUsableHash(user)).map((user) => ({ uid: user.uid, email: user.email ?? null }));
}

function compact(object) {
  return Object.fromEntries(Object.entries(object).filter(([, value]) => value !== undefined && value !== null));
}

/** A UserImportRecord for importUsers(). */
export function importRecord(user, { withHash }) {
  const record = compact({
    uid: user.uid,
    email: user.email,
    emailVerified: Boolean(user.emailVerified),
    displayName: user.displayName,
    photoURL: user.photoURL,
    phoneNumber: user.phoneNumber,
    disabled: Boolean(user.disabled),
    customClaims: user.customClaims && Object.keys(user.customClaims).length > 0 ? user.customClaims : undefined,
  });
  const metadata = compact({ creationTime: user.metadata?.creationTime, lastSignInTime: user.metadata?.lastSignInTime });
  if (Object.keys(metadata).length > 0) record.metadata = metadata;
  const providers = (user.providerData ?? [])
    .filter((provider) => !SKIPPED_PROVIDERS.has(provider.providerId))
    .map((provider) => compact({
      uid: provider.uid, providerId: provider.providerId, email: provider.email, displayName: provider.displayName, photoURL: provider.photoURL,
    }));
  if (providers.length > 0) record.providerData = providers;
  if (withHash && hasUsableHash(user)) {
    record.passwordHash = Buffer.from(user.passwordHash, 'base64');
    record.passwordSalt = Buffer.from(user.passwordSalt, 'base64');
  }
  return record;
}

/**
 * Which accounts to import: everyone in the project pool except the Super
 * Admins (they stay at project level). Accounts already in the tenant are
 * never imported again, not even with --force: their tenant record (a
 * password changed in the new app, for example) is the newer one.
 */
export function planAuthImport(projectUsers, { excludeUids = new Set(), existingInTenant = new Set(), withHash = false }) {
  const candidates = projectUsers.filter((user) => !excludeUids.has(user.uid));
  const excluded = projectUsers.filter((user) => excludeUids.has(user.uid)).map((user) => ({ uid: user.uid, email: user.email ?? null }));
  const already = candidates.filter((user) => existingInTenant.has(user.uid));
  const toImport = candidates.filter((user) => !existingInTenant.has(user.uid));
  const needReset = toImport
    .filter((user) => hasPasswordSignIn(user) && !(withHash && hasUsableHash(user)))
    .map((user) => ({ uid: user.uid, email: user.email ?? null }));
  return { toImport, excluded, alreadyInTenant: already.map((user) => user.uid), needReset };
}

/** The importUsers hash option for Firebase SCRYPT. */
export function scryptHashOption(hash) {
  return {
    hash: {
      algorithm: 'SCRYPT',
      key: Buffer.from(hash.key, 'base64'),
      saltSeparator: Buffer.from(hash.saltSeparator, 'base64'),
      rounds: hash.rounds,
      memoryCost: hash.memoryCost,
    },
  };
}

/** Imports in chunks of 1000; returns {imported, failures: [{uid, message}]}. */
export async function importAccounts(tenantAuth, users, { hash, beforeWrite }) {
  const withHash = Boolean(hash);
  let imported = 0;
  const failures = [];
  for (let i = 0; i < users.length; i += IMPORT_CHUNK) {
    const chunk = users.slice(i, i + IMPORT_CHUNK);
    const records = chunk.map((user) => importRecord(user, { withHash }));
    const needsHash = records.some((record) => record.passwordHash);
    beforeWrite?.();
    const result = await tenantAuth.importUsers(records, needsHash ? scryptHashOption(hash) : undefined);
    imported += result.successCount;
    for (const failure of result.errors) {
      failures.push({ uid: chunk[failure.index]?.uid ?? `#${i + failure.index}`, message: failure.error?.message ?? String(failure.error) });
    }
  }
  return { imported, failures };
}
