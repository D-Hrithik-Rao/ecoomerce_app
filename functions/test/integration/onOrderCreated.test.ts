import assert from 'node:assert/strict';
import path from 'node:path';
import { after, before, describe, it } from 'node:test';

import { Timestamp, type DocumentReference, type DocumentSnapshot } from 'firebase-admin/firestore';

import {
  admin,
  closeAdmin,
  createAccount,
  createAdmin,
  double,
  FUNCTIONS_DIR,
  loadFirestoreRules,
  resetEmulators,
  restCreate,
  restUpdateWithServerTime,
  signIn,
  waitFor,
  type TestAccount,
} from './emulator';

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

/** Exactly the five fields checkout writes (OrderRegistrationReq.toMap). */
function checkoutOrder(products: Record<string, unknown>[], totalPrice: number) {
  return {
    products,
    createdDate: '2026-10-20 10:00:00.000',
    itemCount: products.length,
    totalPrice,
    shippingAddress: '12 MG Road, Pune',
  };
}

async function waitForStamp(ref: DocumentReference): Promise<DocumentSnapshot> {
  return waitFor(async () => {
    const snapshot = await ref.get();
    return snapshot.get('createdAt') instanceof Timestamp ? snapshot : undefined;
  }, `onOrderCreated to stamp ${ref.path}`);
}

async function waitForAudit(id: string): Promise<Record<string, unknown>> {
  return waitFor(async () => (await admin().db.collection('OrderAudits').doc(id).get()).data(), `OrderAudits/${id}`);
}

describe('onOrderCreated on the emulators', () => {
  let customer: TestAccount;

  before(async () => {
    await resetEmulators();
    customer = await createAccount({ name: 'Shopper' });
    const products = admin().db.collection('Products');
    await products.doc('dress').set({ productId: 'dress', title: 'Dress', price: 100, discountedPrice: 80, archived: false });
    await products.doc('shirt').set({ productId: 'shirt', title: 'Shirt', price: 50, discountedPrice: 0 });
    await products.doc('old').set({ productId: 'old', title: 'Old', price: 30, discountedPrice: 0, archived: true });
  });

  after(closeAdmin);

  it('stamps code, status, the initial timeline, userId and createdAt, and leaves the checkout fields alone', async () => {
    const ref = admin().db.collection('Users').doc(customer.uid).collection('Orders').doc();
    const order = checkoutOrder([line('dress', 2, 160, 100), line('shirt', 1, 50, 50)], 210);
    await ref.set(order);

    const stamped = await waitForStamp(ref);
    const data = stamped.data() ?? {};
    assert.equal(data.code, ref.id.substring(0, 8).toUpperCase());
    assert.equal(data.status, 'placed');
    assert.equal(data.userId, customer.uid);
    const timeline = data.orderStatus as { title: string; done: boolean; createdDate: Timestamp }[];
    assert.deepEqual(timeline.map((step) => step.title), ['Order Placed', 'Order Confirmed', 'Shipped', 'Delivered']);
    assert.deepEqual(timeline.map((step) => step.done), [true, false, false, false]);
    for (const step of timeline) {
      assert.ok(step.createdDate instanceof Timestamp);
      assert.equal(step.createdDate.isEqual(timeline[0].createdDate), true);
      assert.deepEqual(Object.keys(step).sort(), ['createdDate', 'done', 'title']);
    }
    for (const [key, value] of Object.entries(order)) assert.deepEqual(data[key], value, key);
    assert.deepEqual(Object.keys(data).sort(),
      ['code', 'createdAt', 'createdDate', 'itemCount', 'orderStatus', 'products', 'shippingAddress', 'status', 'totalPrice', 'userId']);

    // The price check goes to OrderAudits/{orderId}, not onto the customer's order.
    const audit = await waitForAudit(ref.id);
    assert.ok(audit.checkedAt instanceof Timestamp);
    assert.deepEqual({ ...audit, checkedAt: 'ts' }, {
      userId: customer.uid,
      orderId: ref.id,
      orderPath: `Users/${customer.uid}/Orders/${ref.id}`,
      recordedTotal: 210,
      expectedSubtotal: 210,
      matches: true,
      issues: [],
      lineCount: 2,
      checkedAt: 'ts',
    });
  });

  it('records list-price totals, missing, archived and unsafe products in the audit', async () => {
    const ref = admin().db.collection('Users').doc(customer.uid).collection('Orders').doc();
    await ref.set(checkoutOrder([
      line('dress', 2, 200, 100), // list price x 2 instead of the discounted 80 x 2
      line('ghost', 1, 10, 10),
      line('old', 1, 30, 30),
      line('bad id!', 1, 5, 5),
    ], 245));

    const audit = await waitForAudit(ref.id);
    assert.equal(audit.matches, false);
    assert.equal(audit.recordedTotal, 245);
    assert.equal(audit.expectedSubtotal, null);
    assert.deepEqual(audit.issues, [
      { type: 'line-total-mismatch', line: 0, productId: 'dress', expected: 160, recorded: 200 },
      { type: 'product-missing', line: 1, productId: 'ghost' },
      { type: 'product-archived', line: 2, productId: 'old' },
      { type: 'invalid-product-id', line: 3, productId: 'bad id!' },
    ]);
    const order = (await waitForStamp(ref)).data() ?? {};
    for (const key of ['matches', 'issues', 'expectedSubtotal', 'recordedTotal']) {
      assert.equal(key in order, false, `the customer-readable order must not contain ${key}`);
    }
  });

  it('never overwrites fields an admin wrote before the trigger ran', async () => {
    const ref = admin().db.collection('Users').doc(customer.uid).collection('Orders').doc();
    const adminTimeline = [
      { title: 'Order Placed', done: true, createdDate: Timestamp.fromMillis(1_700_000_000_000) },
      { title: 'Order Confirmed', done: true, createdDate: Timestamp.fromMillis(1_700_000_100_000) },
    ];
    await ref.set({ ...checkoutOrder([line('shirt', 1, 50, 50)], 50), status: 'confirmed', orderStatus: adminTimeline, code: 'KEEPME12' });

    const data = (await waitForStamp(ref)).data() ?? {};
    assert.equal(data.status, 'confirmed');
    assert.equal(data.code, 'KEEPME12');
    assert.deepEqual(data.orderStatus, adminTimeline);
    assert.equal(data.userId, customer.uid);
  });

  it('stamps an order id shorter than 8 characters with the whole id upper-cased', async () => {
    const ref = admin().db.collection('Users').doc(customer.uid).collection('Orders').doc('ab1x');
    await ref.set(checkoutOrder([line('shirt', 1, 50, 50)], 50));
    assert.equal((await waitForStamp(ref)).get('code'), 'AB1X');
  });

  it('works with the production rules: customer checkout over REST, then an admin stage update', async () => {
    await loadFirestoreRules(path.join(FUNCTIONS_DIR, '..', 'firestore.rules'));
    const buyer = await createAccount({ name: 'Buyer' });
    const storeAdmin = await createAdmin('StoreAdmin');
    const buyerToken = await signIn(buyer);
    const adminToken = await signIn(storeAdmin);
    const orderId = 'restOrder0001';
    const orderPath = `Users/${buyer.uid}/Orders/${orderId}`;

    // Checkout as the Flutter app sends it (Dart doubles for prices).
    const created = await restCreate(buyerToken, `Users/${buyer.uid}/Orders`, orderId, {
      products: [{ ...line('dress', 1, 80, 100), productPrice: double(100), totalPrice: double(80) }],
      createdDate: '2026-10-20 10:00:00.000000',
      itemCount: 1,
      totalPrice: double(80),
      shippingAddress: '',
    });
    assert.equal(created.status, 200, `customer checkout refused by the rules: ${created.body}`);

    const ref = admin().db.doc(orderPath);
    const stamped = (await waitForStamp(ref)).data() ?? {};
    assert.equal(stamped.code, 'RESTORDE');
    assert.equal((await waitForAudit(orderId)).matches, true);

    // The admin dashboard's stage update (placed -> confirmed) on the stamped order.
    const placedAt = (stamped.orderStatus as { createdDate: Timestamp }[])[0].createdDate.toDate();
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
    const after = (await ref.get()).data() ?? {};
    assert.equal(after.status, 'confirmed');
    assert.equal(after.code, 'RESTORDE');
    assert.equal(after.updatedBy, storeAdmin.uid);
  });
});
