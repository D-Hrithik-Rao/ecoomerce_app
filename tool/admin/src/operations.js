// The four commands: grant (default), --create, --revoke and --list.
//
// Every function receives a session from cli.js: {app, auth, db, project,
// target, io, principal}. Writes only happen after assertProjectBeforeWrite()
// has confirmed that the initialised Firebase app is the --project one.

import { FieldValue } from 'firebase-admin/firestore';

import {
  ADMIN_ROLE,
  AUDIT_COLLECTION,
  MAX_CLAIMS_BYTES,
  USERS_COLLECTION,
  adminState,
  blockingAccountStatus,
  buildAdminProfile,
  claimsBytes,
  hasAdminClaim,
  hasRoleMirror,
  isTombstone,
  otherClaimNames,
  withAdminClaim,
  withoutAdminClaim,
} from './admin-model.js';
import { CliError, ExitCode, redact } from './errors.js';
import { obtainPassword } from './password.js';

// ---------------------------------------------------------------------------
//  Shared helpers
// ---------------------------------------------------------------------------

/** "2026-10-20 14:03 UTC", or "never". */
export function formatTime(value) {
  if (!value) return 'never';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  return `${date.toISOString().slice(0, 16).replace('T', ' ')} UTC`;
}

function isoOrNull(value) {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date.toISOString();
}

function accountLabel(user, uid) {
  return user?.email || `uid ${user?.uid ?? uid}`;
}

/**
 * Last line of defence: no write may run unless the initialised Firebase app
 * targets exactly the project named by --project (checked in cli.js against
 * the credentials and the environment before the app was used at all).
 */
export function assertProjectBeforeWrite(session) {
  const appProject = session.app?.options?.projectId;
  if (!appProject || appProject !== session.project || session.verifiedProject !== session.project) {
    throw new CliError(ExitCode.WRONG_PROJECT,
      `Safety check failed: the Firebase app is set up for "${appProject ?? 'no project'}", not "${session.project}". Nothing was written.`);
  }
}

/** The sign-in account for {email} or {uid}, or null when there is none. */
export async function findAccount(auth, { email, uid }) {
  try {
    return email ? await auth.getUserByEmail(email) : await auth.getUser(uid);
  } catch (error) {
    if (error?.code === 'auth/user-not-found') return null;
    throw error;
  }
}

async function readProfile(db, uid) {
  const snapshot = await db.collection(USERS_COLLECTION).doc(uid).get();
  return snapshot.exists ? snapshot.data() : null;
}

/** Users docs with role 'admin', as a Map uid -> data. */
export async function roleMirrorDocs(db) {
  const snapshot = await db.collection(USERS_COLLECTION).where('role', '==', ADMIN_ROLE).get();
  return new Map(snapshot.docs.map((doc) => [doc.id, doc.data()]));
}

/** Sign-in accounts by uid (missing uids are left out), 100 per request. */
export async function getUsersByUid(auth, uids) {
  const found = new Map();
  for (let i = 0; i < uids.length; i += 100) {
    const result = await auth.getUsers(uids.slice(i, i + 100).map((uid) => ({ uid })));
    for (const user of result.users) found.set(user.uid, user);
  }
  return found;
}

async function readProfiles(db, uids) {
  const found = new Map();
  for (let i = 0; i < uids.length; i += 100) {
    const refs = uids.slice(i, i + 100).map((uid) => db.collection(USERS_COLLECTION).doc(uid));
    if (refs.length === 0) continue;
    const snapshots = await db.getAll(...refs);
    for (const snapshot of snapshots) if (snapshot.exists) found.set(snapshot.id, snapshot.data());
  }
  return found;
}

function profileSummary(profile) {
  if (!profile) return 'missing (Users/{uid} does not exist yet)';
  if (isTombstone(profile)) return "deleted-account tombstone (accountStatus 'deleted')";
  const status = profile.accountStatus ?? 'active';
  const role = hasRoleMirror(profile) ? "'admin'" : 'not set';
  return `exists, accountStatus ${typeof status === 'string' ? status : JSON.stringify(status)}, role ${role}`;
}

function printAccount(io, user, profile, uid) {
  io.info('Account');
  if (user) {
    io.info(`  Email          ${user.email ?? '(no email)'}`);
    io.info(`  UID            ${user.uid}`);
    io.info(`  Created        ${formatTime(user.metadata?.creationTime)}`);
    io.info(`  Last sign-in   ${formatTime(user.metadata?.lastSignInTime)}`);
    io.info(`  Sign-in        ${user.disabled ? 'DISABLED' : 'enabled'}`);
    io.info(`  Admin claim    ${hasAdminClaim(user.customClaims) ? 'yes' : 'no'}`);
  } else {
    io.info(`  UID            ${uid}`);
    io.info('  Sign-in        no sign-in account with this uid');
  }
  io.info(`  Profile        ${profileSummary(profile)}`);
}

function printChanges(io, changes, dryRun) {
  io.info('');
  io.info(dryRun ? 'Would change (dry run, nothing is written):' : 'Changes:');
  for (const change of changes) io.info(`  - ${change}`);
  if (dryRun) {
    io.info('');
    io.info('Dry run: nothing was changed. Run the same command without --dry-run to apply it.');
  }
}

function printSignInAgain(session) {
  const { io } = session;
  io.info('');
  io.info('Next:');
  io.info('  - In the Babli Fashions app, sign out and sign in again with this account (or close and reopen the app).');
  io.info('    The admin claim is only picked up with a fresh sign-in; then the admin dashboard opens.');
  if (!session.target.emulator) {
    io.info('  - When you are done, delete the service-account key you used (README step 7).');
  }
}

/** Reads the account back and fails loudly if the change did not stick. */
async function verifyState(session, uid, expectAdmin) {
  const [user, profile] = await Promise.all([findAccount(session.auth, { uid }), readProfile(session.db, uid)]);
  const claim = hasAdminClaim(user?.customClaims);
  const role = hasRoleMirror(profile);
  const ok = expectAdmin ? claim && role : !claim && !role;
  if (!ok) {
    throw new CliError(ExitCode.UNEXPECTED,
      `The change was sent, but reading it back shows admin claim ${claim ? 'set' : 'not set'} and role mirror ${role ? 'set' : 'not set'}. Run the same command again.`);
  }
}

/** Best effort: records the change in AdminAuditLog (same collection the Cloud Functions write). */
async function writeAuditLog(session, targetUid, details) {
  try {
    await session.db.collection(AUDIT_COLLECTION).add({
      action: 'setAdminRole',
      actorUid: null,
      actor: 'tool/admin/set-admin.js',
      actorPrincipal: session.principal,
      targetUid,
      details,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    session.io.warn(`The change was made, but the AdminAuditLog entry could not be written (${redact(error?.message ?? error)}).`);
  }
}

// ---------------------------------------------------------------------------
//  Grant (default command)
// ---------------------------------------------------------------------------

/** Throws REFUSED when the account must not become an admin. */
function checkCanBecomeAdmin(user, profile) {
  if (user.disabled) {
    throw new CliError(ExitCode.REFUSED,
      `The sign-in account ${accountLabel(user)} is disabled, so it could not sign in as admin. Nothing changed.`,
      { hint: 'Enable it first in Firebase console > Authentication > Users (menu on the account > Enable account), then run again.' });
  }
  if (isTombstone(profile)) {
    throw new CliError(ExitCode.REFUSED,
      `Users/${user.uid} is a deleted-account tombstone (accountStatus 'deleted'). Nothing changed.`,
      { hint: 'Use another account: register it in the app, or use --create.' });
  }
  const status = blockingAccountStatus(profile);
  if (status) {
    throw new CliError(ExitCode.REFUSED,
      `The profile Users/${user.uid} has accountStatus "${status}". An admin's status cannot be changed from the dashboard later, so it must be active first. Nothing changed.`,
      { hint: `In Firebase console > Firestore Database > Users > ${user.uid}, delete the accountStatus field (or set it to "active"), then run again.` });
  }
}

async function undoRole(session, ref, profileCreated) {
  try {
    if (profileCreated) {
      await ref.delete();
    } else {
      await ref.update({ role: FieldValue.delete() });
    }
  } catch (error) {
    session.io.warn(`Could not undo the role written to ${ref.path} (${redact(error?.message ?? error)}). Run the same command again to finish, or --revoke to clean up.`);
  }
}

/**
 * Makes [user] an admin: the role mirror on Users/{uid} first (a complete
 * profile is created when there is none), then the custom claim merged into
 * the existing claims. If the claim cannot be set, the role written here is
 * undone, so the account never keeps half of the role from this run.
 */
export async function grantAdmin(session, user, { dryRun }) {
  const { auth, db, io } = session;
  const ref = db.collection(USERS_COLLECTION).doc(user.uid);
  const snapshot = await ref.get();
  const profile = snapshot.exists ? snapshot.data() : null;
  printAccount(io, user, profile);

  checkCanBecomeAdmin(user, profile);
  const hadClaim = hasAdminClaim(user.customClaims);
  const hadRole = hasRoleMirror(profile);
  if (hadClaim && hadRole) {
    io.info('');
    io.info(`${accountLabel(user)} is already an admin (admin claim and role mirror are both set). Nothing changed.`);
    io.info('If the app does not show the admin dashboard yet, sign out and sign in again with this account.');
    return { changed: false };
  }
  if (!hadClaim && claimsBytes(withAdminClaim(user.customClaims)) > MAX_CLAIMS_BYTES) {
    throw new CliError(ExitCode.REFUSED,
      'This account already has so many custom claims that the admin claim would exceed the 1000-byte limit. Nothing changed.');
  }

  const changes = [];
  if (!profile) {
    changes.push(`create Users/${user.uid}: a complete profile (firstName, lastName, email, gender 1, age '', image null, userId) with role 'admin'`);
  } else if (!hadRole) {
    changes.push(`set Users/${user.uid}.role = 'admin' (the other profile fields stay as they are)`);
  }
  if (!hadClaim) {
    const others = otherClaimNames(user.customClaims);
    changes.push(`add the custom claim admin: true${others.length > 0 ? ` (keeping the existing claims: ${others.join(', ')})` : ''}`);
  }
  printChanges(io, changes, dryRun);
  if (dryRun) return { changed: false, dryRun: true };

  assertProjectBeforeWrite(session);
  const outcome = await db.runTransaction(async (tx) => {
    const current = await tx.get(ref);
    if (!current.exists) {
      tx.create(ref, buildAdminProfile(user));
      return { profileCreated: true, roleWritten: true };
    }
    const data = current.data();
    checkCanBecomeAdmin(user, data);
    if (hasRoleMirror(data)) return { profileCreated: false, roleWritten: false };
    tx.update(ref, { role: ADMIN_ROLE });
    return { profileCreated: false, roleWritten: true };
  });

  if (!hadClaim) {
    try {
      // Merge into the claims as they are now, not as they were a moment ago.
      const fresh = await auth.getUser(user.uid);
      if (!hasAdminClaim(fresh.customClaims)) {
        const claims = withAdminClaim(fresh.customClaims);
        if (claimsBytes(claims) > MAX_CLAIMS_BYTES) {
          throw new CliError(ExitCode.REFUSED, 'The admin claim would exceed the 1000-byte custom claims limit.');
        }
        await auth.setCustomUserClaims(user.uid, claims);
      }
    } catch (error) {
      if (outcome.roleWritten) await undoRole(session, ref, outcome.profileCreated);
      throw error;
    }
  }

  await verifyState(session, user.uid, true);
  await writeAuditLog(session, user.uid, {
    admin: true,
    hadClaim,
    hadRole,
    profileCreated: outcome.profileCreated,
    tokensRevoked: false,
  });
  io.info('');
  io.info(`Done: ${accountLabel(user)} is now an admin of ${session.project}.`);
  printSignInAgain(session);
  return { changed: true, profileCreated: outcome.profileCreated };
}

function notFoundError(session, { email, uid }) {
  return new CliError(ExitCode.USER_NOT_FOUND,
    email
      ? `No sign-in account with the email ${email} exists in project "${session.project}". Nothing changed.`
      : `No sign-in account with the uid ${uid} exists in project "${session.project}". Nothing changed.`,
    {
      hint: email
        ? 'Register this email in the Babli Fashions app first (recommended) or use --create. Also check the spelling, and that --project is the project the app uses.'
        : 'Check the uid. node set-admin.js --project <id> --list shows every admin and role mirror.',
    });
}

export async function runGrant(session, args) {
  const user = await findAccount(session.auth, args);
  if (!user) throw notFoundError(session, args);
  await grantAdmin(session, user, { dryRun: args.dryRun });
}

// ---------------------------------------------------------------------------
//  --create
// ---------------------------------------------------------------------------

/**
 * Creates an email/password account (password typed with hidden input, twice)
 * and makes it an admin. An existing account is never taken over: anyone can
 * register any email address in the app, so the owner must confirm it is
 * theirs by running the grant without --create.
 */
export async function runCreate(session, args, { env, stdin, stderr }) {
  const { auth, db, io } = session;
  const existing = await findAccount(auth, { email: args.email });
  if (existing) {
    const profile = await readProfile(db, existing.uid);
    printAccount(io, existing, profile);
    if (hasAdminClaim(existing.customClaims) && hasRoleMirror(profile)) {
      io.info('');
      io.info(`${accountLabel(existing)} already exists and is already an admin. Nothing changed (the password was not touched).`);
      return;
    }
    throw new CliError(ExitCode.REFUSED,
      `An account with the email ${args.email} already exists (created ${formatTime(existing.metadata?.creationTime)}). `
        + '--create never takes over an existing account, because anyone can register any email address in the app. Nothing changed.',
      { hint: 'If you created this account yourself (in the app, or with an earlier --create run), make it an admin with the same command '
        + 'without --create. If you do not recognise it, delete it in Firebase console > Authentication > Users and run --create again.' });
  }

  io.info('Account');
  io.info(`  Email          ${args.email}`);
  io.info('  Sign-in        no account with this email yet');
  printChanges(io, [
    `create the sign-in account ${args.email} (email/password; you type the password next, it is not shown)`,
    "create Users/<new uid>: a complete profile with role 'admin'",
    'add the custom claim admin: true',
  ], args.dryRun);
  if (args.dryRun) {
    io.info('(A dry run does not ask for the password.)');
    return;
  }

  io.info('');
  const password = await obtainPassword({
    email: args.email,
    env,
    target: session.target,
    project: session.project,
    input: stdin,
    output: stderr,
    io,
  });

  assertProjectBeforeWrite(session);
  let user;
  try {
    user = await auth.createUser({ email: args.email, password, emailVerified: false, disabled: false });
  } catch (error) {
    if (error?.code === 'auth/email-already-exists') {
      throw new CliError(ExitCode.REFUSED,
        `An account with the email ${args.email} was registered while the password was being typed. Nothing changed.`,
        { hint: 'Run the command again to see that account.' });
    }
    throw error;
  }
  io.info('');
  io.info(`Created the sign-in account ${user.email} (uid ${user.uid}).`);
  io.info('');
  await grantAdmin(session, user, { dryRun: false });
}

// ---------------------------------------------------------------------------
//  --revoke
// ---------------------------------------------------------------------------

/** Working admins (claim + role mirror + sign-in enabled) other than [excludeUid]. */
export async function countOtherWorkingAdmins(session, excludeUid) {
  const uids = [...(await roleMirrorDocs(session.db)).keys()].filter((uid) => uid !== excludeUid);
  const users = await getUsersByUid(session.auth, uids);
  return uids.filter((uid) => {
    const user = users.get(uid);
    return Boolean(user) && !user.disabled && hasAdminClaim(user.customClaims);
  }).length;
}

/**
 * Removes admin: the role mirror first (the security rules stop treating the
 * account as admin at once), then the admin claim (other claims are kept),
 * then the refresh tokens so every device has to sign in again. Refuses to
 * remove the last working admin unless --force.
 */
export async function runRevoke(session, args) {
  const { auth, db, io } = session;
  const user = await findAccount(auth, args);
  if (!user && args.email) {
    const error = notFoundError(session, args);
    error.hint = 'If the sign-in account was deleted but its profile still has the role mirror, use --uid <uid> (see --list).';
    throw error;
  }
  const uid = user?.uid ?? args.uid;
  const ref = db.collection(USERS_COLLECTION).doc(uid);
  const snapshot = await ref.get();
  const profile = snapshot.exists ? snapshot.data() : null;
  if (!user && !profile) {
    throw new CliError(ExitCode.USER_NOT_FOUND,
      `No sign-in account and no Users profile with the uid ${uid} exist in project "${session.project}". Nothing changed.`);
  }
  printAccount(io, user, profile, uid);

  const hadClaim = hasAdminClaim(user?.customClaims);
  const hadRole = hasRoleMirror(profile);
  if (!hadClaim && !hadRole) {
    io.info('');
    io.info(`${accountLabel(user, uid)} is not an admin (no admin claim and no role mirror). Nothing changed.`);
    return;
  }

  const workingAdmin = Boolean(user) && hadClaim && hadRole && !user.disabled;
  let forced = false;
  if (workingAdmin) {
    const remaining = await countOtherWorkingAdmins(session, uid);
    if (remaining === 0) {
      if (!args.force) {
        throw new CliError(ExitCode.REFUSED,
          `${accountLabel(user)} is the last working admin of ${session.project}. Removing it would leave the store without an admin, `
            + 'and only this tool could make a new one. Nothing changed.',
          { hint: 'Make another account an admin first, or add --force if you really want to leave the store without an admin.' });
      }
      forced = true;
      io.warn(args.dryRun
        ? `--force: this would remove the last admin of ${session.project}.`
        : `--force: removing the last admin. ${session.project} will have no admin until you run this tool again.`);
    }
  }

  const changes = [];
  if (hadRole) changes.push(`remove Users/${uid}.role (the security rules stop treating the account as admin at once)`);
  if (hadClaim) {
    const others = otherClaimNames(user.customClaims);
    changes.push(`remove the custom claim admin${others.length > 0 ? ` (keeping the other claims: ${others.join(', ')})` : ''}`);
  }
  if (user) changes.push('revoke the refresh tokens (every device has to sign in again)');
  printChanges(io, changes, args.dryRun);
  if (args.dryRun) return;

  assertProjectBeforeWrite(session);
  if (hadRole) {
    await db.runTransaction(async (tx) => {
      const current = await tx.get(ref);
      if (current.exists && hasRoleMirror(current.data())) tx.update(ref, { role: FieldValue.delete() });
    });
  }
  let tokensRevoked = false;
  if (user) {
    try {
      const fresh = await auth.getUser(uid);
      if (hasAdminClaim(fresh.customClaims)) await auth.setCustomUserClaims(uid, withoutAdminClaim(fresh.customClaims));
      await auth.revokeRefreshTokens(uid);
      tokensRevoked = true;
    } catch (error) {
      // Deleted meanwhile: the role mirror is gone, nothing else is left to remove.
      if (error?.code !== 'auth/user-not-found') throw error;
    }
  }

  await verifyState(session, uid, false);
  await writeAuditLog(session, uid, { admin: false, hadClaim, hadRole, profileCreated: false, tokensRevoked, forced });
  io.info('');
  io.info(`Done: ${accountLabel(user, uid)} is no longer an admin of ${session.project}.`);
  if (tokensRevoked) {
    io.info('Admin access in the security rules ended now. The account\'s sessions were revoked, so the app signs it out within an hour at the latest.');
  }
}

// ---------------------------------------------------------------------------
//  --list
// ---------------------------------------------------------------------------

/**
 * Every account holding some part of the admin role: the admin claim (found
 * by paging through all sign-in accounts) or the role mirror (a Users query).
 */
export async function collectAdminAccounts(session, { pageSize = 1000 } = {}) {
  const { auth, db } = session;
  const claimHolders = new Map();
  let scannedAccounts = 0;
  let pages = 0;
  let pageToken;
  do {
    const page = await auth.listUsers(pageSize, pageToken);
    pages += 1;
    scannedAccounts += page.users.length;
    for (const user of page.users) {
      if (hasAdminClaim(user.customClaims)) claimHolders.set(user.uid, user);
    }
    pageToken = page.pageToken;
  } while (pageToken);

  const mirrors = await roleMirrorDocs(db);
  const claimOnlyProfiles = await readProfiles(db, [...claimHolders.keys()].filter((uid) => !mirrors.has(uid)));
  const mirrorOnlyUsers = await getUsersByUid(auth, [...mirrors.keys()].filter((uid) => !claimHolders.has(uid)));

  const accounts = [];
  for (const uid of new Set([...claimHolders.keys(), ...mirrors.keys()])) {
    const user = claimHolders.get(uid) ?? mirrorOnlyUsers.get(uid) ?? null;
    const profile = mirrors.get(uid) ?? claimOnlyProfiles.get(uid) ?? null;
    const claim = hasAdminClaim(user?.customClaims);
    const role = hasRoleMirror(profile);
    accounts.push({
      uid,
      email: user?.email ?? (typeof profile?.email === 'string' ? profile.email : null),
      claim,
      role,
      signIn: user ? (user.disabled ? 'disabled' : 'enabled') : 'missing',
      profile: profile ? (isTombstone(profile) ? 'tombstone' : 'exists') : 'missing',
      lastSignIn: isoOrNull(user?.metadata?.lastSignInTime),
      state: adminState({ claim, role, authUser: Boolean(user), disabled: Boolean(user?.disabled) }),
    });
  }
  accounts.sort((a, b) => Number(b.state === 'ok') - Number(a.state === 'ok')
    || (a.email ?? '~').localeCompare(b.email ?? '~') || a.uid.localeCompare(b.uid));
  return {
    scannedAccounts,
    pages,
    workingAdmins: accounts.filter((account) => account.state === 'ok').length,
    accounts,
  };
}

function fixFor(account, project) {
  const selector = account.email && account.signIn !== 'missing' ? `--email ${account.email}` : `--uid ${account.uid}`;
  switch (account.state) {
    case 'role mirror missing':
      return `not an admin under the security rules. Repair: node set-admin.js --project ${project} ${selector}  (or remove the claim with --revoke)`;
    case 'claim missing':
      return `not an admin under the security rules. Repair: node set-admin.js --project ${project} ${selector}  (or clean up with --revoke)`;
    case 'no sign-in account':
      return `leftover role mirror. Clean up: node set-admin.js --project ${project} --uid ${account.uid} --revoke`;
    case 'sign-in disabled':
      return `cannot sign in. Enable it in Firebase console > Authentication, or remove admin with: node set-admin.js --project ${project} ${selector} --revoke`;
    default:
      return '';
  }
}

export async function runList(session, args) {
  const { io } = session;
  const result = await collectAdminAccounts(session);
  if (args.json) {
    io.data(JSON.stringify({
      project: session.project,
      target: session.target.emulator ? 'emulators' : 'live',
      ...result,
    }, null, 2));
    return;
  }

  io.info(`Scanned ${result.scannedAccounts} sign-in account(s) in ${result.pages} page(s).`);
  io.info('');
  if (result.accounts.length === 0) {
    io.info('No account has the admin claim or the role mirror.');
    io.info(`Make the first admin with: node set-admin.js --project ${session.project} --email you@example.com`);
    return;
  }
  const header = ['EMAIL', 'UID', 'CLAIM', 'ROLE', 'SIGN-IN', 'LAST SIGN-IN', 'STATE'];
  const rows = result.accounts.map((account) => [
    account.email ?? '(no email)',
    account.uid,
    account.claim ? 'yes' : 'no',
    account.role ? 'yes' : 'no',
    account.signIn,
    account.lastSignIn ? formatTime(account.lastSignIn) : 'never',
    account.state,
  ]);
  const widths = header.map((title, column) => Math.max(title.length, ...rows.map((row) => row[column].length)));
  const line = (cells) => `  ${cells.map((cell, column) => cell.padEnd(widths[column])).join('  ')}`.trimEnd();
  io.info(line(header));
  for (const row of rows) io.info(line(row));
  io.info('');
  io.info(`${result.workingAdmins} working admin(s): admin claim + role mirror + sign-in enabled.`);
  const problems = result.accounts.filter((account) => account.state !== 'ok');
  if (problems.length > 0) {
    io.info('');
    io.info(`${problems.length} account(s) need attention:`);
    for (const account of problems) {
      io.info(`  - ${account.email ?? `uid ${account.uid}`}: ${fixFor(account, session.project)}`);
    }
  }
}
