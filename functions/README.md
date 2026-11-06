# Babli Fashions: admin Cloud Functions

These are 2nd gen Cloud Functions for Firebase, written in TypeScript. They use firebase-functions 7 (v2 API), firebase-admin 14 and the Node.js 22 runtime. They back the Flutter admin dashboard (`lib/data/admin/`) and check every new order on the server.

| Function | Type | What it does |
|---|---|---|
| `setAdminRole` | callable | Grants or revokes the admin role (custom claim `admin: true` plus `Users/{uid}.role = 'admin'`). |
| `setUserAccountStatus` | callable | Sets `Users/{uid}.accountStatus` to active, restricted or disabled, and disables or re-enables the sign-in account. |
| `deleteUserAccount` | callable | Deletes a customer's sign-in account, cart and favorites. Keeps the orders and leaves a tombstone. |
| `onOrderCreated` | Firestore trigger | Stamps new orders and writes a price check to `OrderAudits/{orderId}`. |

The callables run in `REGION` (`src/config.ts`, currently `us-central1`). That value **must match** `AdminConfig.functionsRegion` in `lib/core/constants/admin_config.dart`.

## Who is an admin

Every callable first runs `assertAdmin` (`src/auth/`). It uses the same definition as `firestore.rules`: the custom claim `admin: true` **and** `role: 'admin'` on the caller's own `Users/{uid}` document. The caller's account is read again from Firebase Authentication on every call, so:

- **Removed claim:** the call is refused at once, even while the old ID token (valid up to 1 hour) still contains the claim.
- **Disabled account:** the call is refused.
- **Revoked sessions:** a token whose `auth_time` is older than `tokensValidAfterTime` is refused (`revokeRefreshTokens`).
- **Newly granted admin:** can use the callables before refreshing their token. The Firestore rules still need the refreshed token, which comes from signing out and in again or from `getIdTokenResult(true)`.

## The callables

| Call | Request | Response |
|---|---|---|
| `setAdminRole` | `{uid: string, admin: boolean}` | `{uid, admin}` |
| `setUserAccountStatus` | `{uid: string, status: 'active' \| 'restricted' \| 'disabled'}` | `{uid, status, authDisabled}` |
| `deleteUserAccount` | `{uid: string}` | `{uid, authDeleted, profileDeleted, ordersRetained}` |

`uid` must match `/^[A-Za-z0-9]{1,128}$/`. Other keys in the request are ignored.

**setAdminRole, grant**
- Refuses: your own uid, unknown users, deactivated sign-in accounts, and profiles that are restricted, disabled or deleted.
- Writes `role: 'admin'` plus `updatedAt`/`updatedBy` to the profile. If the account has no profile, it creates a complete one: `{firstName, lastName}` from the display name (or `Store`/`Admin`), `email`, `gender: 1`, `age: ''`, `image: null`, `userId` and `role`.
- Then merges `admin: true` into the existing custom claims. If that fails, the role written by this call is rolled back.

**setAdminRole, revoke**
- Removes `role` in a transaction that counts `Users` documents with `role == 'admin'`. It refuses when fewer than 1 admin would remain.
- Then removes only the `admin` claim (other claims stay) and revokes the refresh tokens.
- Revoking a user who is not an admin succeeds and changes nothing.
- On a profile whose sign-in account no longer exists, it clears the leftover role.

**setUserAccountStatus**
- Refuses: your own uid, admins (claim or role), deleted-account tombstones, and unknown users.
- Writes the same fields as the app's Firestore-only fallback: `{accountStatus, updatedAt: serverTimestamp, updatedBy}`. If the sign-in account has no profile, it creates a complete one so the status is enforced.
- Then sets the sign-in account to `disabled: status === 'disabled'` and revokes its sessions when disabling. `authDisabled` is the account's state after the call; it is false when there is no sign-in account.

**deleteUserAccount**
- Refuses: your own uid, admins (claim or role), and unknown users.
- Steps, in order:
  1. Disable the sign-in account and revoke its sessions.
  2. Recursively delete only `Users/{uid}/Cart` and `Users/{uid}/Favorites`.
  3. Overwrite `Users/{uid}` with `{userId, accountStatus: 'deleted', deletedAt: serverTimestamp, deletedBy}`. No personal data is kept.
  4. Count `Users/{uid}/Orders` (kept as business records) and return the count as `ordersRetained`.
  5. Delete the sign-in account.
- Safe to call again. `authDeleted` / `profileDeleted` say whether **this** call deleted the sign-in account or wrote the tombstone; a repeat call returns false for both and keeps the original tombstone.

Every successful callable appends to `AdminAuditLog`: `{action, actorUid, targetUid, details, createdAt}`, with uids and flags only. Writing the log is best effort. A failure is logged but does not fail the action, which has already happened.

### Error codes

All errors are `HttpsError`s with a message meant to be shown to the admin.

| Code | When |
|---|---|
| `unauthenticated` | Not signed in. The caller's account was deleted. Or the token was issued before the account's sessions were revoked. |
| `permission-denied` | Not an admin (claim and role are both required), or the caller's account is disabled. |
| `invalid-argument` | Bad `uid`, `admin` or `status`, or data that is not an object. |
| `failed-precondition` | Own account, admin target, last admin, deleted account, deactivated or restricted account being made admin, or too many custom claims. |
| `not-found` | `No user with that id.`, with `details: {reason: 'user-not-found', uid}`. |
| `internal` | Unexpected server error. The message always says what failed, never a bare `INTERNAL`. |

The app treats a `not-found`, `internal` or `unavailable` **without a message** as "functions not deployed" (`AdminErrorMapper.isFunctionUnavailable`). A missing function answers with a bare 404. These functions always send a message, so the app shows it.

## onOrderCreated

The trigger runs on `onDocumentCreated('Users/{userId}/Orders/{orderId}')` with retries off.

1. **Stamping.** In a transaction, it fills **only absent fields**, so it never overwrites a change an admin already made:
   - `code`: the first 8 characters of the order id, upper-cased (`OrderStageFlow.codeFromOrderId`; the rules accept exactly this value).
   - `status`: `'placed'`. If a timeline exists but the status does not, it uses the stage that timeline shows.
   - `orderStatus`: the initial timeline `Order Placed` (done), `Order Confirmed`, `Shipped`, `Delivered`, all with the same `Timestamp.now()` (serverTimestamp is not allowed inside arrays). It is only written while the order is still placed.
   - `userId` and `createdAt` (serverTimestamp).
2. **Price check.** Each line is checked independently:
   - The product id must match `/^[A-Za-z0-9_-]{1,128}$/` before `Products/{productId}` is read.
   - Expected line total = (`discountedPrice` if it is not 0, else `price`) × `productQuantity`. This is compared with the line's `totalPrice`. `productPrice` is the list price and is deliberately not used.
   - The sum of the expected line totals is compared with the order's `totalPrice` (the items subtotal).
   - Missing or archived products, bad quantities and mismatches become `issues`.
   - The result `{userId, orderId, orderPath, recordedTotal, expectedSubtotal, matches, issues[], lineCount, checkedAt}` goes to `OrderAudits/{orderId}`. That collection is admin-readable only, and nothing is written onto the customer's order.
   - If `OrderAudits/{orderId}` already belongs to another order path, the result goes to `OrderAudits/{orderId}_{userId}` instead.

## Requirements before deploying

- **Blaze (pay-as-you-go) plan.** Cloud Functions cannot be deployed on the Spark plan. Without them the app still works and uses its Firestore-only fallback for account status. The first admin is created with the `tool/admin` bootstrap script, which needs no Functions.
- **Region.** 2nd gen Firestore triggers should run in the same location as the Firestore database. Check the database location under Firebase console → Firestore → Settings.
  - **us-central1 or nam5:** nothing to change.
  - **Anywhere else**, either:
    - change `REGION` in `src/config.ts` **and** `AdminConfig.functionsRegion` in `lib/core/constants/admin_config.dart`, then rebuild the app; or
    - set only `TRIGGER_REGION` in `src/config.ts` to the database region. The callables stay in `REGION`.
- **Recommended: a dedicated runtime service account** instead of the default compute account:
  1. Create it, for example `babli-admin-functions@hrecom-cf66a.iam.gserviceaccount.com`, under Google Cloud console → IAM → Service accounts.
  2. Grant it **Firebase Authentication Admin** (`roles/firebaseauth.admin`) and **Cloud Datastore User** (`roles/datastore.user`). The `onOrderCreated` trigger also needs **Eventarc Event Receiver** (`roles/eventarc.eventReceiver`) and **Cloud Run Invoker** (`roles/run.invoker`). The CLI usually adds these; add them if the deploy reports a permission error.
  3. Let the deploying account use it: grant **Service Account User** on that service account.
  4. Set `SERVICE_ACCOUNT` in `src/config.ts` to its email.
- The callables are deployed with public invoker access, which is normal for callables because they check the caller themselves. An organization policy that forbids `allUsers` (domain restricted sharing) would block them.

## Deploy

From the project root (the folder with `firebase.json`), logged in as a project owner:

```sh
firebase deploy --only functions --project hrecom-cf66a
```

The `predeploy` hook in `firebase.json` runs `npm --prefix "$RESOURCE_DIR" run build` (the TypeScript build). The global firebase-tools 15.x is fine for deploying; Java is only needed for the emulators.
- **First deploy:** it enables the Cloud Functions, Cloud Build, Artifact Registry, Cloud Run, Eventarc and Pub/Sub APIs. If it stops with an Eventarc or service-agent permission error, wait a few minutes and run it again.
- **After deploying:** make sure at least one admin exists (`tool/admin` bootstrap script, claim plus role). Then try each action from the admin dashboard and check the logs under Firebase console → Functions.

## Local development and tests

Everything below uses only the local emulators with the project id `demo-babli-functions`. No real project is contacted and no login is needed.

```sh
cd functions
npm install                 # once
npm run build               # tsc -> lib/
npm test                    # unit tests of src/lib and the admin guard (node:test, no emulators)
npm run test:integration    # Auth + Firestore + Functions emulators, test/integration, then shut down
npm run serve               # same emulators kept running for manual tries (Ctrl+C)
```

- **Integration tests:** they call the callables over HTTP as an admin, a customer, partial admins and with no sign-in, and check results, error codes, messages, claims, profiles, tombstones and audit entries. They also create orders to check the trigger's stamping and the `OrderAudits` document. One end-to-end case loads `../firestore.rules`, places an order through the REST API as a customer, then runs the dashboard's stage update as an admin on the stamped order.
- **firebase-tools 14.27.0** is pinned as a devDependency for the emulators:
  - 13.x cannot run these functions: its Functions emulator calls `functions.config()`, which firebase-functions 7 removed, and every function crashes.
  - 14.24 and later handle v7. Up to 14.27 they only warn when Java is older than 21; 15.x refuses Java 17.
  - The Firestore emulator JAR (1.19.8) is the same one firebase-tools 13 uses.
- **Emulator config:** `firebase.emulators-test.json` uses its own ports so it does not collide with the root `firebase.json` emulators, `firebase_tests` or a web server on 8080. The ports are Auth 9399, Firestore 8380 (websocket 9360), Functions 5301, Eventarc 9420, Tasks 9430, hub 4430 and logging 4530.
- **Run script:** `scripts/run-integration-tests.mjs` puts the real JDK first on PATH (Oracle's `javapath` launcher would leave the emulator JVM running), and stops any emulator JVM or functions worker a run leaves behind.

## Files

- `src/index.ts`: exports the four functions.
- `src/config.ts`: `REGION`, `TRIGGER_REGION`, `SERVICE_ACCOUNT`, runtime options and collection names.
- `src/auth/`: `adminGuard.ts` (pure, unit-tested guard) and `assertAdmin.ts` (wired to Firebase).
- `src/callables/`: the three callables.
- `src/triggers/onOrderCreated.ts`: stamping and the price check.
- `src/lib/`: shared helpers with unit tests.
  - `validation.ts`: request parsing.
  - `claims.ts`: claim merge and removal.
  - `orderStage.ts`: timeline builder, code derivation and stage resolution, mirroring `OrderStageFlow`.
  - `orderStamp.ts`: absent-field stamping.
  - `pricing.ts`: the price check.
  - `profile.ts`: default profile and tombstone.
  - `adminPolicy.ts`: last-admin guard.
  - `errors.ts`: error helpers.
- `src/services/`: Auth helpers and the audit log writer.
- `test/unit`, `test/integration`: tests. They are compiled to `test/.build`, which is ignored and never deployed.
