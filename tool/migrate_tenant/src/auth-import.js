// Copying the project-level sign-in accounts into Babli's tenant with the
// same uids (only when --tenant-id is given). Password hashes are carried over
// when the Firebase SCRYPT parameters are supplied; otherwise the accounts
// are imported without passwords and listed for a password reset.

const IMPORT_CHUNK = 1000;
const SKIPPED_PROVIDERS = new Set(['password', 'phone']);

function hasPasswordSignIn(user) {
  return Boolean(user.passwordHash) || (user.providerData ?? []).some((provider) => provider.providerId === 'password');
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
  if (withHash && user.passwordHash) {
    record.passwordHash = Buffer.from(user.passwordHash, 'base64');
    record.passwordSalt = Buffer.from(user.passwordSalt ?? '', 'base64');
  }
  return record;
}

/**
 * Which accounts to import: everyone in the project pool except the Super
 * Admins (they stay at project level), skipping accounts already in the
 * tenant unless force.
 */
export function planAuthImport(projectUsers, { excludeUids = new Set(), existingInTenant = new Set(), force = false, withHash = false }) {
  const candidates = projectUsers.filter((user) => !excludeUids.has(user.uid));
  const excluded = projectUsers.filter((user) => excludeUids.has(user.uid)).map((user) => ({ uid: user.uid, email: user.email ?? null }));
  const already = candidates.filter((user) => existingInTenant.has(user.uid));
  const toImport = force ? candidates : candidates.filter((user) => !existingInTenant.has(user.uid));
  const needReset = toImport
    .filter((user) => hasPasswordSignIn(user) && !(withHash && user.passwordHash))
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
