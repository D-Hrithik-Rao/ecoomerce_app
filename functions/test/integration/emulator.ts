/**
 * Shared helpers of the integration tests. They talk to the emulators
 * started by scripts/run-integration-tests.mjs (firebase.emulators-test.json)
 * and refuse to run against anything but a demo- project.
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';

import { deleteApp, initializeApp, type App } from 'firebase-admin/app';
import { getAuth, type Auth } from 'firebase-admin/auth';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

import { REGION } from '../../src/config';

export const FUNCTIONS_DIR = process.env.FUNCTIONS_DIR ?? path.resolve(__dirname, '..', '..', '..', '..');
const CONFIG_PATH = process.env.FUNCTIONS_TEST_CONFIG ?? path.join(FUNCTIONS_DIR, 'firebase.emulators-test.json');
const config = JSON.parse(readFileSync(CONFIG_PATH, 'utf8')) as {
  emulators: Record<string, { host?: string; port: number }>;
};

export const PROJECT_ID = process.env.FUNCTIONS_TEST_PROJECT ?? 'demo-babli-functions';
if (!PROJECT_ID.startsWith('demo-')) {
  throw new Error(`Integration tests only run against a demo- project (got ${PROJECT_ID}).`);
}

const hostOf = (name: string): string => `${config.emulators[name].host ?? '127.0.0.1'}:${config.emulators[name].port}`;
export const HOSTS = { auth: hostOf('auth'), firestore: hostOf('firestore'), functions: hostOf('functions') };

// The Admin SDK used by the tests goes to the emulators only.
process.env.FIRESTORE_EMULATOR_HOST = HOSTS.firestore;
process.env.FIREBASE_AUTH_EMULATOR_HOST = HOSTS.auth;

let app: App | undefined;

export function admin(): { auth: Auth; db: Firestore } {
  if (!app) app = initializeApp({ projectId: PROJECT_ID }, `integration-tests-${process.pid}`);
  return { auth: getAuth(app), db: getFirestore(app) };
}

export async function closeAdmin(): Promise<void> {
  if (app) await deleteApp(app);
  app = undefined;
}

export const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** Deletes every document and every account in the emulators. */
export async function resetEmulators(): Promise<void> {
  const docs = await fetch(`http://${HOSTS.firestore}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, { method: 'DELETE' });
  assert.ok(docs.ok, `clearing Firestore failed: ${docs.status}`);
  const accounts = await fetch(`http://${HOSTS.auth}/emulator/v1/projects/${PROJECT_ID}/accounts`, { method: 'DELETE' });
  assert.ok(accounts.ok, `clearing Auth failed: ${accounts.status}`);
}

/** The business of the project-level pool (tenantId ''), as the Babli migration sets it up. */
export const BABLI = 'babli';

/** Businesses/{bid}/Users/{uid} */
export const userPath = (uid: string, businessId: string = BABLI) => `Businesses/${businessId}/Users/${uid}`;

/**
 * Writes Businesses/{bid} (active, with [tenantId]) and the Tenants mapping
 * (Tenants/{tenantId or _default} -> bid), as tool/admin and the migration do.
 */
export async function createBusiness(businessId: string, tenantId = '', fields: Record<string, unknown> = {}): Promise<void> {
  const { db } = admin();
  await db.doc(`Businesses/${businessId}`).set({
    businessId, name: businessId, tenantId, status: 'active', lockMode: '', lockReason: '', ...fields,
  });
  await db.doc(`Tenants/${tenantId === '' ? '_default' : tenantId}`).set({ businessId });
}

/** Creates an Identity Platform tenant on the Auth emulator; resolves its id. */
export async function createTenant(displayName: string): Promise<string> {
  const tenant = await admin().auth.tenantManager().createTenant({
    displayName, emailSignInConfig: { enabled: true, passwordRequired: true },
  });
  return tenant.tenantId;
}

export interface TestAccount {
  uid: string;
  email: string;
  password: string;
  /** '' for the project-level pool. */
  tenantId: string;
}

let accountCounter = 0;

/**
 * Creates a sign-in account (in [tenantId]; default the project pool) with
 * optional custom claims and a signup-shaped Businesses/{businessId}/Users/{uid}
 * profile (`profile: null` = no profile; other keys are merged in).
 */
export async function createAccount(options: {
  name: string;
  displayName?: string;
  claims?: Record<string, unknown>;
  profile?: Record<string, unknown> | null;
  businessId?: string;
  tenantId?: string;
}): Promise<TestAccount> {
  const { auth: projectAuth, db } = admin();
  const tenantId = options.tenantId ?? '';
  const auth = tenantId ? projectAuth.tenantManager().authForTenant(tenantId) : projectAuth;
  accountCounter += 1;
  const email = `${options.name.toLowerCase()}${accountCounter}@example.test`;
  const password = 'Passw0rd!';
  const user = await auth.createUser({ email, password, displayName: options.displayName });
  if (options.claims) await auth.setCustomUserClaims(user.uid, options.claims);
  if (options.profile !== null) {
    await db.doc(userPath(user.uid, options.businessId ?? BABLI)).set({
      firstName: options.name,
      lastName: 'Tester',
      email,
      gender: 2,
      age: '25-34',
      image: null,
      userId: user.uid,
      ...(options.profile ?? {}),
    });
  }
  return { uid: user.uid, email, password, tenantId };
}

/** An admin as firestore.rules define it in Spark mode: role 'admin' on the business profile (no claim). */
export function createAdmin(name: string, options: { businessId?: string; tenantId?: string } = {}): Promise<TestAccount> {
  return createAccount({ name, profile: { role: 'admin' }, ...options });
}

/** Signs in with email/password on the Auth emulator (in the account's tenant) and returns the ID token. */
export async function signIn(account: TestAccount): Promise<string> {
  const response = await fetch(
    `http://${HOSTS.auth}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: account.email,
        password: account.password,
        returnSecureToken: true,
        ...(account.tenantId ? { tenantId: account.tenantId } : {}),
      }),
    },
  );
  const body = (await response.json()) as { idToken?: string };
  assert.ok(response.ok && body.idToken, `sign-in failed for ${account.email}: ${JSON.stringify(body)}`);
  return body.idToken;
}

export type CallOutcome =
  | { ok: true; result: Record<string, unknown> }
  | { ok: false; httpStatus: number; code: string; message: string; details: unknown };

/**
 * Calls a callable over the callable protocol, like the Flutter SDK does:
 * POST {data} with the ID token as Bearer. Error codes are returned in the
 * SDK's kebab-case form (PERMISSION_DENIED -> permission-denied).
 */
export async function callFunction(name: string, data: unknown, idToken?: string): Promise<CallOutcome> {
  const response = await fetch(`http://${HOSTS.functions}/${PROJECT_ID}/${REGION}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
    },
    body: JSON.stringify({ data }),
  });
  const text = await response.text();
  let body: { result?: Record<string, unknown>; error?: { status?: string; message?: string; details?: unknown } } | undefined;
  try {
    body = JSON.parse(text);
  } catch {
    body = undefined;
  }
  if (response.ok && body && 'result' in body) return { ok: true, result: body.result ?? {} };
  return {
    ok: false,
    httpStatus: response.status,
    code: (body?.error?.status ?? `http-${response.status}`).toLowerCase().replace(/_/g, '-'),
    message: body?.error?.message ?? text,
    details: body?.error?.details,
  };
}

export async function callOk(name: string, data: unknown, idToken: string): Promise<Record<string, unknown>> {
  const outcome = await callFunction(name, data, idToken);
  assert.ok(outcome.ok, `${name} failed: ${JSON.stringify(outcome)}`);
  return outcome.result;
}

export async function callError(
  name: string,
  data: unknown,
  idToken: string | undefined,
  code: string,
  message?: string | RegExp,
): Promise<Extract<CallOutcome, { ok: false }>> {
  const outcome = await callFunction(name, data, idToken);
  assert.equal(outcome.ok, false, `${name} should have failed with ${code}: ${JSON.stringify(outcome)}`);
  const failure = outcome as Extract<CallOutcome, { ok: false }>;
  assert.equal(failure.code, code, `${name}: ${JSON.stringify(failure)}`);
  // The Flutter app only trusts a not-found/internal that carries a message.
  assert.ok(failure.message.length > 0 && failure.message.toLowerCase().replace(/[^a-z]/g, '') !== code.replace(/-/g, ''),
    `${name}: expected an explanatory message, got ${JSON.stringify(failure.message)}`);
  if (typeof message === 'string') assert.equal(failure.message, message);
  if (message instanceof RegExp) assert.match(failure.message, message);
  return failure;
}

/** Polls until [probe] returns a truthy value. */
export async function waitFor<T>(probe: () => Promise<T | null | undefined | false>, what: string, timeoutMs = 45_000): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const value = await probe();
    if (value) return value;
    if (Date.now() > deadline) throw new Error(`Timed out after ${timeoutMs} ms waiting for ${what}`);
    await sleep(250);
  }
}

// ---------------------------------------------------------------------------
// Firestore REST with an ID token: requests evaluated by the security rules,
// as the Flutter client's writes are.
// ---------------------------------------------------------------------------

/** Marks a number that must be sent as a double (Dart sends 160.0 as a double). */
export class Double {
  constructor(readonly value: number) {}
}
export const double = (value: number) => new Double(value);

export function encodeValue(value: unknown): Record<string, unknown> {
  if (value === null) return { nullValue: null };
  if (value instanceof Double) return { doubleValue: value.value };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'number') return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  if (typeof value === 'string') return { stringValue: value };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encodeValue) } };
  if (typeof value === 'object') return { mapValue: { fields: encodeFields(value as Record<string, unknown>) } };
  throw new Error(`Cannot encode ${String(value)}`);
}

export function encodeFields(data: Record<string, unknown>): Record<string, unknown> {
  return Object.fromEntries(Object.entries(data).map(([key, value]) => [key, encodeValue(value)]));
}

const documentsUrl = () => `http://${HOSTS.firestore}/v1/projects/${PROJECT_ID}/databases/(default)/documents`;
export const documentName = (docPath: string) => `projects/${PROJECT_ID}/databases/(default)/documents/${docPath}`;

export async function restCreate(idToken: string, collectionPath: string, documentId: string, data: Record<string, unknown>) {
  const response = await fetch(`${documentsUrl()}/${collectionPath}?documentId=${encodeURIComponent(documentId)}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
    body: JSON.stringify({ fields: encodeFields(data) }),
  });
  return { status: response.status, body: await response.text() };
}

/** Updates [fields] of a document, with updatedAt set to the request time (FieldValue.serverTimestamp()). */
export async function restUpdateWithServerTime(idToken: string, docPath: string, fields: Record<string, unknown>, serverTimeField: string) {
  const response = await fetch(`${documentsUrl()}:commit`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
    body: JSON.stringify({
      writes: [{
        update: { name: documentName(docPath), fields: encodeFields(fields) },
        updateMask: { fieldPaths: Object.keys(fields) },
        updateTransforms: [{ fieldPath: serverTimeField, setToServerValue: 'REQUEST_TIME' }],
        currentDocument: { exists: true },
      }],
    }),
  });
  return { status: response.status, body: await response.text() };
}

/** Creates [docPath] with [fields] and [serverTimeField] set to the request time (FieldValue.serverTimestamp()). */
export async function restCreateWithServerTime(idToken: string, docPath: string, fields: Record<string, unknown>, serverTimeField: string) {
  const response = await fetch(`${documentsUrl()}:commit`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
    body: JSON.stringify({
      writes: [{
        update: { name: documentName(docPath), fields: encodeFields(fields) },
        updateTransforms: [{ fieldPath: serverTimeField, setToServerValue: 'REQUEST_TIME' }],
        currentDocument: { exists: false },
      }],
    }),
  });
  return { status: response.status, body: await response.text() };
}

/** Loads a rules file into the Firestore emulator (until the emulator stops). */
export async function loadFirestoreRules(rulesPath: string): Promise<void> {
  const content = readFileSync(rulesPath, 'utf8');
  const response = await fetch(`http://${HOSTS.firestore}/emulator/v1/projects/${PROJECT_ID}:securityRules`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ rules: { files: [{ name: path.basename(rulesPath), content }] } }),
  });
  assert.ok(response.ok, `loading ${rulesPath} failed: ${response.status} ${await response.text()}`);
}
