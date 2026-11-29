// Contract tests: every client write of the STORE app (shopper and business
// admin screens, plus the Super Admin's admin removal), replayed against the
// final ../firestore.rules with the exact shapes the Dart code writes.
//
// The shapes come from shared fixtures, so the app and the rules can not
// drift apart:
//   test/fixtures/rules/store_writes.json            (pinned by
//     test/data/store_write_contract_test.dart: the real Dart code must
//     write exactly these documents)
//   test/fixtures/rules/admin_key_activation_batch.json  (pinned by
//     test/auth/admin_key_activation_test.dart)
// When the Dart code changes a write, its Dart test fails until the fixture
// is updated, and this suite then checks the new shape against the rules.
//
// Run with `npm test` from firebase_tests/ (demo- project, own ports).

import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import {
  B,
  KEYS,
  ROOT,
  UID,
  codeFromOrderId,
  createTestEnv,
  keyHash,
  normaliseKey,
  seed,
  tokenFor,
} from './helpers.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

const readFixture = (name) => JSON.parse(readFileSync(path.join(ROOT, 'test', 'fixtures', 'rules', name), 'utf8'));
const STORE = readFixture('store_writes.json');
const ACTIVATION = readFixture('admin_key_activation_batch.json');

const autoId = () => randomUUID().replaceAll('-', '').slice(0, 20);

/**
 * Fills the fixture placeholders (fresh copy): <serverTimestamp>,
 * <timestamp> (a device Timestamp), <auto> (a new id each time) and the
 * named values in [vars] (e.g. <uid>, <orderId>, <code>).
 */
function fill(value, vars = {}) {
  if (value === '<serverTimestamp>') return serverTimestamp();
  if (value === '<timestamp>') return Timestamp.now();
  if (typeof value === 'string') {
    let text = value;
    for (const [key, v] of Object.entries(vars)) text = text.replaceAll(key, v);
    return text.replaceAll('<auto>', autoId());
  }
  if (Array.isArray(value)) return value.map((v) => fill(v, vars));
  if (value && typeof value === 'object') return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, fill(v, vars)]));
  return value;
}

/** The writes of scenario [name] with placeholders filled; [tamper] edits them. */
function writesOf(name, vars = {}, tamper = (writes) => writes) {
  const scenario = STORE.scenarios[name];
  assert.ok(scenario, `fixture scenario ${name}`);
  return tamper(scenario.writes.map((w) => ({ op: w.op, path: fill(w.path, vars), data: w.data && fill(w.data, vars) })));
}

/** Commits [writes] the way the app does ('single', 'batch' or 'transaction'). */
async function commit(fs, writes, mode) {
  if (mode === 'batch') {
    const batch = writeBatch(fs);
    for (const w of writes) {
      const ref = doc(fs, w.path);
      if (w.op === 'update') batch.update(ref, w.data);
      else if (w.op === 'delete') batch.delete(ref);
      else batch.set(ref, w.data);
    }
    return batch.commit();
  }
  if (mode === 'transaction') {
    // Same order as the app: read the documents, then write.
    return runTransaction(fs, async (tx) => {
      for (const w of writes) if (w.op === 'update') await tx.get(doc(fs, w.path));
      for (const w of writes) {
        const ref = doc(fs, w.path);
        if (w.op === 'update') tx.update(ref, w.data);
        else if (w.op === 'delete') tx.delete(ref);
        else tx.set(ref, w.data);
      }
    });
  }
  for (const w of writes) {
    const ref = doc(fs, w.path);
    if (w.op === 'update') await updateDoc(ref, w.data);
    else if (w.op === 'delete') await deleteDoc(ref);
    else await setDoc(ref, w.data);
  }
  return undefined;
}

/** Replays scenario [name] as [fs]. */
const replay = (fs, name, vars = {}, tamper) => commit(fs, writesOf(name, vars, tamper), STORE.scenarios[name].commit);

/** Writes for the shared licence-key activation fixture, for [key]. */
function activationWrites({ uid, key, email }) {
  const proof = normaliseKey(key);
  const vars = { '<bid>': 'babli', '<uid>': uid, '<keyId>': keyHash(proof), '<email>': email };
  const writes = ACTIVATION.writes.map((w) => ({ op: w.op, path: fill(w.path, vars), data: fill(w.data, vars) }));
  writes[0].data.proof = proof;
  writes[3].data.details.keyLast4 = proof.slice(-4);
  return writes;
}

describe('firestore.rules: the store app\'s client writes (store_writes.json)', function () {
  let testEnv;

  /** Firestore of [uid] (token: tokenFor options). */
  const as = (uid, options = {}) => testEnv.authenticatedContext(uid, tokenFor(uid, options)).firestore();
  const asRoot = (fn) => testEnv.withSecurityRulesDisabled((context) => fn(context.firestore()));
  const read = async (p) => {
    let data;
    await asRoot(async (root) => { data = (await getDoc(doc(root, p))).data(); });
    return data;
  };

  before(async function () {
    testEnv = await createTestEnv({ firestore: true });
  });

  beforeEach(async function () {
    await testEnv.clearFirestore();
    await seed(testEnv);
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  it('covers every scenario of the fixture', function () {
    assert.deepEqual(Object.keys(STORE.scenarios).sort(), [
      'adminRemoval', 'cartAdd', 'favoriteAdd', 'homeSettings', 'importMapping', 'integrationSave', 'orderCancel', 'orderConfirm',
      'orderCreate', 'productCreate', 'productUpdate', 'signup', 'storeSettings', 'userStatus',
    ]);
  });

  // ------------------------------------------------------------- shoppers

  describe('shopper', function () {
    it('signup: the profile of a new account', async function () {
      await allowed(replay(as(UID.nora), 'signup', { '<uid>': UID.nora }));
      assert.equal((await read(B(`Users/${UID.nora}`))).email, 'nora@example.com');
    });

    it('signup: refused for another account, or with a photo URL', async function () {
      await denied(replay(as(UID.alice), 'signup', { '<uid>': UID.nora }));
      await denied(replay(as(UID.nora), 'signup', { '<uid>': UID.nora }, (w) => {
        w[0].data.image = 'https://example.com/me.png';
        return w;
      }));
    });

    it('add to bag: a cart line', async function () {
      await allowed(replay(as(UID.alice), 'cartAdd'));
      await allowed(replay(as(UID.rita), 'cartAdd', {}, (w) => [{ ...w[0], path: w[0].path.replace(UID.alice, UID.rita) }]));
    });

    it('add to bag: refused for a deactivated account and in another shopper\'s cart', async function () {
      await denied(replay(as(UID.dave), 'cartAdd', {}, (w) => [{ ...w[0], path: w[0].path.replace(UID.alice, UID.dave) }]));
      await denied(replay(as(UID.bob), 'cartAdd'));
    });

    it('favorite: the product snapshot', async function () {
      await allowed(replay(as(UID.alice), 'favoriteAdd'));
      await denied(replay(as(UID.bob), 'favoriteAdd'));
    });

    it('checkout: the 14-key COD order and the cart lines it clears, in one batch', async function () {
      const orderId = autoId();
      await allowed(replay(as(UID.alice), 'orderCreate', { '<orderId>': orderId, '<code>': codeFromOrderId(orderId) }));
      const order = await read(B(`Orders/${orderId}`));
      assert.equal(Object.keys(order).length, 14);
      assert.equal(order.code, codeFromOrderId(orderId));
      assert.equal(order.status, 'placed');
      assert.equal(await read(B(`Users/${UID.alice}/Cart/cartLine1`)), undefined);
    });

    it('checkout: refused with a wrong code, an extra key, for a restricted account or with COD off', async function () {
      const orderId = autoId();
      const vars = { '<orderId>': orderId, '<code>': codeFromOrderId(orderId) };
      await denied(replay(as(UID.alice), 'orderCreate', { ...vars, '<code>': 'WRONG123' }));
      await denied(replay(as(UID.alice), 'orderCreate', vars, (w) => {
        w[0].data.discount = 10;
        return w;
      }));
      await denied(replay(as(UID.rita), 'orderCreate', vars, (w) => {
        w[0].data.userId = UID.rita;
        return [w[0]];
      }));
      await asRoot((root) => updateDoc(doc(root, B('Integrations/cod')), { enabled: false, status: 'off' }));
      await denied(replay(as(UID.alice), 'orderCreate', vars));
    });
  });

  // ---------------------------------------------------------------- admins

  describe('business admin', function () {
    it('creates a product with its SKU', async function () {
      await allowed(replay(as(UID.admin), 'productCreate'));
      const product = await read(B('Products/newProduct01'));
      assert.equal(product.sku, 'BF-LINEN-01');
      assert.equal(product.gender, 4);
    });

    it('product gender: 1 Men, 2 Women, 3 Unisex, 4 Boys, 5 Girls, 6 Kids; nothing else', async function () {
      for (const gender of [1, 2, 3, 5, 6]) {
        await allowed(replay(as(UID.admin), 'productCreate', {}, (w) => {
          w[0].data.gender = gender;
          return w;
        }));
      }
      for (const gender of [0, 7, -1, 3.5, '3']) {
        await denied(replay(as(UID.admin), 'productCreate', {}, (w) => {
          w[0].data.gender = gender;
          return w;
        }));
      }
    });

    it('product try-on image: an https link or none; nothing else', async function () {
      for (const link of ['', 'https://res.cloudinary.com/demo/image/upload/tryon.png']) {
        await allowed(replay(as(UID.admin), 'productCreate', {}, (w) => {
          w[0].data.tryOnImage = link;
          return w;
        }));
      }
      await allowed(replay(as(UID.admin), 'productCreate', {}, (w) => {
        delete w[0].data.tryOnImage;
        return w;
      }));
      for (const link of ['http://example.com/tryon.png', 'tryon.png', 5, null, 'https://x/' + 'a'.repeat(2048)]) {
        await denied(replay(as(UID.admin), 'productCreate', {}, (w) => {
          w[0].data.tryOnImage = link;
          return w;
        }));
      }
    });

    it('saves the bulk upload column matching (Settings/importMapping), without an audit entry', async function () {
      await allowed(replay(as(UID.admin), 'importMapping'));
      const saved = await read(B('Settings/importMapping'));
      assert.equal(saved.headerRow, 3);
      assert.deepEqual(saved.genderValues, { boys: 4, girls: 5, uniform: 6 });
      assert.equal(saved.updatedBy, UID.admin);
      // Saving it again replaces it; admins read it back.
      await allowed(replay(as(UID.admin), 'importMapping', {}, (w) => {
        w[0].data.trimLeadingZeros = false;
        w[0].data.categoryValues = {};
        // A Subcategory column (ERP LEVEL3).
        w[0].data.columns = { ...w[0].data.columns, subcategory: 'LEVEL3' };
        return w;
      }));
      await allowed(getDoc(doc(as(UID.admin), B('Settings/importMapping'))));
      await allowed(getDoc(doc(as(UID.admin2), B('Settings/importMapping'))));
    });

    it('the column matching is not public: shoppers and visitors can not read or write it', async function () {
      await allowed(replay(as(UID.admin), 'importMapping'));
      await denied(getDoc(doc(as(UID.alice), B('Settings/importMapping'))));
      await denied(getDoc(doc(testEnv.unauthenticatedContext().firestore(), B('Settings/importMapping'))));
      await denied(replay(as(UID.alice), 'importMapping', {}, (w) => {
        w[0].data.updatedBy = UID.alice;
        return w;
      }));
      // Other Settings documents stay closed, and the store settings stay public.
      await denied(replay(as(UID.admin), 'importMapping', {}, (w) => [{ ...w[0], path: B('Settings/other') }]));
      await allowed(getDoc(doc(testEnv.unauthenticatedContext().firestore(), B('Settings/store'))));
    });

    it('the column matching follows the lock like every admin write', async function () {
      await asRoot((root) => updateDoc(doc(root, 'Businesses/babli'), { status: 'locked', lockMode: 'admin', lockReason: 'AMC unpaid' }));
      await denied(replay(as(UID.admin), 'importMapping'));
    });

    for (const [name, tamper] of [
      ['an unknown key', (d) => { d.notes = 'x'; }],
      ['no stamp', (d) => { delete d.updatedAt; }],
      ['a stamp of another user', (d) => { d.updatedBy = UID.admin2; }],
      ['another version', (d) => { d.version = 2; }],
      ['headerRow 0', (d) => { d.headerRow = 0; }],
      ['headerRow 2.5', (d) => { d.headerRow = 2.5; }],
      ['headers as a list', (d) => { d.headers = ['SKU', 'Title']; }],
      ['headers longer than 30300 characters', (d) => { d.headers = 'x'.repeat(30301); }],
      ['a column for an unknown field', (d) => { d.columns.supplier = 'X'; }],
      ['a column that is not text', (d) => { d.columns.price = 7; }],
      ['a column given as a map', (d) => { d.columns.sku = { column: 'ITEM CODE' }; }],
      ['a column longer than 200 characters', (d) => { d.columns.title = 'x'.repeat(201); }],
      ['a fixed value for a field that takes none', (d) => { d.fixedValues.price = '99'; }],
      ['a fixed value that is not text', (d) => { d.fixedValues.gender = 3; }],
      ['a fixed value longer than 200 characters', (d) => { d.fixedValues.sizes = 'x'.repeat(201); }],
      ['no fixedValues map', (d) => { delete d.fixedValues; }],
      ['groupBy that is not text', (d) => { d.groupBy = ['A']; }],
      ['groupByColor that is not a bool', (d) => { d.groupByColor = 'yes'; }],
      ['a gender code 7', (d) => { d.genderValues.uniform = 7; }],
      ['a gender code as text', (d) => { d.genderValues.uniform = '6'; }],
      ['more than 200 gender values', (d) => { d.genderValues = Object.fromEntries(Array.from({ length: 201 }, (_, i) => [`v${i}`, 1])); }],
      ['a category that is not text', (d) => { d.categoryValues.frocks = { id: 'women' }; }],
      ['more than 500 category values', (d) => { d.categoryValues = Object.fromEntries(Array.from({ length: 501 }, (_, i) => [`v${i}`, 'men'])); }],
    ]) {
      it(`the column matching is refused with ${name}`, async function () {
        await denied(replay(as(UID.admin), 'importMapping', {}, (w) => {
          tamper(w[0].data);
          return w;
        }));
      });
    }

    it('saves the home section (Settings/home), public to read, without an audit entry', async function () {
      await allowed(replay(as(UID.admin), 'homeSettings'));
      const saved = await read(B('Settings/home'));
      assert.equal(saved.featuredTitle, 'Shop by School');
      assert.deepEqual(saved.featuredCategoryIds, ['somaiya', 'cnms']);
      // Hidden, default title, no categories chosen.
      await allowed(replay(as(UID.admin), 'homeSettings', {}, (w) => {
        Object.assign(w[0].data, { featuredTitle: '', featuredVisible: false, featuredCategoryIds: [] });
        return w;
      }));
      await allowed(getDoc(doc(testEnv.unauthenticatedContext().firestore(), B('Settings/home'))));
      await allowed(getDoc(doc(as(UID.alice), B('Settings/home'))));
    });

    it('shoppers can not write the home section, and it follows the lock', async function () {
      await denied(replay(as(UID.alice), 'homeSettings', {}, (w) => {
        w[0].data.updatedBy = UID.alice;
        return w;
      }));
      await asRoot((root) => updateDoc(doc(root, 'Businesses/babli'), { status: 'locked', lockMode: 'admin', lockReason: 'AMC unpaid' }));
      await denied(replay(as(UID.admin), 'homeSettings'));
    });

    for (const [name, tamper] of [
      ['an unknown key', (d) => { d.notes = 'x'; }],
      ['no stamp', (d) => { delete d.updatedAt; }],
      ['a stamp of another user', (d) => { d.updatedBy = UID.admin2; }],
      ['no title', (d) => { delete d.featuredTitle; }],
      ['a title longer than 60 characters', (d) => { d.featuredTitle = 'x'.repeat(61); }],
      ['visibility as text', (d) => { d.featuredVisible = 'yes'; }],
      ['categories as text', (d) => { d.featuredCategoryIds = 'somaiya'; }],
      ['more than 30 categories', (d) => { d.featuredCategoryIds = Array.from({ length: 31 }, (_, i) => `c${i}`); }],
      ['an empty category id', (d) => { d.featuredCategoryIds = ['somaiya', '']; }],
      ['a category id that is not text', (d) => { d.featuredCategoryIds = [7]; }],
    ]) {
      it(`the home section is refused with ${name}`, async function () {
        await denied(replay(as(UID.admin), 'homeSettings', {}, (w) => {
          tamper(w[0].data);
          return w;
        }));
      });
    }

    it('a product without an SKU, or by a shopper, is refused', async function () {
      await denied(replay(as(UID.admin), 'productCreate', {}, (w) => {
        delete w[0].data.sku;
        return w;
      }));
      await denied(replay(as(UID.alice), 'productCreate', {}, (w) => {
        w[0].data.updatedBy = UID.alice;
        return w;
      }));
    });

    it('edits a product, changing its SKU', async function () {
      await allowed(replay(as(UID.admin), 'productUpdate'));
      assert.equal((await read(B('Products/p2'))).sku, 'SKU-P2-W');
    });

    it('confirms a migrated order: status, timeline and code in a transaction', async function () {
      await allowed(replay(as(UID.admin), 'orderConfirm'));
      const order = await read(B('Orders/aB3dE5gH7jK9mN1pQ3sT'));
      assert.equal(order.status, 'confirmed');
      assert.equal(order.code, 'AB3DE5GH');
    });

    it('cancels a confirmed order with a reason', async function () {
      await allowed(replay(as(UID.admin), 'orderCancel'));
      assert.equal((await read(B('Orders/Cf0nF1rMeD2xY3zW4vU5'))).status, 'cancelled');
    });

    it('order updates are refused for shoppers and without a reason when cancelling', async function () {
      await denied(replay(as(UID.alice), 'orderConfirm', {}, (w) => {
        w[0].data.updatedBy = UID.alice;
        return w;
      }));
      await denied(replay(as(UID.admin), 'orderCancel', {}, (w) => {
        delete w[0].data.cancelReason;
        return w;
      }));
    });

    it('restricts a shopper (Spark mode)', async function () {
      await allowed(replay(as(UID.admin), 'userStatus'));
      assert.equal((await read(B(`Users/${UID.bob}`))).accountStatus, 'restricted');
    });

    it('can not change the status of another admin or of their own account', async function () {
      const target = (uid) => (w) => [{ ...w[0], path: w[0].path.replace(UID.bob, uid) }];
      await denied(replay(as(UID.admin), 'userStatus', {}, target(UID.admin2)));
      await denied(replay(as(UID.admin), 'userStatus', {}, target(UID.admin)));
    });

    it('saves the store settings with their audit entry in one batch', async function () {
      await allowed(replay(as(UID.admin), 'storeSettings'));
      assert.equal((await read(B('Settings/store'))).shippingFee, 49);
    });

    it('saves COD with its audit entry in one batch', async function () {
      await allowed(replay(as(UID.admin), 'integrationSave'));
      const cod = await read(B('Integrations/cod'));
      assert.deepEqual(cod.settings, { extraCharge: 20, maxOrderValue: 5000 });
      assert.equal(cod.status, 'on');
    });

    it('an admin audit entry is refused outside the batch of the change it records', async function () {
      await denied(replay(as(UID.admin), 'storeSettings', {}, (w) => [w[1]]));
      await denied(replay(as(UID.admin), 'integrationSave', {}, (w) => [w[1]]));
      // A settings entry riding on the integration batch names the wrong document.
      await denied(replay(as(UID.admin), 'integrationSave', {}, (w) => [w[0], writesOf('storeSettings')[1]]));
    });

    it('admin audit entries other than the three allowed actions are refused, even inside a valid write', async function () {
      // e.g. an order-status, product, user-status or admin-removal entry.
      for (const [name, action, target] of [
        ['orderConfirm', 'order.status', { type: 'order', id: 'aB3dE5gH7jK9mN1pQ3sT' }],
        ['productUpdate', 'product.update', { type: 'product', id: 'p2' }],
        ['userStatus', 'user.status', { type: 'user', id: UID.bob }],
      ]) {
        const writes = writesOf(name);
        writes.push({
          op: 'set',
          path: B(`AuditLog/${autoId()}`),
          data: {
            action, actorUid: UID.admin, actorRole: 'admin', businessId: 'babli', target, details: {},
            createdAt: serverTimestamp(),
          },
        });
        await denied(commit(as(UID.admin), writes, 'batch'));
        await allowed(commit(as(UID.admin), writes.slice(0, -1), 'batch'));
        await testEnv.clearFirestore();
        await seed(testEnv);
      }
    });
  });

  // ------------------------------------------------------------ activation

  describe('licence-key activation (admin_key_activation_batch.json)', function () {
    it('a key bound to an email: allowed once the token shows the email verified', async function () {
      const email = `${UID.newbie}@example.com`;
      const writes = activationWrites({ uid: UID.newbie, key: KEYS.bound, email });
      await denied(commit(as(UID.newbie), writes, 'batch'));
      const verified = as(UID.newbie, { claims: { email_verified: true } });
      await allowed(commit(verified, activationWrites({ uid: UID.newbie, key: KEYS.bound, email }), 'batch'));
      assert.equal((await read(B(`Users/${UID.newbie}`))).role, 'admin');
      assert.equal((await read(B(`AdminKeys/${keyHash(KEYS.bound)}`))).status, 'used');
    });

    it('a bound key is refused for another verified email', async function () {
      const other = as(UID.newbie, { email: 'someone@example.com', claims: { email_verified: true } });
      await denied(commit(other, activationWrites({ uid: UID.newbie, key: KEYS.bound, email: 'someone@example.com' }), 'batch'));
    });

    it('an unbound key needs no verified email', async function () {
      await allowed(commit(as(UID.newbie), activationWrites({ uid: UID.newbie, key: KEYS.valid, email: `${UID.newbie}@example.com` }), 'batch'));
    });
  });

  // ----------------------------------------------------------- Super Admin

  describe('Super Admin', function () {
    it('removes an admin: role, registry and both audit entries in one batch', async function () {
      await allowed(replay(as(UID.sa), 'adminRemoval'));
      assert.equal((await read(B(`Users/${UID.admin2}`))).role, '');
      assert.equal((await read(B(`Admins/${UID.admin2}`))).status, 'removed');
    });

    it('a business admin can not remove another admin', async function () {
      await denied(replay(as(UID.admin), 'adminRemoval', {}, (w) => {
        w[1].data.removedBy = UID.admin;
        return w.slice(0, 2);
      }));
    });
  });
});
