import { HttpsError, onCall, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';

import { assertAdmin } from '../auth/assertAdmin';
import { CALLABLE_OPTIONS, COLLECTIONS } from '../config';
import { adminAuth, db } from '../firebase';
import { runCallable, userNotFound } from '../lib/errors';
import { buildTombstone, isAdminAccount, isTombstone } from '../lib/profile';
import { parseDeleteUserAccountInput } from '../lib/validation';
import { getUserOrNull, ignoringMissingUser } from '../services/accounts';
import { writeAdminAuditLog } from '../services/auditLog';

export interface DeleteUserAccountResult {
  uid: string;
  /** True when this call deleted the Firebase Authentication account (false: there was none left). */
  authDeleted: boolean;
  /** True when this call replaced the profile with the tombstone (false: it already was one). */
  profileDeleted: boolean;
  /** Number of Users/{uid}/Orders documents kept as business records. */
  ordersRetained: number;
}

const ADMIN_MESSAGE = "Admins can't be deleted. Remove their admin role first.";

export async function handleDeleteUserAccount(request: CallableRequest<unknown>): Promise<DeleteUserAccountResult> {
  const caller = await assertAdmin(request);
  const { uid } = parseDeleteUserAccountInput(request.data);
  if (uid === caller.uid) {
    throw new HttpsError('failed-precondition', "You can't delete your own account.");
  }

  const target = await getUserOrNull(uid);
  const firestore = db();
  const userRef = firestore.collection(COLLECTIONS.users).doc(uid);
  const profileSnapshot = await userRef.get();
  const profile = profileSnapshot.exists ? profileSnapshot.data() ?? {} : undefined;
  if (!target && !profile) throw userNotFound(uid);
  if (isAdminAccount(target?.customClaims, profile)) throw new HttpsError('failed-precondition', ADMIN_MESSAGE);

  // 1. Block the sign-in account and end its sessions first, so the customer
  //    cannot write anything while the data is being removed.
  if (target) {
    await ignoringMissingUser(async () => {
      if (!target.disabled) await adminAuth().updateUser(uid, { disabled: true });
      await adminAuth().revokeRefreshTokens(uid);
    });
  }

  // 2. Personal working data: cart and favorites (with any subcollections).
  //    Orders are NOT deleted: they are business records.
  await firestore.recursiveDelete(userRef.collection(COLLECTIONS.cart));
  await firestore.recursiveDelete(userRef.collection(COLLECTIONS.favorites));

  // 3. Replace the profile with a tombstone without personal data. A
  //    tombstone from an earlier call is kept as is (idempotent).
  const profileDeleted = await firestore.runTransaction(async (tx) => {
    const snapshot = await tx.get(userRef);
    const current = snapshot.exists ? snapshot.data() ?? {} : undefined;
    if (current?.role === 'admin') throw new HttpsError('failed-precondition', ADMIN_MESSAGE);
    if (isTombstone(current)) return false;
    tx.set(userRef, buildTombstone(uid, caller.uid, FieldValue.serverTimestamp()));
    return true;
  });

  // 4. Orders stay (set() above does not touch subcollections).
  const ordersRetained = (await userRef.collection(COLLECTIONS.orders).count().get()).data().count;

  // 5. Finally delete the sign-in account (already gone counts as done).
  const authDeleted = target ? await ignoringMissingUser(() => adminAuth().deleteUser(uid)) : false;

  await writeAdminAuditLog({
    action: 'deleteUserAccount',
    actorUid: caller.uid,
    targetUid: uid,
    details: { authDeleted, profileDeleted, ordersRetained, hadProfile: profile !== undefined },
  });
  return { uid, authDeleted, profileDeleted, ordersRetained };
}

/**
 * deleteUserAccount({uid}) -> {uid, authDeleted, profileDeleted,
 * ordersRetained}. Deletes a customer account and personal data, keeps the
 * orders, and leaves a {userId, accountStatus: 'deleted', deletedAt,
 * deletedBy} tombstone. Safe to call again.
 */
export const deleteUserAccount = onCall(CALLABLE_OPTIONS, (request) =>
  runCallable('deleteUserAccount', () => handleDeleteUserAccount(request)));
