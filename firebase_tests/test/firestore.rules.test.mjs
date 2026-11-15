// Emulator tests for ../firestore.rules: the single-store cases, rebased onto
// the business paths of Babli (Businesses/babli/..., tenantId '').
//
// "allows" tests replay the exact payloads the Flutter shopper app and the
// admin dashboard send; "denies" tests are the abuse cases the rules exist for.
// The multi-business cases (isolation matrix, key activation, locks,
// integrations, AMC, platform documents, legacy paths) are in
// firestore.platform.test.mjs.
// Run with `npm test` (starts and stops the emulators) from firebase_tests/.
//
// Spark mode: roles come from documents and custom claims are ignored, so the
// admin actors carry no claims, a claim-only user is NOT an admin, and a user
// with role 'admin' but no claim IS one.

import assert from 'node:assert/strict';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  addDoc,
  collection,
  collectionGroup,
  deleteDoc,
  deleteField,
  doc,
  getCountFromServer,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import {
  ADMIN_CLAIMS,
  B,
  NEW_IN_SINCE,
  ORDER,
  UID,
  cartItem,
  codeFromOrderId,
  createTestEnv,
  favoriteSnapshot,
  initialTimeline,
  largestProduct,
  newOrder,
  orderLine,
  productMap,
  seed,
  signupDoc,
  skuFor,
  stageUpdate,
  stamp,
  timelineFor,
  tokenFor,
} from './helpers.mjs';
import {
  dartCartFields,
  dartOrderFields,
  dartProductFields,
  expectRestAllowed,
  expectRestDenied,
  restBatch,
  restWrite,
  restWriteOf,
  toRestFields,
  v,
} from './rest.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

describe('firestore.rules (Babli store, business paths)', function () {
  let testEnv;
  const db = {};

  before(async function () {
    testEnv = await createTestEnv({ firestore: true });
    db.anon = testEnv.unauthenticatedContext().firestore();
    for (const name of ['alice', 'bob', 'rita', 'dave', 'zed', 'nora', 'legacy', 'roleOnly', 'admin', 'admin2']) {
      db[name] = testEnv.authenticatedContext(UID[name], tokenFor(UID[name])).firestore();
    }
    db.claimOnly = testEnv.authenticatedContext(UID.claimOnly, tokenFor(UID.claimOnly, { claims: ADMIN_CLAIMS })).firestore();
    db.noEmail = testEnv.authenticatedContext('noEmailUser').firestore();
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    await testEnv.clearFirestore();
    await seed(testEnv);
  });

  const userRef = (fs, uid) => doc(fs, B(`Users/${uid}`));
  const orderRef = (fs, orderId) => doc(fs, B(`Orders/${orderId}`));
  const ordersOf = (fs) => collection(fs, B('Orders'));

  /** Checkout as the app does it: an auto id, then the order with its code. */
  function placeOrder(fs, uid, overrides = {}) {
    const ref = doc(ordersOf(fs));
    return setDoc(ref, newOrder(ref.id, uid, overrides));
  }

  // ===========================================================================
  describe('Users: shopper signup and profile', function () {
    it('allows signup with the exact app payload (gender 1, age "", image null)', async function () {
      await allowed(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora)));
    });

    it('allows signup with gender 2 and an age range from Ages', async function () {
      await allowed(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { gender: 2, age: '25-34' })));
    });

    it('allows signup without the image key', async function () {
      const { image, ...withoutImage } = signupDoc(UID.nora);
      await allowed(setDoc(userRef(db.nora, UID.nora), withoutImage));
    });

    it('denies signup that sets role: admin (self-escalation)', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), { ...signupDoc(UID.nora), role: 'admin' }));
    });

    it('denies signup that sets accountStatus', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), { ...signupDoc(UID.nora), accountStatus: 'active' }));
    });

    it('denies signup for another uid', async function () {
      await denied(setDoc(userRef(db.nora, 'newcomer'), signupDoc('newcomer')));
    });

    it('denies signup whose userId is not the signed-in uid', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { userId: UID.alice })));
    });

    it('denies signup with gender as a string', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { gender: '1' })));
    });

    it('denies signup with an extra field', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), { ...signupDoc(UID.nora), phone: '+91 99999 99999' }));
    });

    it('allows signup when the profile email differs from the sign-in email only in letter case', async function () {
      await allowed(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { email: `${UID.nora.toUpperCase()}@Example.COM` })));
    });

    it('denies signup with a profile email that is not the sign-in email (impersonation)', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { email: 'owner@babli.example' })));
    });

    it('denies signup from an account without an email in its token', async function () {
      await denied(setDoc(userRef(db.noEmail, 'noEmailUser'), signupDoc('noEmailUser')));
    });

    it('denies signup with an image URL (could track admins)', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { image: 'https://tracker.example/p.gif' })));
    });

    it('denies a profile write from a visitor who is not signed in', async function () {
      await denied(setDoc(userRef(db.anon, UID.nora), signupDoc(UID.nora)));
    });

    it('allows a shopper to read their own profile', async function () {
      const snapshot = await allowed(getDoc(userRef(db.alice, UID.alice)));
      assert.equal(snapshot.data().userId, UID.alice);
    });

    it('allows a shopper without a profile document to read the (missing) document', async function () {
      const snapshot = await allowed(getDoc(userRef(db.nora, UID.nora)));
      assert.equal(snapshot.exists(), false);
    });

    it("denies reading another shopper's profile", async function () {
      await denied(getDoc(userRef(db.alice, UID.bob)));
    });

    it('denies a shopper listing Users', async function () {
      await denied(getDocs(collection(db.alice, B('Users'))));
    });

    it('denies a visitor reading a profile', async function () {
      await denied(getDoc(userRef(db.anon, UID.alice)));
    });

    it('allows a shopper to change their own name', async function () {
      await allowed(updateDoc(userRef(db.alice, UID.alice), { firstName: 'Alicia' }));
    });

    it('denies a shopper writing role on their profile', async function () {
      await denied(updateDoc(userRef(db.alice, UID.alice), { role: 'admin' }));
    });

    it('denies a shopper writing accountStatus on their profile', async function () {
      await denied(updateDoc(userRef(db.rita, UID.rita), { accountStatus: 'active' }));
    });

    it('denies a shopper changing their email', async function () {
      await denied(updateDoc(userRef(db.alice, UID.alice), { email: 'other@example.com' }));
    });

    it('denies a shopper changing their image', async function () {
      await denied(updateDoc(userRef(db.alice, UID.alice), { image: 'https://tracker.example/p.gif' }));
    });

    it('denies a disabled shopper editing their profile', async function () {
      await denied(updateDoc(userRef(db.dave, UID.dave), { firstName: 'Dave' }));
    });

    it('denies a deleted shopper re-creating their profile over the tombstone', async function () {
      await denied(setDoc(userRef(db.zed, UID.zed), signupDoc(UID.zed)));
    });

    it('denies a shopper deleting their profile', async function () {
      await denied(deleteDoc(userRef(db.alice, UID.alice)));
    });
  });

  // ===========================================================================
  describe('Users: admin access', function () {
    it('allows an admin to list Users', async function () {
      const snapshot = await allowed(getDocs(collection(db.admin, B('Users'))));
      assert.ok(snapshot.size >= 9);
    });

    it('allows an admin to read any profile', async function () {
      await allowed(getDoc(userRef(db.admin, UID.bob)));
    });

    it('allows an admin count() on Users', async function () {
      await allowed(getCountFromServer(collection(db.admin, B('Users'))));
    });

    it('allows an admin profile edit {firstName, lastName, gender, age, updatedAt, updatedBy}', async function () {
      await allowed(updateDoc(userRef(db.admin, UID.bob), {
        firstName: 'Robert', lastName: 'Brown', gender: 1, age: '35-44', ...stamp(),
      }));
    });

    it('allows an admin profile edit with a subset of the fields', async function () {
      await allowed(updateDoc(userRef(db.admin, UID.bob), { firstName: 'Rob', ...stamp() }));
    });

    for (const [uid, status] of [[UID.alice, 'restricted'], [UID.alice, 'disabled'], [UID.rita, 'active']]) {
      it(`allows an admin to set accountStatus '${status}' (no Cloud Functions on Spark)`, async function () {
        await allowed(updateDoc(userRef(db.admin, uid), { accountStatus: status, ...stamp() }));
      });
    }

    it('allows an admin to set accountStatus with a statusReason', async function () {
      await allowed(updateDoc(userRef(db.admin, UID.bob), {
        accountStatus: 'disabled', statusReason: 'Repeated fake orders', ...stamp(),
      }));
    });

    it('allows an admin to restrict an older profile that has null gender/age', async function () {
      await allowed(updateDoc(userRef(db.admin, UID.legacy), { accountStatus: 'restricted', ...stamp() }));
    });

    it('denies an admin changing their own accountStatus', async function () {
      await denied(updateDoc(userRef(db.admin, UID.admin), { accountStatus: 'disabled', ...stamp() }));
    });

    it("denies an admin changing another admin's accountStatus", async function () {
      await denied(updateDoc(userRef(db.admin, UID.admin2), { accountStatus: 'restricted', ...stamp() }));
    });

    it("denies an admin setting accountStatus 'deleted' (server code only)", async function () {
      await denied(updateDoc(userRef(db.admin, UID.alice), { accountStatus: 'deleted', ...stamp() }));
    });

    it('denies an admin setting an unknown accountStatus', async function () {
      await denied(updateDoc(userRef(db.admin, UID.alice), { accountStatus: 'banned', ...stamp() }));
    });

    it('denies an admin reviving a deleted-account tombstone', async function () {
      await denied(updateDoc(userRef(db.admin, UID.zed), { accountStatus: 'active', ...stamp() }));
    });

    it('denies an admin editing a deleted-account tombstone', async function () {
      await denied(updateDoc(userRef(db.admin, UID.zed), { firstName: 'Zed', ...stamp() }));
    });

    it('denies an admin granting role: admin to a shopper', async function () {
      await denied(updateDoc(userRef(db.admin, UID.bob), { role: 'admin', ...stamp() }));
      await denied(updateDoc(userRef(db.admin, UID.bob), { role: 'admin' }));
    });

    it('denies an admin removing their own role', async function () {
      await denied(updateDoc(userRef(db.admin, UID.admin), { role: deleteField(), ...stamp() }));
    });

    it("denies an admin changing another admin's role", async function () {
      await denied(updateDoc(userRef(db.admin, UID.admin2), { role: 'customer', ...stamp() }));
      await denied(updateDoc(userRef(db.admin, UID.admin2), { role: '' }));
    });

    for (const [field, value] of [['email', 'new@example.com'], ['userId', 'someoneelse'], ['image', 'https://example.com/a.png']]) {
      it(`denies an admin changing ${field}`, async function () {
        await denied(updateDoc(userRef(db.admin, UID.bob), { [field]: value, ...stamp() }));
      });
    }

    it('denies an admin user edit without updatedAt/updatedBy', async function () {
      await denied(updateDoc(userRef(db.admin, UID.bob), { firstName: 'Rob' }));
    });

    it('denies an admin user edit with a device-clock updatedAt', async function () {
      await denied(updateDoc(userRef(db.admin, UID.bob), {
        firstName: 'Rob', updatedAt: Timestamp.now(), updatedBy: UID.admin,
      }));
    });

    it('denies an admin user edit with updatedBy set to someone else', async function () {
      await denied(updateDoc(userRef(db.admin, UID.bob), { firstName: 'Rob', ...stamp(UID.admin2) }));
    });

    it('denies an admin setting gender as a string', async function () {
      await denied(updateDoc(userRef(db.admin, UID.bob), { gender: '2', ...stamp() }));
    });

    it('denies an admin deleting a profile document', async function () {
      await denied(deleteDoc(userRef(db.admin, UID.bob)));
    });

    it('denies a claim-only user (admin:true claim, no role) listing Users', async function () {
      await denied(getDocs(collection(db.claimOnly, B('Users'))));
    });

    it('denies a claim-only user changing accountStatus', async function () {
      await denied(updateDoc(userRef(db.claimOnly, UID.alice), { accountStatus: 'disabled', ...stamp(UID.claimOnly) }));
    });

    it('allows a user with role admin and no claim to list Users (claims are ignored)', async function () {
      await allowed(getDocs(collection(db.roleOnly, B('Users'))));
    });

    it('allows a user with role admin and no claim to change accountStatus', async function () {
      await allowed(updateDoc(userRef(db.roleOnly, UID.alice), { accountStatus: 'disabled', ...stamp(UID.roleOnly) }));
    });
  });

  // ===========================================================================
  describe('Users/{uid}/Cart', function () {
    const cart = (fs, uid = UID.alice) => collection(fs, B(`Users/${uid}/Cart`));

    it('allows adding the exact AddToCartReq payload', async function () {
      await allowed(addDoc(cart(db.alice), cartItem()));
    });

    it('allows whole-number prices (sent as integers)', async function () {
      await allowed(addDoc(cart(db.alice), cartItem({ productPrice: 999, totalPrice: 1398 })));
    });

    it('allows Dart doubles on the wire (doubleValue 999.0)', async function () {
      await expectRestAllowed(restWrite({ uid: UID.alice, path: B(`Users/${UID.alice}/Cart/dartLine`), fields: dartCartFields() }));
    });

    it('allows listing and reading own cart', async function () {
      const snapshot = await allowed(getDocs(cart(db.alice)));
      assert.equal(snapshot.size, 2);
      await allowed(getDoc(doc(db.alice, B(`Users/${UID.alice}/Cart/cartLine1`))));
    });

    it('allows deleting own cart line', async function () {
      await allowed(deleteDoc(doc(db.alice, B(`Users/${UID.alice}/Cart/cartLine1`))));
    });

    it("denies an extra key (e.g. 'id')", async function () {
      await denied(addDoc(cart(db.alice), cartItem({ id: 'cartLine9' })));
    });

    it('denies a missing key', async function () {
      const { createdDate, ...incomplete } = cartItem();
      await denied(addDoc(cart(db.alice), incomplete));
    });

    it('denies productQuantity 0', async function () {
      await denied(addDoc(cart(db.alice), cartItem({ productQuantity: 0 })));
    });

    it('denies productQuantity as a string', async function () {
      await denied(addDoc(cart(db.alice), cartItem({ productQuantity: '1' })));
    });

    it('denies productPrice as a string', async function () {
      await denied(addDoc(cart(db.alice), cartItem({ productPrice: '999' })));
    });

    it('denies updating a cart line', async function () {
      await denied(updateDoc(doc(db.alice, B(`Users/${UID.alice}/Cart/cartLine1`)), { productQuantity: 3 }));
    });

    it("denies reading another shopper's cart", async function () {
      await denied(getDocs(cart(db.alice, UID.bob)));
      await denied(getDoc(doc(db.alice, B(`Users/${UID.bob}/Cart/bobLine`))));
    });

    it("denies writing another shopper's cart", async function () {
      await denied(addDoc(cart(db.alice, UID.bob), cartItem()));
      await denied(deleteDoc(doc(db.alice, B(`Users/${UID.bob}/Cart/bobLine`))));
    });

    it('denies a visitor adding to a cart', async function () {
      await denied(addDoc(cart(db.anon), cartItem()));
    });

    it('allows a restricted shopper to use the cart (add and delete)', async function () {
      await allowed(addDoc(cart(db.rita, UID.rita), cartItem()));
      await allowed(deleteDoc(doc(db.rita, B(`Users/${UID.rita}/Cart/ritaLine`))));
    });

    it('denies a disabled shopper adding to or deleting from the cart', async function () {
      await denied(addDoc(cart(db.dave, UID.dave), cartItem()));
      await denied(deleteDoc(doc(db.dave, B(`Users/${UID.dave}/Cart/daveLine`))));
    });

    it('denies a deleted shopper (tombstone) adding to the cart', async function () {
      await denied(addDoc(cart(db.zed, UID.zed), cartItem()));
    });

    it('allows a shopper without a profile document (missing = active)', async function () {
      await allowed(addDoc(cart(db.nora, UID.nora), cartItem()));
    });

    // Spec 3.2: Cart and Favorites are readable by the user only.
    it("denies an admin listing or reading a shopper's cart (user only)", async function () {
      await denied(getDocs(cart(db.admin)));
      await denied(getDoc(doc(db.admin, B(`Users/${UID.alice}/Cart/cartLine1`))));
    });

    it("denies an admin writing a shopper's cart", async function () {
      await denied(addDoc(cart(db.admin), cartItem()));
    });
  });

  // ===========================================================================
  describe('Users/{uid}/Favorites', function () {
    const favorites = (fs, uid = UID.alice) => collection(fs, B(`Users/${uid}/Favorites`));

    it('allows adding the full product snapshot (stock null)', async function () {
      await allowed(addDoc(favorites(db.alice), favoriteSnapshot('p2')));
    });

    it('allows a snapshot with stock, archived and description set', async function () {
      await allowed(addDoc(favorites(db.alice), favoriteSnapshot('p3', { stock: 4, archived: true, description: 'Light cotton' })));
    });

    it('allows querying own favorites by productId', async function () {
      const snapshot = await allowed(getDocs(query(favorites(db.alice), where('productId', '==', 'p1'))));
      assert.equal(snapshot.size, 1);
    });

    it('allows listing own favorites', async function () {
      await allowed(getDocs(favorites(db.alice)));
    });

    it('allows removing a favorite the way the app does (query, then delete)', async function () {
      const snapshot = await getDocs(query(favorites(db.alice), where('productId', '==', 'p1')));
      await allowed(deleteDoc(snapshot.docs[0].ref));
    });

    it('denies a favorite without productId', async function () {
      const { productId, ...rest } = favoriteSnapshot('p2');
      await denied(addDoc(favorites(db.alice), rest));
    });

    it('denies a favorite with more than 30 fields', async function () {
      const bloated = favoriteSnapshot('p2');
      for (let i = 0; i < 20; i += 1) bloated[`extra${i}`] = i;
      await denied(addDoc(favorites(db.alice), bloated));
    });

    it('denies updating a favorite', async function () {
      await denied(updateDoc(doc(db.alice, B(`Users/${UID.alice}/Favorites/fav1`)), { title: 'Changed' }));
    });

    it("denies reading another shopper's favorites", async function () {
      await denied(getDocs(favorites(db.alice, UID.bob)));
    });

    it('allows a restricted shopper to add a favorite', async function () {
      await allowed(addDoc(favorites(db.rita, UID.rita), favoriteSnapshot('p1')));
    });

    it('denies a disabled shopper adding or removing favorites', async function () {
      await denied(addDoc(favorites(db.dave, UID.dave), favoriteSnapshot('p2')));
      await denied(deleteDoc(doc(db.dave, B(`Users/${UID.dave}/Favorites/favDave`))));
    });

    it('denies a deleted shopper (tombstone) adding a favorite', async function () {
      await denied(addDoc(favorites(db.zed, UID.zed), favoriteSnapshot('p2')));
    });

    it("denies an admin listing or reading a shopper's favorites (user only)", async function () {
      await denied(getDocs(favorites(db.admin)));
      await denied(getDoc(doc(db.admin, B(`Users/${UID.alice}/Favorites/fav1`))));
    });
  });

  // ===========================================================================
  describe('Orders: shopper checkout (Businesses/{bid}/Orders)', function () {
    it('allows the exact 14-key order with a whole-number totalPrice', async function () {
      const lines = [orderLine(1, { totalPrice: 699 }), orderLine(2, { totalPrice: 1398 })];
      const ref = doc(ordersOf(db.alice));
      const order = newOrder(ref.id, UID.alice, { lines });
      assert.equal(order.totalPrice, 2097);
      assert.equal(Object.keys(order).length, 14);
      await allowed(setDoc(ref, order));
    });

    it('allows a fractional totalPrice', async function () {
      await allowed(placeOrder(db.alice, UID.alice));
    });

    it("allows an empty shippingAddress ('')", async function () {
      await allowed(placeOrder(db.alice, UID.alice, { shippingAddress: '' }));
    });

    it('allows a free-shipping order with a COD charge (shippingFee 0, codCharge 40)', async function () {
      await allowed(placeOrder(db.alice, UID.alice, { shippingFee: 0, codCharge: 40 }));
    });

    it('allows Dart doubles on the wire (doubleValue totals, server-time createdAt)', async function () {
      const orderId = 'dartOrder0000000001';
      await expectRestAllowed(restWrite({
        uid: UID.alice, path: B(`Orders/${orderId}`), fields: dartOrderFields(orderId), serverTimeFields: ['createdAt'],
      }));
    });

    it('allows the full checkout: create the order, then delete each cart line', async function () {
      const lines = [orderLine(1, { id: 'cartLine1' }), orderLine(2, { id: 'cartLine2' })];
      await allowed(placeOrder(db.alice, UID.alice, { lines }));
      for (const line of lines) {
        await allowed(deleteDoc(doc(db.alice, B(`Users/${UID.alice}/Cart/${line.id}`))));
      }
    });

    it("allows listing own orders (where userId == uid) and reading one", async function () {
      const snapshot = await allowed(getDocs(query(ordersOf(db.alice), where('userId', '==', UID.alice))));
      assert.ok(snapshot.size >= 6);
      await allowed(getDoc(orderRef(db.alice, ORDER.placed)));
    });

    it("allows the 'my orders' query ordered by createdDate", async function () {
      await allowed(getDocs(query(ordersOf(db.alice), where('userId', '==', UID.alice), orderBy('createdDate', 'desc'))));
    });

    for (const [name, overrides] of [
      ["status 'delivered'", { status: 'delivered' }],
      ['a code not derived from the order id', { code: 'AB3DE5GH' }],
      ['a delivered timeline', { orderStatus: timelineFor('delivered') }],
      ["another shopper's userId", { userId: UID.bob }],
      ['businessId of another business', { businessId: 'acme' }],
      ["paymentMethod 'razorpay'", { paymentMethod: 'razorpay' }],
      ['a negative shippingFee', { shippingFee: -1 }],
      ['shippingFee as a string', { shippingFee: '99' }],
      ['a negative codCharge', { codCharge: -5 }],
      ['a device-clock createdAt', { createdAt: Timestamp.now() }],
      ['an extra field (discount)', { discount: 100 }],
      ['updatedAt/updatedBy stamps', { updatedAt: serverTimestamp(), updatedBy: UID.alice }],
    ]) {
      it(`denies an order with ${name}`, async function () {
        await denied(placeOrder(db.alice, UID.alice, overrides));
      });
    }

    for (const key of ['userId', 'businessId', 'paymentMethod', 'shippingFee', 'codCharge', 'code', 'status', 'orderStatus', 'createdAt']) {
      it(`denies an order without ${key}`, async function () {
        const ref = doc(ordersOf(db.alice));
        const order = newOrder(ref.id, UID.alice);
        delete order[key];
        await denied(setDoc(ref, order));
      });
    }

    it('denies an initial timeline that is not OrderStageFlow.initialTimeline()', async function () {
      const timeline = initialTimeline();
      await denied(placeOrder(db.alice, UID.alice, { orderStatus: timeline.slice(0, 3) }));
      await denied(placeOrder(db.alice, UID.alice, { orderStatus: timeline.map((s) => ({ ...s, done: true })) }));
      await denied(placeOrder(db.alice, UID.alice, { orderStatus: [{ ...timeline[0], title: 'Order Confirmed' }, ...timeline.slice(1)] }));
      await denied(placeOrder(db.alice, UID.alice, { orderStatus: timeline.map((s) => ({ ...s, createdDate: '2026-10-20' })) }));
    });

    it('denies an itemCount that does not match products.length', async function () {
      await denied(placeOrder(db.alice, UID.alice, { itemCount: 3 }));
    });

    it('denies an order with no products', async function () {
      await denied(placeOrder(db.alice, UID.alice, { lines: [], itemCount: 0, totalPrice: 0 }));
    });

    it('denies totalPrice as a string', async function () {
      await denied(placeOrder(db.alice, UID.alice, { totalPrice: '2098.5' }));
    });

    it('denies createdDate as a Timestamp (the app writes a String)', async function () {
      await denied(placeOrder(db.alice, UID.alice, { createdDate: Timestamp.now() }));
    });

    it('denies an order without shippingAddress', async function () {
      const ref = doc(ordersOf(db.alice));
      const { shippingAddress, ...incomplete } = newOrder(ref.id, UID.alice);
      await denied(setDoc(ref, incomplete));
    });

    it('denies a restricted shopper placing an order', async function () {
      await denied(placeOrder(db.rita, UID.rita));
    });

    it('denies a disabled shopper placing an order', async function () {
      await denied(placeOrder(db.dave, UID.dave));
    });

    it('denies a deleted shopper (tombstone) placing an order', async function () {
      await denied(placeOrder(db.zed, UID.zed));
    });

    it('allows a shopper without a profile document to order (missing = active)', async function () {
      await allowed(placeOrder(db.nora, UID.nora));
    });

    it('denies placing an order for another shopper', async function () {
      await denied(placeOrder(db.alice, UID.bob));
    });

    it('denies a visitor placing an order', async function () {
      await denied(placeOrder(db.anon, 'anon'));
    });

    it('denies a shopper updating their own order status', async function () {
      await denied(updateDoc(orderRef(db.alice, ORDER.placed), stageUpdate('cancelled', {
        cancelReason: 'Changed my mind', adminUid: UID.alice,
      })));
    });

    it('denies a shopper changing their own order address', async function () {
      await denied(updateDoc(orderRef(db.alice, ORDER.placed), { shippingAddress: 'Somewhere else' }));
    });

    it('denies a shopper deleting their own order', async function () {
      await denied(deleteDoc(orderRef(db.alice, ORDER.placed)));
    });

    it("denies reading another shopper's orders", async function () {
      await denied(getDoc(orderRef(db.alice, ORDER.bob)));
      await denied(getDocs(query(ordersOf(db.alice), where('userId', '==', UID.bob))));
    });

    it('denies a shopper listing all orders without the userId filter', async function () {
      await denied(getDocs(ordersOf(db.alice)));
    });

    it("denies a shopper's collectionGroup('Orders') query", async function () {
      await denied(getDocs(collectionGroup(db.alice, 'Orders')));
    });

    it("denies a visitor's collectionGroup('Orders') query", async function () {
      await denied(getDocs(collectionGroup(db.anon, 'Orders')));
    });
  });

  // ===========================================================================
  describe('Orders: admin order management', function () {
    it("denies even an admin's collectionGroup('Orders') query (no {path=**} rule)", async function () {
      await denied(getDocs(collectionGroup(db.admin, 'Orders')));
    });

    it('allows an admin to list every order of the business and read one', async function () {
      const snapshot = await allowed(getDocs(ordersOf(db.admin)));
      assert.ok(snapshot.size >= 7);
      await allowed(getDoc(orderRef(db.admin, ORDER.placed)));
    });

    it('allows the admin order queries (by status, newest first, count)', async function () {
      await allowed(getDocs(query(ordersOf(db.admin), where('status', '==', 'confirmed'), orderBy('createdDate', 'desc'))));
      await allowed(getCountFromServer(ordersOf(db.admin)));
    });

    it('allows an admin to move a freshly placed (stamped) order to confirmed', async function () {
      const ref = doc(ordersOf(db.alice));
      await setDoc(ref, newOrder(ref.id, UID.alice));
      await allowed(updateDoc(doc(db.admin, ref.path), stageUpdate('confirmed')));
    });

    it('allows placed (migrated, no status) -> confirmed, adding the code', async function () {
      const code = codeFromOrderId(ORDER.placed);
      assert.equal(code, 'AB3DE5GH');
      await allowed(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed', { code })));
    });

    it('allows placed -> confirmed without sending a code', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed')));
    });

    it('allows placed -> cancelled with a reason (5-step timeline)', async function () {
      const update = stageUpdate('cancelled', { code: codeFromOrderId(ORDER.placed), cancelReason: 'Out of stock' });
      assert.equal(update.orderStatus.length, 5);
      await allowed(updateDoc(orderRef(db.admin, ORDER.placed), update));
    });

    it('allows confirmed -> shipped (order already has a code)', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.confirmed), stageUpdate('shipped', { reached: 'confirmed' })));
    });

    it('allows confirmed -> shipped when the unchanged code is sent again', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.confirmed), stageUpdate('shipped', { code: codeFromOrderId(ORDER.confirmed) })));
    });

    it('allows confirmed -> cancelled with a reason', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.confirmed), stageUpdate('cancelled', {
        reached: 'confirmed', cancelReason: 'Customer asked to cancel',
      })));
    });

    it('allows shipped -> delivered', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.shipped), stageUpdate('delivered')));
    });

    it('allows a timeline of up to 6 steps (the maximum)', async function () {
      const update = stageUpdate('delivered');
      update.orderStatus = [
        ...update.orderStatus,
        { title: 'Out for Delivery', done: true, createdDate: Timestamp.now() },
        { title: 'Review requested', done: false, createdDate: Timestamp.now() },
      ];
      assert.equal(update.orderStatus.length, 6);
      await allowed(updateDoc(orderRef(db.admin, ORDER.shipped), update));
    });

    it('allows the code of an order id shorter than 8 characters (whole id, upper-cased)', async function () {
      await allowed(updateDoc(orderRef(db.admin, ORDER.shortId), stageUpdate('confirmed', { code: 'ABC12' })));
    });

    for (const [name, orderId, next, extra] of [
      ['placed -> shipped', ORDER.placed, 'shipped', {}],
      ['placed -> delivered', ORDER.placed, 'delivered', {}],
      ['delivered -> cancelled', ORDER.delivered, 'cancelled', { cancelReason: 'Late cancel' }],
      ['cancelled -> confirmed', ORDER.cancelled, 'confirmed', {}],
      ['shipped -> cancelled', ORDER.shipped, 'cancelled', { cancelReason: 'Lost' }],
      ['confirmed -> placed (backwards)', ORDER.confirmed, 'placed', {}],
      ['shipped -> shipped (no change)', ORDER.shipped, 'shipped', {}],
    ]) {
      it(`denies ${name}`, async function () {
        await denied(updateDoc(orderRef(db.admin, orderId), stageUpdate(next, extra)));
      });
    }

    it('denies an unknown status value', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), { ...stageUpdate('confirmed'), status: 'refunded' }));
    });

    it('denies cancelling without a reason', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('cancelled')));
    });

    it('denies cancelling with a blank reason', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('cancelled', { cancelReason: '   ' })));
    });

    it('denies a cancel reason longer than 1000 characters', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('cancelled', { cancelReason: 'x'.repeat(1001) })));
    });

    it('denies a cancelReason on an update that does not cancel', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed', { cancelReason: 'Not cancelling' })));
    });

    it('denies a status change that does not rewrite the timeline', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.confirmed), { status: 'shipped', ...stamp() }));
    });

    for (const [field, value] of [
      ['totalPrice', 1],
      ['products', [orderLine(1, { totalPrice: 1 })]],
      ['shippingAddress', 'Changed by admin'],
      ['itemCount', 9],
      ['userId', 'bob'],
      ['shippingFee', 0],
      ['codCharge', 0.5],
    ]) {
      it(`denies an admin changing ${field} along with a valid transition`, async function () {
        await denied(updateDoc(orderRef(db.admin, ORDER.placed), { ...stageUpdate('confirmed'), [field]: value }));
      });
    }

    it('denies overwriting an existing code', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.confirmed), stageUpdate('shipped', { code: 'AAAAAAAA' })));
    });

    it('denies removing an existing code', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.confirmed), stageUpdate('shipped', { code: deleteField() })));
    });

    it('denies a new code that is not derived from the order id', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed', { code: 'ZZZZZZZZ' })));
    });

    it('denies a lower-case code', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed', { code: 'aB3dE5gH' })));
    });

    it('denies a stage update without updatedAt/updatedBy', async function () {
      const { updatedAt, updatedBy, ...unstamped } = stageUpdate('shipped');
      await denied(updateDoc(orderRef(db.admin, ORDER.confirmed), unstamped));
    });

    it('denies a stage update with a device-clock updatedAt', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), { ...stageUpdate('confirmed'), updatedAt: Timestamp.now() }));
    });

    it('denies a stage update with updatedBy set to someone else', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), stageUpdate('confirmed', { adminUid: UID.admin2 })));
    });

    it('denies a stage update without orderStatus', async function () {
      const { orderStatus, ...withoutTimeline } = stageUpdate('confirmed');
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), withoutTimeline));
    });

    it('denies a timeline step whose createdDate is not a Timestamp', async function () {
      const update = stageUpdate('confirmed');
      update.orderStatus[3] = { ...update.orderStatus[3], createdDate: '2026-10-20' };
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), update));
    });

    it('denies a timeline step without done', async function () {
      const update = stageUpdate('confirmed');
      update.orderStatus[1] = { title: update.orderStatus[1].title, createdDate: update.orderStatus[1].createdDate };
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), update));
    });

    it('denies a timeline with more than 6 steps', async function () {
      const update = stageUpdate('confirmed');
      update.orderStatus = [...update.orderStatus, ...update.orderStatus];
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), update));
    });

    it('denies an empty timeline', async function () {
      await denied(updateDoc(orderRef(db.admin, ORDER.placed), { ...stageUpdate('confirmed'), orderStatus: [] }));
    });

    it('denies an admin deleting an order', async function () {
      await denied(deleteDoc(orderRef(db.admin, ORDER.placed)));
    });

    it('denies a claim-only user updating an order', async function () {
      await denied(updateDoc(orderRef(db.claimOnly, ORDER.placed), stageUpdate('confirmed', { adminUid: UID.claimOnly })));
    });

    it("denies a claim-only user's collectionGroup('Orders') query and order list", async function () {
      await denied(getDocs(collectionGroup(db.claimOnly, 'Orders')));
      await denied(getDocs(ordersOf(db.claimOnly)));
    });

    it('allows a role-only admin (no claim) to list orders; denies their collectionGroup query', async function () {
      await allowed(getDocs(ordersOf(db.roleOnly)));
      await denied(getDocs(collectionGroup(db.roleOnly, 'Orders')));
    });
  });

  // ===========================================================================
  describe('Catalog reads (storefront)', function () {
    for (const actor of ['anon', 'alice']) {
      const who = actor === 'anon' ? 'a visitor' : 'a shopper';

      it(`allows ${who} the Top Selling query (salesNumber >= 20)`, async function () {
        const snapshot = await allowed(getDocs(query(collection(db[actor], B('Products')), where('salesNumber', '>=', 20))));
        assert.ok(snapshot.size >= 2);
      });

      it(`allows ${who} the New In query (createdDate >= 2024-07-25)`, async function () {
        await allowed(getDocs(query(collection(db[actor], B('Products')), where('createdDate', '>=', NEW_IN_SINCE))));
      });

      it(`allows ${who} the category query (categoryId == 'men')`, async function () {
        await allowed(getDocs(query(collection(db[actor], B('Products')), where('categoryId', '==', 'men'))));
      });

      it(`allows ${who} the search query (title >= 'D')`, async function () {
        await allowed(getDocs(query(collection(db[actor], B('Products')), where('title', '>=', 'D'))));
      });

      it(`allows ${who} to read all Categories`, async function () {
        const snapshot = await allowed(getDocs(collection(db[actor], B('Categories'))));
        assert.equal(snapshot.size, 2);
      });

      it(`allows ${who} to read Ages`, async function () {
        await allowed(getDocs(collection(db[actor], 'Ages')));
      });
    }
  });

  // ===========================================================================
  describe('Products: admin writes', function () {
    const productRef = (fs, id) => doc(fs, B(`Products/${id}`));

    it('allows creating a product with the full ProductModel map (stock null) + updatedAt/updatedBy', async function () {
      await allowed(setDoc(productRef(db.admin, 'newp'), { ...productMap('newp'), ...stamp() }));
    });

    it('allows creating a product with tracked stock, archived and a description', async function () {
      await allowed(setDoc(productRef(db.admin, 'newp'), {
        ...productMap('newp', { stock: 25, archived: true, description: 'Soft cotton tee' }), ...stamp(),
      }));
    });

    it('allows the largest product the admin app can save (8 colors, 60 sizes, 8 long image links, SKU) and partial updates of it', async function () {
      // Guards Firestore's limit of 1000 evaluated expressions per request.
      await allowed(setDoc(productRef(db.admin, 'bigp'), { ...largestProduct('bigp'), ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'bigp'), { archived: true, ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'bigp'), { stock: null, ...stamp() }));
      await expectRestAllowed(restWrite({
        uid: UID.admin, path: B('Products/bigrest'),
        fields: toRestFields({ ...largestProduct('bigrest'), updatedBy: UID.admin }), serverTimeFields: ['updatedAt'],
      }));
    });

    // -------------------------------------------------------------- SKU

    it('allows creating a product with an SKU of up to 64 characters, letters, digits and - _ . /', async function () {
      await allowed(setDoc(productRef(db.admin, 'sku1'), { ...productMap('sku1', { sku: 'BF-TSHIRT-001' }), ...stamp() }));
      await allowed(setDoc(productRef(db.admin, 'sku2'), { ...productMap('sku2', { sku: 'A'.repeat(64) }), ...stamp() }));
      await allowed(setDoc(productRef(db.admin, 'sku3'), { ...productMap('sku3', { sku: '9_TEE.XL/2-B' }), ...stamp() }));
    });

    for (const [name, sku] of [
      ['without an SKU', undefined],
      ["with SKU ''", ''],
      ['with SKU 123 (not text)', 123],
      ['with SKU null', null],
      ['with a 65-character SKU', 'A'.repeat(65)],
      ['with a lower-case SKU (the app stores it upper case)', 'bf-001'],
      ['with a space in the SKU', 'BF 001'],
      ['with an SKU starting with -', '-BF001'],
      ['with an SKU containing #', 'BF#001'],
    ]) {
      it(`denies creating a product ${name}`, async function () {
        const product = productMap('skubad');
        if (sku === undefined) delete product.sku;
        else product.sku = sku;
        await denied(setDoc(productRef(db.admin, 'skubad'), { ...product, ...stamp() }));
        await expectRestDenied(restWrite({
          uid: UID.admin, path: B('Products/skubad'),
          fields: toRestFields({ ...product, updatedBy: UID.admin }), serverTimeFields: ['updatedAt'],
        }));
      });
    }

    it('allows changing the SKU of a product (editor save and bulk upload update)', async function () {
      await allowed(updateDoc(productRef(db.admin, 'p2'), { sku: 'BF-JACKET-002', ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p2'), { ...productMap('p2', { sku: 'BF-JACKET-003', price: 3499 }), ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p2'), { productId: 'p2', sku: 'BF-JACKET-003', price: 2999, ...stamp() }));
    });

    it('denies clearing an existing SKU: empty, deleted, or a full map without one', async function () {
      await denied(updateDoc(productRef(db.admin, 'p2'), { sku: '', ...stamp() }));
      await denied(updateDoc(productRef(db.admin, 'p2'), { sku: deleteField(), ...stamp() }));
      const { sku, ...withoutSku } = productMap('p2');
      await denied(setDoc(productRef(db.admin, 'p2'), { ...withoutSku, ...stamp() }));
      await denied(updateDoc(productRef(db.admin, 'p2'), { sku: 'bad sku', ...stamp() }));
    });

    it('products created before SKUs existed: archive and stock updates work, an edit adds an SKU that then stays', async function () {
      await allowed(updateDoc(productRef(db.admin, 'p1'), { archived: true, ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p1'), { stock: 5, ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p1'), { stock: null, ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p1'), { ...productMap('p1', { sku: 'BF-CLASSIC' }), ...stamp() }));
      await denied(updateDoc(productRef(db.admin, 'p1'), { sku: '', ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'p1'), { archived: false, ...stamp() }));
    });

    it('denies shoppers changing an SKU', async function () {
      await denied(updateDoc(productRef(db.alice, 'p2'), { sku: 'MINE', ...stamp(UID.alice) }));
    });

    // ------------------------------------------------------- Bulk upload

    it('allows a batch of 50 of the largest products (the bulk upload chunk size)', async function () {
      const batch = writeBatch(db.admin);
      for (let i = 0; i < 50; i++) {
        batch.set(productRef(db.admin, `bulk${i}`), { ...largestProduct(`bulk${i}`), ...stamp() });
      }
      await allowed(batch.commit());
      const count = await getCountFromServer(collection(db.admin, B('Products')));
      assert.equal(count.data().count, 53);
    });

    it('allows a batch mixing new products and partial updates of existing ones', async function () {
      const batch = writeBatch(db.admin);
      batch.set(productRef(db.admin, 'mix1'), { ...productMap('mix1'), ...stamp() });
      batch.update(productRef(db.admin, 'p2'), { productId: 'p2', sku: skuFor('p2'), price: 1999, archived: true, ...stamp() });
      batch.update(productRef(db.admin, 'p1'), { productId: 'p1', sku: 'BF-SEEDED-1', stock: 4, ...stamp() });
      await allowed(batch.commit());
    });

    it('allows 150 of the largest products in one request; the request size, not the rules, limits a batch', async function () {
      // adminCanWrite() reads the business and the admin's profile once per
      // batch, so the rules accept batches of 500 (the Firestore maximum) as
      // well; at about 20 KB per product, 150 products stay under the
      // emulator's 4 MiB request limit (production allows 10 MiB). The app
      // writes 50 per batch.
      const writes = Array.from({ length: 150 }, (_, i) => restWriteOf({
        path: B(`Products/many${i}`),
        fields: toRestFields({ ...largestProduct(`many${i}`), updatedBy: UID.admin }),
        serverTimeFields: ['updatedAt'],
      }));
      await expectRestAllowed(restBatch({ uid: UID.admin, writes }));

      const small = Array.from({ length: 500 }, (_, i) => restWriteOf({
        path: B(`Products/small${i}`),
        fields: toRestFields({ ...productMap(`small${i}`), updatedBy: UID.admin }),
        serverTimeFields: ['updatedAt'],
      }));
      await expectRestAllowed(restBatch({ uid: UID.admin, writes: small }));
    });

    it('denies a whole batch when one product in it is invalid', async function () {
      const batch = writeBatch(db.admin);
      batch.set(productRef(db.admin, 'okp'), { ...productMap('okp'), ...stamp() });
      batch.set(productRef(db.admin, 'nosku'), { ...productMap('nosku', { sku: '' }), ...stamp() });
      await denied(batch.commit());
      const snapshot = await getDoc(productRef(db.admin, 'okp'));
      assert.equal(snapshot.exists(), false);
    });

    it('allows Dart-typed values on the wire (price 999.0, discountedPrice 0.0, stock null)', async function () {
      await expectRestAllowed(restWrite({
        uid: UID.admin, path: B('Products/dartp'),
        fields: dartProductFields('dartp'), serverTimeFields: ['updatedAt'],
      }));
    });

    it('allows replacing a product with the full map (set on an existing id)', async function () {
      await allowed(setDoc(productRef(db.admin, 'p2'), { ...productMap('p2', { title: 'Denim Jacket v2', stock: 7 }), ...stamp() }));
    });

    it('allows updating a product with the full map (update)', async function () {
      await allowed(updateDoc(productRef(db.admin, 'p2'), { ...productMap('p2', { price: 3499, discountedPrice: 2999 }), ...stamp() }));
    });

    for (const id of ['p1', 'p2']) {
      it(`allows archiving with {archived, updatedAt, updatedBy} (${id === 'p1' ? 'seeded product without the new fields' : 'admin-created product'})`, async function () {
        await allowed(updateDoc(productRef(db.admin, id), { archived: true, ...stamp() }));
      });
    }

    for (const [id, stock] of [['p1', 10], ['p2', null], ['p2', 0]]) {
      it(`allows a stock update {stock: ${stock}, updatedAt, updatedBy} on ${id}`, async function () {
        await allowed(updateDoc(productRef(db.admin, id), { stock, ...stamp() }));
      });
    }

    it('allows deleting a product', async function () {
      await allowed(deleteDoc(productRef(db.admin, 'p3')));
    });

    it('allows the dashboard queries (category in use, newest 5, counts)', async function () {
      const products = collection(db.admin, B('Products'));
      await allowed(getDocs(query(products, where('categoryId', '==', 'men'), limit(1))));
      await allowed(getDocs(query(products, orderBy('createdDate', 'desc'), limit(5))));
      const total = await allowed(getCountFromServer(products));
      assert.equal(total.data().count, 3);
      const archived = await allowed(getCountFromServer(query(products, where('archived', '==', true))));
      assert.equal(archived.data().count, 1);
      await allowed(getCountFromServer(query(products, where('stock', '<=', 5))));
      const outOfStock = await allowed(getCountFromServer(query(products, where('stock', '==', 0))));
      assert.equal(outOfStock.data().count, 1);
    });

    for (const [gender, label] of [[3, 'Unisex'], [4, 'Boys'], [5, 'Girls'], [6, 'Kids']]) {
      it(`allows a product for ${label} (gender ${gender}); 1 Men and 2 Women keep working`, async function () {
        await allowed(setDoc(productRef(db.admin, `g${gender}`), { ...productMap(`g${gender}`, { gender }), ...stamp() }));
      });
    }

    it('a shopper profile gender is still only 1 or 2', async function () {
      await denied(setDoc(userRef(db.nora, UID.nora), signupDoc(UID.nora, { gender: 3 })));
    });

    it('allows a product without photos yet (images [])', async function () {
      await allowed(setDoc(productRef(db.admin, 'nophoto'), { ...productMap('nophoto'), images: [], ...stamp() }));
    });

    it('allows a product with a subcategory, and none ("")', async function () {
      await allowed(setDoc(productRef(db.admin, 'subp'), { ...productMap('subp'), subcategoryId: 'polo', ...stamp() }));
      await allowed(updateDoc(productRef(db.admin, 'subp'), { subcategoryId: '', ...stamp() }));
    });

    for (const [name, overrides] of [
      ['salesNumber 20.5 (not a whole number)', { salesNumber: 20.5 }],
      ["gender '1' (string)", { gender: '1' }],
      ['gender 0', { gender: 0 }],
      ['gender 7', { gender: 7 }],
      ['gender 4.5', { gender: 4.5 }],
      ['colors []', { colors: [] }],
      ['rgb [0, 0]', { colors: [{ title: 'Black', rgb: [0, 0] }] }],
      ['rgb with 4 values', { colors: [{ title: 'Black', rgb: [0, 0, 0, 0] }] }],
      ['rgb value 1.5', { colors: [{ title: 'Black', rgb: [0, 0, 1.5] }] }],
      ["rgb value '255' (string)", { colors: [{ title: 'Black', rgb: [0, 0, '255'] }] }],
      ['a bad color after valid ones', { colors: [...productMap('x').colors, { title: 'Bad', rgb: [1, 2] }] }],
      ['more than 8 colors', { colors: Array.from({ length: 9 }, (_, i) => ({ title: `C${i}`, rgb: [i, i, i] })) }],
      ['a color without a title', { colors: [{ rgb: [0, 0, 0] }] }],
      ['images that is not a list', { images: 'https://example.com/a.jpg' }],
      ['an empty image URL', { images: [''] }],
      ['more than 8 images', { images: Array.from({ length: 9 }, (_, i) => `https://example.com/${i}.jpg`) }],
      ['sizes []', { sizes: [] }],
      ['an empty size', { sizes: ['S', ''] }],
      ['a first size that is not text', { sizes: [5, 'S'] }],
      ['more than 60 sizes', { sizes: Array.from({ length: 61 }, (_, i) => `S${i}`) }],
      ['createdDate as a string', { createdDate: '2026-10-04T10:00:00Z' }],
      ['discountedPrice >= price', { price: 999, discountedPrice: 999 }],
      ['price 0', { price: 0, discountedPrice: 0 }],
      ['stock -1', { stock: -1 }],
      ['stock 2.5', { stock: 2.5 }],
      ["archived 'yes'", { archived: 'yes' }],
      ['a description longer than 5000 characters', { description: 'x'.repeat(5001) }],
      ['an empty title', { title: '' }],
      ['subcategoryId 5 (not text)', { subcategoryId: 5 }],
      ['a subcategoryId equal to its categoryId', { categoryId: 'men', subcategoryId: 'men' }],
    ]) {
      it(`denies a product with ${name}`, async function () {
        await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), ...overrides, ...stamp() }));
        // Same payload over REST, where the emulator says why it refused: the
        // rule itself, not the expression limit.
        await expectRestDenied(restWrite({
          uid: UID.admin, path: B('Products/badp'),
          fields: toRestFields({ ...productMap('badp'), ...overrides, updatedBy: UID.admin }),
          serverTimeFields: ['updatedAt'],
        }));
      });
    }

    it('denies salesNumber sent as doubleValue 20.0 (Dart double.parse)', async function () {
      await expectRestDenied(restWrite({
        uid: UID.admin, path: B('Products/dartbad'),
        fields: dartProductFields('dartbad', { salesNumber: v.dbl(20) }), serverTimeFields: ['updatedAt'],
      }));
    });

    it('denies productId different from the document id', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('other-id'), ...stamp() }));
    });

    it('denies a missing required field (title)', async function () {
      const { title, ...incomplete } = productMap('badp');
      await denied(setDoc(productRef(db.admin, 'badp'), { ...incomplete, ...stamp() }));
    });

    it('denies an unknown extra field (e.g. costPrice)', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), costPrice: 400, ...stamp() }));
    });

    it('denies a product without updatedBy', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), updatedAt: serverTimestamp() }));
    });

    it('denies a product with updatedBy set to someone else', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), ...stamp(UID.admin2) }));
    });

    it('denies a product without updatedAt', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), updatedBy: UID.admin }));
    });

    it('denies a product whose updatedAt is not the server time (device clock)', async function () {
      await denied(setDoc(productRef(db.admin, 'badp'), { ...productMap('badp'), updatedAt: Timestamp.now(), updatedBy: UID.admin }));
    });

    it('denies archiving without updatedAt/updatedBy', async function () {
      await denied(updateDoc(productRef(db.admin, 'p1'), { archived: true }));
      await denied(updateDoc(productRef(db.admin, 'p2'), { archived: true }));
    });

    it('denies shoppers and visitors writing Products', async function () {
      await denied(setDoc(productRef(db.alice, 'newp'), { ...productMap('newp'), ...stamp(UID.alice) }));
      await denied(updateDoc(productRef(db.alice, 'p1'), { price: 1, ...stamp(UID.alice) }));
      await denied(deleteDoc(productRef(db.alice, 'p1')));
      await denied(setDoc(productRef(db.anon, 'newp'), productMap('newp')));
    });

    it('denies a claim-only user writing Products; allows a role-only admin (claims are ignored)', async function () {
      await denied(setDoc(productRef(db.claimOnly, 'newp'), { ...productMap('newp'), ...stamp(UID.claimOnly) }));
      await denied(deleteDoc(productRef(db.claimOnly, 'p1')));
      await allowed(setDoc(productRef(db.roleOnly, 'newp'), { ...productMap('newp'), ...stamp(UID.roleOnly) }));
    });
  });

  // ===========================================================================
  describe('Categories: admin writes', function () {
    const categoryRef = (fs, id) => doc(fs, B(`Categories/${id}`));
    const category = (slug, overrides = {}) => ({
      categoryId: slug, title: 'Kids', image: `https://picsum.photos/seed/${slug}/600/600`, ...overrides,
    });

    it('allows creating {categoryId: slug, title, image, updatedAt, updatedBy}', async function () {
      await allowed(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), ...stamp() }));
    });

    it('allows updating {title, image, updatedAt, updatedBy}', async function () {
      await allowed(updateDoc(categoryRef(db.admin, 'men'), {
        title: 'Men & Boys', image: 'https://picsum.photos/seed/men2/600/600', ...stamp(),
      }));
    });

    it('allows deleting a category', async function () {
      await allowed(deleteDoc(categoryRef(db.admin, 'women')));
    });

    it('denies categoryId different from the document id', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('children'), ...stamp() }));
    });

    it('denies a category without updatedAt', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), updatedBy: UID.admin }));
    });

    it('denies a category whose updatedAt is not the server time', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), updatedAt: Timestamp.now(), updatedBy: UID.admin }));
    });

    it('denies a category without updatedBy', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), updatedAt: serverTimestamp() }));
    });

    it('denies a category update without updatedAt/updatedBy', async function () {
      await denied(updateDoc(categoryRef(db.admin, 'men'), { title: 'Gents' }));
    });

    it('allows a category without a photo yet (empty image)', async function () {
      await allowed(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids', { image: '' }), ...stamp() }));
    });

    it('denies a category image that is not text', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids', { image: 5 }), ...stamp() }));
    });

    it('denies an extra field', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), sortOrder: 1, ...stamp() }));
    });

    it('allows a subcategory (parentId) and a top-level category with parentId ""', async function () {
      await allowed(setDoc(categoryRef(db.admin, 'polo'), { ...category('polo'), parentId: 'men', ...stamp() }));
      await allowed(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), parentId: '', ...stamp() }));
      await allowed(updateDoc(categoryRef(db.admin, 'women'), { parentId: 'men', ...stamp() }));
      await allowed(updateDoc(categoryRef(db.admin, 'women'), { parentId: '', ...stamp() }));
    });

    it('denies a category that is its own parent, or a parentId that is not text', async function () {
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), parentId: 'kids', ...stamp() }));
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), parentId: 5, ...stamp() }));
      await denied(setDoc(categoryRef(db.admin, 'kids'), { ...category('kids'), parentId: 'x'.repeat(129), ...stamp() }));
    });

    it('denies shoppers, visitors and claim-only users writing Categories', async function () {
      await denied(setDoc(categoryRef(db.alice, 'kids'), { ...category('kids'), ...stamp(UID.alice) }));
      await denied(updateDoc(categoryRef(db.alice, 'men'), { title: 'X', ...stamp(UID.alice) }));
      await denied(deleteDoc(categoryRef(db.alice, 'men')));
      await denied(setDoc(categoryRef(db.anon, 'kids'), category('kids')));
      await denied(setDoc(categoryRef(db.claimOnly, 'kids'), { ...category('kids'), ...stamp(UID.claimOnly) }));
    });
  });

  // ===========================================================================
  describe('Banners: public read, admin writes', function () {
    const bannerRef = (fs, id) => doc(fs, B(`Banners/${id}`));
    const banner = (id, overrides = {}) => ({
      bannerId: id,
      title: 'Summer Collection',
      subtitle: 'Up to 50% off',
      buttonText: 'Shop Now',
      image: `https://picsum.photos/seed/${id}/1200/540`,
      categoryId: 'men',
      active: true,
      order: 0,
      ...overrides,
    });

    it('lets visitors and shoppers read banners', async function () {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await setDoc(doc(context.firestore(), B('Banners/seeded')), banner('seeded'));
      });
      await allowed(getDocs(collection(db.anon, B('Banners'))));
      await allowed(getDoc(bannerRef(db.alice, 'seeded')));
    });

    it('allows an admin to create a banner with createdAt and the stamp', async function () {
      await allowed(setDoc(bannerRef(db.admin, 'b1'), { ...banner('b1'), createdAt: serverTimestamp(), ...stamp() }));
    });

    it('allows an image-only banner (empty title, subtitle and button)', async function () {
      await allowed(setDoc(bannerRef(db.admin, 'b2'), {
        ...banner('b2', { title: '', subtitle: '', buttonText: '', categoryId: '' }), ...stamp(),
      }));
    });

    it('allows an admin to update and delete a banner', async function () {
      await allowed(setDoc(bannerRef(db.admin, 'b3'), { ...banner('b3'), ...stamp() }));
      await allowed(updateDoc(bannerRef(db.admin, 'b3'), { active: false, ...stamp() }));
      await allowed(deleteDoc(bannerRef(db.admin, 'b3')));
    });

    for (const [name, overrides] of [
      ['an http image', { image: 'http://example.com/a.jpg' }],
      ['an empty image', { image: '' }],
      ['a title longer than 60 characters', { title: 'x'.repeat(61) }],
      ['a button text longer than 24 characters', { buttonText: 'x'.repeat(25) }],
      ['active as text', { active: 'yes' }],
      ['a negative position', { order: -1 }],
      ['a position above 999', { order: 1000 }],
      ['a decimal position', { order: 1.5 }],
      ['an extra field', { link: 'https://example.com' }],
      ['a bannerId different from the document id', { bannerId: 'other' }],
    ]) {
      it(`denies a banner with ${name}`, async function () {
        await denied(setDoc(bannerRef(db.admin, 'bad'), { ...banner('bad'), ...overrides, ...stamp() }));
      });
    }

    it('denies a banner without the admin stamp', async function () {
      await denied(setDoc(bannerRef(db.admin, 'b4'), banner('b4')));
    });

    it('denies shoppers, visitors and claim-only users writing Banners', async function () {
      await denied(setDoc(bannerRef(db.alice, 'b5'), { ...banner('b5'), ...stamp(UID.alice) }));
      await denied(setDoc(bannerRef(db.anon, 'b5'), banner('b5')));
      await denied(setDoc(bannerRef(db.claimOnly, 'b5'), { ...banner('b5'), ...stamp(UID.claimOnly) }));
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await setDoc(doc(context.firestore(), B('Banners/keep')), banner('keep'));
      });
      await denied(deleteDoc(bannerRef(db.alice, 'keep')));
    });
  });

  // ===========================================================================
  describe('Ages, audit collections and unknown paths', function () {
    it('denies shoppers and admins writing Ages (console only)', async function () {
      await denied(setDoc(doc(db.alice, 'Ages/a3'), { value: '35-44' }));
      await denied(setDoc(doc(db.admin, 'Ages/a3'), { value: '35-44' }));
      await denied(deleteDoc(doc(db.admin, 'Ages/a1')));
    });

    it('allows admins to read OrderAudits and the business AuditLog', async function () {
      await allowed(getDoc(doc(db.admin, B('OrderAudits/x1'))));
      await allowed(getDocs(collection(db.admin, B('OrderAudits'))));
      await allowed(getDocs(collection(db.admin, B('AuditLog'))));
    });

    it('denies shoppers reading OrderAudits and the AuditLog', async function () {
      await denied(getDoc(doc(db.alice, B('OrderAudits/x1'))));
      await denied(getDocs(collection(db.alice, B('AuditLog'))));
    });

    it('denies any app writing OrderAudits (server code only) and shoppers writing AuditLog', async function () {
      await denied(setDoc(doc(db.admin, B('OrderAudits/x')), { match: true }));
      await denied(setDoc(doc(db.alice, B('AuditLog/x')), { action: 'fake' }));
    });

    it('denies reads and writes on paths without a rule', async function () {
      await denied(setDoc(doc(db.admin, 'Secrets/x'), { value: 1 }));
      await denied(getDoc(doc(db.admin, 'Secrets/x')));
      await denied(getDoc(doc(db.anon, 'Secrets/x')));
      await denied(setDoc(doc(db.admin, B('Secrets/x')), { value: 1 }));
      await denied(getDoc(doc(db.admin, B('KeyAttempts/x'))));
    });

    it('denies a shopper writing an unlisted subcollection of their own profile', async function () {
      await denied(setDoc(doc(db.alice, B(`Users/${UID.alice}/Addresses/home`)), { line1: '12 MG Road' }));
      await denied(getDoc(doc(db.alice, B(`Users/${UID.alice}/Addresses/home`))));
    });
  });
});
