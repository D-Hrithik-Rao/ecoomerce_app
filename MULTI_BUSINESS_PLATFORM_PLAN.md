# Multi-Business Platform with Super Admin: Implementation Plan (v2)

**Project:** Babli Fashions Flutter app, extended into a platform you sell to businesses
**Date:** 2026-11-06
**Status:** Plan for review. No source code, security rules, configuration or data was changed.

**Changes since v1 (2026-11-05):** this version is rebuilt around your answers to the questions:
- Each business gets **its own branded app**.
- Business admins are activated with **licence keys**.
- AMC is **per business**, and nothing locks automatically.
- The **Super Admin has a separate app**.
- **Each business has separate shopper accounts**.
- The first version has **Cash on Delivery only**.
- **Babli is client business #1**.

The owner/manager/staff roles and the "support access" mode from v1 have been removed.

File references are relative to the project root.

---

## 0. Confirmed requirements

| # | Requirement |
|---|---|
| R1 | Each business that buys the app gets **its own branded app**: its own name, logo and Play Store listing. |
| R2 | The public can sign up **only as users (shoppers)** of that business. No one can create a business or become an admin without the Super Admin. |
| R3 | **Only the Super Admin creates businesses.** For each admin it generates a **licence key**, which the admin **enters once** to activate their account. A business can have **several admins, each with their own key, all with equal access**. |
| R4 | **The AMC is per business** and runs in billing periods. The system **only sends reminders**; the Super Admin locks a business by hand when needed. AMC payments are **recorded offline, or paid online through a Razorpay payment link from your own account**. |
| R5 | **One shared Firebase project.** Each business's data is kept strictly separate. |
| R6 | The **Super Admin has a separate app** (same codebase, different build). |
| R7 | **Each business has separate shopper accounts.** The same email can register separately in each business's app. |
| R8 | **Shipping and payment options:** the Super Admin chooses which ones each business may use. Either the Super Admin or the business admin enters the provider keys, decided per business. **Version 1 has Cash on Delivery only**; Razorpay, Shiprocket and Unicommerce come later. |
| R9 | **Babli Fashions is client business #1.** Its products, users, orders and current admin move into it. |
| R10 | **The copyright belongs to the Super Admin.** The platform name, logo and copyright text, and each business's name, logo and so on, are **settings you can change later**, not fixed in the code. |

---

## 1. What exists today (findings from the code)

- **One Flutter app** contains both the shopper screens and an admin dashboard. Admin modules: products with SKU and Excel/CSV bulk upload, categories, banners, orders with stages, users.
  - The backend is Firebase only: Auth, Firestore, Cloud Functions in TypeScript, and Storage. Images go to Cloudinary.
  - Android is configured. Web is configured but has never been built.
- **Admin today:** the claim `admin:true` plus `Users/{uid}.role == 'admin'` (`firestore.rules:72-77`).
  - It covers **the whole platform**: admins can list every user and every order (`firestore.rules:464,496-498`).
  - Firestore has no idea of a "business".
- **Shopper data sits in top-level collections:** `Products`, `Categories`, `Banners`, and `Users/{uid}` with `Cart`, `Favorites` and `Orders`. The paths are written as literal strings in the data sources.
- **Payment: none.**
  - Orders are written straight from the app with five fields (`firestore.rules:220-229`). In practice this behaves as Cash on Delivery.
  - Shipping is a flat ₹99 in code and is **not saved** on the order (`lib/common/helper/cart/cart.dart:5`).
- **Role routing is written in five places**: `splash.dart`, `enter_password.dart`, `gender_and_age_selection.dart`, `admin_dashboard_tile.dart` and `admin_guard.dart`. This needs one shared session check before new roles are added.
- **Theme and logo are fixed when the app is built**: `core/configs/theme/*`, `assets/vectors/logo.svg`.
- **Nothing on the backend has been deployed.** Rules, functions and the first admin were never deployed or created.
- **Tests:** 495 Flutter, 304 rules, 105 functions and 106 tool tests passed at the last recorded run.

> **Urgent, whatever you decide about this project:** the live database was left in open test mode, with an expiry around early November 2026, which is now. **Update 2026-11-07:** v1 is built in free-plan (Spark) mode (`MULTI_BUSINESS_SPEC.md` §0 overrides this plan where they differ: no Cloud Functions, no Storage, no custom claims). Go live with the ordered owner runbook in [IMPLEMENTATION_REPORT.md](IMPLEMENTATION_REPORT.md#multi-business-v1--owner-setup-runbook): it deploys `firestore.rules` **with** `firestore.indexes.json`; `storage.rules` only after a Blaze upgrade. The old §7 and §9 there are superseded.

---

## 2. Recommended architecture

```
  ┌─────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
  │ Super Admin app     │   │ Babli app (branded)  │   │ Business X app       │
  │ (yours only)        │   │ shopper + admin      │   │ (branded)            │
  │ main_super_admin    │   │ BUSINESS_ID=babli    │   │ BUSINESS_ID=x        │
  └─────────┬───────────┘   └──────────┬───────────┘   └──────────┬───────────┘
            │ no tenant                │ tenant "babli"           │ tenant "x"
  ┌─────────▼───────────────────────────▼──────────────────────────▼───────────┐
  │                        ONE Firebase project                                 │
  │  Auth with Identity Platform: one separate user pool (tenant) per business  │
  │  Firestore:  PlatformSettings, PlatformAdmins, IntegrationCatalog, …        │
  │              Businesses/{bid}/  Users, Orders, Products, Categories,        │
  │                                 Banners, AdminKeys, AmcPeriods, …           │
  │  Cloud Functions: key activation, business creation, AMC reminders,         │
  │                   payment links, (later) Razorpay/Shiprocket/Unicommerce    │
  └─────────────────────────────────────────────────────────────────────────────┘
```

| Decision | Choice | Why |
|---|---|---|
| Backend | One Firebase project for everything | Your answer (R5). One place to manage, one deployment, cheapest to run |
| Keeping business data apart | Everything a business owns lives under `Businesses/{businessId}/…`, and the rules take the business from the path | The path itself is the boundary, which is simple to check and hard to get wrong. Today's structure is reused with a prefix |
| Separate shopper accounts | **Firebase Identity Platform multi-tenancy**: one tenant (separate user pool) per business. The branded app selects its tenant at startup | Required by R7. Plain Firebase Auth allows one account per email per project. A tenant per business also makes a login from business A unusable at business B |
| Admins | Users in the business's tenant with the claim `{admin:true, bid}` **and** `role:'admin'` on their profile. Created **only by key activation** | Same two-part check as today, now scoped to one business (R2, R3) |
| Super Admin | A project-level account (no tenant) with claim `{sa:true}` **and** a `PlatformAdmins/{uid}` document. Created only by a local tool | It can't be signed up from any app |
| Super Admin app | A separate build of the same codebase: `lib/main_super_admin.dart`, Android plus web | Your answer (R6). The businesses' apps never contain Super Admin screens |
| Branded apps | Same codebase. A build script fills in the business's app name, package ID, icon, `BUSINESS_ID` and `TENANT_ID`. Inside the app, name, logo, colours and copyright load at runtime | R1, R10 |
| Shipping and payments | An on/off framework per business, controlled by the Super Admin. **v1 provider: Cash on Delivery**, with the shipping fee as a business setting. Online providers plug into the same framework later | R8 |
| Where privileged work happens | Cloud Functions only. Provider secrets are never on a phone | Security |

---

## 3. Super Admin app: functionality

| Area | What the Super Admin can do |
|---|---|
| **Dashboard** | Count of businesses (active or locked); AMCs expiring in 30 days; expired AMCs; payments due; amount collected this month and this financial year; recent activity |
| **Businesses** | Create a business (this also creates its login pool); edit profile and branding (name, logo, colours, contact, GSTIN); set the shipping defaults; **lock or unlock by hand** with a reason, choosing *admin panel only* or *admin panel and store* |
| **Admins and keys** | **Generate a licence key** for a new admin (optionally tied to an email; expires if unused); copy or share it; revoke unused keys; see which keys were used, by whom and when; **disable or remove an admin** |
| **AMC** | Create billing periods (start, end, amount); renew; record offline payments; **send a Razorpay payment link** from your own account; see reminders sent; receipts |
| **Shipping and payments** | For each business, **allow or block each provider**, and choose **who enters its keys** (Super Admin or business admin); see each provider's status |
| **Platform settings** | **Platform name, logo, copyright text, "Powered by" line**, support phone and email, terms and privacy links, reminder days, key expiry, your Razorpay keys for payment links |
| **Activity log** | Every Super Admin and admin action, with who, what and when |
| **Safeguards** | Super Admin accounts are created only by `tool/admin --super-admin` on your computer. Keep at least one Super Admin. Use a separate account from the Babli admin |

By default the Super Admin sees **totals** for each business (users, orders, sales), not the individual shoppers' personal data. This is open question Q2.

---

## 4. Business onboarding and admin licence keys

### 4.1 Selling to a new business

1. **Create the business** in the Super Admin app: business name, contact, logo, colours, shipping fee and the first AMC period. The server creates `Businesses/{bid}` and the business's **Identity Platform tenant**, then stores the `tenantId`.
2. **Build the branded app.** The build script uses the business's config (app name, package ID, icon, `BUSINESS_ID`, `TENANT_ID`). It is then published to the Play Store (Q4: whose developer account?).
3. **Generate the admin keys** (one per admin) and send them to the business.
4. **Activate.** The business admin opens their app, taps **"Admin? Activate with key"**, and enters the key, name, email and password. The admin dashboard opens.
5. **The admin sets up the store:** products (including bulk upload), categories, banners, shipping fee, and Cash on Delivery if the Super Admin has allowed it.
6. **Shoppers sign up in that app** and belong only to that business.

### 4.2 Licence key design

**Format.** For example `BBL7-K9Q2-MXD4-TPRA`: 16 random characters with no look-alike characters (0/O, 1/I), about 80 bits of randomness.

**Storage**
- Only a **SHA-256 hash** plus the last 4 characters are stored.
- The full key is **shown once** to the Super Admin, with Copy and Share buttons. If it is lost, the Super Admin revokes it and generates a new one.

**Rules**
- A key belongs to one business and works **only once**.
- Unused keys expire (default 30 days, which you can change).
- A key can optionally be tied to one email address.
- The Super Admin can revoke a key at any time.

**Activation** (`activateAdminKey` Cloud Function), run after the person has created or signed into an account **in that business's app**:
1. The function checks:
   - the key hash exists in `Businesses/{bid}/AdminKeys`
   - the caller's tenant is that business's tenant
   - the key is unused, not revoked and not expired
   - the email matches, if the key is tied to one
2. In **one transaction** it then:
   - marks the key used (by uid, at a time)
   - sets `role:'admin'` on the profile
   - sets the claims `{admin:true, bid}`
   - writes the activity log
3. The app refreshes its login token, then opens the dashboard.
4. Failed attempts are rate-limited (e.g. 5 per hour per account).

**Removing an admin (Super Admin).** Clears the role and claims and signs that admin out of all devices (token revocation through the tenant).

**Admins can no longer make other users admins.** The "make admin" switch in today's Users screen is removed, because only the Super Admin creates admins (R2, R3).

### 4.3 Locking a business (manual only)

The Super Admin chooses **Lock**, writes a reason, and picks a mode:

| Lock mode | Business admins | Shoppers |
|---|---|---|
| **Admin panel only** | See "Your account is locked. Contact <platform support>" and can't make changes | Store works as normal |
| **Admin panel and store** | Same as above | See "Store temporarily unavailable" and can't order |

**Unlock** restores everything. The rules enforce the lock as well as the app.

---

## 5. AMC (Annual Maintenance Contract) workflow

**Periods.** Each business has AMC periods with a start date, end date, amount, notes and payment status (unpaid, partly paid or paid).
- A **renewal** creates the next period, pre-filled with the next year and the same amount.

**Reminders, with no automatic lock**
- A daily job runs at 00:15 India time (the timezone must be set explicitly; the default is UTC).
- It sends reminders **30, 15, 7 and 1 days before expiry, on the expiry day, then weekly after expiry until renewed** (Q6).
- They go to:
  - the Super Admin dashboard (lists of "expiring soon" and "expired")
  - an in-app banner in that business's admin dashboard ("Your AMC expires on 12 Dec 2026")
  - email to the business contact and to you
- Each reminder has a fixed id (`{bid}_{periodId}_{day}`), so it can never be sent twice.

**Payments**
- **Offline:** the Super Admin records the amount, mode (bank transfer, UPI, cash, cheque), reference and date. The period's payment status updates.
- **Online:** the Super Admin taps "Send payment link". A Cloud Function creates a **Razorpay Payment Link with your own Razorpay account** for that amount. The business pays, Razorpay calls our webhook, and the payment is recorded automatically.
  - Your Razorpay secret is stored on the server (Secret Manager) and never in an app.
  - This is completely separate from any Razorpay account a business later uses for its own customers.
- **Receipts** are numbered per financial year (e.g. `AMC/26-27/0001`) from a counter, with no gaps. Proper GST tax invoices can be added (Q5). If so, the likely SAC code is 998313 (IT support services), but a CA should confirm it.

**Super Admin AMC views:** periods by business, expiring and expired lists, payments, outstanding amounts, and amounts collected.
**Business admin view:** current period, end date, payment status, and a "Pay now" link when one has been sent.

---

## 6. Shipping and payment options

### 6.1 How the Super Admin controls them (all versions)

- **`IntegrationCatalog`** is the platform's list of providers. Each entry has a category (payment, shipping, or order management) and a status (available or coming soon).
  - v1: **Cash on Delivery** available.
  - Later: Razorpay, Shiprocket, Unicommerce.
- **`Businesses/{bid}/Integrations/{provider}`** holds:
  - `allowed`: only the **Super Admin** can set it.
  - `keysManagedBy` (`superAdmin` or `admin`): set by the **Super Admin**, per business.
  - `enabled`: the admin can switch it on only if `allowed` is true.
  - non-secret `settings` and `status`.
- **Business admin screen** (Settings → Payments and Shipping) lists only the allowed providers. For each one there is an on/off switch and its settings. Key fields appear only when `keysManagedBy == admin`.
- **Checkout** shows only the payment methods that are enabled. If none is enabled, it shows "This store is not accepting orders right now".

### 6.2 Version 1: Cash on Delivery and the shipping fee

**Cash on Delivery settings:** on/off, an optional extra COD charge, and an optional maximum order value for COD.

**Shipping fee** (a business setting in place of the ₹99 constant): a flat fee, plus optional free shipping above an amount. Babli starts at ₹99.

**Order changes**
- The order stores `paymentMethod: 'cod'`, `shippingFee`, and `codCharge` if there is one.
- **Past order totals then stay correct** even if the fee changes later. Today, admin totals add the current constant back.
- Old orders without the field fall back to ₹99.

**The admin order detail** shows the payment method and the stored fees, replacing today's "no payment records" placeholder.

**Babli after migration:** Cash on Delivery is allowed and enabled, so shoppers see the same checkout as today.

### 6.3 Later phase: online providers (Razorpay, Shiprocket, Unicommerce)

Designed now so they plug into the same framework:

- **Adapter per provider** in Cloud Functions, behind a registry. Each adapter implements: test connection, webhook handler, actions.
- **Secrets are encrypted** (Cloud KMS) in a collection no app can read. Fields are write-only in the UI, which shows only the last 4 characters.
- **One webhook address** of the form `/wh/{random id}`, with signature checks and duplicate protection.
- **A job queue** with retries, plus integration logs that are deleted after 30 days.
- **Razorpay requires creating orders on the server first** (`startCheckout` and `confirmPayment`). Otherwise a customer could skip paying.
- **Shiprocket and Unicommerce need data the app doesn't collect yet:**
  - a structured address with phone and PIN
  - product weight and dimensions
  - a SKU per size and colour
  - stock reduction when an order is placed

---

## 7. Database structure

### 7.1 Platform level (shared)

| Path | Contents | Who writes / who reads |
|---|---|---|
| `PlatformAdmins/{uid}` | active, createdAt | Local tool / Super Admin |
| `PlatformSettings/branding` | platformName, logoUrl, copyrightText, poweredByText, supportEmail, supportPhone, termsUrl, privacyUrl | Super Admin / **everyone** (shown in every app) |
| `PlatformSettings/defaults` | reminder days, key expiry days, default shipping fee | Super Admin / Super Admin |
| `IntegrationCatalog/{providerId}` | name, category, status, needsKeys, settings schema | Super Admin / signed-in users |
| `Reminders/{bid}_{periodId}_{day}` | sent channels, sentAt | Functions / Super Admin |
| `MailQueue/{id}` | Outgoing emails, deleted after 30 days | Functions / none |
| `PlatformAuditLog/{id}` | actor, action, business, target, before/after, time | Functions / Super Admin |
| `PlatformCounters/receipt_{fy}` | Receipt number counter | Functions / none |

### 7.2 Per business: `Businesses/{bid}`

| Path | Contents | Who writes / who reads |
|---|---|---|
| `Businesses/{bid}` | name, legalName, gstin, contact, address, **branding** (logoUrl, colours), **tenantId**, appIds, **status** (`active` or `locked`), lockMode (`admin` or `all`), lockReason, **amc** summary (current period, end date, payment status) | Functions (Super Admin actions) / admins of that business and the Super Admin; the public profile fields are readable by its shoppers |
| `…/Settings/store` | shippingFee, freeShippingAbove, store contact | Admins (validated) / everyone in that business |
| `…/Users/{uid}` | Same fields as today's `Users/{uid}`; `role:'admin'` for admins; `accountStatus` | User (signup), admins / user and admins |
| `…/Users/{uid}/Cart`, `/Favorites` | Same as today | User |
| `…/Products`, `/Categories`, `/Banners` | **Same documents and validators as today** | Admins / shoppers of that business |
| `…/Orders/{orderId}` | Today's 5 fields plus `customerUid`, `businessId`, `paymentMethod`, `shippingFee`, `codCharge`; the server stamps code, status and timeline | Shopper creates (COD); admins update stages |
| `…/OrderAudits/{orderId}` | Price check | Functions / admins |
| `…/AdminKeys/{keyId}` | keyHash, last4, label, boundEmail, status (unused, used, revoked), expiresAt, usedBy, usedAt, createdBy | Functions / Super Admin |
| `…/AmcPeriods/{id}` | start, end, amount, paymentStatus, notes | Functions / Super Admin; admins of that business (read) |
| `…/AmcPayments/{id}` | amount, mode, reference, receivedAt, receiptNo, periodId, razorpayLinkId | Functions / Super Admin; admins (read) |
| `…/Integrations/{provider}` | allowed, keysManagedBy, enabled, settings, status | Super Admin for `allowed` and `keysManagedBy`; admins for `enabled` and `settings` |
| `…/AuditLog/{id}` | That business's activity | Functions / admins and Super Admin |
| `…/Stats/summary` | Counts and totals for dashboards | Functions / admins and Super Admin |

**Indexes** (new `firestore.indexes.json`):
- Orders: (customerUid, createdDate desc) and (status, createdDate desc).
- AdminKeys: (keyHash).
- AmcPeriods: collection group on (endDate).
- AuditLog: (createdAt desc).

---

## 8. Backend changes and new APIs

### 8.1 Access checks (Cloud Functions)

- **`assertSuperAdmin`**: the account has no tenant, the claim `sa` is set, `PlatformAdmins/{uid}` is active, and the account is not disabled or revoked.
- **`assertBusinessAdmin(request)`**:
  - the business is taken from the **login token's tenant and claim**, never from the request
  - `role == 'admin'` on the profile
  - the business is not locked (for changes)
  - Auth calls use the **tenant-scoped Admin SDK client** (`authForTenant`)
- These generalise today's `functions/src/auth/adminGuard.ts` and `assertAdmin.ts`.

### 8.2 Changes to existing functions

| Today | Change |
|---|---|
| `setAdminRole` | **Removed from the business admin.** Admins are created only through keys. The Super Admin uses `removeAdmin` instead |
| `setUserAccountStatus` | Same behaviour, now limited to the admin's own business and tenant. Accounts belong to one business, so disabling one affects only that store |
| `deleteUserAccount` | Same behaviour, limited to the business and tenant |
| `onOrderCreated` | Path becomes `Businesses/{bid}/Orders/{orderId}`. The business comes from the path. It checks prices against that business's products. Retries switched on with duplicate protection |
| `writeAdminAuditLog` | Writes to the business's `AuditLog` and to the `PlatformAuditLog` |
| `COLLECTIONS` (`config.ts:37-45`) | Replaced by a path builder that matches the Flutter path factory |

### 8.3 New APIs by phase

| Phase | Function | Called by |
|---|---|---|
| 2 | `createBusiness` (creates the tenant and the business), `updateBusiness`, `setBusinessLock({bid, locked, mode, reason})`, `generateAdminKey({bid, label?, email?, expiresInDays?}) → key shown once`, `revokeAdminKey`, `removeAdmin({bid, uid})`, `updatePlatformSettings` | Super Admin |
| 2 | `activateAdminKey({key})` | A signed-in user in a branded app |
| 3 | `createAmcPeriod`, `updateAmcPeriod`, `recordAmcPayment`, `createAmcPaymentLink`; HTTP `platformPaymentWebhook` (Razorpay); scheduled `amcDailyJob`; trigger `sendMail` | Super Admin / Razorpay / system |
| 4 | `setIntegrationAccess({bid, provider, allowed, keysManagedBy})` | Super Admin |
| 4 | `saveIntegrationSettings({provider, enabled, settings})` (checks `allowed`) | Business admin |
| Later | `setIntegrationSecret`, `testIntegration`, HTTP `/wh/{id}`, job runner, `startCheckout`, `confirmPayment`, Shiprocket and Unicommerce actions | Admin / shopper / providers |

### 8.4 Security rules approach

```
function biz(bid)        { return get(/databases/$(database)/documents/Businesses/$(bid)).data; }
function inTenant(bid)   { return request.auth != null
                             && request.auth.token.firebase.get('tenant', '') == biz(bid).tenantId; }
function isUser(bid, u)  { return inTenant(bid) && request.auth.uid == u; }
function isAdmin(bid)    { return inTenant(bid)
                             && request.auth.token.get('admin', false) == true
                             && request.auth.token.get('bid', '') == bid
                             && get(/databases/$(database)/documents/Businesses/$(bid)/Users/$(request.auth.uid)).data.get('role', '') == 'admin'; }
function adminCanWrite(bid) { return isAdmin(bid) && biz(bid).get('status', 'active') == 'active'; }
function storeOpen(bid)  { return !(biz(bid).get('status', 'active') == 'locked' && biz(bid).get('lockMode', '') == 'all'); }
function isSuperAdmin()  { return request.auth != null && request.auth.token.get('sa', false) == true
                             && request.auth.token.firebase.get('tenant', '') == ''
                             && get(/databases/$(database)/documents/PlatformAdmins/$(request.auth.uid)).data.get('active', false) == true; }
```

- **All existing validators are reused unchanged** under the new paths: products, categories, banners, cart, favourites and order stages.
- **Rules that match every subcollection** (`{path=**}`), such as today's all-orders admin rule, are **removed or made Super Admin only**.
- **Each request reads at most 2 documents in the rules** (the business and the user profile), well within the limit of 10.
- **Storage paths become `Businesses/{bid}/…/Images/**`**, writable only by that business's admins.
- **Cloudinary moves to signed uploads** in a folder per business.

---

## 9. Permission matrix

| Module | Super Admin | Business Admin | User (shopper) |
|---|---|---|---|
| Platform branding, copyright, settings | Full control | Shown only (can't change or hide) | Shown only |
| Businesses (create, edit, lock, unlock) | Full control | View own profile; edit store contact and shipping fee | Sees store name and logo |
| Admin licence keys | Generate, revoke, view | Activates own account with a key once | – |
| Admins | View, disable, remove | View own business's admins | – |
| AMC periods and payments | Full control; send payment links | View own AMC and payments; pay link | – |
| Shipping and payment options | Allow or block per business; choose who manages keys; enter keys when Super Admin-managed | Turn allowed options on or off; settings; enter keys when admin-managed | Sees enabled methods at checkout |
| Products, categories, banners | Totals only (Q2) | Full control | View |
| Orders | Totals only (Q2) | View all of the business's orders; change stages | Place (COD); view own |
| Users (shoppers) | Counts only (Q2) | View, restrict, disable, delete (own business) | Own profile |
| Activity log | Platform and all businesses | Own business | – |

Every row is enforced by the security rules and Cloud Functions, not only hidden in the app.

---

## 10. Screens and navigation

### 10.1 Three apps from one codebase

```
Branded store app (main.dart, built per business with BUSINESS_ID + TENANT_ID)
  Splash: set tenant -> load platform branding + business profile -> SessionResolver (one place)
    signed out ----------------> Sign in / Sign up (shoppers)  |  "Admin? Activate with key"
    shopper -------------------> Home (unchanged)  | store locked (all) -> StoreUnavailable page
    admin ---------------------> Admin dashboard   | business locked -> AccountLocked page
  Footer on splash / login / Settings -> About: "© <platform copyright> · Powered by <platform name>"

Super Admin app (main_super_admin.dart, Android + web, no tenant)
  Login -> Dashboard | Businesses -> [Profile & branding | Admins & keys | AMC | Shipping & payments | Activity]
        | AMC (all businesses) | Platform settings | Activity log
```

### 10.2 New Super Admin app screens

| Screen | Main content | Reuses existing widgets |
|---|---|---|
| Login | Email and password (project-level account) | Sign-in page styles |
| Dashboard | KPI cards; expiring and expired AMC lists; recent activity | `StatCard`, `AdminMetricGrid`, `AdminSection` |
| Businesses list | Search; filter by status and AMC; row shows name, status, AMC end date, admin count | `AdminSearchField`, `FilterMenuChip`, `StatusPill`, `AdminResponsiveList` |
| Create business | Name, contact, logo and colours, shipping fee, first AMC period | Step flow like the bulk-import screen, `AdminFormTheme` |
| Business: Profile and branding | Edit details; live preview of logo and colours; Lock/Unlock with mode and reason | Banner editor preview pattern, `showConfirmDialog` |
| Business: Admins and keys | Generate key (shown once, Copy and Share); key list with status; admins list with Disable/Remove | `showTextInputDialog`, `AdminUserTile`; **new** `CopyableValue` |
| Business: AMC | Periods, payments, Record payment, Send payment link, reminders sent | List and editor pattern, `AdminFormat` |
| Business: Shipping and payments | Provider list with Allowed switch and "Keys managed by" choice | Switch list pattern from banners |
| Platform settings | Platform name, logo, copyright, support contacts, reminder days, key expiry, Razorpay keys (write-only) | Form pattern; **new** `MaskedSecretField` |
| Activity log | Filterable list | `FilterMenuChip`, `AdminFormat.dateTime` |

### 10.3 Changes to the branded app

**Shopper screens**
- Unchanged, except:
  - business name and logo from settings
  - copyright footer
  - checkout shows the payment method (COD) and the business's shipping fee
  - a "store unavailable" page when the store is locked

**Login**
- New **"Admin? Activate with key"** screen: key, name, email, password.

**Admin dashboard (existing `AdminShell`)**
- Business name and logo in the header.
- **AMC banner** (expiring or expired).
- **Locked** screen.
- New **Settings** section with three parts:
  - **Store**: contact and shipping fee.
  - **Payments and Shipping**: allowed providers, COD switch and charge.
  - **AMC**: period, payment status, pay link.
- The Users screen shows only this business's shoppers (automatic). The **"make admin" switch is removed**.

**Shared groundwork**
- One `SessionResolver` replaces the five routing copies.
- A generic blocked-state screen.
- Admin widgets moved into one folder and decoupled from shopper pages, so the Super Admin app doesn't pull them in.
- The theme can take a business's colours at runtime. This means fixing `identical(p, AppPalette.dark)` in `app_theme.dart:355` and adding a contrast check.

---

## 11. Security and data separation

1. **Separate login pools:** a login from business A's app is a different account and can't sign in to business B.
2. **Path and rules:** every business record is under `Businesses/{bid}`. The rules require the login's tenant to match that business's `tenantId`, and admins also need `bid` and `role`.
3. **Functions** take the business from the login token, never from the request. Auth actions use the tenant-scoped client.
4. **Admins can only be created with a key** from the Super Admin. Keys are stored only as hashes, work once, expire, and can be revoked. Activation attempts are rate-limited.
5. **The Super Admin** is a separate account type (no tenant), created only by a local tool. Its screens are not in any business's app.
6. **Secrets** (your Razorpay keys now; business provider keys later) live only on the server and are never shown again after entry.
7. **Activity logs** are written only by the server.
8. **Later hardening:**
   - App Check, so only your genuine apps can call the backend.
   - Separate service accounts for functions.
   - Signed Cloudinary uploads.
9. **Automated test matrix** with two businesses: users, admins and the Super Admin trying to read or write the other business, including Storage.

---

## 12. Existing features that must keep working

**Shopper features**
- Sign up (with gender and age), sign in, forgot password.
- Home (banners, New In, Top Selling), search, categories, product detail.
- Favourites, cart, checkout, order placed, My Orders, settings, light/dark theme.

**Admin features**
- Dashboard; products with SKU rules and Excel/CSV bulk upload (same template).
- Categories, banners, orders with stages and timeline, users with account status.

**How this is protected**
- Repository interfaces stay as they are; only the data paths behind them change.
- All existing test suites stay green, with fixtures moved to the business paths.
- Babli's build behaves as today.

**Intended changes (please confirm)**
1. Admins can't make other users admins; only the Super Admin can, through keys.
2. Babli's shoppers and admin are moved into Babli's own login pool. Their passwords should carry over; if they can't, they reset by email (§13).
3. After the switch, app versions installed before it can't write data and must be updated.

---

## 13. Dependencies and risks

**Dependencies**
- Firebase **Blaze plan** with budget alerts.
- **Identity Platform upgrade with multi-tenancy switched on.** Free up to 50,000 monthly active users, paid after that.
- Cloud Scheduler.
- Secret Manager (for your Razorpay keys).
- An **email provider** (e.g. SendGrid or Amazon SES).
- **Your Razorpay account** with the Payment Links API.
- Flutter packages: `go_router` for the Super Admin app, and `firebase_app_check` later.
- A Play Store developer account and a signing key for each branded app.

| # | Risk | Mitigation |
|---|---|---|
| 1 | **The Identity Platform upgrade may be one-way.** Google's docs don't say whether it can be undone | Enable it in a **staging** project first; treat it as permanent |
| 2 | **Moving Babli's existing logins into its tenant:** keeping the passwords isn't confirmed by the tenant docs (the only example uses a different hash type) | Rehearse in staging. Fallback: those users reset their password by email (few users; nothing deployed yet) |
| 3 | **Branded Auth emails** (verify email, reset password): Google-sent emails have "limited customizability" and may show the platform name, not the business | Send these emails ourselves: Admin SDK generates the link and our mail function sends it with the business's branding (Phase 3) |
| 4 | Revoking a tenant user's access needs the tenant-scoped client | Use `authForTenant` everywhere (covered in the guards) |
| 5 | Every Firestore path changes, along with role routing in five places | Do the path factory and single session check first, with no behaviour change, and keep the tests green at every step |
| 6 | The web build has never been run (the Super Admin app needs web) | Test web build in Phase 0 |
| 7 | One build and store listing per business | A build script and a config file per business; document the release steps |
| 8 | Live database open in test mode | Phase 0 |
| 9 | Later online payments: if the app keeps writing orders directly, customers can skip paying | Create orders on the server when Razorpay arrives (later phase) |

---

## 14. Phased roadmap

Durations are rough estimates for one developer who knows this codebase. Every phase ends with all test suites green.

| Phase | Content | Rough time |
|---|---|---|
| **0. Safety and setup** | Deploy current rules; own git repo for the project; Blaze plan plus budget alerts; staging project; enable Identity Platform multi-tenancy in staging; web test build; record the test baseline | 1–3 days |
| **1. Foundation: businesses, login pools, data separation** | Detailed tasks in §15 | 3–4 weeks |
| **2. Super Admin app, business creation, admin keys, lock, platform branding** | Covered below | ≈ 3 weeks |
| **3. AMC** | Covered below | ≈ 2 weeks |
| **4. Shipping and payment options v1** | Covered below | 1–1.5 weeks |
| **5. Testing, hardening, Babli go-live** | Covered below | ≈ 2 weeks |
| **6. Later: online providers** | Covered below | 6–8 weeks, after v1 |

**Version 1 (Phases 0–5): about 11–13 weeks.**

### Phase 2: Super Admin app, business creation, admin keys, lock, platform branding (≈ 3 weeks)

**Super Admin app**
- `main_super_admin.dart` (Android plus web) with login, dashboard and the businesses screens.
- Business creation through `createBusiness`, which creates the tenant.
- Licence keys: generate, revoke, and the list of keys.
- Removing admins.
- Lock and unlock.
- Platform settings for branding and copyright.
- Activity log.

**Branded app**
- "Activate with key" screen.
- Locked and unavailable screens.
- Branding loaded at runtime, and the copyright footer.

**Build script** for each business.

**Existing files:** `admin_shell.dart`, `admin_app_bar.dart`, `admin/widgets/*`, `auth/pages/*`, `splash/*`, `core/configs/theme/*`, `firestore.rules`, `functions/src/index.ts`.
**New files:** `lib/presentation/super_admin/**`, `functions/src/{business,keys}/**`, `tool/build_business/`.
**Depends on:** Phase 1.

**Testing**
- Keys: expired, reused, revoked, wrong business, wrong email.
- Lock modes enforced by the rules.
- Super Admin screens on phone and desktop.
- A second test business built and shown to be isolated.

### Phase 3: AMC (≈ 2 weeks)

**Develop**
- AMC periods, renewals and payments.
- Receipt numbering.
- `amcDailyJob` reminders (India timezone).
- Mail function, also used for branded verification and reset emails.
- Razorpay payment links from your account, plus the webhook.
- AMC banner and AMC page for the business admin.
- AMC screens and KPIs in the Super Admin app.

**New files:** `functions/src/amc/**`, `functions/src/mail/**`, `presentation/super_admin/amc/**`, `admin/amc/**`.
**Depends on:** Phase 2.

**Testing**
- Date edges with a fake clock.
- Running the job twice sends no duplicate reminders.
- Webhook signature check, with duplicate events handled.
- No gaps in receipt numbers.

### Phase 4: Shipping and payment options v1 (1–1.5 weeks)

**Develop**
- `IntegrationCatalog`, and `Integrations/{provider}` with allowed, keysManagedBy and enabled.
- Super Admin: allow or block per business.
- Admin: Payments and Shipping settings, the COD switch and charge, the shipping-fee setting.
- Checkout: payment-method choice and the stored fees.
- Admin order detail: payment method and fees.

**Existing files:** `presentation/cart/pages/checkout.dart`, `common/helper/cart/cart.dart`, `data/order/**`, `admin/orders/helpers/order_display.dart`, `admin_order_detail.dart`, `firestore.rules`.
**Depends on:** Phase 1 (Phase 2 for the Super Admin screens).

**Testing**
- An admin can't enable a provider that isn't allowed.
- Checkout with COD on and off, and with free shipping above the threshold.
- Old orders still show correct totals.

### Phase 5: Testing, hardening and Babli go-live (≈ 2 weeks)

**Develop**
- App Check.
- Separate service accounts for functions.
- Signed Cloudinary uploads.
- Paginated admin lists.
- Security review of rules and functions.
- User acceptance testing (UAT) checklist for each role.

**Babli go-live, in this order**
1. Back up the data.
2. Deploy functions.
3. Run the migration (dry run, then real): data plus logins.
4. Deploy the rules.
5. Release the new Babli app.
6. Re-run the migration to catch late changes.
7. Delete the old data after 30 days.

**Testing**
- Full regression.
- Two-business isolation matrix.
- Attempts to tamper with the business or tenant.
- Rollback rehearsed on staging.

### Phase 6: Later, online providers (6–8 weeks)

**Develop**
- Encrypted secrets (KMS), the webhook endpoint, the job queue, logs and alerts.
- **Razorpay** for each business, with server-side checkout (and web checkout through `checkout.js`).
- **Shiprocket**.
- **Unicommerce**.
- The data they need: structured address with phone and PIN, weight and dimensions, SKU per variant, stock reduction.

**Depends on:** Phase 4.

---

## 15. Final recommendation and first phase

### Recommendation

Build version 1 on **one Firebase project**:
- **Identity Platform login pools**, one per business.
- All of a business's data under **`Businesses/{bid}`**.
- **Admins created only through Super Admin licence keys**.
- A **separate Super Admin app** from the same codebase.
- **Branded store apps** whose name, logo, colours and copyright come from settings.
- A **per-business on/off framework for shipping and payments**, starting with Cash on Delivery.

This matches all ten requirements above. It also reuses almost everything already built: the clean architecture, the admin dashboard and its tests, bulk upload, and the order stages. Nothing is deployed yet, which makes this the cheapest moment to restructure.

### Start with Phase 0, then Phase 1

**Phase 0 tasks (1–3 days)**
1. Deploy the current `firestore.rules` and `storage.rules` to `hrecom-cf66a` and check that test mode is closed.
2. Run `git init` in the project folder and commit a baseline (ignore `build/` and `node_modules/`).
3. Switch to Blaze, set budget alerts, and create a **staging** Firebase project. Enable **Identity Platform plus multi-tenancy in staging first**.
4. Run `flutter build web` once and note any failures. Run all the test suites and record the counts.

**Phase 1 tasks (3–4 weeks)**

*A. Groundwork, with no change in behaviour*
1. Add `lib/core/tenant/business_context.dart`. It reads `BUSINESS_ID` and `TENANT_ID` from the build (`--dart-define`), with Babli as the default, and is registered in DI.
2. Add `lib/core/firestore/firestore_paths.dart` (the path factory) and its mirror `functions/src/lib/paths.ts` (replacing `COLLECTIONS`).
3. Pass Firestore, Auth and the paths into the data sources instead of using the globals:
   - `product_firebase_service.dart`, `category_firebase_service.dart`, `order_firebase_service.dart`, `auth_firebase_service.dart`, `banner_repository_impl.dart`
   - `admin_firebase.dart`, `admin_storage.dart`, `admin_image_uploader.dart`

   Repository interfaces stay unchanged, so the tests keep passing.
4. Split `service_locator.dart` into a core part plus a part per feature.
5. Build one `SessionResolver` to replace the five routing copies. Add the states super admin, admin, shopper, business locked and store unavailable, plus a generic blocked screen.
6. Remove the admin widgets' imports of shopper pages (use callbacks instead).

*B. Login pools*

7. In the app, set `FirebaseAuth.instance.tenantId = TENANT_ID` at startup, before any auth call.
8. In functions, use `getAuth().tenantManager().authForTenant(tenantId)` for every user action: claims, disable, delete, revoke.

*C. Data and rules*

9. Create the `Businesses/{bid}` structure (§7.2) and `PlatformAdmins`. Orders get the new fields once and for all: `customerUid`, `businessId`, `paymentMethod` (default `cod`), `shippingFee` (from `Settings/store`, default ₹99), `codCharge`.
10. Rewrite `firestore.rules` with the §8.4 helpers and reuse every existing validator. Remove the all-orders admin rule. Make the old top-level paths read-only until go-live.
11. Rewrite `storage.rules` for `Businesses/{bid}/…`, and add `firestore.indexes.json`.

*D. Cloud Functions*

12. Add `assertSuperAdmin` and `assertBusinessAdmin`, generalised from `adminGuard.ts`.
13. Limit `setUserAccountStatus` and `deleteUserAccount` to the admin's own business and tenant.
14. Remove `setAdminRole` from the admin, and remove the "make admin" switch in the admin Users screen.
15. Move `onOrderCreated` to `Businesses/{bid}/Orders/{orderId}`. The business comes from the path; prices are checked against that business's products.
16. Make the audit log write to the business's `AuditLog` and to `PlatformAuditLog`.

*E. Tools*

17. Extend `tool/admin` with `--super-admin grant|revoke|list`, which creates a project-level account plus `PlatformAdmins`.
18. Add `tool/migrate_tenant/`:
    - create Babli's tenant and `Businesses/babli`
    - copy Products, Categories, Banners, Users (with Cart and Favorites), Orders (to `Businesses/babli/Orders`, with `customerUid`), OrderAudits and the audit log, keeping the same ids
    - export Babli's logins and import them into the Babli tenant, keeping the uids (password hashes if supported)
    - make the current admin Babli's admin
    - allow and enable COD
    - options `--dry-run` and `--force`; safe to re-run; checks that counts match
19. Replace `tool/seed_firestore.js` with an Admin SDK seed for `babli` and a second test business with its own tenant.

*F. App behaviour inside one business*

20. Shoppers read and write under `Businesses/{bid}`. My Orders lists orders where `customerUid` is the shopper's uid.
21. The admin dashboard reads only its business. Counts use `count()` instead of reading every order.

*G. Testing*

22. **Rules matrix:** two businesses and two tenants × every collection × these roles:
    - anonymous
    - shopper A and shopper B
    - admin A and admin B
    - Super Admin
    - an account with the old `admin` claim
    - a token whose tenant doesn't match

    Cover Storage too.
23. **Functions:** unit and emulator tests. A business given in the request is ignored; the tenant-scoped client is used; the trigger writes to the right business.
24. **Flutter:** all existing tests pass after their fixtures move to the business paths, plus tests for `SessionResolver` and the blocked screens.
25. **Migration** rehearsed in staging, including moving logins into the tenant: counts match, a second run changes nothing, rollback tried.
26. **Manual check** on Android and web: a Babli shopper and the Babli admin sign in with their existing details and everything works as before. The test business's data is invisible.

**Phase 1 is done when:** Babli works exactly as today but runs on business paths in its own login pool, a second test business is fully isolated, and a Super Admin account exists.

---

## Appendix A: Remaining smaller questions (defaults used until you decide)

| # | Question | Default in this plan |
|---|---|---|
| Q1 | When the Super Admin locks a business, choose the mode each time (admin only, or admin and store)? | Yes, choose each time |
| Q2 | Can the Super Admin see a business's individual shoppers and orders, or only totals? | Totals only |
| Q3 | Who can edit the business name, logo and colours: Super Admin only, or the admin too? | Super Admin only; the admin edits store contact and shipping fee |
| Q4 | Whose Play Store developer account publishes each branded app: yours or the business's? | Yours, under your copyright |
| Q5 | AMC GST tax invoices generated in the Super Admin app, or in your accounting software? | Receipts in the app; GST invoices decided with your CA |
| Q6 | Reminder days | 30, 15, 7 and 1 days before, on the day, then weekly |
| Q7 | Unused key expiry; tie keys to an email? | 30 days; email optional |
| Q8 | Do you need iOS now? (Its Firebase setup still points at the old tutorial project) | Android and web first |
| Q9 | Can admins still disable and delete their own shoppers (today's feature)? | Yes, within their business |

## Appendix B: Items still to verify

**Identity Platform**
- Whether the upgrade can be undone.
- Importing users into a tenant while keeping their Firebase password hashes.
- Customising Auth emails for each tenant.
- Any limit on tenants per project.

**Live project**
- Whether test mode has already expired.
- How much real data exists.
- The Firestore location.
- Whether the APKs in the project folder were given to anyone.

**Razorpay Payment Links**
- The exact webhook event name for a paid link.

**GST**
- The 18% rate for SAC 998313.
- Whether e-invoicing applies to you.

## Appendix C: Sources (official documentation)

- Identity Platform multi-tenancy (limits, account linking, blocking functions): https://docs.cloud.google.com/identity-platform/docs/multi-tenancy
- Managing tenants (create tenant, tenant-scoped claims, user import): https://docs.cloud.google.com/identity-platform/docs/multi-tenancy-managing-tenants
- Identity Platform compared with Firebase Authentication: https://docs.cloud.google.com/identity-platform/docs/product-comparison
- Identity Platform pricing: https://cloud.google.com/identity-platform/pricing
- Firebase custom claims: https://firebase.google.com/docs/auth/admin/custom-claims
- Firestore rules conditions and `get()` limits: https://firebase.google.com/docs/firestore/security/rules-conditions
- Scheduled functions: https://firebase.google.com/docs/functions/schedule-functions
- Razorpay Payment Links: https://razorpay.com/docs/payments/payment-links/
- Razorpay webhooks: https://razorpay.com/docs/webhooks/validate-test/
