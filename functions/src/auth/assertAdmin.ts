import { COLLECTIONS } from '../config';
import { adminAuth, db } from '../firebase';
import { isUserNotFound } from '../lib/errors';
import { createAdminGuard } from './adminGuard';

/**
 * Throws HttpsError('unauthenticated' | 'permission-denied') unless the
 * caller is an admin; returns {uid} of the admin otherwise.
 */
export const assertAdmin = createAdminGuard({
  async getAccount(uid) {
    try {
      const user = await adminAuth().getUser(uid);
      return {
        disabled: user.disabled,
        customClaims: user.customClaims ?? null,
        tokensValidAfterTime: user.tokensValidAfterTime ?? null,
      };
    } catch (error) {
      if (isUserNotFound(error)) return null;
      throw error;
    }
  },
  async getProfileRole(uid) {
    const snapshot = await db().collection(COLLECTIONS.users).doc(uid).get();
    return snapshot.exists ? snapshot.get('role') : undefined;
  },
});
