# Multi-business admin Cloud Functions

> **Not deployed on the free plan; enable FUNCTIONS_ENABLED in the app after a Blaze upgrade.**
>
> The platform v1 runs on the Spark plan (`MULTI_BUSINESS_SPEC.md` §0). Cloud Functions cannot be deployed there, and nothing in the apps depends on them: the Firestore rules do the enforcing, and the apps hide or label "Available after upgrade" every feature that needs these functions (Flutter define `FUNCTIONS_ENABLED`, default `false`). This folder is kept compiling, tested and on the business-scoped paths, ready for a later Blaze upgrade.

These are 2nd gen Cloud Functions for Firebase, written in TypeScript. They use firebase-functions 7 (v2 API), firebase-admin 14 and the Node.js 22 runtime. Every function works on one business, `Businesses/{bid}` (spec §3.2).

| Function | Type | What it does |
|---|---|---|
| `setUserAccountStatus` | callable | Sets `Businesses/{bid}/Users/{uid}.accountStatus` to active, restricted or disabled, and disables or re-enables the sign-in account in the business's tenant. |
| `deleteUserAccount` | callable | Deletes a shopper's sign-in account (in the business's tenant), cart and favorites. Keeps the orders and leaves a tombstone. |
| `onOrderCreated` | Firestore trigger | On `Businesses/{businessId}/Orders/{orderId}`: fills any backend field checkout left out (normally none) and writes a price check to `Businesses/{businessId}/OrderAudits/{orderId}`. |

`setAdminRole` was removed: admins are activated only with a licence key (spec §1 R3).

The callables run in `REGION` (`src/config.ts`, currently `us-central1`). That value **must match** `AdminConfig.functionsRegion` in `lib/core/constants/admin_config.dart`.

## Who is an admin

Every callable first runs `assertBusinessAdmin` (`src/auth/`), with the same document-based definition as `firestore.rules` in Spark mode (custom claims are ignored):

1. **The business comes from the caller's token tenant**, never from the request data: `bid = Tenants/{tenantId or _default}.businessId` (`firebase.tenant` of the ID token; `_default` for the project-level pool, which Babli uses with `tenantId ''`). The mapping is written by `tool/admin tenant create`, or (create-once) by the Super Admin app when it saves a business with a new tenant id, e.g. one created in the Google Cloud console. When it is still missing (a business that got its tenant id before the app wrote mappings) or names a business with another `tenantId` (mappings are never changed, so a business that moved to another tenant leaves its old one behind), a real tenant falls back to the single business whose `tenantId` is the token's tenant. No match, or more than one, is refused. The project pool (`''`) always needs `Tenants/_default`.
2. `Businesses/{bid}.tenantId` must equal the token's tenant.
3. `Businesses/{bid}/Users/{uid}.role` must be `'admin'`. A removed admin (role `''`) is refused at once.
4. The caller's account is read again from the business's Auth pool (`authFor(tenantId)`), so a deleted or disabled account, or a token older than `tokensValidAfterTime` (`revokeRefreshTokens`), is refused.
5. Both callables write, so the business must also be active (`status` absent or `'active'`). A locked business refuses them.

`authFor(tenantId)` (`src/lib/tenantAuth.ts`) is `getAuth().tenantManager().authForTenant(tenantId)` for a tenant and `getAuth()` for `''`. Every Auth call (getUser, updateUser, revokeRefreshTokens, deleteUser) goes through it, so an admin can only reach the accounts of their own business.

## The callables

| Call | Request | Response |
|---|---|---|
| `setUserAccountStatus` | `{uid: string, status: 'active' \| 'restricted' \| 'disabled'}` | `{uid, status, authDisabled}` |
| `deleteUserAccount` | `{uid: string}` | `{uid, authDeleted, profileDeleted, ordersRetained}` |

`uid` must match `/^[A-Za-z0-9]{1,128}$/`. Other keys in the request are ignored (a `businessId` in the data has no effect).

**setUserAccountStatus**
- Refuses: your own uid, admins (`role: 'admin'`), deleted-account tombstones, unknown users, and Super Admin accounts (`PlatformAdmins/{uid}`, which share the project pool with a `tenantId ''` business).
- Writes the same fields as the app's Firestore-only fallback: `{accountStatus, updatedAt: serverTimestamp, updatedBy}`. If the sign-in account has no profile, it creates a complete one so the status is enforced.
- Then sets the sign-in account to `disabled: status === 'disabled'` and revokes its sessions when disabling. `authDisabled` is the account's state after the call; it is false when there is no sign-in account.

**deleteUserAccount**
- Refuses: your own uid, admins, Super Admin accounts, and unknown users.
- Steps, in order:
  1. Disable the sign-in account and revoke its sessions.
  2. Recursively delete only `Businesses/{bid}/Users/{uid}/Cart` and `/Favorites`.
  3. Overwrite `Businesses/{bid}/Users/{uid}` with `{userId, accountStatus: 'deleted', deletedAt: serverTimestamp, deletedBy}`. No personal data is kept.
  4. Count the user's orders in `Businesses/{bid}/Orders` (`userId == uid`, kept as business records) and return the count as `ordersRetained`.
  5. Delete the sign-in account.
- Safe to call again. `authDeleted` / `profileDeleted` say whether **this** call deleted the sign-in account or wrote the tombstone; a repeat call returns false for both and keeps the original tombstone.

Every successful callable appends to `Businesses/{bid}/AuditLog`, in the spec §0.1 shape: `{action, actorUid, actorRole: 'admin', businessId, target: {type: 'user', id}, details, createdAt}`, with uids and flags only. Writing the log is best effort. A failure is logged but does not fail the action, which has already happened.

### Error codes

All errors are `HttpsError`s with a message meant to be shown to the admin.

| Code | When |
|---|---|
| `unauthenticated` | Not signed in. The caller's account was deleted. Or the token was issued before the account's sessions were revoked. |
| `permission-denied` | Not an admin of the token tenant's business, the caller's account is disabled, or the business is locked. |
| `invalid-argument` | Bad `uid` or `status`, or data that is not an object. |
| `failed-precondition` | Own account, admin target, Super Admin account, or deleted account. |
| `not-found` | `No user with that id.`, with `details: {reason: 'user-not-found', uid}`. Also for a uid of another business. |
| `internal` | Unexpected server error. The message always says what failed, never a bare `INTERNAL`. |

The app treats a `not-found`, `internal` or `unavailable` **without a message** as "functions not deployed" (`AdminErrorMapper.isFunctionUnavailable`). A missing function answers with a bare 404. These functions always send a message, so the app shows it.

## onOrderCreated

The trigger runs on `onDocumentCreated('Businesses/{businessId}/Orders/{orderId}')` with retries off. Orders elsewhere (the legacy `Users/{uid}/Orders`) are ignored.

1. **Stamping (idempotent).** v1 checkout already writes `code`, `status`, `orderStatus`, `userId`, `businessId` and `createdAt` (spec §0.1, validated by the rules), so for those orders nothing is written. For an order that lacks some of them (written with the Admin SDK, for example), a transaction fills **only absent fields**, so it never overwrites a change an admin already made:
   - `code`: the first 8 characters of the order id, upper-cased (`OrderStageFlow.codeFromOrderId`; the rules accept exactly this value).
   - `status`: `'placed'`. If a timeline exists but the status does not, it uses the stage that timeline shows.
   - `orderStatus`: the initial timeline `Order Placed` (done), `Order Confirmed`, `Shipped`, `Delivered`, all with the same `Timestamp.now()`. It is only written while the order is still placed.
   - `businessId` (the path's business) and `createdAt` (serverTimestamp). `userId` is never invented.
2. **Price check** against that business's catalog, `Businesses/{bid}/Products`. Each line is checked independently:
   - The product id must match `/^[A-Za-z0-9_-]{1,128}$/` before the product is read.
   - Expected line total = (`discountedPrice` if it is not 0, else `price`) × `productQuantity`. This is compared with the line's `totalPrice`. `productPrice` is the list price and is deliberately not used.
   - The sum of the expected line totals is compared with the order's `totalPrice` (the items subtotal; `shippingFee` and `codCharge` are separate).
   - Missing or archived products, bad quantities and mismatches become `issues`.
   - The result `{businessId, userId, orderId, orderPath, recordedTotal, expectedSubtotal, matches, issues[], lineCount, checkedAt}` goes to `Businesses/{bid}/OrderAudits/{orderId}`. That collection is admin-readable only, and nothing is written onto the shopper's order.

Not built yet (spec §5, for the Blaze phase): `Stats/summary` counters, `onBusinessUserCreated`, and the Phase 2-4 functions.

## After a Blaze upgrade

1. Deploy (below), then build the apps with `--dart-define=FUNCTIONS_ENABLED=true`.
2. **Region.** 2nd gen Firestore triggers should run in the same location as the Firestore database. Check the database location under Firebase console → Firestore → Settings.
   - **us-central1 or nam5:** nothing to change.
   - **Anywhere else**, either:
     - change `REGION` in `src/config.ts` **and** `AdminConfig.functionsRegion` in `lib/core/constants/admin_config.dart`, then rebuild the app; or
     - set only `TRIGGER_REGION` in `src/config.ts` to the database region. The callables stay in `REGION`.
3. **Recommended: a dedicated runtime service account** instead of the default compute account:
   1. Create it, for example `platform-admin-functions@<project>.iam.gserviceaccount.com`, under Google Cloud console → IAM → Service accounts.
   2. Grant it **Firebase Authentication Admin** (`roles/firebaseauth.admin`) and **Cloud Datastore User** (`roles/datastore.user`). The `onOrderCreated` trigger also needs **Eventarc Event Receiver** (`roles/eventarc.eventReceiver`) and **Cloud Run Invoker** (`roles/run.invoker`). The CLI usually adds these; add them if the deploy reports a permission error.
   3. Let the deploying account use it: grant **Service Account User** on that service account.
   4. Set `SERVICE_ACCOUNT` in `src/config.ts` to its email.
4. The callables are deployed with public invoker access, which is normal for callables because they check the caller themselves. An organization policy that forbids `allUsers` (domain restricted sharing) would block them.

### Deploy

Only after the Blaze upgrade, from the project root (the folder with `firebase.json`), logged in as a project owner:

```sh
firebase deploy --only functions --project <project id>
```

The `predeploy` hook in `firebase.json` runs `npm --prefix "$RESOURCE_DIR" run build` (the TypeScript build).
- **First deploy:** it enables the Cloud Functions, Cloud Build, Artifact Registry, Cloud Run, Eventarc and Pub/Sub APIs. If it stops with an Eventarc or service-agent permission error, wait a few minutes and run it again.
- **After deploying:** try each action from the admin dashboard and check the logs under Firebase console → Functions.

## Local development and tests

Everything below uses only the local emulators with the project id `demo-babli-functions`. No real project is contacted and no login is needed.

```sh
cd functions
npm install                 # once
npm run build               # tsc -> lib/
npm test                    # unit tests of src/lib, the paths and the admin guard (node:test, no emulators)
npm run test:integration    # Auth + Firestore + Functions emulators, test/integration, then shut down
npm run serve               # same emulators kept running for manual tries (Ctrl+C)
```

- **Integration tests:** they set up `Businesses/babli` (`tenantId ''`, `Tenants/_default`) and a second business with its own emulator tenant. They call the callables over HTTP as admins, shoppers, removed admins, claim-only accounts and with no sign-in, and check results, error codes, messages, profiles, tombstones, audit entries, the lock and tenant isolation. They also create orders under `Businesses/babli/Orders` to check the trigger's no-op on stamped orders, the stamping of incomplete ones and the `OrderAudits` document. One end-to-end case loads `../firestore.rules`, places a 14-key order through the REST API as a shopper, then runs the dashboard's stage update as an admin.
- **firebase-tools 14.27.0** is pinned as a devDependency for the emulators:
  - 13.x cannot run these functions: its Functions emulator calls `functions.config()`, which firebase-functions 7 removed, and every function crashes.
  - 14.24 and later handle v7. Up to 14.27 they only warn when Java is older than 21; 15.x refuses Java 17.
- **Emulator config:** `firebase.emulators-test.json` uses its own ports so it does not collide with the root `firebase.json` emulators, `firebase_tests` or a web server on 8080. The ports are Auth 9399, Firestore 8380 (websocket 9360), Functions 5301, Eventarc 9420, Tasks 9430, hub 4430 and logging 4530.
- **Run script:** `scripts/run-integration-tests.mjs` puts the real JDK first on PATH (Oracle's `javapath` launcher would leave the emulator JVM running), and stops any emulator JVM or functions worker a run leaves behind.

## Files

- `src/index.ts`: exports the three functions.
- `src/config.ts`: `REGION`, `TRIGGER_REGION`, `SERVICE_ACCOUNT` and runtime options.
- `src/auth/`: `adminGuard.ts` (pure, unit-tested business-admin guard) and `assertBusinessAdmin.ts` (wired to Firebase).
- `src/callables/`: the two callables.
- `src/triggers/onOrderCreated.ts`: stamping and the price check.
- `src/lib/`: shared helpers with unit tests.
  - `paths.ts`: every Firestore path, mirroring `lib/core/firestore/firestore_paths.dart`.
  - `tenantAuth.ts`: `authFor(tenantId)` and the token tenant.
  - `validation.ts`: request parsing.
  - `orderStage.ts`: timeline builder, code derivation and stage resolution, mirroring `OrderStageFlow`.
  - `orderStamp.ts`: absent-field stamping.
  - `pricing.ts`: the price check.
  - `profile.ts`: default profile, tombstone and the admin-role test.
  - `errors.ts`: error helpers.
- `src/services/`: Auth helpers and the `AuditLog` writer.
- `test/unit`, `test/integration`: tests. They are compiled to `test/.build`, which is ignored and never deployed.
