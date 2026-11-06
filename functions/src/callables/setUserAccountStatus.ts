import { HttpsError, onCall, type CallableRequest } from 'firebase-functions/v2/https';

import { assertBusinessAdmin } from '../auth/assertBusinessAdmin';
import { CALLABLE_OPTIONS } from '../config';
import { db } from '../firebase';
import { runCallable, userNotFound } from '../lib/errors';
import { businessPaths } from '../lib/paths';
import { buildDefaultProfile, CUSTOMER_NAME_FALLBACK, isAdminProfile, isTombstone } from '../lib/profile';
import { authFor } from '../lib/tenantAuth';
import { parseSetUserAccountStatusInput, type AssignableStatus } from '../lib/validation';
import {
  adminStamp, getUserOrNull, ignoringMissingUser, isPlatformAccount, PLATFORM_ACCOUNT_MESSAGE,
} from '../services/accounts';
import { writeBusinessAudit } from '../services/auditLog';

export interface SetUserAccountStatusResult {
  uid: string;
  status: AssignableStatus;
  /** Whether the Firebase Authentication account is disabled after the call. */
  authDisabled: boolean;
}

export async function handleSetUserAccountStatus(request: CallableRequest<unknown>): Promise<SetUserAccountStatusResult> {
  const caller = await assertBusinessAdmin(request, { write: true });
  const { uid, status } = parseSetUserAccountStatusInput(request.data);
  if (uid === caller.uid) {
    throw new HttpsError('failed-precondition', "You can't change the status of your own account.");
  }
  if (await isPlatformAccount(caller.tenantId, uid)) {
    throw new HttpsError('failed-precondition', PLATFORM_ACCOUNT_MESSAGE);
  }

  // The business's own sign-in pool (its tenant, or the project pool for '').
  const auth = authFor(caller.tenantId);
  const target = await getUserOrNull(auth, uid);
  const firestore = db();
  const userRef = firestore.doc(businessPaths(caller.bid).user(uid));

  // Same fields as the app's Firestore-only fallback: accountStatus,
  // updatedAt (server time) and updatedBy.
  const outcome = await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(userRef);
    const profile = snapshot.exists ? snapshot.data() ?? {} : undefined;
    if (!profile && !target) throw userNotFound(uid);
    if (isTombstone(profile)) {
      throw new HttpsError('failed-precondition', 'This account was deleted and can no longer be changed.');
    }
    if (isAdminProfile(profile)) {
      throw new HttpsError('failed-precondition', "An admin's account status can't be changed. Remove their admin role first.");
    }
    const previousStatus = typeof profile?.accountStatus === 'string' ? profile.accountStatus : null;
    if (profile) {
      tx.update(userRef, { accountStatus: status, ...adminStamp(caller.uid) });
    } else {
      // Sign-in account without a profile: create a complete one so the
      // status is enforced by the rules and the app can still read it.
      tx.create(userRef, {
        ...buildDefaultProfile(target!, CUSTOMER_NAME_FALLBACK),
        accountStatus: status,
        ...adminStamp(caller.uid),
      });
    }
    return { previousStatus, profileCreated: !profile };
  });

  // The Firebase Authentication account follows: disabled only for
  // 'disabled' (with its sessions revoked), enabled again otherwise.
  let authDisabled = false;
  let tokensRevoked = false;
  if (target) {
    const disable = status === 'disabled';
    const exists = await ignoringMissingUser(async () => {
      if (target.disabled !== disable) await auth.updateUser(uid, { disabled: disable });
      if (disable) await auth.revokeRefreshTokens(uid);
    });
    authDisabled = exists && disable;
    tokensRevoked = exists && disable;
  }

  await writeBusinessAudit({
    businessId: caller.bid,
    action: 'setUserAccountStatus',
    actorUid: caller.uid,
    targetUid: uid,
    details: {
      status,
      previousStatus: outcome.previousStatus,
      profileCreated: outcome.profileCreated,
      authUserFound: target !== null,
      authDisabled,
      tokensRevoked,
    },
  });
  return { uid, status, authDisabled };
}

/**
 * setUserAccountStatus({uid, status}) -> {uid, status, authDisabled}. Sets
 * Businesses/{bid}/Users/{uid}.accountStatus to 'active' | 'restricted' |
 * 'disabled' and disables (with session revocation) or re-enables the
 * sign-in account in the business's tenant. bid is the caller's business
 * (from its token tenant).
 */
export const setUserAccountStatus = onCall(CALLABLE_OPTIONS, (request) =>
  runCallable('setUserAccountStatus', () => handleSetUserAccountStatus(request)));
