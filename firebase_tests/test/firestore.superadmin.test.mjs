// Contract tests (superadmin-tests-no-rules): every write of the Super Admin
// app, replayed with the exact shapes of
// lib/data/super_admin/firestore_super_admin_repository.dart against the
// final ../firestore.rules. When the Dart code changes a write, change the
// matching function below in the same commit, so the rules and the app never
// drift apart.
//
// Transactions are replayed with runTransaction (same reads, then writes),
// batches with writeBatch. Run with `npm test` from firebase_tests/.

import assert from 'node:assert/strict';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  runTransaction,
  serverTimestamp,
  writeBatch,
} from 'firebase/firestore';
import { BIZ, TENANT, UID, bp, createTestEnv, keyHash, normaliseKey, seed, tokenFor } from './helpers.mjs';

const allowed = (promise) => assertSucceeds(promise);
const denied = (promise) => assertFails(promise);

const SA = UID.sa;
const updated = () => ({ updatedAt: serverTimestamp(), updatedBy: SA });
const created = () => ({ createdAt: serverTimestamp(), createdBy: SA });

/** AmcLogic.emptySummary plus the mirrored window (createBusiness). */
const emptySummary = (windowDays = 30) => ({ currentPeriodId: '', endDate: '', paymentStatus: '', state: 'none', windowDays });

/** BusinessProfile of the create-business form. */
function profileOf(bid, tenantId, overrides = {}) {
  return {
    name: 'Globex Fashion',
    legalName: 'Globex Fashion Pvt Ltd',
    gstin: '27AAPFU0939F1ZV',
    contact: { name: 'Asha', email: `owner@${bid}.in`, phone: '9876543210' },
    address: { line1: '12 MG Road', line2: '', city: 'Pune', state: 'Maharashtra', stateCode: '27', pin: '411001' },
    logoUrl: 'https://res.cloudinary.com/demo/logo.png',
    primaryColor: '#E91E63',
    tenantId,
    androidAppId: `com.example.${bid}`,
    ...overrides,
  };
}

/** BusinessProfile.toBusinessFields(). */
const businessFields = (p) => ({
  name: p.name,
  legalName: p.legalName,
  gstin: p.gstin,
  contact: p.contact,
  address: p.address,
  branding: { logoUrl: p.logoUrl, primaryColor: p.primaryColor },
  tenantId: p.tenantId,
  appIds: { android: p.androidAppId },
});

/** _publicProfile(). */
const publicProfileOf = (p, status, lockMode) => ({
  name: p.name,
  logoUrl: p.logoUrl,
  primaryColor: p.primaryColor,
  status,
  lockMode,
  supportEmail: p.contact.email,
  supportPhone: p.contact.phone,
  ...updated(),
});

/** _audit(): PlatformAuditLog entry plus the business copy. */
function audit(fs, set, { action, businessId, targetType, targetId, details = {}, businessTargetId, businessDetails }) {
  const entry = (id, d) => ({
    action,
    actorUid: SA,
    actorRole: 'superAdmin',
    ...(businessId != null ? { businessId } : {}),
    target: { type: targetType, id },
    details: d,
    createdAt: serverTimestamp(),
  });
  set(doc(collection(fs, 'PlatformAuditLog')), entry(targetId, details));
  if (businessId != null) {
    set(doc(collection(fs, bp(businessId, 'AuditLog'))), entry(businessTargetId ?? targetId, businessDetails ?? details));
  }
}

// ------------------------------------------------------------------ the app

const app = {
  /** createBusiness: one batch; Tenants/{tenantId} when not mapped yet. */
  async createBusiness(fs, bid, profile, { shippingFee = 79, freeShippingAbove = 999, windowDays = 30 } = {}) {
    let claim = false;
    if (profile.tenantId) {
      const mapping = await getDoc(doc(fs, `Tenants/${profile.tenantId}`));
      if (mapping.exists() && mapping.data().businessId !== bid) throw new Error('tenant taken');
      claim = !mapping.exists();
    }
    const batch = writeBatch(fs);
    batch.set(doc(fs, `Businesses/${bid}`), {
      businessId: bid, ...businessFields(profile), status: 'active', lockMode: '', lockReason: '',
      amc: emptySummary(windowDays), ...created(), ...updated(),
    });
    if (claim) batch.set(doc(fs, `Tenants/${profile.tenantId}`), { businessId: bid });
    batch.set(doc(fs, bp(bid, 'Public/profile')), publicProfileOf(profile, 'active', ''));
    batch.set(doc(fs, bp(bid, 'Settings/store')), {
      shippingFee, freeShippingAbove, contactEmail: profile.contact.email, contactPhone: profile.contact.phone, ...updated(),
    });
    batch.set(doc(fs, bp(bid, 'Integrations/cod')), {
      providerId: 'cod', allowed: false, keysManagedBy: 'admin', enabled: false,
      settings: { extraCharge: 0, maxOrderValue: null }, status: 'off', ...updated(),
    });
    audit(fs, batch.set.bind(batch), {
      action: 'business.create', businessId: bid, targetType: 'business', targetId: bid,
      details: { name: profile.name, tenantId: profile.tenantId, shippingFee },
    });
    return batch.commit();
  },

  /** updateProfile: business + (tenant claim) + Public/profile + Settings/store contact + audits. */
  async updateProfile(fs, bid, before, profile, { status = 'active', lockMode = '' } = {}) {
    let claim = false;
    if (profile.tenantId !== before.tenantId && profile.tenantId) {
      const mapping = await getDoc(doc(fs, `Tenants/${profile.tenantId}`));
      claim = !mapping.exists();
    }
    const store = (await getDoc(doc(fs, bp(bid, 'Settings/store')))).data();
    const batch = writeBatch(fs);
    batch.update(doc(fs, `Businesses/${bid}`), { ...businessFields(profile), ...updated() });
    if (claim) batch.set(doc(fs, `Tenants/${profile.tenantId}`), { businessId: bid });
    batch.set(doc(fs, bp(bid, 'Public/profile')), publicProfileOf(profile, status, lockMode));
    const follows = (v, prev) => v == null || v === '' || v === prev;
    const contact = {};
    if (store && follows(store.contactEmail, before.contact.email) && store.contactEmail !== profile.contact.email) contact.contactEmail = profile.contact.email;
    if (store && follows(store.contactPhone, before.contact.phone) && store.contactPhone !== profile.contact.phone) contact.contactPhone = profile.contact.phone;
    if (Object.keys(contact).length) batch.update(doc(fs, bp(bid, 'Settings/store')), { ...contact, ...updated() });
    audit(fs, batch.set.bind(batch), {
      action: 'business.update', businessId: bid, targetType: 'business', targetId: bid,
      details: { name: profile.name, ...(profile.tenantId !== before.tenantId ? { tenantId: profile.tenantId } : {}) },
    });
    return batch.commit();
  },

  /** setLock / unlock: business + Public/profile (set) + audits. */
  setLock(fs, bid, profile, { locked, mode = '', reason = '' }) {
    const status = locked ? 'locked' : 'active';
    const lockMode = locked ? mode : '';
    const batch = writeBatch(fs);
    batch.update(doc(fs, `Businesses/${bid}`), { status, lockMode, lockReason: locked ? reason : '', ...updated() });
    batch.set(doc(fs, bp(bid, 'Public/profile')), publicProfileOf(profile, status, lockMode));
    audit(fs, batch.set.bind(batch), {
      action: locked ? 'business.lock' : 'business.unlock', businessId: bid, targetType: 'business', targetId: bid,
      details: locked ? { mode: lockMode, reason } : {},
    });
    return batch.commit();
  },

  saveStoreSettings(fs, bid, { shippingFee, freeShippingAbove, contactEmail, contactPhone }) {
    const batch = writeBatch(fs);
    batch.set(doc(fs, bp(bid, 'Settings/store')), { shippingFee, freeShippingAbove, contactEmail, contactPhone, ...updated() });
    audit(fs, batch.set.bind(batch), {
      action: 'store_settings.update', businessId: bid, targetType: 'settings', targetId: 'store',
      details: { shippingFee, freeShippingAbove },
    });
    return batch.commit();
  },

  /** generateKey: AdminKeys/{sha256} + audits (business copy without the hash). */
  generateKey(fs, bid, key, { label = 'Owner', boundEmail = '', expiresAt = new Date(Date.now() + 30 * 864e5) } = {}) {
    const hash = keyHash(key);
    const last4 = normaliseKey(key).slice(-4);
    const batch = writeBatch(fs);
    batch.set(doc(fs, bp(bid, `AdminKeys/${hash}`)), {
      keyHash: hash, last4, label, boundEmail, status: 'unused', expiresAt: Timestamp.fromDate(expiresAt), ...created(),
    });
    audit(fs, batch.set.bind(batch), {
      action: 'admin_key.generate', businessId: bid, targetType: 'adminKey', targetId: hash, businessTargetId: '',
      details: { last4, label, boundEmail, expiresAt: expiresAt.toISOString() },
    });
    return batch.commit();
  },

  revokeKey(fs, bid, hash) {
    const batch = writeBatch(fs);
    batch.update(doc(fs, bp(bid, `AdminKeys/${hash}`)), { status: 'revoked', revokedAt: serverTimestamp(), revokedBy: SA });
    audit(fs, batch.set.bind(batch), { action: 'admin_key.revoke', businessId: bid, targetType: 'adminKey', targetId: hash, businessTargetId: '' });
    return batch.commit();
  },

  /** removeAdmin: role '' + registry removed + audits; withRole:false is the retry. */
  removeAdmin(fs, bid, uid, { withRole = true } = {}) {
    const batch = writeBatch(fs);
    if (withRole) batch.update(doc(fs, bp(bid, `Users/${uid}`)), { role: '' });
    batch.update(doc(fs, bp(bid, `Admins/${uid}`)), { status: 'removed', removedAt: serverTimestamp(), removedBy: SA });
    audit(fs, batch.set.bind(batch), {
      action: 'admin.remove', businessId: bid, targetType: 'admin', targetId: uid, details: { roleCleared: withRole },
    });
    return batch.commit();
  },

  /** createPeriod transaction (reads the business and every period first). */
  createPeriod(fs, bid, { startDate, endDate, amount, notes = '' }, summary) {
    const ref = doc(collection(fs, bp(bid, 'AmcPeriods')));
    return runTransaction(fs, async (tx) => {
      await tx.get(doc(fs, `Businesses/${bid}`));
      for (const d of (await getDocs(collection(fs, bp(bid, 'AmcPeriods')))).docs) await tx.get(d.ref);
      tx.set(ref, {
        startDate, endDate, amount, paidAmount: 0, paymentStatus: amount <= 0 ? 'paid' : 'unpaid', notes, paymentLinkUrl: '',
        ...created(), ...updated(),
      });
      tx.update(doc(fs, `Businesses/${bid}`), { amc: summary(ref.id), ...updated() });
      audit(fs, tx.set.bind(tx), {
        action: 'amc.period.create', businessId: bid, targetType: 'amcPeriod', targetId: ref.id, details: { startDate, endDate, amount },
      });
    }).then(() => ref.id);
  },

  /** updatePeriod transaction: period fields (paidAmount and creation kept), summary, audits. */
  updatePeriod(fs, bid, periodId, { startDate, endDate, amount, notes = '', paymentStatus }, summary, previous) {
    return runTransaction(fs, async (tx) => {
      await tx.get(doc(fs, `Businesses/${bid}`));
      for (const d of (await getDocs(collection(fs, bp(bid, 'AmcPeriods')))).docs) await tx.get(d.ref);
      tx.update(doc(fs, bp(bid, `AmcPeriods/${periodId}`)), { startDate, endDate, amount, paymentStatus, notes, ...updated() });
      tx.update(doc(fs, `Businesses/${bid}`), { amc: summary, ...updated() });
      audit(fs, tx.set.bind(tx), {
        action: 'amc.period.update', businessId: bid, targetType: 'amcPeriod', targetId: periodId,
        details: { startDate, endDate, amount, paymentStatus, previousStartDate: previous.startDate, previousEndDate: previous.endDate, previousAmount: previous.amount },
      });
    });
  },

  setPaymentLink(fs, bid, periodId, url) {
    const batch = writeBatch(fs);
    batch.update(doc(fs, bp(bid, `AmcPeriods/${periodId}`)), { paymentLinkUrl: url, ...updated() });
    audit(fs, batch.set.bind(batch), {
      action: 'amc.payment_link.set', businessId: bid, targetType: 'amcPeriod', targetId: periodId, details: { paymentLinkUrl: url },
    });
    return batch.commit();
  },

  /**
   * recordPayment transaction: counter (Receipts.allocate) {next, lastPayment},
   * the payment, the period's paidAmount/paymentStatus, the summary, audits.
   */
  recordPayment(fs, bid, { periodId, amount, mode = 'upi', reference = 'UPI 42', receivedAt = new Date('2026-11-06T10:00:00'), fy = '26-27' }, summaryOf) {
    const counterRef = doc(fs, `PlatformCounters/receipt_${fy}`);
    const paymentRef = doc(collection(fs, bp(bid, 'AmcPayments')));
    return runTransaction(fs, async (tx) => {
      const counter = await tx.get(counterRef);
      await tx.get(doc(fs, `Businesses/${bid}`));
      const periods = [];
      for (const d of (await getDocs(collection(fs, bp(bid, 'AmcPeriods')))).docs) {
        const snap = await tx.get(d.ref);
        periods.push({ id: snap.id, ...snap.data() });
      }
      const period = periods.find((p) => p.id === periodId);
      const next = counter.exists() ? counter.data().next : null;
      const sequence = next == null || next < 1 ? 1 : next;
      const receiptNo = `AMC/${fy}/${String(sequence).padStart(4, '0')}`;
      const data = { next: sequence + 1, lastPayment: paymentRef.path };
      if (next == null) tx.set(counterRef, data);
      else tx.update(counterRef, data);
      tx.set(paymentRef, {
        periodId, amount, mode, reference, receivedAt: Timestamp.fromDate(receivedAt), receiptNo, recordedBy: SA, createdAt: serverTimestamp(),
      });
      const paid = period.paidAmount + amount;
      const status = paid >= period.amount ? 'paid' : paid > 0 ? 'partial' : 'unpaid';
      tx.update(doc(fs, bp(bid, `AmcPeriods/${periodId}`)), { paidAmount: paid, paymentStatus: status, ...updated() });
      tx.update(doc(fs, `Businesses/${bid}`), { amc: summaryOf(periodId, status), ...updated() });
      audit(fs, tx.set.bind(tx), {
        action: 'amc.payment.record', businessId: bid, targetType: 'amcPayment', targetId: paymentRef.id,
        details: { periodId, amount, mode, receiptNo, paymentStatus: status },
      });
      return receiptNo;
    });
  },

  /** setIntegrationAccess transaction: update, or create switched off. */
  setIntegrationAccess(fs, bid, providerId, { allowed: allow, keysManagedBy }) {
    const ref = doc(fs, bp(bid, `Integrations/${providerId}`));
    return runTransaction(fs, async (tx) => {
      const snap = await tx.get(ref);
      let enabled;
      if (!snap.exists()) {
        enabled = false;
        tx.set(ref, {
          providerId, allowed: allow, keysManagedBy, enabled: false,
          settings: providerId === 'cod' ? { extraCharge: 0, maxOrderValue: null } : {}, status: 'off', ...updated(),
        });
      } else {
        enabled = allow ? snap.data().enabled === true : false;
        tx.update(ref, { allowed: allow, keysManagedBy, enabled, status: enabled ? 'on' : 'off', ...updated() });
      }
      audit(fs, tx.set.bind(tx), {
        action: 'integration.access', businessId: bid, targetType: 'integration', targetId: providerId,
        details: { allowed: allow, keysManagedBy, enabled },
      });
    });
  },

  /** seedCatalog: CatalogEntry.seed + one platform audit entry. */
  seedCatalog(fs) {
    const seedEntries = [
      ['cod', 'Cash on Delivery', 'payment', 'available', false, 'Customers pay in cash when the order is delivered.'],
      ['razorpay', 'Razorpay', 'payment', 'coming_soon', true, 'Online payments (cards, UPI, net banking).'],
      ['shiprocket', 'Shiprocket', 'shipping', 'coming_soon', true, 'Courier aggregation and shipping labels.'],
      ['unicommerce', 'Unicommerce', 'oms', 'coming_soon', true, 'Order and inventory management.'],
    ];
    const batch = writeBatch(fs);
    for (const [id, name, category, status, needsKeys, description] of seedEntries) {
      batch.set(doc(fs, `IntegrationCatalog/${id}`), { name, category, status, needsKeys, description, ...updated() });
    }
    audit(fs, batch.set.bind(batch), {
      action: 'catalog.seed', targetType: 'integrationCatalog', targetId: '', details: { providers: seedEntries.map((e) => e[0]).join(',') },
    });
    return batch.commit();
  },

  saveBranding(fs, branding) {
    const batch = writeBatch(fs);
    batch.set(doc(fs, 'PlatformSettings/branding'), { ...branding, ...updated() });
    audit(fs, batch.set.bind(batch), {
      action: 'platform.branding.update', targetType: 'platformSettings', targetId: 'branding', details: { platformName: branding.platformName },
    });
    return batch.commit();
  },

  /** saveDefaults, then the best-effort amc.windowDays mirror on every business. */
  async saveDefaults(fs, defaults, businesses) {
    const batch = writeBatch(fs);
    batch.set(doc(fs, 'PlatformSettings/defaults'), { ...defaults, ...updated() });
    audit(fs, batch.set.bind(batch), { action: 'platform.defaults.update', targetType: 'platformSettings', targetId: 'defaults', details: defaults });
    await batch.commit();
    const window = Math.min(366, Math.max(0, ...defaults.reminderDaysBefore, 0));
    const mirror = writeBatch(fs);
    for (const bid of businesses) {
      mirror.update(doc(fs, `Businesses/${bid}`), { 'amc.windowDays': window, 'amc.state': 'expiring', ...updated() });
    }
    return mirror.commit();
  },
};

// =============================================================================
describe('firestore.rules: Super Admin app write shapes (contract)', function () {
  let testEnv;
  let sa;
  let admin;
  let saInactive;
  const NEW = 'globex';
  const NEW_TENANT = 'globex-t2';

  before(async function () {
    testEnv = await createTestEnv({ firestore: true });
    sa = testEnv.authenticatedContext(SA, tokenFor(SA)).firestore();
    admin = testEnv.authenticatedContext(UID.admin, tokenFor(UID.admin)).firestore();
    saInactive = testEnv.authenticatedContext(UID.saInactive, tokenFor(UID.saInactive)).firestore();
  });

  after(async function () {
    await testEnv?.cleanup();
  });

  beforeEach(async function () {
    await testEnv.clearFirestore();
    await seed(testEnv);
  });

  const asRoot = (fn) => testEnv.withSecurityRulesDisabled((context) => fn(context.firestore()));
  const read = (path) => {
    let data;
    return asRoot(async (root) => { data = (await getDoc(doc(root, path))).data(); }).then(() => data);
  };

  describe('businesses', function () {
    it('createBusiness: business, Tenants claim, Public/profile, Settings/store, Integrations/cod and both audits in one batch', async function () {
      await allowed(app.createBusiness(sa, NEW, profileOf(NEW, NEW_TENANT)));
      assert.deepEqual(await read(`Tenants/${NEW_TENANT}`), { businessId: NEW });
      assert.equal((await read(`Businesses/${NEW}`)).amc.windowDays, 30);
    });

    it('createBusiness with a tenant the tool already mapped to it (no Tenants write)', async function () {
      await asRoot((root) => writeBatch(root).set(doc(root, `Tenants/${NEW_TENANT}`), { businessId: NEW }).commit());
      await allowed(app.createBusiness(sa, NEW, profileOf(NEW, NEW_TENANT)));
    });

    it("createBusiness is refused for another business's tenant, the pool, or by an inactive Super Admin / admin", async function () {
      await assert.rejects(app.createBusiness(sa, NEW, profileOf(NEW, TENANT.acme)), /tenant taken/);
      await denied(app.createBusiness(sa, NEW, profileOf(NEW, '')));
      await denied(app.createBusiness(saInactive, NEW, profileOf(NEW, NEW_TENANT)));
      await denied(app.createBusiness(admin, NEW, profileOf(NEW, NEW_TENANT)));
    });

    it('updateProfile: contact follows into Settings/store; a tenant change claims the new tenant', async function () {
      const before = profileOf(NEW, NEW_TENANT);
      await allowed(app.createBusiness(sa, NEW, before));
      const after = profileOf(NEW, 'globex-t3', { name: 'Globex Two', contact: { name: 'Asha', email: 'help@globex.in', phone: '9000000000' } });
      await allowed(app.updateProfile(sa, NEW, before, after));
      const store = await read(bp(NEW, 'Settings/store'));
      assert.equal(store.contactEmail, 'help@globex.in');
      assert.equal(store.contactPhone, '9000000000');
      assert.deepEqual(await read('Tenants/globex-t3'), { businessId: NEW });
      assert.equal((await read(`Businesses/${NEW}`)).tenantId, 'globex-t3');
    });

    it('updateProfile of a seeded business without a tenant change (acme)', async function () {
      const acme = profileOf(BIZ.acme, TENANT.acme, { name: 'Acme Stores' });
      await allowed(app.updateProfile(sa, BIZ.acme, { ...acme, contact: { name: 'Owner', email: 'owner@acme.example', phone: '+91 99999 00000' } }, acme));
    });

    it('lock (admin, all) and unlock write the business and Public/profile together', async function () {
      const p = profileOf(BIZ.babli, '', { name: 'Babli Fashions' });
      await allowed(app.setLock(sa, BIZ.babli, p, { locked: true, mode: 'admin', reason: 'AMC unpaid' }));
      await allowed(app.setLock(sa, BIZ.babli, p, { locked: true, mode: 'all', reason: 'AMC unpaid' }));
      assert.equal((await read(bp(BIZ.babli, 'Public/profile'))).lockMode, 'all');
      await allowed(app.setLock(sa, BIZ.babli, p, { locked: false }));
      assert.equal((await read(bp(BIZ.babli, 'Public/profile'))).status, 'active');
    });

    it('saveStoreSettings', async function () {
      await allowed(app.saveStoreSettings(sa, BIZ.acme, { shippingFee: 49, freeShippingAbove: null, contactEmail: '', contactPhone: '' }));
      await allowed(app.saveStoreSettings(sa, BIZ.acme, { shippingFee: 0, freeShippingAbove: 1999, contactEmail: 'a@acme.in', contactPhone: '+91 1' }));
    });
  });

  describe('licence keys and admins', function () {
    it('generateKey (unbound and email-bound) and revokeKey', async function () {
      await allowed(app.generateKey(sa, BIZ.acme, 'GLBX-AAAA-BBBB-CCCC'));
      await allowed(app.generateKey(sa, BIZ.acme, 'GLBX-DDDD-EEEE-FFFF', { label: 'Manager', boundEmail: 'boss@acme.in' }));
      await allowed(app.revokeKey(sa, BIZ.acme, keyHash('GLBX-AAAA-BBBB-CCCC')));
      await denied(app.revokeKey(sa, BIZ.babli, keyHash('BBL3-USED-ALRE-ADY7')));     // used keys stay used
    });

    it('lists keys newest first (watchKeys) and admins (watchAdmins)', async function () {
      await allowed(getDocs(query(collection(sa, bp(BIZ.babli, 'AdminKeys')), orderBy('createdAt', 'desc'))));
      await allowed(getDocs(collection(sa, bp(BIZ.babli, 'Admins'))));
    });

    it('removeAdmin, and the retry without the role when the role is already cleared', async function () {
      await allowed(app.removeAdmin(sa, BIZ.babli, UID.admin2));
      await asRoot(async (root) => {
        const batch = writeBatch(root);
        batch.update(doc(root, bp(BIZ.babli, `Users/${UID.roleOnly}`)), { role: '' });
        await batch.commit();
      });
      await denied(app.removeAdmin(sa, BIZ.babli, UID.roleOnly));
      await allowed(app.removeAdmin(sa, BIZ.babli, UID.roleOnly, { withRole: false }));
    });

    it('removeAdmin of an acme admin (project-level Super Admin)', async function () {
      await allowed(app.removeAdmin(sa, BIZ.acme, UID.acmeAdmin));
    });
  });

  describe('AMC', function () {
    // AmcLogic.summary with the window mirrored.
    const summary = (currentPeriodId, endDate, paymentStatus, state = 'ok', windowDays = 30) =>
      ({ currentPeriodId, endDate, paymentStatus, state, windowDays });

    it('createPeriod, updatePeriod and setPaymentLink (transactions and batch)', async function () {
      const id = await app.createPeriod(sa, BIZ.acme, { startDate: '2027-04-01', endDate: '2028-03-31', amount: 15000, notes: 'Renewal' },
        // An unpaid renewal: the current period to pay, valid through the paid one.
        (pid) => summary(pid, '2027-03-31', 'unpaid'));
      await allowed(app.updatePeriod(sa, BIZ.acme, id, { startDate: '2027-04-01', endDate: '2028-03-31', amount: 12000, notes: '', paymentStatus: 'unpaid' },
        summary(id, '2027-03-31', 'unpaid'), { startDate: '2027-04-01', endDate: '2028-03-31', amount: 15000 }));
      await allowed(app.setPaymentLink(sa, BIZ.acme, id, 'https://rzp.io/l/abc123'));
      await allowed(app.setPaymentLink(sa, BIZ.acme, id, ''));
      await denied(app.setPaymentLink(sa, BIZ.acme, id, 'HTTPS://rzp.io/l/abc123'));    // the validator now refuses this too
      const period = await read(bp(BIZ.acme, `AmcPeriods/${id}`));
      assert.equal(period.amount, 12000);
      assert.equal(period.createdBy, SA);
    });

    it('recordPayment bumps the counter it names, and creates a new year\'s counter at next 2', async function () {
      let receipt;
      await allowed(app.recordPayment(sa, BIZ.babli, { periodId: 'p2026', amount: 500 }, (pid, status) => summary(pid, '2027-03-31', status))
        .then((r) => { receipt = r; }));
      assert.equal(receipt, 'AMC/26-27/0005');
      const counter = await read('PlatformCounters/receipt_26-27');
      assert.equal(counter.next, 6);
      assert.match(counter.lastPayment, /^Businesses\/babli\/AmcPayments\/[A-Za-z0-9]{20}$/);
      await allowed(app.recordPayment(sa, BIZ.acme, { periodId: 'p2026', amount: 500 }, (pid, status) => summary(pid, '2027-03-31', status))
        .then((r) => { receipt = r; }));
      assert.equal(receipt, 'AMC/26-27/0006');
      await allowed(app.recordPayment(sa, BIZ.acme, { periodId: 'p2026', amount: 500, receivedAt: new Date('2027-04-02T10:00:00'), fy: '27-28' },
        (pid, status) => summary(pid, '2027-03-31', status, 'expired')).then((r) => { receipt = r; }));
      assert.equal(receipt, 'AMC/27-28/0001');
      assert.equal((await read('PlatformCounters/receipt_27-28')).next, 2);
    });

    it('reads periods, payments (watchPeriods / watchPayments) and the counter', async function () {
      await allowed(getDocs(collection(sa, bp(BIZ.acme, 'AmcPeriods'))));
      await allowed(getDocs(collection(sa, bp(BIZ.acme, 'AmcPayments'))));
      await allowed(getDoc(doc(sa, 'PlatformCounters/receipt_26-27')));
    });
  });

  describe('integrations and platform settings', function () {
    it('setIntegrationAccess: allow / disallow an existing provider, create a missing one switched off', async function () {
      await allowed(app.setIntegrationAccess(sa, BIZ.babli, 'cod', { allowed: false, keysManagedBy: 'admin' }));
      await allowed(app.setIntegrationAccess(sa, BIZ.babli, 'cod', { allowed: true, keysManagedBy: 'superAdmin' }));
      await allowed(app.setIntegrationAccess(sa, BIZ.babli, 'razorpay', { allowed: false, keysManagedBy: 'superAdmin' }));
      await denied(app.setIntegrationAccess(sa, BIZ.babli, 'razorpay', { allowed: true, keysManagedBy: 'superAdmin' }));   // coming_soon
      await allowed(app.setIntegrationAccess(sa, BIZ.acme, 'shiprocket', { allowed: false, keysManagedBy: 'admin' }));
    });

    it('seedCatalog, saveBranding (empty poweredByText) and saveDefaults with the window mirror', async function () {
      await allowed(app.seedCatalog(sa));
      await allowed(app.saveBranding(sa, {
        platformName: 'Acme Cloud', logoUrl: '', copyrightText: '© 2026 Acme Cloud. All rights reserved.', poweredByText: '',
        supportEmail: '', supportPhone: '', termsUrl: '', privacyUrl: '',
      }));
      await allowed(app.saveDefaults(sa, { reminderDaysBefore: [60, 30, 7], reminderRepeatAfterDays: 7, keyExpiryDays: 30, defaultShippingFee: 99 },
        [BIZ.babli, BIZ.acme]));
      assert.equal((await read(`Businesses/${BIZ.acme}`)).amc.windowDays, 60);
      await denied(writeBatch(sa).update(doc(sa, `Businesses/${BIZ.acme}`), { 'amc.windowDays': 400, ...updated() }).commit());
    });

    it('reads the Super Admin screens need: businesses, catalog, audit logs, defaults, branding, own PlatformAdmins, a Tenants mapping', async function () {
      await allowed(getDocs(collection(sa, 'Businesses')));
      await allowed(getDocs(collection(sa, 'IntegrationCatalog')));
      await allowed(getDocs(collection(sa, bp(BIZ.acme, 'Integrations'))));
      await allowed(getDocs(query(collection(sa, 'PlatformAuditLog'), orderBy('createdAt', 'desc'), limit(200))));
      await allowed(getDocs(query(collection(sa, bp(BIZ.acme, 'AuditLog')), orderBy('createdAt', 'desc'), limit(200))));
      await allowed(getDoc(doc(sa, 'PlatformSettings/defaults')));
      await allowed(getDoc(doc(sa, 'PlatformSettings/branding')));
      await allowed(getDoc(doc(sa, `PlatformAdmins/${SA}`)));
      await allowed(getDoc(doc(sa, `Tenants/${TENANT.acme}`)));
      await allowed(getDoc(doc(sa, bp(BIZ.acme, 'Settings/store'))));
    });
  });
});
