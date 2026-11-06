# Implementation Report — Light Theme, Secure Admin Dashboard, SKU Codes + Bulk Upload

Project: **Babli Fashions** (`babli_fashion`) · Flutter 3.44.9 / Dart 3.12 · Firebase project **hrecom-cf66a**
Companion documents: [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) (findings and design), [tool/admin/README.md](tool/admin/README.md) (first admin, step by step), [functions/README.md](functions/README.md) (Cloud Functions), comments at the top of [firestore.rules](firestore.rules) and [storage.rules](storage.rules).

> **Nothing has been deployed and no admin account has been created.** The code is ready, but the new security rules, the Cloud Functions and the first admin need the manual steps in [section 7](#7-create-the-first-admin-account) and [section 9](#9-remaining-manual-setup-and-blockers). **Deploy the Firestore rules soon.** The live database appears to run on test-mode rules: anyone with the app's public API key can read and write everything, and test-mode rules usually expire about 30 days after creation (around early November 2026). After that, every Firestore call in the app fails.
>
> **Update 2026-10-21:** products now have a required **SKU code**, and admins can **bulk upload products from Excel or CSV**; see [section 10](#10-sku-codes-and-bulk-product-upload-added-2026-10-21). This update changes `firestore.rules` again, so deploy the current file with this app version (an earlier copy of these rules would refuse the new `sku` field).

---

## 1. Did an admin login exist before?

**No.** No admin login, admin role, admin route, admin screen or authorization mechanism existed anywhere in the project. The inspection searched `lib/`, `test/`, `tool/`, every platform folder, `firebase.json`, and every rules, functions and index file (none existed) for admin, role, claim, `getIdTokenResult`, security rules and similar terms, and found nothing.

Every signed-in user got the same customer experience, and the only access control was whatever rules were live in the Firebase console. They were open: `tool/seed_firestore.js` writes products with nothing but the public API key.

## 2. Light theme

**What you get**
- A complete white/light theme plus the original dark theme, selectable in **Settings → Appearance** (Light / Dark / System). Admins also get a one-tap toggle and an *Appearance* sheet in the dashboard's app bar.
- The choice is saved with `shared_preferences` and restored before the first frame, with no flash. **Dark stays the default**, so existing users see no change until they switch.

**How it is built**
- `lib/core/configs/theme/app_palette.dart` is a `ThemeExtension` holding about 25 color tokens (background, surfaces, text, muted text, borders, status colors…), read with `context.palette`.
  - Its dark values reproduce the original dark design exactly.
  - Its light values meet WCAG AA contrast (4.5:1 for text); a unit test checks this.
- `AppTheme.dark` is the original dark `ThemeData`, unchanged, plus the palette and styling for new components. `AppTheme.light` has an explicit light color scheme and component themes: inputs, buttons, snackbars, bottom sheets, dialogs, navigation, chips, switches, date picker and others.
- The light primary is `#724DCD`, the same hue as the brand purple `#8E6CEF` but darker. White button text on it reaches 5.7:1, while the original purple only reaches 3.8:1 on white.

**Customer screens migrated** (no layout or flow changes)
- Every customer screen moved from hardcoded colors to theme tokens, across about 40 files: sign-in, password, sign-up, gender and age, forgot password, home (header, search, categories, top selling, new in), search, all categories, category products, product detail and its size/color sheets, cart, checkout, order placed, settings, my orders, order detail, order items and favorites.
- An independent audit diffed all 66 customer files against the originals: no regressions and no hardcoded dark-only colors left.
- **Dark-mode differences (all intentional):**
  - The red debug color behind the avatar became the surface color.
  - Labels and icons on purple controls are pure white instead of `#E6E0E9` (better contrast).
  - Three text links and button and snackbar text now use the app font CircularStd; some of these previously fell back to Roboto.
  - The status bar over the splash and home screens is transparent.
- **Fixes that only show in light mode:**
  - The white search icon is now tinted.
  - Text links were white on white.
  - Light hairlines separate white-on-white areas.
  - Rings mark pending order steps and light color swatches.
  - The status-bar icons are dark.

## 3. Admin modules implemented

**Access**
- Admins sign in through the **existing** login screen and are routed by role: a verified admin opens the **admin dashboard**, a customer opens the store home.
- Startup (splash) applies the same check. An account an admin deactivated or deleted is signed out, with a message.
- `AdminGuard` re-verifies the admin claim with a fresh token before rendering anything.
- Admins also get an "Admin dashboard" tile in Settings, and the dashboard's account menu has *View store* and *Sign out*.
- The real protection is server-side; see section 5.

**Layout:** bottom navigation on phones, a navigation rail on tablets and wide screens. Five sections, all in both themes:

| Section | What the admin can do (all real Firebase operations) |
|---|---|
| **Overview** | Live counts from Firestore: registered users, products (with the number archived), total, pending, completed and cancelled orders, low stock and out of stock. Also an order-status breakdown, recent orders, recently added products, and "open / delivered order value". Every card links to the matching filtered list. Pull to refresh. |
| **Orders** | All orders created by the existing checkout (collection group `Users/*/Orders`). Search by order code or ID, customer name or email; filter by status (including *Open*) and date range. **Order detail** shows items, quantities, unit and line prices, the recorded total against the items subtotal (with a mismatch warning), flat shipping, the grand total, timestamps, customer, shipping address and the status timeline. It also shows the **server price check** (when the Cloud Functions are deployed) and the cancellation reason. Status changes only move forward (placed → confirmed → shipped → delivered; placed or confirmed → cancelled, which needs a reason). The customer sees the change in *My Orders → Order detail*. |
| **Products** | *Catalog:* search; filter by category, status (active/archived) and stock level; product cards with stock and archived badges; edit, archive/restore or delete, with confirmations. *Inventory:* stock list (lowest first) with −1/+1, *Set stock* and *Track/Stop tracking*. *Editor:* every field of the existing product model (title, category, gender, price, discounted price, sizes, colors with RGB, images, sales count) plus three new optional fields: stock, a *hidden from store* (archived) switch and a description. Images are **uploaded to Firebase Storage** (gallery picker) or added by URL, and can be reordered or removed. Inline validation stops anything the store screens could not show. Products are written to the same `Products` collection and schema, so they **appear in the customer app** at once (archived ones are hidden from listings). |
| **Users** | The existing `Users` collection: search by name or email; filter by status (active, restricted, deactivated) and role (admin or customer). **User detail** shows the profile, an editable profile (first and last name, gender, age from the existing age list; email is read-only), account status, admin access and the user's **order history**. *Restrict* lets the user browse but not order; *deactivate* blocks cart, favorites and orders and signs them out. *Grant/revoke admin* and *delete account* need the Cloud Functions: deletion removes the sign-in account, profile, cart and favorites, keeps orders as business records, and requires typing the user's email. Admins cannot change their own role or status, or delete themselves. |
| **Categories** | List with images and product counts. Add or edit (title plus an uploaded or URL image). Delete is blocked while products still use the category. |

Every screen has loading, empty and error states (with retry), success messages and confirmation dialogs for destructive actions. Errors are translated, for example "Permission denied…", "Can't reach Firebase…", "Storage is not enabled…" and "needs the admin Cloud Functions…". Operations have time limits, so working offline never locks a screen.

**Payments:** the app has no payment provider and order totals are written by the customer's phone, so the dashboard shows *order value, not payment-verified*, never "revenue". Payment confirmation and refunds are deliberately **not** offered, because they need a payment provider verified on a trusted backend. When the Cloud Functions are deployed, every new order is re-priced against the catalog on the server, and the result appears on the order detail screen.

## 4. Important modified and new files

**Modified existing files (56)**, all minimal.
- **Theme and app wiring:** `lib/main.dart`, `lib/core/configs/theme/app_theme.dart`, `app_colors.dart`, `lib/service_locator.dart`.
- **Auth (role routing, sign-out, clearer sign-in errors, deactivated and expired sessions):** `lib/data/auth/source/auth_firebase_service.dart`, `lib/data/auth/repository/auth_repository_impl.dart`, `lib/domain/auth/repository/auth.dart`, `lib/presentation/auth/pages/enter_password.dart`, `lib/presentation/splash/**`, `lib/common/bloc/button/button_state*.dart` (success carries data).
- **Data layer (no change to how customers write data):**
  - Order reads tolerate missing or odd fields: `lib/data/order/models/{order,order_status,product_ordered}.dart`.
  - `getOrders` adds the document ID, and cart and order errors from the new rules get clear messages: `lib/data/order/source/order_firebase_service.dart`.
  - Products gain the optional `stock`, `archived` and `description` fields: `lib/data/product/models/product.dart`, `lib/domain/product/entities/product.dart`.
  - Store listings skip archived products: `lib/data/product/source/product_firebase_service.dart`.
- **Customer screens:** theme tokens in about 40 widget files under `lib/presentation/**` and `lib/common/widgets/**`, plus the small fixes in section 6.
- **Other:** `pubspec.yaml` (4 runtime and 3 test dependencies; existing Firebase packages pinned to their locked versions), `firebase.json` (rules, functions and emulator sections), `test/widget_test.dart` (the broken counter template replaced by real startup tests), `.gitignore`, and `ios/Runner/Info.plist` (photo library and camera usage descriptions for the image picker).

**New**
- `lib/core/configs/theme/{app_palette,theme_extensions,theme_preferences}.dart`, `lib/common/bloc/theme/theme_cubit.dart`, `lib/common/widgets/theme/theme_mode_selector.dart`
- `lib/domain/auth/entity/{account_status,session_role,session_check}.dart` and auth use cases: `is_admin`, `sign_out`, `resolve_session_role`, `signin_with_role`, `get_account_status`, `get_current_user_id`
- `lib/domain/order/{entities/order_stage.dart,order_stage_flow.dart}`: order status rules
- `lib/domain/admin/**`: entities, validator, repository contracts and use cases
- `lib/data/admin/**`: Firestore, Storage and Functions implementation
- `lib/presentation/admin/**`: shell, guard, shared widgets, and the overview, orders, products, categories and users modules (about 100 files)
- `lib/presentation/settings/widgets/{appearance_tile,admin_dashboard_tile,sign_out_tile}.dart`
- `firestore.rules`, `storage.rules`, `.firebaserc` (default project `hrecom-cf66a`)
- `firebase_tests/`: emulator test suite for the rules
- `functions/`: admin Cloud Functions (TypeScript)
- `tool/admin/`: first-admin bootstrap tool
- `test/**`: theme, domain, admin data-layer and screen-rendering tests

## 5. Firebase changes (rules, Storage, functions, indexes, configuration)

**Who counts as an admin:** an account with **both** the custom claim `admin: true` (only the Admin SDK can set it) **and** `role: 'admin'` on its `Users/{uid}` document (only server code can write it). Removing either one revokes admin access immediately. A customer cannot make themselves an admin by editing documents or app state: the rules refuse `role`, `accountStatus` and order-status fields from customers.

**`firestore.rules` (new; deny by default)**
- **Catalog:** Products, Categories and Ages are public-read and admin-write. Product writes are validated so the store screens can always render them.
- **Customer data:** the existing customer writes are accepted exactly as the app sends them: signup, cart, favorites and the 5-key order.
  - The signup profile email must match the sign-in email, and no image URL is accepted.
  - Profiles, carts, favorites and orders are readable only by their owner and admins.
- **Account status:** *restricted* customers can't place orders; *deactivated* or deleted ones can't write anything.
- **Orders:** customers can't update or delete orders. Admins can only move the status forward, record a reason when cancelling, and set a code that never changes afterwards. The collection-group `Orders` query is admin-only.
- **Accountability:** every admin write must carry `updatedAt` (server time) and `updatedBy` (the admin's uid). `OrderAudits` and `AdminAuditLog` are admin-read and server-write only.

**`storage.rules` (new)**
- Product and category images are public to view; folder listing is admin-only.
- Uploads and deletes are admin-only: JPEG, PNG, WebP or GIF under 5 MB. Everything else is denied.
- A stricter variant that also checks the Firestore role is included, commented out.

**Cloud Functions (`functions/`, new, optional, Blaze plan)**
- The callables `setAdminRole`, `setUserAccountStatus` (also disables or enables the sign-in account and revokes sessions) and `deleteUserAccount` all re-verify the caller on the server.
- The trigger `onOrderCreated` stamps the order code, status and timeline, and writes the server price check to `OrderAudits`.
- Region `us-central1`, set in `functions/src/config.ts` and matched by `lib/core/constants/admin_config.dart`.
- **Without the functions:** everything except *grant/revoke admin* and *delete account* still works. *Deactivate* then only blocks the store through the rules, and the dashboard says so.

**Indexes:** none needed. The dashboard reads the order collection group without filters and uses only single-field queries and `count()` aggregates. The client sorts and filters orders, which suits a store of this size; see the limitations.

**Configuration**
- `firebase.json` gains `firestore`, `storage`, `functions` and `emulators` sections. The FlutterFire `flutter` block is untouched.
- `.firebaserc` sets the default project to `hrecom-cf66a`.
- No credentials are in the app or the repository. `.gitignore` covers service-account key patterns.

## 6. Tests run and their actual results

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze` | **1 issue, the same pre-existing info** as before this work (`lib/core/usecase/usecase.dart`: type parameter named `Type`). No new issues. |
| Flutter tests | `flutter test` | **454 passed, 0 failed** after the SKU and bulk-upload update (214 before it; section 10 lists what the new tests cover). Covers: theme persistence and contrast; order-status rules; tolerant order parsing; product validation; the admin data layer against Firebase fakes (including a round trip of admin-saved products through the **customer** product parser); every customer and admin screen rendered in **both themes** at phone size, plus dialogs and a tablet layout; startup routing (signed out, customer, admin, deactivated, server-disabled, expired session). |
| Security rules | `cd firebase_tests && npm test` (Firestore and Storage emulators) | **286 passing, 0 failing** (268 before the SKU update). Every existing customer write is accepted as the app sends it; every admin write is accepted; self-escalation, cross-user access, order tampering, invalid products, impersonation and Storage abuse are refused. |
| Cloud Functions | `cd functions && npm run build && npm test && npm run test:integration` | **Build OK; 78/78 unit and 27/27 emulator integration tests pass** (Auth, Firestore and Functions emulators). |
| First-admin tool | `cd tool/admin && npm test` | **79/79 unit and 27/27 emulator tests pass.** |
| Android build | `flutter build apk --debug` | **Built** `build/app/outputs/flutter-apk/app-debug.apk` from the final code (also built once before the review fixes). Confirms the 4 new native plugins compile with this Gradle/Kotlin setup. |
| Visual check | Screenshots of every screen in both themes, reviewed by an independent agent | **8 of 9 visual findings confirmed and fixed**; the ninth was a stale screenshot, not a bug. |
| Independent review | 4 reviewers (security/contract, customer regressions, admin completeness, visuals), each finding re-checked by a skeptic | **29 findings confirmed** (3 refuted). All fixed, except the trade-offs listed in section 9 (large-order abuse, stock edit races, orphaned uploads, customer-supplied order images). |

**Not run (needs your Firebase project, a device or deployment):**
- Signing in as a real admin.
- Writes against the live `hrecom-cf66a` data.
- Real Storage uploads, deployed rules and deployed functions.
- Running the app on a phone (no device or emulator was available here).

The emulator tests above use local "demo" projects only. The test environment has no system fallback font, so the ₹ sign appears as a box in screenshots; Android renders it normally.

**Pre-existing bugs fixed along the way** (all small, and needed for the work):
- *My Orders* never loaded: orders created by the app lack `code` and `orderStatus`, and parsing crashed.
- A successful signup did not navigate anywhere.
- A missing profile made the home header spin forever and hid Settings.
- Password fields were not masked.
- Sign-in errors other than two codes showed an empty message.
- *My Favorites* logged a layout error.
- "2 item" now reads "2 items".

## 7. Create the first admin account

No admin exists yet. Making one needs credentials that must never be in the app, so it is done with the **local Admin SDK tool**, which works on the free plan. Full details, safety checks and troubleshooting are in [tool/admin/README.md](tool/admin/README.md).

1. **Deploy the Firestore rules first** (section 9, step 1). Without them the database stays open to everyone.
2. **Register the admin account in the app** as a normal customer (password of at least 12 characters).
3. **Get a service-account key:** Firebase console → Project settings → *Service accounts* → **Generate new private key**. Move the file **outside `D:\`**; `D:\` itself is a git repository on this computer:
   ```powershell
   New-Item -ItemType Directory -Force "$env:USERPROFILE\.secrets" | Out-Null
   Move-Item "$env:USERPROFILE\Downloads\hrecom-cf66a-firebase-adminsdk-*.json" "$env:USERPROFILE\.secrets\"
   ```
4. **Install and run the tool** (PowerShell, Node 22+):
   ```powershell
   cd D:\Ecommerce-App-With-Flutter-main\Ecommerce-App-With-Flutter-main\tool\admin
   npm install --omit=dev
   $env:GOOGLE_APPLICATION_CREDENTIALS = "$env:USERPROFILE\.secrets\<the key file>.json"
   node set-admin.js --project hrecom-cf66a --email you@example.com --dry-run   # preview: check "Created" is when you registered
   node set-admin.js --project hrecom-cf66a --email you@example.com
   ```
   (Or `--create` to create the account from the tool with a hidden password prompt.)
5. **In the app:** Settings → **Sign out**, then sign in with that account. The **admin dashboard** opens.
6. **Delete the key:** remove the local file, then delete the key in Google Cloud (*IAM & Admin → Service accounts → firebase-adminsdk… → Keys*). Generate a new one the next time you need the tool.

Later: `node set-admin.js --project hrecom-cf66a --list` checks all admins, and `--email x --revoke` removes one. Once the Cloud Functions are deployed, admins can also grant and revoke admin access from the Users screen.

## 8. How to test

**Admin login**
1. With the first admin created (section 7), sign in: you land on **Overview**.
2. Sign in with a normal customer account: you land on the store home, and opening the admin dashboard shows *Admin access required*.
3. With the rules deployed, a customer can't read other users' data or write products, even with a modified app.

**Create test users**
1. In the app, sign out and use **Create one** on the sign-in screen to register two or three test customers.
2. They appear under **Users**. Open one to edit the profile, restrict or deactivate them, and see their orders.
3. A restricted customer can browse but gets "Your account can't place orders right now" at checkout. A deactivated customer is signed out with a notice at the next start.

**Add and edit products**
1. **Products → +**: fill in title, category, gender, price (optionally a discounted price), at least one size and one color, and at least one image (*Upload from gallery* needs Storage enabled; *Add image URL* always works). Save.
2. Open the store (account menu → **View store**, or a customer account): the product appears under *New In*, its category and search.
3. Edit it, archive it (it disappears from the store), restore it, and change stock in **Inventory**.
4. Deleting asks for confirmation; past orders keep their copies.

**Manage customer orders**
1. As a customer, add items to the bag and place an order.
2. As the admin, **Orders** shows it. Open it and use **Confirm order → Mark as shipped → Mark as delivered**, or **Cancel order** with a reason.
3. The customer sees each step in *My Orders → order → status timeline*.
4. Use search, status chips and the date filter, and check the Overview counts update.

**Theme:** Settings → Appearance (or the sun/moon icon in the dashboard). Close and reopen the app: the choice is kept.

## 9. Remaining manual setup and blockers

**Do these in order:**

1. **Deploy the security rules** (the current `firestore.rules`, which includes the SKU rules of section 10). This replaces the open test-mode rules, which also expire soon:
   ```powershell
   cd D:\Ecommerce-App-With-Flutter-main\Ecommerce-App-With-Flutter-main
   C:\Users\itp\AppData\Roaming\npm\firebase.cmd login
   C:\Users\itp\AppData\Roaming\npm\firebase.cmd deploy --only firestore:rules --project hrecom-cf66a
   ```
   - In the console, confirm the published rules are exactly `firestore.rules`, with no test-mode `allow read, write` block left.
   - Then run the smoke test: sign up, add to cart, checkout, favorites, My Orders.
   - `tool/seed_firestore.js` will now get HTTP 403. That is expected: use the dashboard to add products.
2. **Firebase Storage (for image uploads).** Enable Storage in the console (new `*.firebasestorage.app` buckets require the **Blaze** plan), then:
   ```powershell
   firebase.cmd deploy --only storage --project hrecom-cf66a
   ```
   Until then, add product images by URL.
3. **Create the first admin** (section 7).
4. **Cloud Functions (optional, Blaze plan).** Needed for deactivating the sign-in account, granting or revoking admin from the app, deleting accounts and the server price check.
   - Check the Firestore location (*Firestore → Settings*): `nam5` or `us-central1` needs no change; anywhere else, see `functions/README.md`.
   - Then:
     ```powershell
     cd functions; npm install; cd ..
     firebase.cmd deploy --only functions --project hrecom-cf66a
     ```
   - A dedicated service account is recommended (`functions/README.md`).
5. **Seed the `Ages` collection.** It appears to be empty in this project, so the signup age picker has no options. Add documents with a `value` string field (for example `18-24`, `25-34`, `35-44`, `45+`) in the Firestore console.
6. **Other platforms.** Only Android is connected to `hrecom-cf66a`. The web, iOS, macOS and Windows settings in `lib/firebase_options.dart` (and the `flutter` block of `firebase.json`) still point at the original tutorial's project `ecommerce-0101`. **Don't sign in as admin on those platforms** until you run:
   ```
   flutterfire configure --project=hrecom-cf66a
   ```
   The FlutterFire CLI is installed at `C:\Users\itp\AppData\Local\Pub\Cache\bin\flutterfire.bat`.

**Known limitations and trade-offs (by design or out of scope)**
- **Scale:** the dashboard loads all orders and users into memory for counts, search and filters, which suits a small or medium store. A large store needs paginated queries and server-maintained counters.
- **Order totals:** customers write their own order totals, and the rules can only type-check them (Firestore rules can't loop over items). The server price check flags tampering but doesn't block it. True payment integrity needs orders created on a server with a payment provider.
- **Order size:** one customer can still create many large orders (rules cap orders at 200 lines). Mitigations are App Check, server-side order creation or pagination.
- **Images:**
  - Uploaded images are not deleted when a draft is discarded or an image is removed, and product images are deliberately kept when a product is deleted, so past orders keep their pictures.
  - Order line images are shown as stored with the order (customer-supplied URLs). Profile photos are only shown from your own Storage bucket.
- **Stock:** stock is informational. Checkout does not block purchases when stock runs out, because the customer order flow was left unchanged. Concurrent stock edits by two admins: the last one wins.
- **Archived products** are hidden from listings and search, but items already in a customer's bag or favorites can still be ordered.
- **Revocation timing:**
  - A revoked admin keeps Storage upload rights until their sign-in token expires (up to 1 hour), unless the stricter Storage rule is enabled.
  - Firestore access is revoked immediately.
- **Disk space:** the test tooling in `functions/`, `tool/admin/` and `firebase_tests/` installed about 930 MB of `node_modules` (they include the Firebase emulators). They are ignored by git and can be deleted at any time; `npm install` recreates them.
- **Firebase CLI on this machine:** the emulators in `firebase-tools` 15.x need Java 21, so the test suites pin older CLI versions that run on the installed Java 17. Deploying with the global 15.x CLI works without Java 21.
- **Not verified here:** behavior against the live project, on a real device and after deployment (see section 6).

## 10. SKU codes and bulk product upload (added 2026-10-21)

**Did products store an SKU code before?** No. There was no SKU field in the app, the product model, the Firestore data or the seed script.

**SKU (product code)**
- Every product an admin saves now needs an SKU. It is required in the product editor and in bulk upload, and it must be unique.
- It is stored in upper case without spaces (`bf-tshirt 01` becomes `BF-TSHIRT01`): letters, digits and `- _ . /`, up to 64 characters.
- Products created before this change have no SKU and keep working in the store, and their stock and hide/show quick actions still work. When you next edit one, the editor shows *"This product has no SKU yet. Add one to save your changes."*
- SKUs appear on the catalog and inventory tiles, and the product search finds them.
- Uniqueness is checked against the server (not the phone's offline cache) before every save. An SKU that is already used shows *SKU "…" is already used by "…"* under the field.

**Bulk upload: Admin → Products → upload icon (*Bulk upload*)**

The upload icon sits in the app bar. Below 360 dp it is in the *Add products* menu, and it is also a button when the catalog is empty.

1. **Download template** saves `babli-products-template.xlsx`.
   - *Products* sheet: the header row only, with required columns highlighted and drop-downs for Category, Gender and Hidden.
   - *Instructions* sheet: every column explained, plus your current categories and the accepted color names.
2. Fill one product per row in Excel or Google Sheets. In the Google Sheets phone app, use *⋮ → Share & export → Save as → Excel*. Save as .xlsx or .csv.
3. **Choose file.** The preview checks every row before anything is saved and shows each row as *New*, *Update*, *No changes* or *Error*, with the exact problem in each cell.
4. **Import N products** and confirm. A progress bar runs, then a result screen shows the created, updated, skipped and failed rows with reasons. The product lists refresh.

| Column | New product | Notes |
|---|---|---|
| SKU | required | The key. A row whose SKU already exists **updates** that product (switch *Update existing products*, on by default). |
| Title, Category, Gender, Price, Sizes, Colors, Image URLs | required | Category as named in the app; Gender Men/Women; Sizes and Colors separated by commas; colors by name (Black, Navy, Maroon…) or `Name #RRGGBB`; image links must start with `https://`. |
| Discounted price, Stock, Description, Hidden | optional | In an update row, an **empty cell keeps the current value**, so a file with only SKU + Stock updates stock. Enter 0 to remove a discount. |

**Safety**
- Each file holds at most 500 rows and 5 MB.
- Rows with errors are skipped and listed.
- Ambiguous or risky values are refused with a message that says what to type:
  - "50%" in a price cell (it would have been saved as ₹0.50).
  - "149,50" (European decimal comma).
  - Stock written as "1.000".
  - Formulas: paste the values instead.
  - `http://` image links, which don't load on Android.
- Google Drive, Google Photos and Dropbox share-page links get a warning.
- Uploading the template unchanged imports nothing.
- **Products without an SKU (all products created before this change) cannot be matched.** The preview warns how many exist and that rows for them would be added as new products. Give them SKUs in the editor first if you want a file to update them.
- Writes happen in batches of 50:
  - The SKUs of each batch are re-checked against the server first, so a product added meanwhile is never duplicated or overwritten.
  - If a batch fails, its rows are retried one by one.
  - An offline phone stops the import with a clear message instead of queueing writes.
  - Every write carries `updatedAt` and `updatedBy`, as the rules require.
- Files are read on a background isolate. The reader is a small built-in .xlsx reader, with the `excel` package as a fallback. It is tested with files written by ExcelJS, SheetJS, hand-built XML and a file without styles, plus CSV with BOM, semicolons, quoted line breaks, UTF-16 and Windows-1252. It is protected against zip bombs.

**Firebase**
- `firestore.rules` (validProduct) now accepts `sku`: a string of at most 64 characters matching `^[A-Z0-9][A-Z0-9._/-]*$`.
  - It is required when a product is created, and an update cannot clear it.
  - Older products without an SKU keep their partial updates (archive, stock).
  - **Deploy the current rules with this app version** (section 9, step 1).
- No new index or collection.
- Batch limits measured in the emulator:
  - The rules accepted 500 writes per batch. Only the request size limits a batch: 200 of the largest possible products were accepted and 250 were refused.
  - The import therefore uses 50 per batch.

**Files**
- **New:**
  - Domain: `lib/domain/admin/bulk/{product_import,product_import_planner,product_import_values,product_spreadsheet_codec}.dart`, `lib/domain/admin/usecases/product_import_usecases.dart`, `lib/domain/admin/product_color_presets.dart`.
  - Data: `lib/data/admin/bulk/{excel_product_spreadsheet_codec,xlsx_reader,xlsx_writer,csv_reader,spreadsheet_table_builder}.dart`.
  - Screens: `lib/presentation/admin/products/pages/admin_product_import.dart`, `bloc/product_import_{cubit,state}.dart`, `helpers/{admin_spreadsheet_files,import_display,sku_input_formatter}.dart`, `widgets/import/*` and `widgets/empty_products_actions.dart`.
  - Tests and tools: `test/fixtures/import/*`, `tool/import_fixtures/`, and the tests listed below.
- **Changed:**
  - Product entity and model, product draft and validator (SKU).
  - Admin product repository (SKU check, `importProducts`).
  - Product editor and its cubit, catalog and inventory tiles and tabs, product search, the category editor (image-link scheme), and `admin_states.dart`.
  - `firestore.rules` and its tests, `pubspec.yaml`/`pubspec.lock` (`excel`, `file_picker`, `archive`, `xml`).
  - iOS deployment target 15.0: the Firebase plugins need iOS 15 and file_picker needs iOS 14.
  - macOS file-access entitlement.
- **Customer side:** the product model reads `sku` (any value that isn't text counts as no SKU, so a bad document can't break the store lists). Customer screens and flows are unchanged.

**Tests (final run on the final code)**

| Check | Result |
|---|---|
| `flutter analyze` | Only the same pre-existing info (`lib/core/usecase/usecase.dart`). |
| `flutter test` | **454 passed, 0 failed.** New tests cover the planner rules, the .xlsx/.csv readers and template, SKU uniqueness and the import in the repository (Firebase fakes, offline cases), the import screen and cubit, the editor's SKU field, search by SKU, and an end-to-end run with real files. |
| Screenshots, `--dart-define=SCREENSHOTS=true` | **80 passed** (40 screens × light/dark). The new screens are the import start, columns, preview (360 dp, tablet, warnings), opening, saving, importing and results (incl. skipped and stopped), plus the editor with SKU / missing SKU / used SKU. |
| `cd firebase_tests && npm test` | **286 passing, 0 failing.** Covers SKU required on create, cannot be cleared, type, length and pattern, legacy partial updates, and large batches. |
| Independent review | 3 reviewers (correctness, security/data, UX/theme), each finding re-checked by a skeptic. **20 confirmed and all fixed**, including the "50%" price, SKU checks reading the offline cache, zip-bomb protection and misleading result messages. |
| Android build | `flutter build apk --release` **built** `build/app/outputs/flutter-apk/app-release.apk` (60.4 MB) from the final code. It is signed with the debug key, as `android/app/build.gradle.kts` is configured: fine for testing on phones, but the Play Store needs your own release key. The older `app-debug.apk` in that folder predates this update. |

**Limitations**
- SKU uniqueness is enforced by the app (a server check before each save and each batch), not by the rules. Two admins saving the same new SKU in the same second could both succeed.
- Images are links only: Excel can't carry the photos. Upload photos in the product editor.
- Formula cells are refused. Excel stores "1.000" typed into a *number* cell as 1, so only text or CSV values like that can be refused. For a cell whose link text differs from its hyperlink, the text is read.
- File dialogs were tested with fakes. Nothing was run on a phone or on iOS here.

**How to test on the phone**
1. Admin → Products → upload icon → **Download template** → save it.
2. Fill 2–3 rows (your category names, `https://` image links) and save as .xlsx.
3. **Choose file**, check the preview, then **Import**. The products appear in the store.
4. Upload the same file again: the rows show *No changes*. Change a Stock value and upload again: that row shows *Update*.
5. Products → **+**: saving without an SKU, or with an SKU already in use, is refused with a message.

## 11. Photos are optional (added 2026-10-24)

Until Firebase Storage is enabled (it needs the Blaze plan), products and categories can be saved **without a photo**.
- **Admin:** the product editor's *Images (optional)* section and the category editor's *Image (optional)* can stay empty. In bulk upload, *Image URLs* is now an optional column.
- **Store:** a product or category without a photo shows a grey image icon on cards, in the product page, in category lists and on cart and order lines. A product without a photo can still be added to the bag.
- **Rules:** `firestore.rules` accepts `images: []` for products and `image: ''` for categories. **Deploy the rules again** for this to work.
- **Install the new build everywhere:** an older app build (including the earlier APK) would crash on a product without photos.
- **Tests:** `flutter analyze` shows only the pre-existing info; `flutter test` 459 passed; rules 288 passing. New screenshots: `customer/product_detail_no_photos` and `customer/no_photos_card_and_cart_line` (light and dark).

**Photo uploads without Blaze: Cloudinary (optional)**
- Photo uploads can go to **Cloudinary** (free plan, no card) instead of Firebase Storage. Set the cloud name and an *unsigned* upload preset in `lib/core/constants/image_hosting_config.dart`, or pass them with `--dart-define=CLOUDINARY_CLOUD_NAME=… --dart-define=CLOUDINARY_UPLOAD_PRESET=…`. When both are empty, Firebase Storage is used as before.
- Photos are stored under `babli/Products/Images/<productId>` and `babli/Categories/Images`, and the products keep the `https://res.cloudinary.com/...` link.
- The same checks still run before upload (JPEG/PNG/WebP/GIF, under 5 MB). Errors are explained, for example "Photo uploads are not set up correctly…" or "Couldn't reach the image service…".
- Limits: an unsigned preset lets anyone who has the app upload to your Cloudinary account, so restrict it in Cloudinary (folder `babli`, allowed formats, maximum file size). Removing a photo in the app does not delete it from Cloudinary.
- Tests: `test/admin/data/cloudinary_uploader_test.dart`. Full suite: 465 passed.

## 12. Store UI redesign: premium lavender look (added 2026-10-25)

This was a presentation-only change. Firebase, data models, cart and checkout calculations, order creation and navigation targets were not touched.

- **Theme:** the light palette uses primary `#6F35B5`, lavender `#F7F3FC`, white surfaces, text `#222222`, muted text `#6E6E6E` and borders `#EAE6EF`. Muted text is a shade darker than the requested `#777777` so it meets 4.5:1 contrast on lavender. Inputs and buttons now have 14 px rounded corners, cards have hairline borders and soft shadows, and app bars use round back buttons. Dark mode keeps its colors and gets the same layouts. The app still opens in **dark** by default; customers choose Light in Settings → Appearance.
- **Shared pieces:**
  - `lib/common/widgets/ui/app_ui.dart`: card decoration, section header, round icon button, price label, discount badge, quantity stepper, empty state, section loader.
  - `lib/common/helper/product/price_format.dart`: ₹ formatting such as ₹1,299 with Indian grouping. Display only.
  - `lib/common/widgets/product/product_grid.dart`, `lib/presentation/settings/widgets/settings_tile.dart` and `lib/presentation/auth/widgets/auth_header.dart`.
- **Screens:**
  - **Home:** greeting with the customer's name, cart and profile buttons, lavender search, category circles, product cards with discount badges.
  - **Product page:** swipeable gallery with a 1/N counter, price with discount, inline color swatches and size chips (the same selection state as before), description, and a bottom bar with a quantity stepper and Add to Cart.
  - **Cart:** item cards with a delete button and a rounded summary panel with Checkout.
  - **Other screens:** checkout (address and order summary), order placed, categories, category products, search, favorites, settings, my orders, order detail, order items, and the sign-in, sign-up, forgot-password and profile-setup screens. Every list has empty and error states.
- **Bottom navigation bar** (added after the first pass): Home, Categories, Favorites and Account tabs on the home screen (`HomePage`, with the store front moved to `home/widgets/home_tab.dart`). Every route that opened the store still lands on Home. Favorites reloads each time its tab opens, Back on another tab returns to Home first, and pages opened from a tab keep their back button. `AllCategoriesPage`, `MyFavoritesPage` and `SettingsPage` gained an optional `embedded` flag (no back button when used as a tab). Tests: `test/theme/home_navigation_test.dart`.
- **Not added (no data or logic behind them):** promo banners, ratings, promo codes, card wishlist hearts and Apple Pay from the reference image. The old size/color bottom sheets (`product_sizes.dart`, `product_colors.dart`) are no longer used.
- **Checks:** `flutter analyze` shows only the pre-existing info; `flutter test` 474 passed. All customer and admin screenshots were re-rendered in both themes.

## 13. Admin-managed home banners (added 2026-10-25)

- **Where:** Admin → **Categories** → *Home banners* (the card at the top, or the carousel icon in the app bar).
  - Admins can add, edit, delete and turn on or off banners, and set their position.
  - The editor has a live preview, image upload (Cloudinary, or a pasted `https://` link), title, subtitle, button text, and the category the banner opens.
- **Store:** active banners appear under the search bar on Home as a swipeable carousel with dots, in position order.
  - A banner with a title shows its text on the left and the image on the right. A product photo of about 600 × 600 px works well.
  - A banner without a title shows the image across the whole banner (1200 × 540 px), so the artwork carries its own text.
  - Tapping a banner opens its category. When no banner is active, the section is hidden.
- **Data:** new `Banners` collection with `{bannerId, title, subtitle, buttonText, image, categoryId, active, order, createdAt, updatedAt, updatedBy}`.
  - The store reads every banner and filters them in the app, so no Firestore index is needed.
  - A field with the wrong type counts as empty, so an edited document can't break the home screen.
- **Rules:**
  - `firestore.rules` lets anyone read `Banners`; only admins can write them. Writes are validated: https image, length limits, position 0–999, admin stamp.
  - `storage.rules` allows admin uploads to `Banners/Images/` (used only if Firebase Storage is enabled later).
  - **Deploy both rule files** before using banners.
- **Code:**
  - Customer side: `lib/domain/banner/`, `lib/data/banner/`, `lib/presentation/home/widgets/promo_banners.dart` and `home/bloc/banners_display_cubit.dart`.
  - Admin side: `lib/domain/admin/entities/banner_draft.dart`, `domain/admin/usecases/banner_usecases.dart`, `data/admin/repository/admin_banner_repository_impl.dart` and `presentation/admin/banners/`.
  - Uploads now go through one shared helper, `data/admin/source/admin_image_uploader.dart`, which the product uploads use too, with the same behavior.
- **Tests:** `flutter analyze` shows only the pre-existing info; `flutter test` 495 passed, including `test/admin/data/admin_banner_repository_test.dart`, `test/theme/banners_test.dart` and banner screenshots in both themes; rules emulator tests 304 passing.
