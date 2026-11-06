import assert from 'node:assert/strict';
import path from 'node:path';
import { after, before, describe, it } from 'node:test';

import { Timestamp, type DocumentReference, type DocumentSnapshot } from 'firebase-admin/firestore';

import {
  admin,
  BABLI,
  closeAdmin,
  createAccount,
  createAdmin,
  createBusiness,
  double,
  FUNCTIONS_DIR,
  loadFirestoreRules,
  resetEmulators,
  restCreateWithServerTime,
  restUpdateWithServerTime,
  signIn,
  sleep,
  waitFor,
  type TestAccount,
} from './emulator';

const ORDERS = `Businesses/${BABLI}/Orders`;
const TITLES = ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered'];

/** A cart line as checkout writes it (ProductOrderedModel.toMap). */
function line(productId: string, quantity: number, totalPrice: number, productPrice: number) {
  return {
    productId,
    productTitle: `Product ${productId}`,
    productQuantity: quantity,
    productColor: 'Red',
    productSize: 'M',
    productPrice,
    totalPrice,
    productImage: 'https://example.invalid/image.png',
    createdDate: '2026-10-20 10:00:00.000',
    id: `cart-${productId}`,
  };
}

/** Today's five checkout fields (OrderRegistrationReq.toMap) without the v1 keys. */
function legacyOrder(products: Record<string, unknown>[], totalPrice: number) {
  return {
    products,
    createdDate: '2026-10-20 10:00:00.000',
    itemCount: products.length,
    totalPrice,
    shippingAddress: '12 MG Road, Pune',
  };
}

/** The v1 order as checkout writes it (14 keys, spec §0.1), already stamped by the client. */
function v1Order(orderId: string, userId: string, products: Record<string, unknown>[], totalPrice: number, placedAt: Date | Timestamp) {
  return {
    ...legacyOrder(products, totalPrice),
    userId,
    businessId: BABLI,
    paymentMethod: 'cod',
    shippingFee: 99,
    codCharge: 0,
    code: orderId.substring(0, 8).toUpperCase(),
    status: 'placed',
    orderStatus: TITLES.map((title, index) => ({ title, done: index === 0, createdDate: placedAt })),
  };
}

async function waitForStamp(ref: DocumentReference): Promise<DocumentSnapshot> {
  return waitFor(async () => {
    const snapshot = await ref.get();
    return snapshot.get('createdAt') instanceof Timestamp ? snapshot : undefined;
  }, `onOrderCreated to stamp ${ref.path}`);
}

async function waitForAudit(id: string): Promise<Record<string, unknown>> {
  return waitFor(async () => (await admin().db.doc(`Businesses/${BABLI}/OrderAudits/${id}`).get()).data(),
    `Businesses/${BABLI}/OrderAudits/${id}`);
}

describe('onOrderCreated on the emulators (Businesses/{bid}/Orders)', () => {
  let customer: TestAccount;

  before(async () => {
    await resetEmulators();
    await createBusiness(BABLI, '');
    customer = await createAccount({ name: 'Shopper' });
    const products = admin().db.collection(`Businesses/${BABLI}/Products`);
    await products.doc('dress').set({ productId: 'dress', title: 'Dress', price: 100, discountedPrice: 80, archived: false });
    await products.doc('shirt').set({ productId: 'shirt', title: 'Shirt', price: 50, discountedPrice: 0 });
    await products.doc('old').set({ productId: 'old', title: 'Old', price: 30, discountedPrice: 0, archived: true });
    // A legacy root catalog with other prices must be ignored.
    await admin().db.doc('Products/dress').set({ productId: 'dress', title: 'Dress', price: 1, discountedPrice: 0 });
  });

  after(closeAdmin);

  it('leaves a client-stamped v1 order unchanged and audits it against the business catalog', async () => {
    const ref = admin().db.collection(ORDERS).doc();
    const order = { ...v1Order(ref.id, customer.uid, [line('dress', 2, 160, 100), line('shirt', 1, 50, 50)], 210, Timestamp.now()), createdAt: Timestamp.now() };
    await ref.set(order);

    // The price check goes to Businesses/{bid}/OrderAudits/{orderId}, not onto the shopper's order.
    const audit = await waitForAudit(ref.id);
    assert.ok(audit.checkedAt instanceof Timestamp);
    assert.deepEqual({ ...audit, checkedAt: 'ts' }, {
      businessId: BABLI,
      userId: customer.uid,
      orderId: ref.id,
      orderPath: `${ORDERS}/${ref.id}`,
      recordedTotal: 210,
      expectedSubtotal: 210,
      matches: true,
      issues: [],
      lineCount: 2,
      checkedAt: 'ts',
    });
    const stored = await ref.get();
    assert.deepEqual(stored.data(), order, 'nothing was stamped onto an already stamped order');
    assert.equal(stored.updateTime?.isEqual(stored.createTime!), true, 'the order was never rewritten');
    assert.equal((await admin().db.doc(`OrderAudits/${ref.id}`).get()).exists, false, 'no legacy audit');
  });

  it('records list-price totals, missing, archived and unsafe products in the audit', async () => {
    const ref = admin().db.collection(ORDERS).doc();
    await ref.set(legacyOrder([
      line('dress', 2, 200, 100), // list price x 2 instead of the discounted 80 x 2
      line('ghost', 1, 10, 10),
      line('old', 1, 30, 30),
      line('bad id!', 1, 5, 5),
    ], 245));

    const audit = await waitForAudit(ref.id);
    assert.equal(audit.matches, false);
    assert.equal(audit.recordedTotal, 245);
    assert.equal(audit.expectedSubtotal, null);
    assert.equal(audit.userId, null, 'an order without userId has no owner in the audit');
    assert.deepEqual(audit.issues, [
      { type: 'line-total-mismatch', line: 0, productId: 'dress', expected: 160, recorded: 200 },
      { type: 'product-missing', line: 1, productId: 'ghost' },
      { type: 'product-archived', line: 2, productId: 'old' },
      { type: 'invalid-product-id', line: 3, productId: 'bad id!' },
    ]);
    const order = (await waitForStamp(ref)).data() ?? {};
    for (const key of ['matches', 'issues', 'expectedSubtotal', 'recordedTotal']) {
      assert.equal(key in order, false, `the shopper-readable order must not contain ${key}`);
    }
  });

  it('fills the backend fields an order without them lacks (code, status, timeline, businessId, createdAt), never userId', async () => {
    const ref = admin().db.collection(ORDERS).doc();
    const order = legacyOrder([line('shirt', 1, 50, 50)], 50);
    await ref.set(order);

    const data = (await waitForStamp(ref)).data() ?? {};
    assert.equal(data.code, ref.id.substring(0, 8).toUpperCase());
    assert.equal(data.status, 'placed');
    assert.equal(data.businessId, BABLI);
    assert.equal('userId' in data, false);
    const timeline = data.orderStatus as { title: string; done: boolean; createdDate: Timestamp }[];
    assert.deepEqual(timeline.map((step) => step.title), TITLES);
    assert.deepEqual(timeline.map((step) => step.done), [true, false, false, false]);
    for (const step of timeline) {
      assert.ok(step.createdDate instanceof Timestamp);
      assert.deepEqual(Object.keys(step).sort(), ['createdDate', 'done', 'title']);
    }
    for (const [key, value] of Object.entries(order)) assert.deepEqual(data[key], value, key);
  });

  it('never overwrites fields an admin wrote before the trigger ran', async () => {
    const ref = admin().db.collection(ORDERS).doc();
    const adminTimeline = [
      { title: 'Order Placed', done: true, createdDate: Timestamp.fromMillis(1_700_000_000_000) },
      { title: 'Order Confirmed', done: true, createdDate: Timestamp.fromMillis(1_700_000_100_000) },
    ];
    await ref.set({ ...legacyOrder([line('shirt', 1, 50, 50)], 50), userId: customer.uid, status: 'confirmed', orderStatus: adminTimeline, code: 'KEEPME12' });

    const data = (await waitForStamp(ref)).data() ?? {};
    assert.equal(data.status, 'confirmed');
    assert.equal(data.code, 'KEEPME12');
    assert.deepEqual(data.orderStatus, adminTimeline);
    assert.equal(data.userId, customer.uid);
  });

  it('ignores orders outside Businesses/{bid}/Orders (the legacy Users/{uid}/Orders path)', async () => {
    const ref = admin().db.doc(`Users/${customer.uid}/Orders/legacyOrder1`);
    await ref.set(legacyOrder([line('shirt', 1, 50, 50)], 50));
    await sleep(3000);
    assert.equal((await ref.get()).get('code'), undefined);
    assert.equal((await admin().db.doc('OrderAudits/legacyOrder1').get()).exists, false);
    assert.equal((await admin().db.doc(`Businesses/${BABLI}/OrderAudits/legacyOrder1`).get()).exists, false);
  });

  it('works with the production rules: shopper checkout over REST (14 keys), then an admin stage update', async () => {
    await loadFirestoreRules(path.join(FUNCTIONS_DIR, '..', 'firestore.rules'));
    await admin().db.doc(`Businesses/${BABLI}/Integrations/cod`).set({
      providerId: 'cod', allowed: true, enabled: true, keysManagedBy: 'admin', settings: { extraCharge: 0, maxOrderValue: null }, status: 'on',
    });
    const buyer = await createAccount({ name: 'Buyer' });
    const storeAdmin = await createAdmin('StoreAdmin');
    const buyerToken = await signIn(buyer);
    const adminToken = await signIn(storeAdmin);
    const orderId = 'restOrder0001';
    const orderPath = `${ORDERS}/${orderId}`;

    // Checkout as the Flutter app sends it (Dart doubles for prices, device timestamps in the timeline).
    const placedAt = new Date();
    const created = await restCreateWithServerTime(buyerToken, orderPath, {
      ...v1Order(orderId, buyer.uid, [{ ...line('dress', 1, 80, 100), productPrice: double(100), totalPrice: double(80) }], 80, placedAt),
      createdDate: '2026-10-20 10:00:00.000000',
      totalPrice: double(80),
      shippingFee: double(99),
      codCharge: double(0),
      shippingAddress: '',
    }, 'createdAt');
    assert.equal(created.status, 200, `shopper checkout refused by the rules: ${created.body}`);

    const ref = admin().db.doc(orderPath);
    assert.equal((await waitForAudit(orderId)).matches, true);
    const stored = (await ref.get()).data() ?? {};
    assert.equal(stored.code, 'RESTORDE');
    assert.ok(stored.createdAt instanceof Timestamp);

    // The admin dashboard's stage update (placed -> confirmed).
    const now = new Date();
    const updated = await restUpdateWithServerTime(adminToken, orderPath, {
      status: 'confirmed',
      orderStatus: [
        { title: 'Order Placed', done: true, createdDate: placedAt },
        { title: 'Order Confirmed', done: true, createdDate: now },
        { title: 'Shipped', done: false, createdDate: placedAt },
        { title: 'Delivered', done: false, createdDate: placedAt },
      ],
      updatedBy: storeAdmin.uid,
    }, 'updatedAt');
    assert.equal(updated.status, 200, `admin stage update refused by the rules: ${updated.body}`);
    const afterUpdate = (await ref.get()).data() ?? {};
    assert.equal(afterUpdate.status, 'confirmed');
    assert.equal(afterUpdate.code, 'RESTORDE');
    assert.equal(afterUpdate.updatedBy, storeAdmin.uid);
  });
});
