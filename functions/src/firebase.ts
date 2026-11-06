import { getApps, initializeApp, type App } from 'firebase-admin/app';
import { getAuth, type Auth } from 'firebase-admin/auth';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

let app: App | undefined;

/**
 * The default Admin SDK app, created on first use. In Cloud Functions and the
 * emulator it picks up the project and the emulator hosts from the
 * environment, so no credentials are configured here.
 */
function adminApp(): App {
  if (!app) {
    app = getApps().find((candidate) => candidate.name === '[DEFAULT]') ?? initializeApp();
  }
  return app;
}

export function db(): Firestore {
  return getFirestore(adminApp());
}

export function adminAuth(): Auth {
  return getAuth(adminApp());
}
