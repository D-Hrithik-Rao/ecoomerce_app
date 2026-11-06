import { HttpsError, onCall, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';

import { assertBusinessAdmin } from '../auth/assertBusinessAdmin';
import { CALLABLE_OPTIONS } from '../config';
import { db } from '../firebase';
import { runCallable, userNotFound } from '../lib/errors';
import { businessPaths } from '../lib/paths';
import { buildTombstone, isAdminProfile, isTombstone } from '../lib/profile';
import { authFor } from '../lib/tenantAuth';
import { parseDeleteUserAccountInput } from '../lib/validation';
import { getUserOrNull, ignoringMissingUser, isPlatformAccount, PLATFORM_ACCOUNT_MESSAGE } from '../services/accounts';
import { writeBusinessAudit } from '../services/auditLog';

export interface DeleteUserAccountResult {
  uid: string;
  /** True when this call deleted the Firebase Authentication account (false: there was none left). */
  authDeleted: boolean;
  /** True when this call replaced the profile with the tombstone (false: it already was one). */
  profileDeleted: boolean;
  /** Number of the user's Businesses/{bid}/Orders documents (userId == uid), kept as business records. */
  ordersRetained: number;
}

const ADMIN_MESSAGE = "Admins can't be deleted. Remove their admin role first.";

export async function handleDeleteUserAccount(request: CallableRequest<unknown>): Promise<DeleteUserAccountResult> {
  const caller = await assertBusinessAdmin(request, { write: true });
  const { uid } = parseDeleteUserAccountInput(request.data);
  if (uid === caller.uid) {
    throw new HttpsError('failed-precondition', "You can't delete your own account.");
  }
  if (await isPlatformAccount(caller.tenantId, uid)) {
    throw new HttpsError('failed-precondition', PLATFORM_ACCOUNT_MESSAGE);
  }

  // The business's own sign-in pool (its tenant, or the project pool for '').
  const auth = authFor(caller.tenantId);
  const paths = businessPaths(caller.bid);
  const target = await getUserOrNull(auth, uid);
  const firestore = db();
  const userRef = firestore.doc(paths.user(uid));
  const profileSnapshot = await userRef.get();
  const profile = profileSnapshot.exists ? profileSnapshot.data() ?? {} : undefined;
  if (!target && !profile) throw userNotFound(uid);
  if (isAdminProfile(profile)) throw new HttpsError('failed-precondition', ADMIN_MESSAGE);

  // 1. Block the sign-in account and end its sessions first, so the customer
  //    cannot write anything while the data is being removed.
  if (target) {
    await ignoringMissingUser(async () => {
      if (!target.disabled) await auth.updateUser(uid, { disabled: true });
      await auth.revokeRefreshTokens(uid);
    });
  }

  // 2. Personal working data: cart and favorites (with any subcollections).
  //    Orders are NOT deleted: they are business records.
  await firestore.recursiveDelete(firestore.collection(paths.cart(uid)));
  await firestore.recursiveDelete(firestore.collection(paths.favorites(uid)));

  // 3. Replace the profile with a tombstone without personal data. A
  //    tombstone from an earlier call is kept as is (idempotent).
  const profileDeleted = await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(userRef);
    const current = snapshot.exists ? snapshot.data() ?? {} : undefined;
    if (isAdminProfile(current)) throw new HttpsError('failed-precondition', ADMIN_MESSAGE);
    if (isTombstone(current)) return false;
    tx.set(userRef, buildTombstone(uid, caller.uid, FieldValue.serverTimestamp()));
    return true;
  });

  // 4. Orders stay (they live in Businesses/{bid}/Orders with userId == uid).
  const ordersRetained = (await firestore.collection(paths.orders).where('userId', '==', uid).count().get()).data().count;

  // 5. Finally delete the sign-in account (already gone counts as done).
  const authDeleted = target ? await ignoringMissingUser(() => auth.deleteUser(uid)) : false;

  await writeBusinessAudit({
    businessId: caller.bid,
    action: 'deleteUserAccount',
    actorUid: caller.uid,
    targetUid: uid,
    details: { authDeleted, profileDeleted, ordersRetained, hadProfile: profile !== undefined },
  });
  return { uid, authDeleted, profileDeleted, ordersRetained };
}

/**
 * deleteUserAccount({uid}) -> {uid, authDeleted, profileDeleted,
 * ordersRetained}. Deletes a shopper's sign-in account (in the business's
 * tenant) and personal data under Businesses/{bid}/Users/{uid}, keeps the
 * orders, and leaves a {userId, accountStatus: 'deleted', deletedAt,
 * deletedBy} tombstone. bid is the caller's business. Safe to call again.
 */
export const deleteUserAccount = onCall(CALLABLE_OPTIONS, (request) =>
  runCallable('deleteUserAccount', () => handleDeleteUserAccount(request)));
