// Shared setup for the security-rules tests.
//
// The tests only ever talk to the local emulators, with a project id that
// starts with "demo-" (the Firebase CLI never contacts a real project for
// demo- ids). Payload builders mirror the Flutter models' toMap() exactly; the
// Dart source each one copies is named next to it.
//
// Two businesses are seeded (MULTI_BUSINESS_SPEC.md 3):
//   babli  tenantId ''         (project pool, migrated legacy store)
//   acme   tenantId 'acme-t1'  (its own Identity Platform tenant)
// Tenant users are mocked with a token whose firebase.tenant is set:
//   authenticatedContext(uid, { firebase: { sign_in_provider: 'password', tenant: 'acme-t1' } })

import { createHash } from 'node:crypto';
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

/** Loads the project's rules files into the running emulators. */
export async function createTestEnv({ firestore = false, storage = false } = {}) {
  const config = { projectId: PROJECT_ID };
  if (firestore) config.firestore = { rules: readRules('firestore.rules'), ...FIRESTORE_EMULATOR };
  if (storage) config.storage = { rules: readRules('storage.rules'), ...STORAGE_EMULATOR };
  return initializeTestEnvironment(config);
}

// ---------------------------------------------------------------------------
// Businesses, tenants and paths
// ---------------------------------------------------------------------------

export const BIZ = { babli: 'babli', acme: 'acme' };
export const TENANT = { babli: '', acme: 'acme-t1', wrong: 'evil-t9' };

/** Path inside a business, e.g. bp('acme', 'Products/p1'). */
export const bp = (bid, rel) => `Businesses/${bid}/${rel}`;
/** Path inside Babli (the business the rebased single-store tests use). */
export const B = (rel) => bp(BIZ.babli, rel);

// ---------------------------------------------------------------------------
// Actors
// ---------------------------------------------------------------------------

export const UID = {
  alice: 'alice',         // active Babli shopper (no accountStatus field = active)
  bob: 'bob',             // another active Babli shopper
  rita: 'rita',           // accountStatus: 'restricted'
  dave: 'dave',           // accountStatus: 'disabled'
  zed: 'zed',             // 'deleted' tombstone written by server code
  nora: 'nora',           // signed in, but no Users document at all
  legacy: 'legacy',       // profile written before the rules existed (null gender/age)
  admin: 'admin1',        // Babli admin: Users/admin1.role == 'admin' (no claim needed)
  admin2: 'admin2',       // a second Babli admin
  claimOnly: 'claimonly', // old claim admin:true but no role (claims are ignored)
  roleOnly: 'roleonly',   // role 'admin' without any claim: an admin in Spark mode
  newbie: 'newbie',       // Babli shopper with a profile who activates a key
  carol: 'carol',         // acme shopper (tenant acme-t1)
  acmeAdmin: 'acmeadmin', // acme admin (tenant acme-t1)
  acmeNewbie: 'acmenewbie', // acme shopper who activates an acme key
  sa: 'sa1',              // Super Admin (project pool, PlatformAdmins/sa1.active)
  saInactive: 'sa0',      // PlatformAdmins/sa0.active == false
  oldClaim: 'oldclaim',   // legacy admin: claim admin:true + root Users/oldclaim.role, nothing in a business
};

export const ADMIN_CLAIMS = { admin: true };

/**
 * Token fields for authenticatedContext(uid, token). `tenant` sets
 * firebase.tenant like an Identity Platform tenant user's ID token.
 */
export function tokenFor(uid, { tenant = '', claims = {}, email = `${uid}@example.com` } = {}) {
  const token = { ...claims };
  if (email !== null) token.email = email;
  if (tenant) token.firebase = { sign_in_provider: 'password', tenant };
  return token;
}

// ---------------------------------------------------------------------------
// Licence keys (AdminKeys/{sha256 hex of the normalised key})
// ---------------------------------------------------------------------------

/** generateAdminKey's normalize(): upper case, no dashes or spaces. */
export const normaliseKey = (key) => key.toUpperCase().replace(/[-\s]/g, '');
/** Lower-case hex, as Dart's sha256.convert(utf8.encode(key)).toString() prints it. */
export const keyHash = (key) => createHash('sha256').update(normaliseKey(key), 'utf8').digest('hex');

export const KEYS = {
  valid: 'BBL7-K9Q2-MXD4-TPRA',     // unused, not expired, no bound email
  bound: 'BBL2-NEWB-IEEM-AIL5',     // bound to newbie@example.com
  used: 'BBL3-USED-ALRE-ADY7',      // used by admin2
  expired: 'BBL4-EXPI-REDK-EY99',   // expiresAt in the past
  revoked: 'BBL5-REVO-KEDK-EY22',   // revoked by the Super Admin
  acme: 'ACM7-K9Q2-MXD4-TPRA',      // unused acme key
};

export const FUTURE = Timestamp.fromDate(new Date(Date.now() + 30 * 24 * 3600 * 1000));
export const PAST = Timestamp.fromDate(new Date(Date.now() - 24 * 3600 * 1000));

function adminKeyDoc(key, overrides = {}) {
  return {
    keyHash: keyHash(key),
    last4: normaliseKey(key).slice(-4),
    label: 'Owner',
    boundEmail: '',
    status: 'unused',
    expiresAt: FUTURE,
    createdAt: Timestamp.fromDate(new Date('2026-11-01T10:00:00Z')),
    createdBy: UID.sa,
    ...overrides,
  };
}

// ---------------------------------------------------------------------------
// Payloads written by the SHOPPER app
// ---------------------------------------------------------------------------

/** AuthFirebaseServiceImpl.signup(): Businesses/{bid}/Users/{uid}. */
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
 * with 64-character names, 60 sizes of 32 characters, 8 image links of 2048
 * characters (the bulk upload's limit; 16384 in total, the rules' cap), a
 * 2000-character description and a 64-character SKU. About 20 KB on the wire.
 */
export function largestProduct(productId, overrides = {}) {
  return productMap(productId, {
    title: 'T'.repeat(120),
    colors: Array.from({ length: 8 }, (_, i) => ({ title: `Color ${i} `.padEnd(64, 'x'), rgb: [i * 30, 255 - i * 30, 128] })),
    sizes: Array.from({ length: 60 }, (_, i) => `Size ${i} `.padEnd(32, 's')),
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

/** Today's OrderRegistrationReq.toMap(): exactly 5 keys (migrated orders have only these). */
export function orderFields(lines = [orderLine(1), orderLine(2)], overrides = {}) {
  return {
    products: lines,
    createdDate: '2026-10-20 12:40:00.000123',
    itemCount: lines.length,
    totalPrice: lines.reduce((sum, l) => sum + l.totalPrice, 0),
    shippingAddress: '12 MG Road, Pune 411001',
    ...overrides,
  };
}

/** OrderStageFlow.initialTimeline(): 4 steps, only "Order Placed" done. */
export function initialTimeline(createdAt = Timestamp.now()) {
  return FLOW.map((stage, i) => ({ title: STAGE_TITLES[stage], done: i === 0, createdDate: createdAt }));
}

/**
 * The order a shopper creates at checkout in Spark mode (14 keys): today's 5
 * keys, the 5 business keys, and the fields the client stamps itself
 * (code, status, orderStatus, createdAt).
 */
export function newOrder(orderId, uid, { bid = BIZ.babli, lines, ...overrides } = {}) {
  return {
    ...orderFields(lines),
    userId: uid,
    businessId: bid,
    paymentMethod: 'cod',
    shippingFee: 99,
    codCharge: 0,
    code: codeFromOrderId(orderId),
    status: 'placed',
    orderStatus: initialTimeline(),
    createdAt: serverTimestamp(),
    ...overrides,
  };
}

// ---------------------------------------------------------------------------
// Payloads written by the ADMIN dashboard and the Super Admin app
// ---------------------------------------------------------------------------

/** Every admin / Super Admin write carries these two fields. */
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

/** Audit entry (AuditLog / PlatformAuditLog), createdAt = server time. */
export function auditEntry(actorUid, actorRole, overrides = {}) {
  return {
    action: 'test.action',
    actorUid,
    actorRole,
    target: { type: 'business', id: BIZ.babli },
    details: { note: 'test' },
    createdAt: serverTimestamp(),
    ...overrides,
  };
}

/** Businesses/{bid} as the Super Admin app writes it. */
export function businessDoc(bid, tenantId, overrides = {}) {
  return {
    businessId: bid,
    name: bid === BIZ.babli ? 'Babli Fashions' : `Business ${bid}`,
    legalName: '',
    gstin: '',
    contact: { name: 'Owner', email: `owner@${bid}.example`, phone: '+91 99999 00000' },
    address: { line1: '1 Main Road', line2: '', city: 'Pune', state: 'Maharashtra', stateCode: '27', pin: '411001' },
    branding: { logoUrl: '', primaryColor: '#AA3366' },
    tenantId,
    appIds: { android: `com.example.${bid}` },
    status: 'active',
    lockMode: '',
    lockReason: '',
    amc: { currentPeriodId: 'p2026', endDate: '2027-03-31', paymentStatus: 'paid', state: 'ok' },
    createdAt: Timestamp.fromDate(new Date('2026-11-01T10:00:00Z')),
    createdBy: UID.sa,
    updatedAt: Timestamp.fromDate(new Date('2026-11-01T10:00:00Z')),
    updatedBy: UID.sa,
    ...overrides,
  };
}

/** Businesses/{bid}/Public/profile. */
export function publicProfile(bid, overrides = {}) {
  return {
    name: bid === BIZ.babli ? 'Babli Fashions' : `Business ${bid}`,
    logoUrl: '',
    primaryColor: '#AA3366',
    status: 'active',
    lockMode: '',
    supportEmail: `help@${bid}.example`,
    supportPhone: '',
    updatedAt: Timestamp.fromDate(new Date('2026-11-01T10:00:00Z')),
    updatedBy: UID.sa,
    ...overrides,
  };
}

/** Businesses/{bid}/Integrations/cod. */
export function codIntegration(overrides = {}) {
  return {
    providerId: 'cod',
    allowed: true,
    keysManagedBy: 'admin',
    enabled: true,
    settings: { extraCharge: 0, maxOrderValue: null },
    status: 'on',
    updatedAt: Timestamp.fromDate(new Date('2026-11-01T10:00:00Z')),
    updatedBy: UID.admin,
    ...overrides,
  };
}

// ---------------------------------------------------------------------------
// Seed data (written with security rules disabled before every test)
// ---------------------------------------------------------------------------

// Order ids look like Firestore auto-ids (20 characters), as `.add()` creates.
export const ORDER = {
  placed: 'aB3dE5gH7jK9mN1pQ3sT',     // migrated legacy order: no status / code / orderStatus
  confirmed: 'Cf0nF1rMeD2xY3zW4vU5',
  shipped: 'sH1pPeD3dK4lM5nB6vC7',
  delivered: 'dE1iVeR2eD3qW4eR5tY6',
  cancelled: 'cA1nCeL2lE3dZ4xC5vB6',
  shortId: 'abc12',                   // id shorter than 8 characters
  bob: 'bO1bOrD2eR3pL4aC5eD6',
  carol: 'cA1rOlOrD3eR4aC5mE6x',      // acme order of carol
};

/** An order as migrated from Users/{uid}/Orders: the old 5 keys + userId + businessId. */
function migratedOrder(uid, bid = BIZ.babli) {
  return { ...orderFields(), userId: uid, businessId: bid };
}

function stagedOrder(orderId, status, reached) {
  return {
    ...migratedOrder(UID.alice),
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

const T0 = Timestamp.fromDate(new Date('2026-11-01T10:00:00Z'));

export async function seed(testEnv) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const batch = writeBatch(db);
    const set = (p, data) => batch.set(doc(db, p), data);

    // ---------------------------------------------------------- platform
    set(`PlatformAdmins/${UID.sa}`, { active: true, email: `${UID.sa}@example.com`, createdAt: T0, createdBy: 'tool' });
    set(`PlatformAdmins/${UID.saInactive}`, { active: false, email: `${UID.saInactive}@example.com`, createdAt: T0, createdBy: 'tool' });
    set('PlatformSettings/branding', {
      platformName: 'Your Platform', logoUrl: '', copyrightText: '© 2026 Your Platform. All rights reserved.',
      poweredByText: 'Powered by Your Platform', supportEmail: 'support@platform.example', supportPhone: '',
      termsUrl: '', privacyUrl: '', updatedAt: T0, updatedBy: UID.sa,
    });
    set('PlatformSettings/defaults', {
      reminderDaysBefore: [30, 15, 7, 1, 0], reminderRepeatAfterDays: 7, keyExpiryDays: 30,
      defaultShippingFee: 99, updatedAt: T0, updatedBy: UID.sa,
    });
    set('IntegrationCatalog/cod', { name: 'Cash on Delivery', category: 'payment', status: 'available', needsKeys: false, description: 'Pay on delivery' });
    set('IntegrationCatalog/razorpay', { name: 'Razorpay', category: 'payment', status: 'coming_soon', needsKeys: true, description: 'Online payments' });
    set('Tenants/_default', { businessId: BIZ.babli });
    set(`Tenants/${TENANT.acme}`, { businessId: BIZ.acme });
    set('PlatformCounters/receipt_26-27', { next: 5 });
    set('PlatformAuditLog/pa1', { ...auditEntry(UID.sa, 'superAdmin'), createdAt: T0 });
    set('Ages/a1', { value: '18-24' });
    set('Ages/a2', { value: '25-34' });

    // ---------------------------------------------------------- businesses
    for (const [bid, tenantId] of [[BIZ.babli, TENANT.babli], [BIZ.acme, TENANT.acme]]) {
      set(`Businesses/${bid}`, businessDoc(bid, tenantId));
      set(bp(bid, 'Public/profile'), publicProfile(bid));
      set(bp(bid, 'Settings/store'), {
        shippingFee: 99, freeShippingAbove: null, contactEmail: `help@${bid}.example`, contactPhone: '',
        updatedAt: T0, updatedBy: UID.sa,
      });
      set(bp(bid, 'Integrations/cod'), codIntegration());
      set(bp(bid, 'Integrations/razorpay'), {
        providerId: 'razorpay', allowed: false, keysManagedBy: 'superAdmin', enabled: false, settings: {},
        status: 'off', updatedAt: T0, updatedBy: UID.sa,
      });
      set(bp(bid, 'Categories/men'), { categoryId: 'men', title: 'Men', image: 'https://picsum.photos/seed/men/600/600' });
      set(bp(bid, 'AmcPeriods/p2026'), {
        startDate: '2026-04-01', endDate: '2027-03-31', amount: 12000, paidAmount: 12000, paymentStatus: 'paid',
        notes: '', paymentLinkUrl: '', createdAt: T0, createdBy: UID.sa, updatedAt: T0, updatedBy: UID.sa,
      });
      set(bp(bid, 'AmcPayments/pay1'), {
        periodId: 'p2026', amount: 12000, mode: 'bank', reference: 'NEFT 123', receivedAt: T0,
        receiptNo: 'AMC/26-27/0004', recordedBy: UID.sa, createdAt: T0,
      });
      set(bp(bid, 'AuditLog/a1'), { ...auditEntry(UID.sa, 'superAdmin', { businessId: bid }), createdAt: T0 });
      set(bp(bid, 'OrderAudits/x1'), { userId: 'someone', match: true });
      set(bp(bid, 'Stats/summary'), { userCount: 3, orderCount: 7, salesTotal: 1000, updatedAt: T0 });
    }

    // ---------------------------------------------------------- babli users
    set(B(`Users/${UID.alice}`), signupDoc(UID.alice));
    set(B(`Users/${UID.bob}`), signupDoc(UID.bob, { gender: 2, age: '25-34' }));
    set(B(`Users/${UID.rita}`), { ...signupDoc(UID.rita), accountStatus: 'restricted' });
    set(B(`Users/${UID.dave}`), { ...signupDoc(UID.dave), accountStatus: 'disabled' });
    set(B(`Users/${UID.zed}`), { userId: UID.zed, accountStatus: 'deleted', deletedAt: Timestamp.now() });
    set(B(`Users/${UID.legacy}`), { ...signupDoc(UID.legacy), gender: null, age: null });
    set(B(`Users/${UID.admin}`), { ...signupDoc(UID.admin), role: 'admin' });
    set(B(`Users/${UID.admin2}`), { ...signupDoc(UID.admin2), role: 'admin' });
    set(B(`Users/${UID.claimOnly}`), signupDoc(UID.claimOnly));
    set(B(`Users/${UID.roleOnly}`), { ...signupDoc(UID.roleOnly), role: 'admin' });
    set(B(`Users/${UID.newbie}`), signupDoc(UID.newbie));
    set(B(`Users/${UID.sa}`), signupDoc(UID.sa));    // the Super Admin also shops at Babli (same pool)

    set(B(`Admins/${UID.admin}`), { uid: UID.admin, email: `${UID.admin}@example.com`, name: 'Admin One', keyId: keyHash('OLD1-OLD1-OLD1-OLD1'), activatedAt: T0, status: 'active' });
    set(B(`Admins/${UID.admin2}`), { uid: UID.admin2, email: `${UID.admin2}@example.com`, name: 'Admin Two', keyId: keyHash(KEYS.used), activatedAt: T0, status: 'active' });
    set(B(`Admins/${UID.roleOnly}`), { uid: UID.roleOnly, email: `${UID.roleOnly}@example.com`, name: 'Role Only', keyId: keyHash('OLD2-OLD2-OLD2-OLD2'), activatedAt: T0, status: 'active' });

    set(B(`AdminKeys/${keyHash(KEYS.valid)}`), adminKeyDoc(KEYS.valid));
    set(B(`AdminKeys/${keyHash(KEYS.bound)}`), adminKeyDoc(KEYS.bound, { boundEmail: `${UID.newbie}@example.com` }));
    set(B(`AdminKeys/${keyHash(KEYS.used)}`), adminKeyDoc(KEYS.used, { status: 'used', usedBy: UID.admin2, usedAt: T0, proof: normaliseKey(KEYS.used) }));
    set(B(`AdminKeys/${keyHash(KEYS.expired)}`), adminKeyDoc(KEYS.expired, { expiresAt: PAST }));
    set(B(`AdminKeys/${keyHash(KEYS.revoked)}`), adminKeyDoc(KEYS.revoked, { status: 'revoked', revokedAt: T0, revokedBy: UID.sa }));

    set(B('Categories/women'), { categoryId: 'women', title: 'Women', image: 'https://picsum.photos/seed/women/600/600' });

    // p1: seeded legacy shape; p2: admin-created; p3: archived, out of stock.
    set(B('Products/p1'), seededProduct('p1'));
    set(B('Products/p2'), {
      ...productMap('p2', { title: 'Denim Jacket', categoryId: 'men', stock: 3, description: 'Blue denim' }),
      updatedAt: Timestamp.fromDate(new Date('2026-10-19T08:00:00Z')),
      updatedBy: UID.admin,
    });
    set(B('Products/p3'), {
      ...productMap('p3', { title: 'Summer Dress', categoryId: 'women', gender: 2, stock: 0, archived: true, salesNumber: 5 }),
      updatedAt: Timestamp.fromDate(new Date('2026-10-19T08:00:00Z')),
      updatedBy: UID.admin,
    });

    set(B(`Users/${UID.alice}/Cart/cartLine1`), cartItem());
    set(B(`Users/${UID.alice}/Cart/cartLine2`), cartItem({ productId: 'p2', productQuantity: 1 }));
    set(B(`Users/${UID.rita}/Cart/ritaLine`), cartItem());
    set(B(`Users/${UID.dave}/Cart/daveLine`), cartItem());
    set(B(`Users/${UID.bob}/Cart/bobLine`), cartItem());

    set(B(`Users/${UID.alice}/Favorites/fav1`), favoriteSnapshot('p1'));
    set(B(`Users/${UID.bob}/Favorites/favBob`), favoriteSnapshot('p2'));
    set(B(`Users/${UID.dave}/Favorites/favDave`), favoriteSnapshot('p1'));

    set(B(`Orders/${ORDER.placed}`), migratedOrder(UID.alice));
    set(B(`Orders/${ORDER.shortId}`), migratedOrder(UID.alice));
    set(B(`Orders/${ORDER.confirmed}`), stagedOrder(ORDER.confirmed, 'confirmed'));
    set(B(`Orders/${ORDER.shipped}`), stagedOrder(ORDER.shipped, 'shipped'));
    set(B(`Orders/${ORDER.delivered}`), stagedOrder(ORDER.delivered, 'delivered'));
    set(B(`Orders/${ORDER.cancelled}`), stagedOrder(ORDER.cancelled, 'cancelled', 'confirmed'));
    set(B(`Orders/${ORDER.bob}`), migratedOrder(UID.bob));

    // ---------------------------------------------------------- acme
    const A = (rel) => bp(BIZ.acme, rel);
    set(A(`Users/${UID.carol}`), signupDoc(UID.carol));
    set(A(`Users/${UID.acmeAdmin}`), { ...signupDoc(UID.acmeAdmin), role: 'admin' });
    set(A(`Users/${UID.acmeNewbie}`), signupDoc(UID.acmeNewbie));
    set(A(`Admins/${UID.acmeAdmin}`), { uid: UID.acmeAdmin, email: `${UID.acmeAdmin}@example.com`, name: 'Acme Admin', keyId: keyHash('OLD3-OLD3-OLD3-OLD3'), activatedAt: T0, status: 'active' });
    set(A(`AdminKeys/${keyHash(KEYS.acme)}`), adminKeyDoc(KEYS.acme));
    set(A('Products/p1'), { ...productMap('p1', { title: 'Acme Widget' }), updatedAt: T0, updatedBy: UID.acmeAdmin });
    set(A(`Users/${UID.carol}/Cart/carolLine`), cartItem());
    set(A(`Users/${UID.carol}/Favorites/favCarol`), favoriteSnapshot('p1'));
    set(A(`Orders/${ORDER.carol}`), { ...stagedOrder(ORDER.carol, 'confirmed'), userId: UID.carol, businessId: BIZ.acme, updatedBy: UID.acmeAdmin });

    // ---------------------------------------------------------- legacy root (read-only)
    set(`Users/${UID.oldClaim}`, { ...signupDoc(UID.oldClaim), role: 'admin' });
    set(`Users/${UID.alice}`, signupDoc(UID.alice));
    set(`Users/${UID.alice}/Cart/cartLine1`, cartItem());
    set(`Users/${UID.alice}/Favorites/fav1`, favoriteSnapshot('p1'));
    set(`Users/${UID.alice}/Orders/${ORDER.placed}`, orderFields());
    set('Products/p1', seededProduct('p1'));
    set('Categories/men', { categoryId: 'men', title: 'Men', image: 'https://picsum.photos/seed/men/600/600' });
    set('Banners/b1', { bannerId: 'b1', title: 'Old', subtitle: '', buttonText: '', image: 'https://picsum.photos/seed/b1/1200/540', categoryId: '', active: true, order: 0 });
    set(`OrderAudits/${ORDER.placed}`, { userId: UID.alice, match: true });
    set('AdminAuditLog/entry1', { action: 'setUserAccountStatus', by: UID.admin });

    await batch.commit();
  });
}
