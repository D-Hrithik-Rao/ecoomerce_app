import * as logger from 'firebase-functions/logger';
import { FieldValue } from 'firebase-admin/firestore';

import { COLLECTIONS } from '../config';
import { db } from '../firebase';
import { errorMessage } from '../lib/errors';

export type AdminAction = 'setAdminRole' | 'setUserAccountStatus' | 'deleteUserAccount';

export interface AdminAuditEntry {
  action: AdminAction;
  /** The admin who called the function. */
  actorUid: string;
  /** The account the action was applied to. */
  targetUid: string;
  /** Action-specific outcome. Uids and flags only, no personal data. */
  details: Record<string, string | number | boolean | null>;
}

/**
 * Appends an entry to AdminAuditLog (readable by admins, writable by no app).
 * Written after the action succeeded; a failure to write the log is logged
 * but does not fail the call, because the action itself already happened.
 * Resolves whether the entry was written.
 */
export async function writeAdminAuditLog(entry: AdminAuditEntry): Promise<boolean> {
  try {
    await db().collection(COLLECTIONS.adminAuditLog).add({
      ...entry,
      createdAt: FieldValue.serverTimestamp(),
    });
    return true;
  } catch (error) {
    logger.error('Could not write the AdminAuditLog entry', { ...entry, error: errorMessage(error) });
    return false;
  }
}
