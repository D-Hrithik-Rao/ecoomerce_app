import { db } from '../firebase';
import { isUserNotFound } from '../lib/errors';
import { businessPaths, platformPaths } from '../lib/paths';
import { authFor } from '../lib/tenantAuth';
import { createBusinessAdminGuard } from './adminGuard';

/**
 * Throws HttpsError('unauthenticated' | 'permission-denied') unless the
 * caller is an admin of the business its token tenant belongs to; returns
 * {uid, bid, tenantId} otherwise. See createBusinessAdminGuard.
 */
export const assertBusinessAdmin = createBusinessAdminGuard({
  async getTenantBusiness(tenantKey) {
    const snapshot = await db().doc(platformPaths.tenant(tenantKey)).get();
    return snapshot.exists ? snapshot.get('businessId') : null;
  },
  async getBusiness(businessId) {
    const snapshot = await db().doc(businessPaths(businessId).businessDoc).get();
    if (!snapshot.exists) return null;
    return { tenantId: snapshot.get('tenantId'), status: snapshot.get('status') };
  },
  async getProfileRole(businessId, uid) {
    const snapshot = await db().doc(businessPaths(businessId).user(uid)).get();
    return snapshot.exists ? snapshot.get('role') : undefined;
  },
  async getAccount(tenantId, uid) {
    try {
      const user = await authFor(tenantId).getUser(uid);
      return { disabled: user.disabled, tokensValidAfterTime: user.tokensValidAfterTime ?? null };
    } catch (error) {
      if (isUserNotFound(error)) return null;
      throw error;
    }
  },
});
