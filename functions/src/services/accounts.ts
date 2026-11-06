import { FieldValue } from 'firebase-admin/firestore';
import type { UserRecord } from 'firebase-admin/auth';

import { adminAuth } from '../firebase';
import { isUserNotFound } from '../lib/errors';

/** The Firebase Authentication user, or null when there is none with that uid. */
export async function getUserOrNull(uid: string): Promise<UserRecord | null> {
  try {
    return await adminAuth().getUser(uid);
  } catch (error) {
    if (isUserNotFound(error)) return null;
    throw error;
  }
}

/**
 * Runs an Auth operation on a user that may have been deleted meanwhile.
 * Resolves false (instead of failing) when the user no longer exists.
 */
export async function ignoringMissingUser(operation: () => Promise<unknown>): Promise<boolean> {
  try {
    await operation();
    return true;
  } catch (error) {
    if (isUserNotFound(error)) return false;
    throw error;
  }
}

/** `updatedAt` (server time) and `updatedBy`, as every admin write in firestore.rules carries. */
export function adminStamp(adminUid: string): { updatedAt: FieldValue; updatedBy: string } {
  return { updatedAt: FieldValue.serverTimestamp(), updatedBy: adminUid };
}
