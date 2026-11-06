import { FieldValue } from 'firebase-admin/firestore';
import type { UserRecord } from 'firebase-admin/auth';

import { db } from '../firebase';
import { isUserNotFound } from '../lib/errors';
import { platformPaths } from '../lib/paths';
import type { UserAuth } from '../lib/tenantAuth';

/** The user of [auth] (a business's pool, see authFor), or null when there is none with that uid. */
export async function getUserOrNull(auth: UserAuth, uid: string): Promise<UserRecord | null> {
  try {
    return await auth.getUser(uid);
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

export const PLATFORM_ACCOUNT_MESSAGE = "This account belongs to the platform administrator and can't be changed by a store admin.";

/**
 * True when [uid] is a Super Admin account (`PlatformAdmins/{uid}` exists,
 * active or not) that a business admin could reach: only a business on the
 * project-level pool (tenantId '') shares accounts with the Super Admin.
 * Business admins must never disable or delete such an account.
 */
export async function isPlatformAccount(tenantId: string, uid: string): Promise<boolean> {
  if (tenantId !== '') return false;
  return (await db().doc(platformPaths.platformAdmin(uid)).get()).exists;
}

/** `updatedAt` (server time) and `updatedBy`, as every admin write in firestore.rules carries. */
export function adminStamp(adminUid: string): { updatedAt: FieldValue; updatedBy: string } {
  return { updatedAt: FieldValue.serverTimestamp(), updatedBy: adminUid };
}
