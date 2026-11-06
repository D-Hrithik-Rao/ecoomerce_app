import * as logger from 'firebase-functions/logger';
import { FieldValue } from 'firebase-admin/firestore';

import { db } from '../firebase';
import { errorMessage } from '../lib/errors';
import { businessPaths } from '../lib/paths';

export type AdminAction = 'setUserAccountStatus' | 'deleteUserAccount';

export interface BusinessAuditEntry {
  /** The business the action was applied in (`Businesses/{bid}/AuditLog`). */
  businessId: string;
  action: AdminAction;
  /** The admin who called the function. */
  actorUid: string;
  /** The account the action was applied to. */
  targetUid: string;
  /** Action-specific outcome. Uids and flags only, no personal data (at most 30 keys). */
  details: Record<string, string | number | boolean | null>;
}

/**
 * The stored entry, in the audit shape of MULTI_BUSINESS_SPEC.md §0.1:
 * {action, actorUid, actorRole, businessId, target {type, id}, details, createdAt}.
 */
export function auditDocument<T>(entry: BusinessAuditEntry, createdAt: T) {
  return {
    action: entry.action,
    actorUid: entry.actorUid,
    actorRole: 'admin' as const,
    businessId: entry.businessId,
    target: { type: 'user', id: entry.targetUid },
    details: entry.details,
    createdAt,
  };
}

/**
 * Appends an entry to Businesses/{bid}/AuditLog (append-only, readable by
 * the business's admins and the Super Admin). Written after the action
 * succeeded; a failure to write the log is logged but does not fail the
 * call, because the action itself already happened. Resolves whether the
 * entry was written.
 */
export async function writeBusinessAudit(entry: BusinessAuditEntry): Promise<boolean> {
  try {
    await db().collection(businessPaths(entry.businessId).auditLog).add(auditDocument(entry, FieldValue.serverTimestamp()));
    return true;
  } catch (error) {
    logger.error('Could not write the AuditLog entry', { ...entry, error: errorMessage(error) });
    return false;
  }
}
