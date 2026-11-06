import * as logger from 'firebase-functions/logger';
import { HttpsError, onCall, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, type DocumentReference } from 'firebase-admin/firestore';
import type { UserRecord } from 'firebase-admin/auth';

import { assertAdmin } from '../auth/assertAdmin';
import type { AdminCaller } from '../auth/adminGuard';
import { CALLABLE_OPTIONS, COLLECTIONS } from '../config';
import { adminAuth, db } from '../firebase';
import { canRevokeAdmin } from '../lib/adminPolicy';
import {
  claimsPayloadBytes,
  hasAdminClaim,
  MAX_CLAIMS_BYTES,
  withAdminClaim,
  withoutAdminClaim,
} from '../lib/claims';
import { errorMessage, runCallable, userNotFound } from '../lib/errors';
import { ADMIN_NAME_FALLBACK, buildDefaultProfile, isTombstone } from '../lib/profile';
import { parseSetAdminRoleInput } from '../lib/validation';
import { adminStamp, getUserOrNull, ignoringMissingUser } from '../services/accounts';
import { writeAdminAuditLog } from '../services/auditLog';

export interface SetAdminRoleResult {
  uid: string;
  admin: boolean;
}

const DELETED_MESSAGE = 'This account was deleted and can no longer be changed.';

/**
 * Grants admin: the profile mirror `role: 'admin'` first (creating a complete
 * profile when the account has none), then the custom claim merged into the
 * existing claims. If setting the claim fails, the role written here is
 * rolled back, so the account never keeps half of the role from this call.
 */
async function grantAdmin(caller: AdminCaller, target: UserRecord): Promise<SetAdminRoleResult> {
  if (target.disabled) {
    throw new HttpsError('failed-precondition', 'This account is deactivated. Set it to Active before making it an admin.');
  }
  const claims = withAdminClaim(target.customClaims);
  if (claimsPayloadBytes(claims) > MAX_CLAIMS_BYTES) {
    throw new HttpsError('failed-precondition', 'This account has too many custom claims to add the admin claim.');
  }

  const firestore = db();
  const userRef = firestore.collection(COLLECTIONS.users).doc(target.uid);
  const outcome = await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(userRef);
    if (!snapshot.exists) {
      tx.create(userRef, {
        ...buildDefaultProfile(target, ADMIN_NAME_FALLBACK),
        role: 'admin',
        ...adminStamp(caller.uid),
      });
      return { profileCreated: true, hadRole: false };
    }
    const profile = snapshot.data() ?? {};
    if (isTombstone(profile)) throw new HttpsError('failed-precondition', DELETED_MESSAGE);
    const status = profile.accountStatus;
    if (status !== undefined && status !== null && status !== 'active') {
      throw new HttpsError('failed-precondition', 'Set this account to Active before making it an admin.');
    }
    const hadRole = profile.role === 'admin';
    if (!hadRole) tx.update(userRef, { role: 'admin', ...adminStamp(caller.uid) });
    return { profileCreated: false, hadRole };
  });

  const hadClaim = hasAdminClaim(target.customClaims);
  if (!hadClaim) {
    try {
      await adminAuth().setCustomUserClaims(target.uid, claims);
    } catch (error) {
      if (!outcome.hadRole) await rollbackRole(userRef, outcome.profileCreated, caller.uid);
      throw error;
    }
  }

  await writeAdminAuditLog({
    action: 'setAdminRole',
    actorUid: caller.uid,
    targetUid: target.uid,
    details: { admin: true, hadClaim, hadRole: outcome.hadRole, profileCreated: outcome.profileCreated, tokensRevoked: false },
  });
  return { uid: target.uid, admin: true };
}

/** Best-effort undo of the role written by a grant whose claim update failed. */
async function rollbackRole(userRef: DocumentReference, profileCreated: boolean, callerUid: string): Promise<void> {
  try {
    if (profileCreated) {
      await userRef.delete();
    } else {
      await userRef.update({ role: FieldValue.delete(), ...adminStamp(callerUid) });
    }
  } catch (error) {
    logger.error('setAdminRole: could not roll back the role after the claim update failed', {
      path: userRef.path,
      error: errorMessage(error),
    });
  }
}

/**
 * Revokes admin: removes `role` from the profile in a transaction that
 * refuses to leave fewer than one admin, then removes the `admin` claim
 * (other claims are kept) and revokes the refresh tokens so the change takes
 * effect on every device. Also clears a leftover role mirror on a profile
 * whose sign-in account no longer exists ([target] null).
 */
async function revokeAdmin(caller: AdminCaller, uid: string, target: UserRecord | null): Promise<SetAdminRoleResult> {
  const firestore = db();
  const users = firestore.collection(COLLECTIONS.users);
  const userRef = users.doc(uid);

  const outcome = await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(userRef);
    if (!snapshot.exists && !target) throw userNotFound(uid);
    const hadRole = snapshot.exists && snapshot.get('role') === 'admin';
    if (!hadRole) return { hadRole: false, adminCount: null as number | null };
    // Reading the admin documents inside the transaction serialises
    // concurrent revocations, so two admins cannot remove each other.
    const admins = await tx.get(users.where('role', '==', 'admin'));
    if (!canRevokeAdmin(admins.size, true)) {
      throw new HttpsError('failed-precondition', "You can't remove the last admin. Make another user an admin first.");
    }
    tx.update(userRef, { role: FieldValue.delete(), ...adminStamp(caller.uid) });
    return { hadRole: true, adminCount: admins.size };
  });

  const hadClaim = hasAdminClaim(target?.customClaims);
  let tokensRevoked = false;
  if (target && (hadClaim || outcome.hadRole)) {
    tokensRevoked = await ignoringMissingUser(async () => {
      if (hadClaim) await adminAuth().setCustomUserClaims(uid, withoutAdminClaim(target.customClaims));
      await adminAuth().revokeRefreshTokens(uid);
    });
  }

  await writeAdminAuditLog({
    action: 'setAdminRole',
    actorUid: caller.uid,
    targetUid: uid,
    details: {
      admin: false,
      hadClaim,
      hadRole: outcome.hadRole,
      profileCreated: false,
      authUserFound: target !== null,
      tokensRevoked,
      adminCountBefore: outcome.adminCount,
    },
  });
  return { uid, admin: false };
}

export async function handleSetAdminRole(request: CallableRequest<unknown>): Promise<SetAdminRoleResult> {
  const caller = await assertAdmin(request);
  const { uid, admin } = parseSetAdminRoleInput(request.data);
  if (uid === caller.uid) {
    throw new HttpsError('failed-precondition', "You can't change your own admin role.");
  }
  const target = await getUserOrNull(uid);
  if (!admin) return revokeAdmin(caller, uid, target);
  if (!target) throw userNotFound(uid);
  return grantAdmin(caller, target);
}

/**
 * setAdminRole({uid, admin}) -> {uid, admin}. Grants or revokes the admin
 * role (custom claim `admin: true` + Users/{uid}.role 'admin').
 */
export const setAdminRole = onCall(CALLABLE_OPTIONS, (request) =>
  runCallable('setAdminRole', () => handleSetAdminRole(request)));
