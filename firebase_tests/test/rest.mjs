// Minimal Firestore REST client for the emulator.
//
// Used where the JS SDK cannot reproduce what the Flutter app sends: Dart
// writes `double` values such as 999.0 as doubleValue, while the JS SDK sends
// every whole number as an integerValue. These tests prove the rules accept
// (or refuse) the exact wire types the app produces.
//
// Requests carry an unsigned ID token, which only the emulator accepts (the
// same kind of token @firebase/rules-unit-testing generates).

import assert from 'node:assert/strict';
import { Timestamp } from 'firebase/firestore';
import { BIZ, COLORS, FIRESTORE_EMULATOR, PROJECT_ID, STAGE_TITLES, UID, codeFromOrderId, skuFor } from './helpers.mjs';

const b64url = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');

/** `tenant` sets firebase.tenant like an Identity Platform tenant user's token. */
export function mockIdToken(uid, claims = {}, tenant = '') {
  const now = Math.floor(Date.now() / 1000);
  return [
    b64url({ alg: 'none', type: 'JWT' }),
    b64url({
      iss: `https://securetoken.google.com/${PROJECT_ID}`,
      aud: PROJECT_ID,
      iat: now,
      exp: now + 3600,
      auth_time: now,
      sub: uid,
      user_id: uid,
      email: `${uid}@example.com`,
      firebase: { sign_in_provider: 'password', identities: {}, ...(tenant ? { tenant } : {}) },
      ...claims,
    }),
    '',
  ].join('.');
}

/** Typed Firestore REST values. */
export const v = {
  str: (s) => ({ stringValue: s }),
  int: (n) => ({ integerValue: String(n) }),
  dbl: (n) => ({ doubleValue: n }),
  bool: (b) => ({ booleanValue: b }),
  nul: () => ({ nullValue: null }),
  ts: (date) => ({ timestampValue: date.toISOString() }),
  arr: (values) => ({ arrayValue: { values } }),
  map: (fields) => ({ mapValue: { fields } }),
};

/** Encodes a plain JS value like the JS SDK does (whole numbers become integers). */
export function toRestValue(value) {
  if (value === null) return v.nul();
  if (typeof value === 'string') return v.str(value);
  if (typeof value === 'boolean') return v.bool(value);
  if (typeof value === 'number') return Number.isInteger(value) ? v.int(value) : v.dbl(value);
  if (value instanceof Timestamp) return v.ts(value.toDate());
  if (Array.isArray(value)) return v.arr(value.map(toRestValue));
  if (typeof value === 'object') return v.map(toRestFields(value));
  throw new Error(`Cannot encode ${typeof value}`);
}

export function toRestFields(object) {
  return Object.fromEntries(Object.entries(object).map(([key, value]) => [key, toRestValue(value)]));
}

const documentsRoot = `projects/${PROJECT_ID}/databases/(default)/documents`;

/**
 * Commits one write as `uid`.
 *  mode 'create': the document must not exist yet (like add() / set() on a new id)
 *  mode 'update': the document must exist; only `fields` change (like update())
 *  serverTimeFields: fields set to FieldValue.serverTimestamp()
 */
export async function restWrite({ uid, claims = {}, tenant = '', path, fields, mode = 'create', serverTimeFields = [] }) {
  return restBatch({ uid, claims, tenant, writes: [restWriteOf({ path, fields, mode, serverTimeFields })] });
}

/** One write of a commit; the options are those of restWrite. */
export function restWriteOf({ path, fields, mode = 'create', serverTimeFields = [] }) {
  const write = { update: { name: `${documentsRoot}/${path}`, fields } };
  if (mode === 'create') write.currentDocument = { exists: false };
  if (mode === 'update') {
    write.currentDocument = { exists: true };
    write.updateMask = { fieldPaths: Object.keys(fields) };
  }
  if (serverTimeFields.length > 0) {
    write.updateTransforms = serverTimeFields.map((fieldPath) => ({ fieldPath, setToServerValue: 'REQUEST_TIME' }));
  }
  return write;
}

/**
 * Commits several writes in one request, like a batched write. Over REST a
 * request that is too large gets a definite answer (the JS SDK keeps retrying
 * it).
 */
export async function restBatch({ uid, claims = {}, tenant = '', writes }) {
  const headers = { 'Content-Type': 'application/json' };
  if (uid) headers.Authorization = `Bearer ${mockIdToken(uid, claims, tenant)}`;
  const url = `http://${FIRESTORE_EMULATOR.host}:${FIRESTORE_EMULATOR.port}/v1/${documentsRoot}:commit`;
  const response = await fetch(url, { method: 'POST', headers, body: JSON.stringify({ writes }) });
  return { status: response.status, body: await response.text() };
}

export async function expectRestAllowed(request) {
  const { status, body } = await request;
  assert.equal(status, 200, `expected the write to be allowed, got HTTP ${status}: ${body}`);
}

export async function expectRestDenied(request) {
  const { status, body } = await request;
  assert.equal(status, 403, `expected PERMISSION_DENIED, got HTTP ${status}: ${body}`);
  assert.match(body, /PERMISSION_DENIED/);
  // A denial caused by the expression limit would hide what is being tested.
  assert.doesNotMatch(body, /maximum of 1000 expressions/, `denied by the expression limit, not by a rule: ${body}`);
}

// ---------------------------------------------------------------------------
// Dart-typed payloads (as cloud_firestore for Flutter puts them on the wire)
// ---------------------------------------------------------------------------

/** AddToCartReq.toMap() with Dart doubles 999.0 / 1398.0. */
export function dartCartFields() {
  return {
    productId: v.str('p1'),
    productTitle: v.str('Classic T-Shirt'),
    productQuantity: v.int(2),
    productColor: v.str('Black'),
    productSize: v.str('M'),
    productPrice: v.dbl(999),
    totalPrice: v.dbl(1398),
    productImage: v.str('https://picsum.photos/seed/p1a/600/600'),
    createdDate: v.str('2026-10-20 12:34:56.789012'),
  };
}

/**
 * The Spark-mode checkout order with Dart doubles (createdAt is sent as a
 * server-time transform: serverTimeFields ['createdAt']).
 */
export function dartOrderFields(orderId, uid = UID.alice, bid = BIZ.babli) {
  const line = (i) => v.map({
    productId: v.str(`p${i}`),
    productTitle: v.str(`Product ${i}`),
    productQuantity: v.int(i),
    productColor: v.str('Black'),
    productSize: v.str('M'),
    productPrice: v.dbl(999),
    totalPrice: v.dbl(699 * i),
    productImage: v.str(`https://picsum.photos/seed/p${i}a/600/600`),
    createdDate: v.str('2026-10-20 12:34:56.789012'),
    id: v.str(`cartLine${i}`),
  });
  return {
    products: v.arr([line(1), line(2)]),
    createdDate: v.str('2026-10-20 12:40:00.000123'),
    itemCount: v.int(2),
    totalPrice: v.dbl(2097),
    shippingAddress: v.str(''),
    userId: v.str(uid),
    businessId: v.str(bid),
    paymentMethod: v.str('cod'),
    shippingFee: v.dbl(99),
    codCharge: v.dbl(0),
    code: v.str(codeFromOrderId(orderId)),
    status: v.str('placed'),
    orderStatus: v.arr(['placed', 'confirmed', 'shipped', 'delivered'].map((stage, i) => v.map({
      title: v.str(STAGE_TITLES[stage]),
      done: v.bool(i === 0),
      createdDate: v.ts(new Date()),
    }))),
  };
}

/** ProductModel.toMap() + updatedBy as the admin app writes it (updatedAt = server time). */
export function dartProductFields(productId, overrides = {}) {
  return {
    categoryId: v.str('men'),
    colors: v.arr(COLORS.map((c) => v.map({ title: v.str(c.title), rgb: v.arr(c.rgb.map((n) => v.int(n))) }))),
    createdDate: v.ts(new Date('2026-10-04T10:00:00Z')),
    discountedPrice: v.dbl(0),
    gender: v.int(1),
    images: v.arr([v.str(`https://picsum.photos/seed/${productId}a/600/600`)]),
    price: v.dbl(999),
    sizes: v.arr(['S', 'M', 'L'].map((s) => v.str(s))),
    productId: v.str(productId),
    salesNumber: v.int(45),
    title: v.str('Linen Shirt'),
    stock: v.nul(),
    archived: v.bool(false),
    description: v.str(''),
    sku: v.str(skuFor(productId)),
    updatedBy: v.str(UID.admin),
    ...overrides,
  };
}
