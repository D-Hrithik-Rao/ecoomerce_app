// Comparing Firestore document data and turning it into JSON for backups.
// Handles Timestamps, GeoPoints, DocumentReferences, Bytes (Buffer/Uint8Array),
// nested maps and arrays. Sentinels (FieldValue.serverTimestamp()) never
// appear in read data, so they are not handled.

import { DocumentReference, GeoPoint, Timestamp } from 'firebase-admin/firestore';

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && Object.getPrototypeOf(value) === Object.prototype;
}

function isBytes(value) {
  return value instanceof Uint8Array;
}

/** Deep equality as Firestore sees it (map key order does not matter; 1 and 1.0 are equal). */
export function firestoreEqual(a, b) {
  if (a === b) return true;
  if (a === null || b === null || a === undefined || b === undefined) return false;
  if (typeof a === 'number' && typeof b === 'number') return Number.isNaN(a) && Number.isNaN(b);
  if (typeof a !== 'object' || typeof b !== 'object') return false;
  if (a instanceof Timestamp || b instanceof Timestamp) return a instanceof Timestamp && b instanceof Timestamp && a.isEqual(b);
  if (a instanceof GeoPoint || b instanceof GeoPoint) return a instanceof GeoPoint && b instanceof GeoPoint && a.isEqual(b);
  if (a instanceof DocumentReference || b instanceof DocumentReference) {
    return a instanceof DocumentReference && b instanceof DocumentReference && a.path === b.path;
  }
  if (isBytes(a) || isBytes(b)) return isBytes(a) && isBytes(b) && Buffer.compare(Buffer.from(a), Buffer.from(b)) === 0;
  if (Array.isArray(a) || Array.isArray(b)) {
    if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
    return a.every((item, index) => firestoreEqual(item, b[index]));
  }
  if (isPlainObject(a) && isPlainObject(b)) {
    const keysA = Object.keys(a);
    const keysB = Object.keys(b);
    if (keysA.length !== keysB.length) return false;
    return keysA.every((key) => Object.prototype.hasOwnProperty.call(b, key) && firestoreEqual(a[key], b[key]));
  }
  return false;
}

/** Names of the top-level fields whose values differ (for reports; values are never printed). */
export function differingFields(a, b) {
  const keys = new Set([...Object.keys(a ?? {}), ...Object.keys(b ?? {})]);
  return [...keys].filter((key) => !firestoreEqual(a?.[key], b?.[key])).sort();
}

/** A JSON-safe copy of document data; typed values become {"__type": ...} objects. */
export function toJsonValue(value) {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'object') return value;
  if (value instanceof Timestamp) {
    return { __type: 'timestamp', seconds: value.seconds, nanoseconds: value.nanoseconds, iso: value.toDate().toISOString() };
  }
  if (value instanceof GeoPoint) return { __type: 'geopoint', latitude: value.latitude, longitude: value.longitude };
  if (value instanceof DocumentReference) return { __type: 'reference', path: value.path };
  if (isBytes(value)) return { __type: 'bytes', base64: Buffer.from(value).toString('base64') };
  if (value instanceof Date) return { __type: 'timestamp', iso: value.toISOString() };
  if (Array.isArray(value)) return value.map(toJsonValue);
  const out = {};
  for (const [key, item] of Object.entries(value)) out[key] = toJsonValue(item);
  return out;
}
