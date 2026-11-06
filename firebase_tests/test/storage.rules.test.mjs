// Emulator tests for ../storage.rules.
// Run with `npm test` (starts and stops the emulators) from firebase_tests/.
//
// When the Firestore emulator runs as well (`npm test`), the admin's
// Users/{uid}.role mirror is seeded too, and the optional hardened isAdmin()
// from storage.rules (claim AND Firestore role) is tested. With
// `npm run test:storage` those tests are reported as pending.

import assert from 'node:assert/strict';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';
import {
  deleteObject,
  getBytes,
  getDownloadURL,
  getMetadata,
  listAll,
  ref,
  uploadBytes,
} from 'firebase/storage';
import { ADMIN_CLAIMS, UID, createTestEnv, readRules, signupDoc } from './helpers.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

const withFirestore = Boolean(process.env.FIRESTORE_EMULATOR_HOST);

/** Users/{uid} documents for the role mirror (only when Firestore runs). */
async function seedRoleMirror(testEnv) {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, `Users/${UID.admin}`), { ...signupDoc(UID.admin), role: 'admin' });
    await setDoc(doc(db, `Users/${UID.claimOnly}`), signupDoc(UID.claimOnly));
  });
}

/**
 * storage.rules with the commented "Optional hardened version" of isAdmin()
 * switched on (and the claim-only version removed), exactly as the store
 * owner would enable it.
 */
function hardenedStorageRules(text) {
  const lines = text.split(/\r?\n/);
  const marker = lines.findIndex((line) => line.includes('Optional hardened version'));
  if (marker < 0) {
    if (/firestore\.get\(/.test(text)) return text; // already enabled
    throw new Error('storage.rules no longer contains the optional hardened isAdmin()');
  }
  const block = [];
  for (let i = marker + 1; i < lines.length && lines[i].trim().startsWith('//'); i += 1) {
    block.push(lines[i].replace(/^(\s*)\/\/ ?/, '$1'));
  }
  const start = lines.findIndex((line) => /^\s*function isAdmin\(\) \{/.test(line));
  const end = lines.findIndex((line, i) => i > start && /^\s*\}\s*$/.test(line));
  assert.ok(start >= 0 && end > start && end < marker, 'claim-only isAdmin() not found before the hardened version');
  const result = [
    ...lines.slice(0, start),
    ...block,
    ...lines.slice(end + 1, marker),
    ...lines.slice(marker + 1 + block.length),
  ].join('\n');
  assert.equal(result.match(/function isAdmin\(\)/g).length, 1);
  assert.match(result, /firestore\.get\(/);
  return result;
}

const MB = 1024 * 1024;
const file = (size) => new Uint8Array(size); // contents do not matter to the rules
const jpeg = { contentType: 'image/jpeg' };
const png = { contentType: 'image/png' };

const PRODUCT_IMAGE = 'Products/Images/p1/front.jpg';
const CATEGORY_IMAGE = 'Categories/Images/men.png';
const PRIVATE_FILE = 'private/report.pdf';

describe('storage.rules', function () {
  let testEnv;
  const storage = {};

  before(async function () {
    testEnv = await createTestEnv({ storage: true, firestore: withFirestore });
    storage.anon = testEnv.unauthenticatedContext().storage();
    storage.alice = testEnv.authenticatedContext(UID.alice).storage();
    storage.admin = testEnv.authenticatedContext(UID.admin, ADMIN_CLAIMS).storage();
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    if (withFirestore) await seedRoleMirror(testEnv);
    await testEnv.clearStorage();
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const bucket = context.storage();
      await uploadBytes(ref(bucket, PRODUCT_IMAGE), file(1024), jpeg);
      await uploadBytes(ref(bucket, CATEGORY_IMAGE), file(1024), png);
      await uploadBytes(ref(bucket, PRIVATE_FILE), file(1024), { contentType: 'application/pdf' });
    });
  });

  // -------------------------------------------------------------------------
  describe('admin uploads', function () {
    it('allows a 1 MB JPEG to Products/Images/{productId}/{name}', async function () {
      await allowed(uploadBytes(ref(storage.admin, 'Products/Images/newp/1729412345678.jpg'), file(1 * MB), jpeg));
    });

    it('allows a PNG to Categories/Images/{name}', async function () {
      await allowed(uploadBytes(ref(storage.admin, 'Categories/Images/kids.png'), file(200 * 1024), png));
    });

    it('allows WebP and GIF images', async function () {
      await allowed(uploadBytes(ref(storage.admin, 'Products/Images/newp/a.webp'), file(1024), { contentType: 'image/webp' }));
      await allowed(uploadBytes(ref(storage.admin, 'Products/Images/newp/b.gif'), file(1024), { contentType: 'image/gif' }));
    });

    it('allows replacing an existing image', async function () {
      await allowed(uploadBytes(ref(storage.admin, PRODUCT_IMAGE), file(2048), jpeg));
    });

    it('allows a file just under 5 MB', async function () {
      await allowed(uploadBytes(ref(storage.admin, 'Products/Images/newp/big.jpg'), file(5 * MB - 1), jpeg));
    });

    it('denies a file of exactly 5 MB', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/big.jpg'), file(5 * MB), jpeg));
    });

    it('denies a 6 MB JPEG', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/huge.jpg'), file(6 * MB), jpeg));
    });

    it('denies an SVG image', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/logo.svg'), file(1024), { contentType: 'image/svg+xml' }));
    });

    it('denies a HEIC image', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/photo.heic'), file(1024), { contentType: 'image/heic' }));
    });

    it('denies an upload without an image content type', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/unknown'), file(1024)));
    });

    it('denies an empty file', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Products/Images/newp/empty.jpg'), file(0), jpeg));
    });

    it('denies uploads outside the product and category image folders', async function () {
      await denied(uploadBytes(ref(storage.admin, 'Users/alice/avatar.jpg'), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.admin, 'stray.jpg'), file(1024), jpeg));
    });
  });

  // -------------------------------------------------------------------------
  describe('customers and visitors', function () {
    it('denies a customer uploading a product or category image', async function () {
      await denied(uploadBytes(ref(storage.alice, 'Products/Images/p1/mine.jpg'), file(1024), jpeg));
      await denied(uploadBytes(ref(storage.alice, 'Categories/Images/mine.png'), file(1024), png));
    });

    it('denies a visitor uploading an image', async function () {
      await denied(uploadBytes(ref(storage.anon, 'Products/Images/p1/anon.jpg'), file(1024), jpeg));
    });

    it('denies a customer replacing an existing image', async function () {
      await denied(uploadBytes(ref(storage.alice, PRODUCT_IMAGE), file(1024), jpeg));
    });

    it('denies a customer deleting an image', async function () {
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

    it('allows a visitor to read a category image and its download URL', async function () {
      await allowed(getMetadata(ref(storage.anon, CATEGORY_IMAGE)));
      await allowed(getDownloadURL(ref(storage.anon, CATEGORY_IMAGE)));
    });

    it('allows a customer to read a product image', async function () {
      await allowed(getMetadata(ref(storage.alice, PRODUCT_IMAGE)));
    });

    it('denies reading files outside the image folders', async function () {
      await denied(getMetadata(ref(storage.anon, PRIVATE_FILE)));
      await denied(getMetadata(ref(storage.admin, PRIVATE_FILE)));
    });

    it('denies a visitor listing the image folders', async function () {
      await denied(listAll(ref(storage.anon, 'Products/Images')));
      await denied(listAll(ref(storage.anon, 'Products/Images/p1')));
      await denied(listAll(ref(storage.anon, 'Categories/Images')));
    });

    it('denies a customer listing the image folders', async function () {
      await denied(listAll(ref(storage.alice, 'Products/Images/p1')));
    });

    it('allows an admin to list the image folders', async function () {
      const result = await allowed(listAll(ref(storage.admin, 'Products/Images/p1')));
      assert.deepEqual(result.items.map((item) => item.name), ['front.jpg']);
      await allowed(listAll(ref(storage.admin, 'Categories/Images')));
    });

    it('allows an admin to delete product and category images', async function () {
      await allowed(deleteObject(ref(storage.admin, PRODUCT_IMAGE)));
      await allowed(deleteObject(ref(storage.admin, CATEGORY_IMAGE)));
    });

    it('denies an admin deleting files outside the image folders', async function () {
      await denied(deleteObject(ref(storage.admin, PRIVATE_FILE)));
    });
  });
});

// The variant the store owner can switch on in storage.rules: the admin must
// also have role == 'admin' on Users/{uid} in Firestore (immediate revocation).
describe('storage.rules optional hardened isAdmin() (needs the Firestore emulator)', function () {
  let testEnv;
  const storage = {};

  before(async function () {
    if (!withFirestore) this.skip();
    testEnv = await createTestEnv({
      storage: true,
      firestore: true,
      storageRules: hardenedStorageRules(readRules('storage.rules')),
    });
    storage.anon = testEnv.unauthenticatedContext().storage();
    storage.admin = testEnv.authenticatedContext(UID.admin, ADMIN_CLAIMS).storage();
    storage.claimOnly = testEnv.authenticatedContext(UID.claimOnly, ADMIN_CLAIMS).storage();
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    await seedRoleMirror(testEnv);
    await testEnv.clearStorage();
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await uploadBytes(ref(context.storage(), PRODUCT_IMAGE), file(1024), jpeg);
    });
  });

  it('allows an admin with the claim and the role mirror to upload, list and delete', async function () {
    await allowed(uploadBytes(ref(storage.admin, 'Products/Images/newp/a.jpg'), file(1 * MB), jpeg));
    await allowed(listAll(ref(storage.admin, 'Products/Images/p1')));
    await allowed(deleteObject(ref(storage.admin, PRODUCT_IMAGE)));
  });

  it('denies an admin whose role mirror was removed (claim only) from uploading, listing or deleting', async function () {
    await denied(uploadBytes(ref(storage.claimOnly, 'Products/Images/newp/a.jpg'), file(1024), jpeg));
    await denied(listAll(ref(storage.claimOnly, 'Products/Images/p1')));
    await denied(deleteObject(ref(storage.claimOnly, PRODUCT_IMAGE)));
  });

  it('still lets visitors view product images', async function () {
    await allowed(getMetadata(ref(storage.anon, PRODUCT_IMAGE)));
  });
});
