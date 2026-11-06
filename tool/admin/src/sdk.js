// Re-exports of the Firebase Admin SDK for tool/migrate_tenant, which has no
// node_modules of its own: it reuses the firebase-admin installed here, so
// both tools always run the same pinned version.

export { deleteApp, initializeApp } from 'firebase-admin/app';
export { getAuth } from 'firebase-admin/auth';
export { DocumentReference, FieldPath, FieldValue, GeoPoint, Timestamp, getFirestore } from 'firebase-admin/firestore';
