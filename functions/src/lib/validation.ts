import { HttpsError } from 'firebase-functions/v2/https';

/** Firebase Authentication uid accepted by the callables. */
export const UID_PATTERN = /^[A-Za-z0-9]{1,128}$/;

/** Product document id accepted by the order price check. */
export const PRODUCT_ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * Account statuses an admin can assign (AccountStatus.assignable in
 * lib/domain/auth/entity/account_status.dart). 'deleted' is written only by
 * deleteUserAccount.
 */
export const ASSIGNABLE_STATUSES = ['active', 'restricted', 'disabled'] as const;

export type AssignableStatus = (typeof ASSIGNABLE_STATUSES)[number];

export function isValidUid(value: unknown): value is string {
  return typeof value === 'string' && UID_PATTERN.test(value);
}

export function isValidProductId(value: unknown): value is string {
  return typeof value === 'string' && PRODUCT_ID_PATTERN.test(value);
}

export function isAssignableStatus(value: unknown): value is AssignableStatus {
  return typeof value === 'string' && (ASSIGNABLE_STATUSES as readonly string[]).includes(value);
}

/** A JSON object (not null, not an array). */
export function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** A finite number, or null for anything else (NaN, strings, missing). */
export function finiteNumber(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

function requirePayload(data: unknown): Record<string, unknown> {
  if (!isPlainObject(data)) {
    throw new HttpsError('invalid-argument', 'Send the request data as an object, for example {uid: "..."}.');
  }
  return data;
}

function requireUid(payload: Record<string, unknown>): string {
  const uid = payload.uid;
  if (!isValidUid(uid)) {
    throw new HttpsError('invalid-argument', 'uid must be a Firebase Authentication user id (1-128 letters and digits).');
  }
  return uid;
}

/** setUserAccountStatus request: {uid, status}. Throws invalid-argument. */
export function parseSetUserAccountStatusInput(data: unknown): { uid: string; status: AssignableStatus } {
  const payload = requirePayload(data);
  const uid = requireUid(payload);
  if (!isAssignableStatus(payload.status)) {
    throw new HttpsError('invalid-argument', "status must be 'active', 'restricted' or 'disabled'.");
  }
  return { uid, status: payload.status };
}

/** deleteUserAccount request: {uid}. Throws invalid-argument. */
export function parseDeleteUserAccountInput(data: unknown): { uid: string } {
  const payload = requirePayload(data);
  return { uid: requireUid(payload) };
}
