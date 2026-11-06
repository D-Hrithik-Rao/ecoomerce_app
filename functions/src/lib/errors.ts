import * as logger from 'firebase-functions/logger';
import { HttpsError } from 'firebase-functions/v2/https';

/** True for a Firebase Admin SDK error with the given code, e.g. 'auth/user-not-found'. */
export function hasErrorCode(error: unknown, code: string): boolean {
  return typeof error === 'object' && error !== null && (error as { code?: unknown }).code === code;
}

export function isUserNotFound(error: unknown): boolean {
  return hasErrorCode(error, 'auth/user-not-found');
}

export function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

/**
 * not-found for an unknown uid. The Flutter admin app treats a `not-found`
 * WITHOUT a message as "functions not deployed", so this always carries a
 * message and details.reason = 'user-not-found'.
 */
export function userNotFound(uid: string): HttpsError {
  return new HttpsError('not-found', 'No user with that id.', { reason: 'user-not-found', uid });
}

/**
 * Runs a callable's work. HttpsErrors pass through unchanged; anything else
 * is logged and replaced by an `internal` error WITH an explanatory message
 * (a bare `internal` would read as "functions not deployed" in the app).
 */
export async function runCallable<T>(name: string, work: () => Promise<T>): Promise<T> {
  try {
    return await work();
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    logger.error(`${name} failed`, { error: errorMessage(error), stack: error instanceof Error ? error.stack : undefined });
    throw new HttpsError('internal', `${name} failed on the server. Try again; if it keeps failing, check the Cloud Functions logs.`);
  }
}
