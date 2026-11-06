// Emulator tests for ../storage.rules (Businesses/{bid}/{Products|Categories|
// Banners}/Images/**). Storage is unused on the Spark plan; the rules are kept
// correct for a later move to Blaze.
// Run with `npm test` (starts and stops the emulators) from firebase_tests/.
//
// The admin check reads Firestore documents (Businesses/{bid}.tenantId and
// Businesses/{bid}/Users/{uid}.role), so every admin test needs the Firestore
// emulator too (`npm test`). With `npm run test:storage` only the tests that
// never reach firestore.get() run (public reads, visitors, paths without a
// rule); the others are reported as pending.

import assert from 'node:assert/strict';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, updateDoc } from 'firebase/firestore';
import {
  deleteObject,
  getBytes,
  getDownloadURL,
  getMetadata,
  listAll,
  ref,
  uploadBytes,
} from 'firebase/storage';
import { ADMIN_CLAIMS, TENANT, UID, createTestEnv, seed, tokenFor } from './helpers.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

const withFirestore = Boolean(process.env.FIRESTORE_EMULATOR_HOST);

const MB = 1024 * 1024;
const file = (size) => new Uint8Array(size); // contents do not matter to the rules
const jpeg = { contentType: 'image/jpeg' };
const png = { contentType: 'image/png' };

const BABLI = 'Businesses/babli';
const ACME = 'Businesses/acme';
const PRODUCT_IMAGE = `${BABLI}/Products/Images/p1/front.jpg`;
const CATEGORY_IMAGE = `${BABLI}/Categories/Images/men.png`;
const BANNER_IMAGE = `${BABLI}/Banners/Images/summer.jpg`;
const ACME_IMAGE = `${ACME}/Products/Images/p1/front.jpg`;
const LEGACY_IMAGE = 'Products/Images/p1/old.jpg';
const PRIVATE_FILE = 'private/report.pdf';
const OTHER_FOLDER = `${BABLI}/Secrets/Images/x.jpg`;

describe('storage.rules', function () {
  let testEnv;
  const storage = {};

  /** Admin tests need the Firestore documents. */
  function needsFirestore() {
    if (!withFirestore) this.skip();
  }

  before(async function () {
    testEnv = await createTestEnv({ storage: true, firestore: withFirestore });
    const ctx = (uid, options) => testEnv.authenticatedContext(uid, tokenFor(uid, options)).storage();
    storage.anon = testEnv.unauthenticatedContext().storage();
    storage.alice = ctx(UID.alice, {});
    storage.admin = ctx(UID.admin, {});
    storage.adminB = ctx(UID.acmeAdmin, { tenant: TENANT.acme });
    storage.wrongTenant = ctx(UID.acmeAdmin, { tenant: TENANT.wrong });
    storage.claimOnly = ctx(UID.claimOnly, { claims: ADMIN_CLAIMS });
    storage.sa = ctx(UID.sa, {});
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    if (withFirestore) {
      await testEnv.clearFirestore();
      await seed(testEnv);
    }
    await testEnv.clearStorage();
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const bucket = context.storage();
      await uploadBytes(ref(bucket, PRODUCT_IMAGE), file(1024), jpeg);
      await uploadBytes(ref(bucket, CATEGORY_IMAGE), file(1024), png);
      await uploadBytes(ref(bucket, BANNER_IMAGE), file(1024), jpeg);
      await uploadBytes(ref(bucket, ACME_IMAGE), file(1024), jpeg);
      await uploadBytes(ref(bucket, LEGACY_IMAGE), file(1024), jpeg);
      await uploadBytes(ref(bucket, OTHER_FOLDER), file(1024), jpeg);
      await uploadBytes(ref(bucket, PRIVATE_FILE), file(1024), { contentType: 'application/pdf' });
    });
  });

  // -------------------------------------------------------------------------
  describe('admin uploads', function () {
    beforeEach(needsFirestore);

    it('allows a 1 MB JPEG to Businesses/{bid}/Products/Images/{productId}/{name}', async function () {
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/1729412345678.jpg`), file(1 * MB), jpeg));
    });

    it('allows a PNG to Categories/Images and a JPEG to Banners/Images', async function () {
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Categories/Images/kids.png`), file(200 * 1024), png));
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Banners/Images/new.jpg`), file(200 * 1024), jpeg));
    });

    it('allows WebP and GIF images', async function () {
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/a.webp`), file(1024), { contentType: 'image/webp' }));
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/b.gif`), file(1024), { contentType: 'image/gif' }));
    });

    it('allows replacing an existing image', async function () {
      await allowed(uploadBytes(ref(storage.admin, PRODUCT_IMAGE), file(2048), jpeg));
    });

    it('allows a file just under 5 MB', async function () {
      await allowed(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/big.jpg`), file(5 * MB - 1), jpeg));
    });

    it('denies a file of exactly 5 MB', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/big.jpg`), file(5 * MB), jpeg));
    });

    it('denies a 6 MB JPEG', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/huge.jpg`), file(6 * MB), jpeg));
    });

    it('denies an SVG image', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/logo.svg`), file(1024), { contentType: 'image/svg+xml' }));
    });

    it('denies a HEIC image', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/photo.heic`), file(1024), { contentType: 'image/heic' }));
    });

    it('denies an upload without an image content type', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/unknown`), file(1024)));
    });

    it('denies an empty file', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/empty.jpg`), file(0), jpeg));
    });

    it('denies uploads outside the image folders, including other folders of the business', async function () {
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Users/alice/avatar.jpg`), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.admin, OTHER_FOLDER), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.admin, 'stray.jpg'), file(1024), jpeg));
    });

    it('denies uploads to the legacy single-store folders', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/p1/new.jpg'), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.admin, 'Categories/Images/new.png'), file(1024), png));
      await denied(deleteObject(ref(storage.admin, LEGACY_IMAGE)));
    });
  });

  // -------------------------------------------------------------------------
  describe('business isolation and the admin check', function () {
    beforeEach(needsFirestore);

    it('allows the acme admin (acme tenant) to upload to acme', async function () {
      await allowed(uploadBytes(ref(storage.adminB, `${ACME}/Products/Images/p2/a.jpg`), file(1024), jpeg));
      await allowed(deleteObject(ref(storage.adminB, ACME_IMAGE)));
    });

    it('denies an admin of one business uploading, listing or deleting in the other', async function () {
      await denied(uploadBytes(ref(storage.adminB, `${BABLI}/Products/Images/p2/a.jpg`), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.admin, `${ACME}/Products/Images/p2/a.jpg`), file(1024), jpeg));
      await denied(listAll(ref(storage.admin, `${ACME}/Products/Images/p1`)));
      await denied(deleteObject(ref(storage.admin, ACME_IMAGE)));
    });

    it('denies a token with the wrong tenant, an old admin:true claim without a role, and the Super Admin', async function () {
      await denied(uploadBytes(ref(storage.wrongTenant, `${ACME}/Products/Images/p2/a.jpg`), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.claimOnly, `${BABLI}/Products/Images/p2/a.jpg`), file(1024), jpeg));
      await denied(listAll(ref(storage.claimOnly, `${BABLI}/Products/Images/p1`)));
      await denied(uploadBytes(ref(storage.sa, `${BABLI}/Products/Images/p2/a.jpg`), file(1024), jpeg));
    });

    it('denies a business that does not exist', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Businesses/nobiz/Products/Images/p/a.jpg'), file(1024), jpeg));
    });

    it('a removed admin (role cleared) loses access immediately', async function () {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await updateDoc(doc(context.firestore(), `${BABLI}/Users/${UID.admin}`), { role: '' });
      });
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/a.jpg`), file(1024), jpeg));
      await denied(listAll(ref(storage.admin, `${BABLI}/Products/Images/p1`)));
    });

    it('a locked business: admins can list but not upload or delete', async function () {
      await testEnv.withSecurityRulesDisabled(async (context) => {
        await updateDoc(doc(context.firestore(), BABLI), { status: 'locked', lockMode: 'admin', lockReason: 'AMC unpaid' });
      });
      await denied(uploadBytes(ref(storage.admin, `${BABLI}/Products/Images/newp/a.jpg`), file(1024), jpeg));
      await denied(deleteObject(ref(storage.admin, PRODUCT_IMAGE)));
      await allowed(listAll(ref(storage.admin, `${BABLI}/Products/Images/p1`)));
    });
  });

  // -------------------------------------------------------------------------
  describe('shoppers and visitors', function () {
    // A signed-in request reaches firestore.get(), which needs the Firestore emulator.
    beforeEach(needsFirestore);

    it('denies a shopper uploading a product, category or banner image', async function () {
      await denied(uploadBytes(ref(storage.alice, `${BABLI}/Products/Images/p1/mine.jpg`), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.alice, `${BABLI}/Categories/Images/mine.png`), file(1024), png));
      await denied(uploadBytes(ref(storage.alice, `${BABLI}/Banners/Images/mine.jpg`), file(1024), jpeg));
    });

    it('denies a visitor uploading an image', async function () {
      await denied(uploadBytes(ref(storage.anon, `${BABLI}/Products/Images/p1/anon.jpg`), file(1024), jpeg));
    });

    it('denies a shopper replacing an existing image', async function () {
      await denied(uploadBytes(ref(storage.alice, PRODUCT_IMAGE), file(1024), jpeg));
    });

    it('denies a shopper deleting an image', async function () {
      await denied(deleteObject(ref(storage.alice, PRODUCT_IMAGE)));
    });
  });

  // -------------------------------------------------------------------------
  describe('reading, listing and deleting', function () {
    it('allows a visitor to download a product image (get)', async function () {
      const metadata = await allowed(getMetadata(ref(storage.anon, PRODUCT_IMAGE)));
      assert.equal(metadata.contentType, 'image/jpeg');
      const data = await allowed(getBytes(ref(storage.anon, PRODUCT_IMAGE)));
      assert.equal(data.byteLength, 1024);
    });

    it('allows a visitor to read category and banner images and their download URLs', async function () {
      await allowed(getMetadata(ref(storage.anon, CATEGORY_IMAGE)));
      await allowed(getDownloadURL(ref(storage.anon, CATEGORY_IMAGE)));
      await allowed(getMetadata(ref(storage.anon, BANNER_IMAGE)));
      await allowed(getMetadata(ref(storage.anon, ACME_IMAGE)));
    });

    it('allows a shopper to read a product image', async function () {
      await allowed(getMetadata(ref(storage.alice, PRODUCT_IMAGE)));
    });

    it('keeps legacy single-store images viewable (migrated products may link to them)', async function () {
      await allowed(getMetadata(ref(storage.anon, LEGACY_IMAGE)));
      await denied(listAll(ref(storage.anon, 'Products/Images/p1')));
    });

    it('denies reading files outside the image folders', async function () {
      await denied(getMetadata(ref(storage.anon, PRIVATE_FILE)));
      await denied(getMetadata(ref(storage.admin, PRIVATE_FILE)));
      await denied(getMetadata(ref(storage.anon, OTHER_FOLDER)));
    });

    it('denies a visitor listing the image folders', async function () {
      await denied(listAll(ref(storage.anon, `${BABLI}/Products/Images`)));
      await denied(listAll(ref(storage.anon, `${BABLI}/Products/Images/p1`)));
      await denied(listAll(ref(storage.anon, `${BABLI}/Categories/Images`)));
    });

    it('denies a shopper listing the image folders', async function () {
      needsFirestore.call(this);
      await denied(listAll(ref(storage.alice, `${BABLI}/Products/Images/p1`)));
    });

    it('allows an admin to list the image folders', async function () {
      needsFirestore.call(this);
      const result = await allowed(listAll(ref(storage.admin, `${BABLI}/Products/Images/p1`)));
      assert.deepEqual(result.items.map((item) => item.name), ['front.jpg']);
      await allowed(listAll(ref(storage.admin, `${BABLI}/Categories/Images`)));
    });

    it('allows an admin to delete product, category and banner images', async function () {
      needsFirestore.call(this);
      await allowed(deleteObject(ref(storage.admin, PRODUCT_IMAGE)));
      await allowed(deleteObject(ref(storage.admin, CATEGORY_IMAGE)));
      await allowed(deleteObject(ref(storage.admin, BANNER_IMAGE)));
    });

    it('denies an admin deleting files outside the image folders', async function () {
      await denied(deleteObject(ref(storage.admin, PRIVATE_FILE)));
      await denied(deleteObject(ref(storage.admin, OTHER_FOLDER)));
    });
  });
});
