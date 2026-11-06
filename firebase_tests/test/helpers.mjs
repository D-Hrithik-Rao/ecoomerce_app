// Shared setup for the security-rules tests.
//
// The tests only ever talk to the local emulators, with a project id that
// starts with "demo-" (the Firebase CLI never contacts a real project for
// demo- ids). Payload builders mirror the Flutter models' toMap() exactly; the
// Dart source each one copies is named next to it.

import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { Timestamp, serverTimestamp, doc, writeBatch } from 'firebase/firestore';

const here = path.dirname(fileURLToPath(import.meta.url));

/** Project root: the folder with firebase.json, firestore.rules, storage.rules. */
export const ROOT = path.resolve(here, '..', '..');

export const PROJECT_ID = process.env.RULES_TEST_PROJECT || process.env.GCLOUD_PROJECT || 'demo-babli-test';
if (!PROJECT_ID.startsWith('demo-')) {
  throw new Error(`Refusing to run: project id "${PROJECT_ID}" is not a demo- project. ` +
    'These tests must only run against the emulators with a demo- project id.');
}

// The tests use their own emulator config (non-default ports, so they do not
// clash with other emulators or local servers on 8080). emulators:exec passes
// the real addresses through the environment variables below.
const testConfig = JSON.parse(readFileSync(path.join(here, '..', 'firebase.rules-test.json'), 'utf8'));

function emulatorAddress(envVar, emulator) {
  const value = process.env[envVar];
  if (value) {
    const i = value.lastIndexOf(':');
    return { host: value.slice(0, i).replace(/^\[|\]$/g, ''), port: Number(value.slice(i + 1)) };
  }
  const { host = '127.0.0.1', port } = testConfig.emulators[emulator];
  return { host, port };
}

export const FIRESTORE_EMULATOR = emulatorAddress('FIRESTORE_EMULATOR_HOST', 'firestore');
export const STORAGE_EMULATOR = emulatorAddress('FIREBASE_STORAGE_EMULATOR_HOST', 'storage');

export function readRules(file) {
  return readFileSync(path.join(ROOT, file), 'utf8');
}

/**
 * Loads the project's rules files into the running emulators.
 * `storageRules` replaces the storage.rules text (used to test the optional
 * hardened variant).
 */
export async function createTestEnv({ firestore = false, storage = false, storageRules } = {}) {
  const config = { projectId: PROJECT_ID };
  if (firestore) config.firestore = { rules: readRules('firestore.rules'), ...FIRESTORE_EMULATOR };
  if (storage) config.storage = { rules: storageRules ?? readRules('storage.rules'), ...STORAGE_EMULATOR };
  return initializeTestEnvironment(config);
}

// ---------------------------------------------------------------------------
// Actors
// ---------------------------------------------------------------------------

export const UID = {
  alice: 'alice',         // active customer (no accountStatus field = active)
  bob: 'bob',             // another active customer
  rita: 'rita',           // accountStatus: 'restricted'
  dave: 'dave',           // accountStatus: 'disabled'
  zed: 'zed',             // 'deleted' tombstone written by deleteUserAccount
  nora: 'nora',           // signed in, but no Users document at all
  legacy: 'legacy',       // profile written before the rules existed (null gender/age)
  admin: 'admin1',        // claim admin:true + Users/admin1.role == 'admin'
  admin2: 'admin2',       // a second admin
  claimOnly: 'claimonly', // claim admin:true but no role mirror (e.g. revoked)
  roleOnly: 'roleonly',   // role mirror but no claim
};

export const ADMIN_CLAIMS = { admin: true };

// ---------------------------------------------------------------------------
// Payloads written by the CUSTOMER app
// ---------------------------------------------------------------------------

/** AuthFirebaseServiceImpl.signup(): Users/{uid}. */
export function signupDoc(uid, overrides = {}) {
  return {
    firstName: 'Test',
    lastName: uid,
    email: `${uid}@example.com`,
    gender: 1,          // GenderSelectionCubit: 1 = Men, 2 = Women
    age: '',            // AgeSelectionCubit default; otherwise an Ages value
    image: null,        // FirebaseAuth photoURL is null for email/password
    userId: uid,
    ...overrides,
  };
}

/** AddToCartReq.toMap(): Users/{uid}/Cart/{auto}. Prices are Dart doubles. */
export function cartItem(overrides = {}) {
  return {
    productId: 'p1',
    productTitle: 'Classic T-Shirt',
    productQuantity: 2,
    productColor: 'Black',
    productSize: 'M',
    productPrice: 999.5,      // list price
    totalPrice: 1399.5,       // discount-aware price x quantity
    productImage: 'https://picsum.photos/seed/p1a/600/600',
    createdDate: '2026-10-20 12:34:56.789012',   // DateTime.now().toString()
    ...overrides,
  };
}

/** ProductColorModel.toMap(). */
export const COLORS = [
  { title: 'Black', rgb: [0, 0, 0] },
  { title: 'White', rgb: [255, 255, 255] },
  { title: 'Blue', rgb: [33, 97, 190] },
];

export const NEW_IN_SINCE = Timestamp.fromDate(new Date(2024, 6, 25)); // DateTime(2024,07,25)

/** Normalised SKU the admin app would store for a product id, e.g. 'SKU-P2'. */
export function skuFor(productId) {
  return `SKU-${productId.toUpperCase()}`;
}

/** ProductModel.toMap() (15 keys; stock is null when not tracked). */
export function productMap(productId, overrides = {}) {
  return {
    categoryId: 'men',
    colors: COLORS.map((c) => ({ title: c.title, rgb: [...c.rgb] })),
    createdDate: Timestamp.fromDate(new Date('2026-10-04T10:00:00Z')),
    discountedPrice: 699.5,
    gender: 1,
    images: [`https://picsum.photos/seed/${productId}a/600/600`, `https://picsum.photos/seed/${productId}b/600/600`],
    price: 999.5,
    sizes: ['S', 'M', 'L', 'XL'],
    productId,
    salesNumber: 45,
    title: 'Classic T-Shirt',
    stock: null,
    archived: false,
    description: '',
    sku: skuFor(productId),
    ...overrides,
  };
}

/**
 * The largest product the admin app can save: a 120-character title, 8 colors
 * with 64-character names, 20 sizes of 32 characters, 8 image links of 2048
 * characters (the bulk upload's limit; 16384 in total, the rules' cap), a
 * 2000-character description and a 64-character SKU. About 20 KB on the wire.
 */
export function largestProduct(productId, overrides = {}) {
  return productMap(productId, {
    title: 'T'.repeat(120),
    colors: Array.from({ length: 8 }, (_, i) => ({ title: `Color ${i} `.padEnd(64, 'x'), rgb: [i * 30, 255 - i * 30, 128] })),
    sizes: Array.from({ length: 20 }, (_, i) => `Size ${i} `.padEnd(32, 's')),
    images: Array.from({ length: 8 }, (_, i) => `https://picsum.photos/seed/big${i}/600/600?q=`.padEnd(2048, 'q')),
    description: 'd'.repeat(2000),
    stock: 1000,
    sku: `BF-${productId.toUpperCase()}-`.padEnd(64, '0'),
    ...overrides,
  });
}

/** Favorites document = the full ProductModel.toMap() snapshot. */
export function favoriteSnapshot(productId, overrides = {}) {
  return productMap(productId, overrides);
}

/** ProductOrderedModel.toMap(): one element of Orders.products (cart line + id). */
export function orderLine(i = 1, overrides = {}) {
  return {
    productId: `p${i}`,
    productTitle: `Product ${i}`,
    productQuantity: i,
    productColor: 'Black',
    productSize: 'M',
    productPrice: 999.5,
    totalPrice: 699.5 * i,
    productImage: `https://picsum.photos/seed/p${i}a/600/600`,
    createdDate: '2026-10-20 12:34:56.789012',
    id: `cartLine${i}`,
    ...overrides,
  };
}

/** OrderRegistrationReq.toMap(): exactly 5 keys. */
export function newOrder(lines = [orderLine(1), orderLine(2)], overrides = {}) {
  return {
    products: lines,
    createdDate: '2026-10-20 12:40:00.000123',
    itemCount: lines.length,
    totalPrice: lines.reduce((sum, l) => sum + l.totalPrice, 0),
    shippingAddress: '12 MG Road, Pune 411001',
    ...overrides,
  };
}

// ---------------------------------------------------------------------------
// Payloads written by the ADMIN dashboard
// ---------------------------------------------------------------------------

/** Every admin write carries these two fields. */
export function stamp(adminUid = UID.admin) {
  return { updatedAt: serverTimestamp(), updatedBy: adminUid };
}

export const STAGE_TITLES = {
  placed: 'Order Placed',
  confirmed: 'Order Confirmed',
  shipped: 'Shipped',
  delivered: 'Delivered',
  cancelled: 'Cancelled',
};

const FLOW = ['placed', 'confirmed', 'shipped', 'delivered'];

export const ORDER_CREATED_AT = Timestamp.fromDate(new Date('2026-10-20T07:10:00Z'));

/**
 * Same shape as OrderStageFlow.timelineFor(): 4 steps, plus a completed
 * 'Cancelled' step (5 steps) when cancelling. Dates are Timestamps.
 */
export function timelineFor(next, { reached = 'placed' } = {}) {
  const now = Timestamp.now();
  if (next === 'cancelled') {
    const reachedIndex = FLOW.indexOf(reached);
    return [
      ...FLOW.map((stage, i) => ({
        title: STAGE_TITLES[stage],
        done: i <= reachedIndex,
        createdDate: ORDER_CREATED_AT,
      })),
      { title: STAGE_TITLES.cancelled, done: true, createdDate: now },
    ];
  }
  const nextIndex = FLOW.indexOf(next);
  return FLOW.map((stage, i) => ({
    title: STAGE_TITLES[stage],
    done: i <= nextIndex,
    createdDate: i <= nextIndex ? now : ORDER_CREATED_AT,
  }));
}

/** Admin order stage update: {status, orderStatus, updatedAt, updatedBy, code?, cancelReason?}. */
export function stageUpdate(next, { reached, code, cancelReason, adminUid = UID.admin } = {}) {
  const update = { status: next, orderStatus: timelineFor(next, { reached }), ...stamp(adminUid) };
  if (code !== undefined) update.code = code;
  if (cancelReason !== undefined) update.cancelReason = cancelReason;
  return update;
}

/** First 8 characters of the order id, upper-cased (OrderStageFlow.codeFromOrderId). */
export function codeFromOrderId(orderId) {
  return orderId.substring(0, Math.min(8, orderId.length)).toUpperCase();
}

// ---------------------------------------------------------------------------
// Seed data (written with security rules disabled before every test)
// ---------------------------------------------------------------------------

// Order ids look like Firestore auto-ids (20 characters), as `.add()` creates.
export const ORDER = {
  placed: 'aB3dE5gH7jK9mN1pQ3sT',     // app-created: no status / code / orderStatus
  confirmed: 'Cf0nF1rMeD2xY3zW4vU5',
  shipped: 'sH1pPeD3dK4lM5nB6vC7',
  delivered: 'dE1iVeR2eD3qW4eR5tY6',
  cancelled: 'cA1nCeL2lE3dZ4xC5vB6',
  shortId: 'abc12',                   // id shorter than 8 characters
  bob: 'bO1bOrD2eR3pL4aC5eD6',
};

function stagedOrder(orderId, status, reached) {
  return {
    ...newOrder(),
    status,
    code: codeFromOrderId(orderId),
    orderStatus: timelineFor(status, { reached }),
    updatedAt: Timestamp.fromDate(new Date('2026-10-20T08:00:00Z')),
    updatedBy: UID.admin,
    ...(status === 'cancelled' ? { cancelReason: 'Customer asked to cancel' } : {}),
  };
}

/** The 11-field shape written by tool/seed_firestore.js (no stock/archived/description/sku). */
export function seededProduct(productId, overrides = {}) {
  const { stock, archived, description, sku, ...legacy } = productMap(productId);
  return { ...legacy, price: 999, discountedPrice: 699, ...overrides };
}

export async function seed(testEnv) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    const set = (p, data) => batch.set(doc(db, p), data);

    set(`Users/${UID.alice}`, signupDoc(UID.alice));
    set(`Users/${UID.bob}`, signupDoc(UID.bob, { gender: 2, age: '25-34' }));
    set(`Users/${UID.rita}`, { ...signupDoc(UID.rita), accountStatus: 'restricted' });
    set(`Users/${UID.dave}`, { ...signupDoc(UID.dave), accountStatus: 'disabled' });
    set(`Users/${UID.zed}`, { userId: UID.zed, accountStatus: 'deleted', deletedAt: Timestamp.now() });
    set(`Users/${UID.legacy}`, { ...signupDoc(UID.legacy), gender: null, age: null });
    set(`Users/${UID.admin}`, { ...signupDoc(UID.admin), role: 'admin' });
    set(`Users/${UID.admin2}`, { ...signupDoc(UID.admin2), role: 'admin' });
    set(`Users/${UID.claimOnly}`, signupDoc(UID.claimOnly));
    set(`Users/${UID.roleOnly}`, { ...signupDoc(UID.roleOnly), role: 'admin' });

    set('Ages/a1', { value: '18-24' });
    set('Ages/a2', { value: '25-34' });

    set('Categories/men', { categoryId: 'men', title: 'Men', image: 'https://picsum.photos/seed/men/600/600' });
    set('Categories/women', { categoryId: 'women', title: 'Women', image: 'https://picsum.photos/seed/women/600/600' });

    // p1: seeded legacy shape; p2: admin-created; p3: archived, out of stock.
    set('Products/p1', seededProduct('p1'));
    set('Products/p2', {
      ...productMap('p2', { title: 'Denim Jacket', categoryId: 'men', stock: 3, description: 'Blue denim' }),
      updatedAt: Timestamp.fromDate(new Date('2026-10-19T08:00:00Z')),
      updatedBy: UID.admin,
    });
    set('Products/p3', {
      ...productMap('p3', { title: 'Summer Dress', categoryId: 'women', gender: 2, stock: 0, archived: true, salesNumber: 5 }),
      updatedAt: Timestamp.fromDate(new Date('2026-10-19T08:00:00Z')),
      updatedBy: UID.admin,
    });

    set(`Users/${UID.alice}/Cart/cartLine1`, cartItem());
    set(`Users/${UID.alice}/Cart/cartLine2`, cartItem({ productId: 'p2', productQuantity: 1 }));
    set(`Users/${UID.rita}/Cart/ritaLine`, cartItem());
    set(`Users/${UID.dave}/Cart/daveLine`, cartItem());
    set(`Users/${UID.bob}/Cart/bobLine`, cartItem());

    set(`Users/${UID.alice}/Favorites/fav1`, favoriteSnapshot('p1'));
    set(`Users/${UID.bob}/Favorites/favBob`, favoriteSnapshot('p2'));
    set(`Users/${UID.dave}/Favorites/favDave`, favoriteSnapshot('p1'));

    set(`Users/${UID.alice}/Orders/${ORDER.placed}`, newOrder());
    set(`Users/${UID.alice}/Orders/${ORDER.shortId}`, newOrder());
    set(`Users/${UID.alice}/Orders/${ORDER.confirmed}`, stagedOrder(ORDER.confirmed, 'confirmed'));
    set(`Users/${UID.alice}/Orders/${ORDER.shipped}`, stagedOrder(ORDER.shipped, 'shipped'));
    set(`Users/${UID.alice}/Orders/${ORDER.delivered}`, stagedOrder(ORDER.delivered, 'delivered'));
    set(`Users/${UID.alice}/Orders/${ORDER.cancelled}`, stagedOrder(ORDER.cancelled, 'cancelled', 'confirmed'));
    set(`Users/${UID.bob}/Orders/${ORDER.bob}`, newOrder());

    set(`OrderAudits/${ORDER.placed}`, { userId: UID.alice, match: true });
    set('AdminAuditLog/entry1', { action: 'setUserAccountStatus', by: UID.admin });

    await batch.commit();
  });
}
