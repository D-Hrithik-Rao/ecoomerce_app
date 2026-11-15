# Multi-Business Platform v1: Build Specification (contract for all implementers)

This is the **single source of truth** for the v1 build described in `MULTI_BUSINESS_PLATFORM_PLAN.md` (v2).
- Every agent and developer must follow these names, paths, fields and payloads exactly.
- If something here is wrong or missing, record it in the "Spec questions" section of your hand-over. Do not silently invent a different shape.

## 0. FREE-PLAN (SPARK) MODE: overrides the sections below wherever they conflict (decided 2026-11-06)

The owner has no Blaze budget. **v1 must run entirely on the Spark plan.** One Super Admin manages all clients. A project moves to Blaze later only if a client with enough data and budget needs it.

**What Spark rules out**
- No Cloud Functions are deployed.
- No Cloud Scheduler, Secret Manager, TTL policies or Firebase Storage.
- Keep `functions/` compiling, with its tests green and paths updated (low priority), but **nothing in v1 may depend on it**.
- Flutter has a `FUNCTIONS_ENABLED` define (default `false`). Features that need functions are hidden or show "Available after upgrade".

**Rules do the enforcing.** Every write that §3 assigns to "Fn" becomes a client write by the authorised actor, validated by `firestore.rules`:
- field whitelist and types
- `actorUid == request.auth.uid`
- timestamps equal to `request.time`

The exceptions: `PlatformAdmins` is tool-only; `Tenants/{tenantId}` is written by the tool or, create-once, by the Super Admin app (see Tenants below).

**Local tools for privileged jobs.** `tool/admin` uses the Admin SDK on the Super Admin's PC to:
- create the Super Admin (`PlatformAdmins/{uid}`)
- create a business tenant (`tenant create` also writes `Tenants/{tenantId}`), or the Super Admin creates it in the Google Cloud console and pastes the `tenantId` into the Super Admin app, which writes the mapping itself
- migrate Babli

**Roles come from documents; no custom claims are needed.**
- `isAdmin(bid)` = `inTenant(bid)` && `Businesses/{bid}/Users/{uid}.role == 'admin'`.
- `isSuperAdmin()` = no tenant && `PlatformAdmins/{uid}.active == true`.
- Drop the claim conditions from the §4 helpers.
- The apps decide roles from the same documents.
- Old `admin:true` claims are simply ignored.

**Tenants**
- Babli uses the project pool (`tenantId ''`).
- Spark allows 2 more tenants, so **at most 3 businesses with separate accounts** until Blaze.
- The Super Admin app warns when a business has no tenantId and the `''` slot is taken.
- `Tenants/_default` (written by the tool, create-once) reserves the `''` slot for `babli`.
- `Tenants/{tenantId}` = `{businessId}` maps a tenant to exactly one business. The Super Admin app writes it (create-once, never changed or deleted by any client) in the same batch as a create business or a tenantId change, unless the tool already wrote it for that business. The rules require it: a business can only take a non-empty tenantId that `Tenants/{tenantId}` names it for after the write. The Super Admin may `get` one mapping (to explain a clash), never list.

**Admin key activation is enforced by rules.**
- The Super Admin app generates the key, computes `sha256` hex of the normalised key in Dart, and writes `Businesses/{bid}/AdminKeys/{hashHex}` (the doc id is the hash). The key is shown once and never stored in plain text by the Super Admin.
- Activation is **one batched write** by the signed-in user, who must be in the business tenant and have their own `Users` profile:
  1. **Update `AdminKeys/{hashHex}`:** `status` `unused`→`used`, `usedBy = uid`, `usedAt = request.time`, `proof = normalisedKey`. Rules check `hashing.sha256(proof).toHexString() == keyId` (verify the exact function names and case in the emulator), not expired, and `boundEmail` empty, or equal to the lower-cased token email **with `email_verified == true` in the token** (anyone can sign up with someone else's address; only its owner can verify it). For a bound key the store app therefore sends the verification email first, and commits the batch only after `user.reload()` and a refreshed ID token show the email verified.
  2. **Update the user's own `Users` doc** `role` → `'admin'`, allowed only if `getAfter(AdminKeys/{hash})` shows it used by this uid.
  3. **Create `Admins/{uid}`.**
  4. **Write an `AuditLog` entry** (`admin.activate`, allowed only in this batch).
- Before the batch the store app checks the key (exists, unused, not expired, bound email), that the store is not locked and that the account is not a Super Admin; only then does it write the account's signup `Users` profile if it is missing, so a refused activation leaves no profile behind.
- A bound key: the app sends the verification email, and commits the batch only after `user.reload()` and `getIdToken(true)` show `emailVerified == true` (the rules check the token's `email_verified`).
- The shared fixture `test/fixtures/rules/admin_key_activation_batch.json` pins the exact batch; the Dart test and the rules emulator tests both use it. Likewise `test/fixtures/rules/store_writes.json` pins the store app's other client writes (signup, cart, favourites, COD order, products, order stages, account status, settings and integration saves with their audit entries, the bulk upload's column matching `Settings/importMapping`, the home section `Settings/home`, admin removal): `test/data/store_write_contract_test.dart` checks the Dart code writes exactly those documents and `firebase_tests/test/firestore.store.test.mjs` replays them against the rules.
- 80-bit keys make guessing infeasible, so no rate limit is needed.

**Removing an admin.** The Super Admin sets the user's `role` to `''` and `Admins/{uid}.status = 'removed'`. The rules allow the Super Admin to change only those fields, and only for a user who has an `Admins` doc. The change takes effect immediately.

**Orders**
- At create, the client also writes:
  - `code` (must equal the existing `expectedOrderCode(orderId)`)
  - `status: 'placed'`
  - the initial `orderStatus` timeline
  - `createdAt == request.time`
- Rules validate all of these. There is no price audit in v1.
- Checkout reads the fee documents (`Settings/store`, `Integrations/cod`) first and **refuses the order** (with a retry message) when they can't be read; it never stores default fees as the real charges.
- The admin dashboard counts orders by the stored `status` (`count()` aggregates). When some orders lack a valid `status` (legacy orders), it falls back to reading all orders and resolving each stage with `OrderStageFlow.resolve`. `tool/migrate_tenant` stamps `status` on migrated orders with the same logic.

**AMC**
- The Super Admin app writes `AmcPeriods`, `AmcPayments`, the receipt counter (a transaction on `PlatformCounters`), and the `amc` summary on the business doc.
- The `amc` summary: `currentPeriodId`/`paymentStatus` = the period with the latest end date (what the admin pays next, so a renewal's payment link shows at once); `endDate` = the date the AMC is **valid through**: the latest end date among the paid periods and the first period, so an unpaid renewal does not move the reminders a year ahead; `windowDays` = the Super Admin's expiring window (max of `reminderDaysBefore`), mirrored because admins can not read `PlatformSettings/defaults`. Saving the defaults updates `amc.windowDays` on every business (best effort).
- Reminders are **computed in the apps**: expiring and expired lists on the Super Admin dashboard, and the banner in the admin app. The admin banner reads `amc.endDate` as the valid-through date, shows "expiring" from `amc.windowDays` days before it (30 when absent or outside 0–366) and "expired" after it, and also shows "payment due" whenever `amc.paymentStatus` is not `paid`. A Super Admin "Send reminder" button opens email or WhatsApp with pre-filled text (`url_launcher`).
- **Payment link:** the Super Admin creates it in the Razorpay dashboard and pastes the URL into the period (`paymentLinkUrl`). The admin sees "Pay now", and the Super Admin marks it paid by hand.
- No `MailQueue`, `Reminders`, `WebhookEvents`, `PlatformStats` or `Stats` docs in v1. The Super Admin sees no shopper or order totals.

**Shopper accounts.** Admins set `accountStatus` (`active`, `restricted`, `disabled`) through the rules, as the existing fallback already does. Disabling or deleting at the Auth level needs `FUNCTIONS_ENABLED`.

**Audit.** Client-written, append-only `AuditLog` and `PlatformAuditLog` entries, validated by the rules (no update or delete). Super Admin entries for every Super Admin action. Admins write an entry only inside the batch of the change it records: key activation (`admin.activate`), store settings saves (`settings.store.update`) and integration saves (`integration.update`); a new admin action needs a rules change. Product saves, bulk imports, the bulk upload's `Settings/importMapping` and the home section `Settings/home` write no entry.

**Images.** Cloudinary only, in folder `businesses/{bid}/…`. `storage.rules` is updated but unused on Spark.

**Allowed new Flutter packages:** `go_router` (Super Admin app), `url_launcher`, `crypto`.

**Revised stages (one agent at a time; start only when the owner says "start")**
1. Flutter groundwork
2. `firestore.rules` and rules tests (Spark mode, full v1 schema)
3. Flutter data moved to business paths: roles from documents, order stamping
4. Tools: Super Admin, tenant, Babli migration, seed
5. Store app: key activation, locked and unavailable screens, branding and copyright, Settings (Store, COD), COD checkout, AMC banner and page
6. Super Admin app and the per-business build script
7. `functions/` path upkeep (optional)
8. Final verification

## 0.1 Contracts enforced by the committed rules (Stage 2): client code MUST match these exactly

**Stamps**
- Business, Public/profile, Settings/store, Settings/home, Settings/importMapping, Integrations, AmcPeriods, PlatformSettings/* and IntegrationCatalog writes need `updatedAt: serverTimestamp()` and `updatedBy: <own uid>`.
- New records need `createdAt` and `createdBy` the same way.

**Order create: exactly 14 keys**
- Today's 5 keys.
- `userId` (own uid), `businessId` (the path's bid), `paymentMethod: 'cod'`, `shippingFee` (0–100000), `codCharge` (0–100000).
- `code` = the first 8 characters of the order id in upper case.
- `status: 'placed'`.
- `orderStatus` = `OrderStageFlow.initialTimeline()`: the 4 steps with their exact titles, only the first done, device Timestamps.
- `createdAt: serverTimestamp()`.
- Create the id first with `doc()` on the collection, then call `set`.
- Shoppers list orders with `where('userId','==',uid)`. Admins list `Businesses/{bid}/Orders` directly. Collection-group queries are denied for everyone.

**Key activation: one batch**
1. Update `AdminKeys/{hash}` with `{status:'used', usedBy, usedAt: serverTimestamp(), proof: normalisedKey}`.
2. Update `Users/{uid}` with `{role:'admin'}`.
3. Set `Admins/{uid}` to `{uid, email (= token email), name, keyId, activatedAt: serverTimestamp(), status:'active'}`.
4. Optionally add an AuditLog entry: exactly `{action: 'admin.activate', actorUid, actorRole: 'admin', businessId, target, details {keyLast4, email}, createdAt}`. The rules allow this entry only in this batch (the key named by the caller's `Admins` record is consumed by it).

Key details:
- Doc id = **lower-case** sha256 hex of the normalised key (upper case, no dashes or spaces).
- A key with a `boundEmail` needs `request.auth.token.email_verified == true` (and the same email, lower-cased). Unbound keys do not.
- Signed-in tenant users may `get` a key doc by its hash, to explain "used" or "expired". Only the Super Admin may list keys.
- A Super Admin can't activate a key in the project pool.
- A project-pool account with any `PlatformAdmins/{uid}` record (active or revoked) is never an admin, even when its `Users` role is `'admin'` (for example a migrated legacy Babli admin who is also the Super Admin). Use a separate account for each role.

**Admin removal (Super Admin): one batch**
- Update `Users/{uid}` with `{role:''}`.
- Update `Admins/{uid}` with `{status:'removed', removedAt: serverTimestamp(), removedBy}`.
- In Babli, `Admins/{uid}.status == 'removed'` also ends that account's read access to the legacy root collections (the old claim + root role check).

**Lock**
- Any business create, or any change to `status`/`lockMode`, must write `Public/profile` in the same batch with the same `status`/`lockMode`.
- All admin writes need the business to be active. Super Admin audit entries are still allowed while it's locked; admin entries ride on admin writes (activation, settings, integrations), which all need an active business.

**Tenant id `''`** is allowed only when `Tenants/_default.businessId == bid`. A non-empty tenant id (letters, digits, `-`; never `_default`) is allowed on create or change only when `Tenants/{tenantId}.businessId == bid` after the write: the Super Admin app sets `Tenants/{tenantId}` to exactly `{businessId}` in the same batch when it does not exist yet (the rules allow that create only for the business that takes the tenant in that batch). Mappings are create-once: no client update or delete. An unchanged tenantId is always accepted (businesses created before this rule).

**Audit entry:** `{action, actorUid, actorRole ('admin'|'superAdmin'), businessId?, target {type, id}, details (map ≤30 keys), createdAt: serverTimestamp()}`. Append-only. When `actorRole == 'admin'` (no map or list values, text and number values of at most 2000 characters together, key names at most 1000), only:
- `admin.activate`, `details` within `{keyLast4, email}`, in the key-activation batch;
- `settings.store.update`, `target {type: 'settings', id: 'store'}`, `details` within `{shippingFee, freeShippingAbove}` as text (e.g. `'49'`, `''`), in the batch that writes `Settings/store` (stamped by the caller now);
- `integration.update`, `target {type: 'integration', id: providerId}`, `details` within `{enabled ('true'|'false'), extraCharge, maxOrderValue}` as text, in the batch that writes `Integrations/{providerId}`.

**Integrations:** `status` must equal `enabled ? 'on' : 'off'`.

**Product gender (added 2026-11-14).** `Products.gender` is an int code: `1` Men, `2` Women (unchanged, existing data), `3` Unisex, `4` Boys, `5` Girls, `6` Kids (`lib/domain/product/product_gender.dart`); validProduct accepts exactly `[1..6]`. The shopper's own signup/profile `Users.gender` is a separate field and stays `1` or `2` (validGender).

**Bulk upload column matching: `Settings/importMapping` (added 2026-11-14).** One document per business, written with `set()` by an admin after a column-matched (non-template) import, so the next file with the same headers imports in one tap:
- exactly `{version: 1, headerRow (int ≥1), headers: text (the header cells joined with U+001F, ≤30300 chars), columns: {<field>: <column header, or "Column O" for an unnamed column>} (fields within sku, title, category, gender, price, discountedPrice, stock, sizes, colors, images, description, hidden; text ≤200 each), fixedValues: {<field>: text ≤200} (fields within category, gender (a code "1"-"6"), sizes, colors, hidden), groupBy (text ≤200), groupByColor (bool), trimLeadingZeros (bool), genderValues: {<file value, lower case>: 1-6} (≤200 entries), categoryValues: {<file value, lower case>: category id or "+new:<title>"} (≤500 entries, ≤50000 chars of keys and of values), updatedAt: serverTimestamp(), updatedBy: <own uid>}`. Flat texts and maps, because one rules request may evaluate at most 1000 expressions: the value maps are bounded in size and total length (join() also refuses map/list values) and gender codes are checked by value; the app ignores entries it can not use;
- only `adminCanWrite(bid)` (so not while locked); `get` by admins of the business only (not public, not the Super Admin); no delete;
- **no AuditLog entry** (it is not a fee or payment setting, and the admin audit contract has no action for it).

**Bulk upload limits.** A file holds at most 20,000 data rows (5 MB); there is no product-count limit any more. Rows are written in sequential batches of 50 with progress, each batch's SKUs re-checked on the server first.

**Receipts**
- `receiptNo` = `AMC/{fy}/NNNN`, written in the same transaction that moves `PlatformCounters/receipt_{fy}.next` from N to N+1.
- The counter is exactly `{next, lastPayment}` with `lastPayment = 'Businesses/{bid}/AmcPayments/{paymentId}'`: the payment created in that same transaction, holding receipt N. The rules check both ways, so a bump without a payment (a gap) and two payments sharing one bump (a duplicate) are refused.
- For a new financial year, create the counter with `next: 2` and use receipt `0001`. The rules refuse any other starting value.

**Access rules**
- Cart and Favorites are readable by their shopper only. Claims are ignored: being an admin means `role=='admin'` in the business tenant.
- Any signed-in user can read their own `PlatformAdmins/{uid}`.

## 1. Product rules (from the owner)

- **R1.** Each business gets its own branded store app (same codebase, built per business).
- **R2.** The public can sign up **only as shoppers** of that business. Only the Super Admin creates businesses.
- **R3.** Admins are activated **only with a licence key** generated by the Super Admin (one key per admin, single use). A business may have several admins, and all have equal access.
  - Admins can no longer promote users to admin.
- **R4.** The AMC is per business, in billing periods. The system sends reminders only and never locks automatically. The Super Admin locks and unlocks by hand.
  - Payments are recorded offline, or collected through a payment link from the platform's own Razorpay account.
- **R5.** One Firebase project, with each business's data strictly separated.
- **R6.** A separate Super Admin app, built from the same codebase (`lib/main_super_admin.dart`).
- **R7.** Each business has its own shopper accounts: one Identity Platform tenant per business.
- **R8.** Shipping and payment options are allowed per business by the Super Admin. `keysManagedBy` is `superAdmin` or `admin`, chosen per business.
  - **v1 provider: Cash on Delivery (`cod`) only.** The shipping fee is a business setting.
- **R9.** Babli Fashions is business `babli`. Its data and current admin migrate into it.
- **R10.** Platform name, logo and copyright, and each business's name and branding, are settings, never hard-coded.
  - Placeholder defaults: platform name `"Your Platform"`, copyright `"© 2026 Your Platform. All rights reserved."`.

## 2. Identity, tenants, claims

| Actor | Auth pool | Custom claims | Firestore authority |
|---|---|---|---|
| Super Admin | Project level (**no tenant**) | `{ "sa": true }` | `PlatformAdmins/{uid}.active == true` |
| Business admin | The business's tenant | `{ "admin": true, "bid": "<businessId>" }` | `Businesses/{bid}/Users/{uid}.role == 'admin'` |
| Shopper | The business's tenant | none | `Businesses/{bid}/Users/{uid}` |

**Business tenants**
- `Businesses/{bid}.tenantId` holds the Identity Platform tenant id.
- **Legacy mode:** `tenantId == ''` means the business uses the project-level pool. Only the migrated `babli` business may use it, until Identity Platform is enabled. `createBusiness` always creates a real tenant.
- A token's tenant is `request.auth.token.firebase.tenant`. It is absent for project-level users, so always read it with `.get('tenant', '')` in rules and `?? ''` in TypeScript.
- `Tenants/{tenantKey}` maps a tenant to its business: `{ businessId }`. `tenantKey` is the tenantId, or `_default` for `''`. It is server-only (deny all clients) and is used by `activateAdminKey`.

**Store app (`lib/main.dart`)**
- Build-time defines: `BUSINESS_ID` (default `babli`) and `TENANT_ID` (default `''`).
- At startup, before any auth call: if `TENANT_ID` is not empty, set `FirebaseAuth.instance.tenantId = TENANT_ID`.
- Wrap this in an injectable so tests can fake it.

**Super Admin app (`lib/main_super_admin.dart`)**
- Never sets a tenant.

**Admin SDK**
- Every user operation for a business admin or shopper goes through `getAuth().tenantManager().authForTenant(tenantId)` when `tenantId != ''`, otherwise `getAuth()`. This covers getUser, setCustomUserClaims, updateUser (disable), deleteUser and revokeRefreshTokens.
- Put this in one helper: `authFor(tenantId)` in `functions/src/lib/tenantAuth.ts`.

## 3. Firestore schema

All money values are numbers in rupees, as today's prices are.

Notation:
- **Fn** = written only by Cloud Functions or the Admin SDK (client rules `write: false`).
- **SA** = Super Admin.

### 3.1 Platform level

| Path | Fields | Write | Read |
|---|---|---|---|
| `PlatformAdmins/{uid}` | `active: bool, email, createdAt, createdBy` | Fn / tool | SA |
| `PlatformSettings/branding` | `platformName, logoUrl, copyrightText, poweredByText, supportEmail, supportPhone, termsUrl, privacyUrl, updatedAt, updatedBy` | Fn (`updatePlatformSettings`) | **public** |
| `PlatformSettings/defaults` | `reminderDaysBefore: number[]` (default `[30,15,7,1,0]`), `reminderRepeatAfterDays` (7), `keyExpiryDays` (30), `defaultShippingFee` (99) | Fn | SA |
| `IntegrationCatalog/{providerId}` | `name, category ('payment'\|'shipping'\|'oms'), status ('available'\|'coming_soon'), needsKeys: bool, description` | Fn / seed | signed-in users |
| `Tenants/{tenantKey}` | `businessId` | Fn | none |
| `Reminders/{bid}_{periodId}_{offset}` | `businessId, periodId, offsetDays, channels: string[], sentAt` | Fn | SA |
| `MailQueue/{id}` | `to: string[], subject, text, html?, businessId?, status ('pending'\|'sent'\|'skipped'\|'error'), error?, createdAt, sentAt?, expireAt` | Fn | none |
| `WebhookEvents/{provider}_{eventId}` | `receivedAt, type, businessId?, expireAt` | Fn | none |
| `PlatformAuditLog/{id}` | `action, actorUid, actorRole ('superAdmin'\|'admin'\|'system'), businessId?, target {type, id}, details (map, no secrets), createdAt` | Fn | SA |
| `PlatformCounters/receipt_{fy}` | `next: number, lastPayment: 'Businesses/{bid}/AmcPayments/{id}'` (fy like `26-27`; see §0.1 Receipts) | Fn | none |
| `PlatformStats/summary` | `businessCount, activeCount, lockedCount, expiringIn30, expiredCount, collectedThisMonth, collectedThisFy, outstanding, updatedAt` | Fn | SA |
| `Ages/{id}` | unchanged (global) | console | public |

### 3.2 Per business: `Businesses/{bid}` (bid = lower-case slug `[a-z][a-z0-9-]{2,29}`; Babli = `babli`)

| Path | Fields | Write | Read |
|---|---|---|---|
| `Businesses/{bid}` | `businessId, name, legalName, gstin, contact {name, email, phone}, address {line1, line2, city, state, stateCode, pin}, branding {logoUrl, primaryColor}, tenantId, appIds {android}, status ('active'\|'locked'), lockMode ('admin'\|'all'\|''), lockReason, amc {currentPeriodId, endDate (YYYY-MM-DD), paymentStatus ('unpaid'\|'partial'\|'paid'\|''), state ('ok'\|'expiring'\|'expired'\|'none'), windowDays? (0-366, see §0 AMC)}, createdAt, createdBy, updatedAt, updatedBy` | Fn | admins of bid, SA |
| `Businesses/{bid}/Public/profile` | `name, logoUrl, primaryColor, status, lockMode, supportEmail, supportPhone` (Fn mirrors it from the business doc) | Fn | **public** (read at app startup, before sign-in) |
| `Businesses/{bid}/Settings/store` | `shippingFee (≥0, default 99), freeShippingAbove (number ≥0 or null), contactEmail, contactPhone, updatedAt, updatedBy` | admins of bid (validated; stamped) | public |
| `Businesses/{bid}/Settings/importMapping` | bulk upload column matching: `version, headerRow, headers, columns, fixedValues, groupBy, groupByColor, trimLeadingZeros, genderValues, categoryValues, updatedAt, updatedBy` (§0.1) | admins of bid (validated; stamped; not while locked; no audit entry) | admins of bid |
| `Businesses/{bid}/Users/{uid}` | **Same fields and validators as today's `Users/{uid}`** (firstName, lastName, email, gender, age, image, userId, role, accountStatus, statusReason, updatedAt, updatedBy) | user (signup or own profile), admins (validated), Fn (`role`, `accountStatus: 'deleted'`) | user, admins of bid |
| `…/Users/{uid}/Cart/{id}`, `…/Users/{uid}/Favorites/{id}` | Same as today | user | user |
| `Businesses/{bid}/Admins/{uid}` | `uid, email, name, keyId, activatedAt, status ('active'\|'removed'), removedAt?, removedBy?` (registry; the authority is still the Users role) | Fn | admins of bid, SA |
| `Businesses/{bid}/Products/{id}`, `/Categories/{id}`, `/Banners/{id}` | **Same documents and validators as today**, except product `gender` 1-6 (§0.1), up to 60 sizes, optional product `subcategoryId` and category `parentId` (one level of subcategories, IMPLEMENTATION_REPORT §14) | admins of bid (only while the business is not locked) | public |
| `Businesses/{bid}/Orders/{orderId}` | Today's 5 client keys `products, createdDate, itemCount, totalPrice, shippingAddress` + **`userId`** (== auth uid), **`businessId`** (== bid), **`paymentMethod`** (`'cod'`), **`shippingFee`** (number ≥0), **`codCharge`** (number ≥0). The server stamps `code, status, orderStatus, createdAt` (userId is already present). `totalPrice` keeps its meaning (item subtotal); grand total = `totalPrice + shippingFee + codCharge` | shopper create (only while the store is open, account can order, and COD is enabled); admins update the stage as today | the owner (userId == uid), admins of bid |
| `Businesses/{bid}/OrderAudits/{orderId}` | as today | Fn | admins of bid |
| `Businesses/{bid}/AdminKeys/{keyId}` | `keyHash (sha256 hex of normalized key), last4, label, boundEmail ('' if none), status ('unused'\|'used'\|'revoked'), expiresAt, createdAt, createdBy, usedBy?, usedAt?, revokedAt?, revokedBy?` | Fn | SA |
| `Businesses/{bid}/AmcPeriods/{periodId}` | `startDate, endDate (YYYY-MM-DD), amount, paidAmount, paymentStatus ('unpaid'\|'partial'\|'paid'), notes, createdAt, createdBy, updatedAt` | Fn | SA, admins of bid |
| `Businesses/{bid}/AmcPayments/{paymentId}` | `periodId, amount, mode ('bank'\|'upi'\|'cash'\|'cheque'\|'razorpay_link'), reference, receivedAt, receiptNo, recordedBy ('system' for webhook), razorpayPaymentId?, createdAt` | Fn | SA, admins of bid |
| `Businesses/{bid}/AmcPaymentLinks/{linkId}` | `periodId, amount, razorpayLinkId, shortUrl, status ('created'\|'paid'\|'cancelled'\|'expired'), createdAt, paidAt?` | Fn | SA, admins of bid |
| `Businesses/{bid}/Integrations/{providerId}` | `providerId, allowed: bool, keysManagedBy ('superAdmin'\|'admin'), enabled: bool, settings (map; cod: {extraCharge ≥0, maxOrderValue number or null}), status ('off'\|'on'), updatedAt, updatedBy` | Fn only (`setIntegrationAccess` SA, `saveIntegrationSettings` admin) | signed-in users of bid (non-secret), SA |
| `Businesses/{bid}/AuditLog/{id}` | Same shape as `PlatformAuditLog` | Fn | admins of bid, SA |
| `Businesses/{bid}/Stats/summary` | `userCount, orderCount, salesTotal, updatedAt` | Fn | admins of bid, SA |

**Legacy top-level paths** (`Products`, `Categories`, `Banners`, `Users/**`, `OrderAudits`, `AdminAuditLog`):
- **read-only** for the old admin check until go-live
- no client writes at all
- deleted 30 days after go-live (separate step, not in v1 code)

### 3.3 Storage and Cloudinary

- **Storage:** `Businesses/{bid}/{Products|Categories|Banners}/Images/**`. Public read. Writes are allowed for business admins only: the claim must have `admin` and `bid == {bid}`, and `firestore.get` must confirm the tenant matches and the Users role is admin (at most 2 document reads).
- **Cloudinary:** the folder prefix becomes `businesses/{bid}/…` instead of `babli/…`.

## 4. Security rules helpers (names are fixed)

```
function tenantOfToken() { return request.auth.token.firebase.get('tenant', ''); }
function biz(bid)        { return get(/databases/$(database)/documents/Businesses/$(bid)).data; }
function inTenant(bid)   { return request.auth != null && tenantOfToken() == biz(bid).tenantId; }
function isUser(bid, uid){ return inTenant(bid) && request.auth.uid == uid; }
function isAdmin(bid)    { return inTenant(bid) && request.auth.token.get('admin', false) == true
                             && request.auth.token.get('bid', '') == bid
                             && get(/databases/$(database)/documents/Businesses/$(bid)/Users/$(request.auth.uid)).data.get('role', '') == 'admin'; }
function adminCanWrite(bid) { return isAdmin(bid) && biz(bid).get('status', 'active') == 'active'; }
function storeOpen(bid)  { return !(biz(bid).get('status', 'active') == 'locked' && biz(bid).get('lockMode', '') == 'all'); }
function isSuperAdmin()  { return request.auth != null && request.auth.token.get('sa', false) == true && tenantOfToken() == ''
                             && get(/databases/$(database)/documents/PlatformAdmins/$(request.auth.uid)).data.get('active', false) == true; }
```

- **Reuse every existing validator unchanged:** validSignup, validOwnerProfileUpdate, validAdminUserUpdate, validCartItem, validFavorite, validProduct, validCategory, validBanner, validTransition and the order-update validators, stampedByAdmin, and so on.
- **Extend `validNewOrder`** for the 5 new keys.
- **Remove any `{path=**}` rule that a business admin could use.**
- **The Super Admin must NOT read** shoppers' `Users`, `Cart`, `Favorites` or `Orders`. It can read `Stats` totals only.

## 5. Cloud Functions API (region from `functions/src/config.ts`; v2 `onCall` unless noted)

**Guards** (in `functions/src/auth/`):
- **`assertSuperAdmin(request)`**: the token has no tenant and `sa == true`; `PlatformAdmins/{uid}.active`; the user is not disabled and the token was not revoked.
- **`assertBusinessAdmin(request)`**: returns `{bid, tenantId, uid}`.
  - `bid` comes from the token claim, **never from request data**.
  - The business doc's tenantId must equal the token's tenant.
  - Users role must be admin, and the user must not be disabled or revoked (using the tenant-scoped auth).
  - Option `{write: true}` also requires `status == 'active'`.

**Phase 1 (existing functions, now business-scoped)**
- `setUserAccountStatus({uid, status})` → `{uid, status, authDisabled}`. Admin only. Acts on `Businesses/{bid}/Users/{uid}` and the tenant user.
- `deleteUserAccount({uid})` → `{uid, authDeleted, profileDeleted, ordersRetained}`. Admin only, within the business.
- `setAdminRole`: **removed** (export deleted; Flutter gateway constant and UI switch removed).
- `onOrderCreated`: Firestore trigger on `Businesses/{businessId}/Orders/{orderId}`. Same stamping as today, with prices checked against `Businesses/{businessId}/Products`. Writes `Businesses/{bid}/OrderAudits/{orderId}` and increments `Stats/summary` (orderCount, salesTotal).
- `onBusinessUserCreated`: trigger on `Businesses/{bid}/Users/{uid}` create. Increments `Stats/summary.userCount`.
- **Audit:** `writeAudit({scope:'business'|'platform'|'both', ...})` replaces `writeAdminAuditLog`.

**Phase 2**
- `createBusiness({businessId, name, legalName?, gstin?, contact, address?, branding?, shippingFee?, freeShippingAbove?, createTenant? = true})` → `{businessId, tenantId}`. SA only.
  - Creates the tenant (display name derived from bid: 4–20 characters, letters, digits and hyphens, starting with a letter; email/password enabled).
  - Writes `Businesses/{bid}`, `Public/profile`, `Settings/store`, `Tenants/{key}`, `Integrations/cod` (`allowed:false, enabled:false, keysManagedBy:'admin'`) and `Stats/summary`. Audits.
- `updateBusiness({businessId, patch})` → `{businessId}`. SA only. Whitelisted fields; mirrors `Public/profile`.
- `setBusinessLock({businessId, locked, mode, reason})` → `{status, lockMode}`. SA only. Reason is required when locking.
- `generateAdminKey({businessId, label?, email?, expiresInDays?})` → `{keyId, key, last4, expiresAt}`. SA only.
  - The key is shown once: 16 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` in groups of 4, e.g. `BBL7-K9Q2-MXD4-TPRA`.
  - Store `sha256(normalize(key))`, where normalize = upper case with dashes and spaces removed.
- `revokeAdminKey({businessId, keyId})` → `{keyId, status}`. SA only.
- `activateAdminKey({key})` → `{businessId}`. The caller is any signed-in user.
  1. The business comes from the caller's token tenant via `Tenants/{key}`.
  2. Checks: hash match, status unused, not expired, boundEmail match (case-insensitive) if set, the caller has a `Businesses/{bid}/Users/{uid}` profile, and the business is not locked.
  3. In one transaction: mark the key used, set Users role `'admin'`, and write `Admins/{uid}`.
  4. Then set claims `{admin:true, bid}` via the tenant auth, and audit.
  5. Rate limit: at most 5 failed attempts per uid per hour (`Businesses/{bid}/KeyAttempts/{uid}`, Fn only). Errors are `invalid-argument` or `failed-precondition` with clear messages.
- `removeAdmin({businessId, uid})` → `{uid}`. SA only. Clears the role and claims, revokes refresh tokens, marks `Admins/{uid}` removed, and audits.
- `updatePlatformSettings({branding?, defaults?})` → `{ok:true}`. SA only.

**Phase 3**
- `createAmcPeriod({businessId, startDate, endDate, amount, notes?})` → `{periodId}`. SA only.
- `updateAmcPeriod({businessId, periodId, patch})`. SA only.
- `recordAmcPayment({businessId, periodId, amount, mode, reference?, receivedAt})` → `{paymentId, receiptNo, paymentStatus}`. SA only.
  - Receipt numbers look like `AMC/26-27/0001` and are allocated by a transaction on `PlatformCounters`.
- `createAmcPaymentLink({businessId, periodId, amount?})` → `{linkId, shortUrl}`. SA only.
  - Razorpay Payment Links REST via `fetch`, Basic auth.
  - Secrets: `defineSecret('PLATFORM_RAZORPAY_KEY_ID')`, `defineSecret('PLATFORM_RAZORPAY_KEY_SECRET')`.
  - `notes: {businessId, periodId, linkId}`.
  - If the secrets are missing or empty, return `failed-precondition` with the message "Razorpay is not configured".
- `platformPaymentWebhook`: `onRequest` (HTTP).
  - Verify `X-Razorpay-Signature` = HMAC-SHA256(raw body, `defineSecret('PLATFORM_RAZORPAY_WEBHOOK_SECRET')`), compared with `timingSafeEqual`.
  - Dedupe on the `x-razorpay-event-id` header via `WebhookEvents`.
  - On the paid event for a payment link (event name `payment_link.paid`; verify against Razorpay docs), record the payment with `mode:'razorpay_link'`, mark the link paid, and audit.
  - Unknown events get 200; a bad signature gets 401.
- `amcDailyJob`: `onSchedule({schedule:'15 0 * * *', timeZone:'Asia/Kolkata'})`.
  - For each business: compute `amc.state`, then queue reminders at the offsets `reminderDaysBefore`, and every `reminderRepeatAfterDays` after expiry while unpaid or not renewed.
  - Reminder ids are `{bid}_{periodId}_{offset}` written with `create()`, so they are idempotent.
  - Each reminder writes `MailQueue` (business contact plus platform support email) and a notification on the business (the `amc` summary drives the admin banner).
  - Updates `PlatformStats/summary`.
  - **Never locks.**
  - The date logic lives in a pure function that is unit-tested with a fake "today".
- `sendQueuedMail`: trigger on `MailQueue/{id}` create.
  - SendGrid v3 REST via `fetch`, using `defineSecret('SENDGRID_API_KEY')` and `PlatformSettings/branding.supportEmail` as the sender.
  - If the secret is missing, set status `'skipped'`.

**Phase 4**
- `setIntegrationAccess({businessId, providerId, allowed, keysManagedBy})` → `{providerId, allowed, keysManagedBy, enabled}`. SA only.
  - The provider must exist in the catalog with status available.
  - Setting `allowed:false` also forces `enabled:false`.
- `saveIntegrationSettings({providerId, enabled, settings})` → `{providerId, enabled, settings}`. Admin only (`bid` from claims, write guard).
  - Requires `allowed == true`.
  - Validates settings against the provider: for `cod`, `extraCharge` is a number ≥0 and `maxOrderValue` is a number >0 or null.
- **Catalog seed:**
  - `cod` (payment, available, needsKeys false)
  - `razorpay` (payment, coming_soon, needsKeys true)
  - `shiprocket` (shipping, coming_soon, needsKeys true)
  - `unicommerce` (oms, coming_soon, needsKeys true)

**No other new callables in v1.** Online providers, secrets storage, KMS and `/wh/{id}` are a later phase.

## 6. Flutter structure

**Shared**
- `lib/core/tenant/business_context.dart`: `BusinessContext {businessId, tenantId}` read from `String.fromEnvironment`, registered in GetIt.
- `lib/core/firestore/firestore_paths.dart`: a `FirestorePaths` class with platform and business paths. Data sources get the paths, `FirebaseFirestore` and `FirebaseAuth` through their constructors (defaults allowed for production).
- **Repository interfaces stay unchanged**, so the existing test fakes keep working.

**Session**
- `lib/presentation/session/session_resolver.dart` is the only place that decides where to go after splash, sign-in and sign-up.
- States: `signedOut, customer, admin, superAdminInStoreApp, disabled, adminLocked, storeUnavailable`.
- `lib/presentation/session/blocked_state_view.dart` has the actions Refresh access (force token refresh, then resolve again) and Sign out.

**Store app branding**
- `lib/common/bloc/branding/branding_cubit.dart` loads `PlatformSettings/branding`, `Businesses/{bid}/Public/profile` and `Settings/store`.
- If they can't be read, it uses the last branding it read (cached on the device). Without that, only the **Babli build** falls back to the bundled Babli logo and name; any other build shows `APP_NAME` (the `--dart-define` from `tool/build_business`, i.e. the business's `appName`) or "This store", with a neutral icon, and never Babli's name or logo.
- Shows `© copyrightText · Powered by platformName` on the splash, the login screen, Settings → About, and the admin dashboard, composed by `BrandingEntity.composeFooter` (the Super Admin's footer preview uses the same function).

**Super Admin app**
- Entry point: `lib/main_super_admin.dart`.
- Code: `lib/super_admin_service_locator.dart`, `lib/presentation/super_admin/**`, `lib/data/super_admin/**`, `lib/domain/super_admin/**`.
- Uses `go_router` and reuses the admin widget kit from `lib/presentation/admin/widgets/`. It must not import shopper pages.

**Store app admin additions**
- `lib/presentation/admin/settings/**` (Store, Payments & Shipping, AMC).
- `lib/presentation/admin/amc/**` (banner widget).

**Auth**
- `lib/presentation/auth/pages/activate_admin_key.dart`.

**Builds**
- `tool/build_business/`: a script plus a per-business config (`businesses/<bid>.json`: `businessId, tenantId, appName, androidApplicationId`). It passes `--dart-define` values (`BUSINESS_ID`, `TENANT_ID`, `APP_NAME`) and Gradle properties `ORG_GRADLE_PROJECT_appId` and `ORG_GRADLE_PROJECT_appName`, keeps each output as `build/outputs/<bid>-<mode>.apk|aab` (`--aab` for Play app bundles), and lays `businesses/<bid>/res/**` over the shared Android resources for that build only. Release builds are signed with the upload key from `android/key.properties` (`storePassword`, `keyPassword`, `keyAlias`, `storeFile`; see its README) when that file exists, otherwise with the debug key.
- `android/app/build.gradle.kts` reads `project.findProperty("appId") ?: "com.hr.com"` and the `appName` manifest placeholder (default `Babli Fashions`). **Plain `flutter build apk` must behave exactly as today.**

## 7. Engineering rules for every implementer

1. **Never touch the live project `hrecom-cf66a`.**
   - No `firebase deploy`, and no firebase CLI against real projects.
   - No scripts that write to real Firestore, Auth or Storage.
   - Emulators only, with `demo-` project ids, as the existing test runners do.
2. **No Gradle or APK builds, and no emulators of Android devices.** The machine has 4 CPUs and 10 GB RAM, and another agent may be running.
   - Allowed: `flutter analyze`, `flutter test`, `flutter pub get`, `npm test`/`npm run build` in `functions/`, `tool/admin`, `firebase_tests`, and the existing emulator test scripts.
   - Run the full Flutter suite at most once or twice per task (targeted tests in between).
   - Do not run two emulator suites at the same time.
3. **Java 17 is installed.**
   - Keep the pinned firebase-tools versions (13.35.1 in firebase_tests, 14.27.0 in functions). Don't upgrade them.
   - Don't add npm dependencies; Node 24 has `fetch` and `crypto`.
   - Flutter: only `go_router` may be added, and only by the Super Admin task.
4. **Keep existing behaviour and tests green.** Update test fixtures to the new paths rather than deleting tests. Add tests for every new rule, function and screen.
5. **Use the Write/Edit tools for files**, not shell heredocs (they mangle backslashes on this machine).
6. **Don't commit or push.** The coordinator commits checkpoints.
7. **Stay inside your assigned files.** If you must touch a file owned by another task, keep the change minimal and list it in your hand-over.
8. **Hand-over report** (markdown, under about 800 words): what you changed (files), test commands and their exact results, deviations from this spec, known gaps, and spec questions.
