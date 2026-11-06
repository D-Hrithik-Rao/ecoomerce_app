// Helpers for the emulator tests: the Admin SDK pointed at the emulators,
// REST calls a real client would make (sign-in, Firestore reads with an ID
// token), data resets and loading the real firestore.rules.
//
// Refuses to run unless both emulator hosts are loopback addresses and the
// project id starts with demo-, so it can never touch a real project.

import { deleteApp, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

import { isLoopbackHost } from '../../src/environment.js';

export function emulatorContext() {
  const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
  const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST;
  const project = process.env.GCLOUD_PROJECT || process.env.SET_ADMIN_TEST_PROJECT;
  if (!authHost || !firestoreHost || !project) {
    throw new Error('Run these tests with "npm run test:emulators" (it starts the Auth and Firestore emulators).');
  }
  if (!project.startsWith('demo-') || !isLoopbackHost(authHost) || !isLoopbackHost(firestoreHost)) {
    throw new Error(`Refusing to run: project "${project}" is not a demo- project or the emulator hosts are not local.`);
  }
  return { authHost, firestoreHost, project };
}

let app = null;

/** Admin SDK clients for test setup and verification. */
export function adminSdk() {
  const { project } = emulatorContext();
  app ??= initializeApp({ projectId: project }, 'emulator-test-setup');
  return { auth: getAuth(app), db: getFirestore(app) };
}

export async function closeAdminSdk() {
  if (app) await deleteApp(app);
  app = null;
}

async function expectOk(response, what) {
  if (!response.ok) throw new Error(`${what} failed: HTTP ${response.status} ${await response.text()}`);
  return response;
}

/** Deletes every account in the Auth emulator and every document in the Firestore emulator. */
export async function clearEmulators() {
  const { authHost, firestoreHost, project } = emulatorContext();
  await expectOk(await fetch(`http://${authHost}/emulator/v1/projects/${project}/accounts`, { method: 'DELETE' }), 'Clearing Auth');
  await expectOk(await fetch(`http://${firestoreHost}/emulator/v1/projects/${project}/databases/(default)/documents`, { method: 'DELETE' }), 'Clearing Firestore');
}

/** Signs in like the app does (email/password) and returns the ID token. */
export async function signIn(email, password) {
  const { authHost } = emulatorContext();
  const response = await fetch(`http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  await expectOk(response, `Signing in ${email}`);
  return (await response.json()).idToken;
}

/** Loads a ruleset into the Firestore emulator. */
export async function loadFirestoreRules(content) {
  const { firestoreHost, project } = emulatorContext();
  await expectOk(await fetch(`http://${firestoreHost}/emulator/v1/projects/${project}:securityRules`, {
    method: 'PUT',
    body: JSON.stringify({ rules: { files: [{ name: 'firestore.rules', content }] } }),
  }), 'Loading firestore.rules');
}

/** HTTP status of listing the Users collection with [idToken] (an admin-only read in firestore.rules). */
export async function listUsersStatus(idToken) {
  const { firestoreHost, project } = emulatorContext();
  const response = await fetch(`http://${firestoreHost}/v1/projects/${project}/databases/(default)/documents/Users`, {
    headers: { Authorization: `Bearer ${idToken}` },
  });
  await response.arrayBuffer();
  return response.status;
}
