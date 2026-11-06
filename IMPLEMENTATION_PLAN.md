# Implementation Plan — Light Theme + Secure Admin Dashboard

Project: **Babli Fashions** (`babli_fashion`), Flutter 3.44.9 / Dart 3.12, Firebase project **hrecom-cf66a** (Android).
Scope: (1) add a complete light/white theme while keeping the existing dark theme, (2) add a secure admin login and admin dashboard on the existing Firebase backend. Existing customer features (registration, login, catalog, cart, order creation) are kept as they are.

---

## 1. Findings (inspection of the current code)

### 1.1 Stack and architecture
- Clean architecture: `lib/data` (Firebase services, models, repository implementations), `lib/domain` (entities, repository interfaces, use cases), `lib/presentation` (pages, widgets, cubits), `lib/common`, `lib/core`.
- State management: `flutter_bloc` cubits. DI: `get_it` (`sl`, `lib/service_locator.dart`). Errors: `dartz` `Either`.
- Navigation: imperative `Navigator` via `AppNavigator` (no named routes / router package).
- Packages before this work: `firebase_core 4.15.0`, `firebase_auth 6.7.0`, `cloud_firestore 6.10.0`, `flutter_svg`, `flutter_bloc`, `dartz`, `get_it`. No persistence, Storage or Functions packages.

### 1.2 Firebase configuration
- Only **Android** points at the owner's project `hrecom-cf66a` (package `com.hr.com`, `android/app/google-services.json`, bucket `hrecom-cf66a.firebasestorage.app`).
- The web, iOS, macOS and Windows entries in `lib/firebase_options.dart` (and the `flutter` block of `firebase.json`) still point at the original tutorial project `ecommerce-0101`, which is not the owner's.
- No `firestore.rules`, `storage.rules`, indexes, Cloud Functions or `.firebaserc` existed in the repository.
- `tool/seed_firestore.js` writes Categories/Products through the Firestore REST API with only the API key. That this worked means the live database rules were open (test mode) when it ran on 2026-10-04. Test-mode rules expire about 30 days after creation, so every Firestore call would start failing around early November 2026.
- The Firebase CLI (`firebase-tools 15.32.1`) and FlutterFire CLI are installed but not on `PATH`. The CLI's emulators require Java 21; this machine has Java 17.

### 1.3 Data model (reused as-is)
| Path | Written by | Fields |
|---|---|---|
| `Users/{uid}` | signup | `firstName, lastName, email, gender (int 1/2), age (String), image (String or null), userId` |
| `Users/{uid}/Cart/{id}` | add to cart | `productId, productTitle, productQuantity, productColor, productSize, productPrice, totalPrice, productImage, createdDate (String)` |
| `Users/{uid}/Favorites/{id}` | favorite toggle | full product snapshot |
| `Users/{uid}/Orders/{id}` | checkout | `products[] (cart lines + id), createdDate (String), itemCount, totalPrice (= items subtotal, shipping ₹99 excluded), shippingAddress` |
| `Products/{productId}` | seed / admin | `productId, title, categoryId, price, discountedPrice (0 = none), salesNumber, gender, createdDate (Timestamp), images[], sizes[], colors[{title, rgb[3]}]` |
| `Categories/{categoryId}` | seed / admin | `categoryId, title, image` |
| `Ages/{id}` | console | `value` (read on the signup page before the account exists) |

### 1.4 Admin functionality
**No admin login, admin role, admin route, admin dashboard or authorization mechanism existed.** I searched every layer (lib/, test/, tool/, platform folders, firebase.json) for admin, role, claims, getIdTokenResult, security rules and similar terms and found nothing. Every signed-in user got the same UI, and the only access control was whatever rules were live in the console.

### 1.5 Theme
- Dark-only `AppTheme.appTheme` with three colors (`#8E6CEF`, `#1D182A`, `#342F3F`) and no explicit `ColorScheme`, so Material 3 fills in Flutter's baseline dark scheme (default text `#E6E0E9`, lavender spinners).
- About 70 hardcoded colors in about 25 widget files (`AppColors.*`, `Colors.white`/`grey`/`red`), three unstyled `RichText` links (they render white), and a white `search.svg` inside a filled text field. A light theme therefore needs every widget migrated, not just a new background color.

### 1.6 Pre-existing issues relevant to this work
- **My Orders never loads:** checkout writes neither `code` nor `orderStatus`, but `OrderModel.fromMap` requires both. The parse error is uncaught, so the page spins forever. The admin dashboard reads the same orders, so this has to be fixed on the read path.
- After a successful signup the app does not navigate anywhere, so the user is stuck on the gender/age page.
- If `Users/{uid}` is missing, the home header spins forever and hides the only route to Settings.
- Password fields are not obscured.
- Lower-priority issues are left as-is and listed in the report (non-atomic order creation, unbounded title search, stale product snapshots in carts/favorites).

---

## 2. Design decisions

### 2.1 Light theme
- `AppPalette` (`ThemeExtension`, `lib/core/configs/theme/app_palette.dart`) holds every theme-dependent color, with `dark` values identical to the original look and `light` values checked against WCAG AA (≥ 4.5:1 for text).
- `AppTheme.dark` keeps the original `ThemeData` untouched and adds the palette plus component themes for widgets the customer app never used. `AppTheme.light` has an explicit light `ColorScheme` and full component theming (inputs, buttons, snackbars, bottom sheets, dialogs, navigation, chips, switches…).
- Light primary `#724DCD`: the brand purple's hue at lower lightness. White text on it reaches 5.7:1, while the original `#8E6CEF` only reaches 3.8:1.
- `ThemeCubit` with `shared_preferences` persistence (`app_theme_mode`: light/dark/system), read before `runApp` so there is no flash. **Default stays dark.**
- A Light/Dark/System selector in Settings (Appearance) and in the admin app bar (one-tap toggle plus an Appearance sheet).
- Every customer widget is migrated to `context.palette` tokens. Each replacement uses a token whose dark value equals the color it replaces, so dark mode is visually unchanged.

### 2.2 Admin authorization (server-verified)
- **Firebase custom claim `admin: true`** on the ID token. Only the Admin SDK can set it (a bootstrap script or an admin-only Cloud Function), so neither the client nor a Firestore document can grant it.
- Client: `isAdmin()` reads the claim (`getIdTokenResult(true)` forces a refresh). Users with the claim are routed to the dashboard after sign-in and at splash; everyone else goes to the existing customer home. `AdminGuard` re-checks the claim before rendering any admin screen. Admins also get an "Admin dashboard" tile in Settings.
- **Real enforcement is server-side:** Firestore and Storage rules check `request.auth.token.admin == true`, and every privileged Cloud Function checks the claim itself. Hiding UI is only a convenience.
- `role: 'admin'` is mirrored onto the user document **for display only**. Rules never trust it, and clients cannot write it.

### 2.3 Account status (activate / restrict / deactivate)
- `Users/{uid}.accountStatus`: `active` (default when missing) | `restricted` (cannot place orders) | `disabled` (cannot write cart, favorites or orders; signed out on next launch or sign-in).
- Only admins can change it, and rules enforce the restrictions.
- With Cloud Functions deployed, deactivating also disables the Firebase Authentication account and revokes its sessions, and deletion removes the Auth account. Without Functions (Spark plan) the Firestore-level restriction still applies, and the UI says that the sign-in account itself was not disabled.

### 2.4 Orders
- Statuses: `placed → confirmed → shipped → delivered`, plus `placed/confirmed → cancelled`. Defined once in `OrderStageFlow` and mirrored in the rules and functions.
- An admin update writes `status`, rewrites the customer-visible `orderStatus` timeline (the existing customer Order Detail screen shows it), sets `updatedAt`, and adds `code` and `cancelReason` when relevant. Customers cannot change orders after creation.
- The read path tolerates app-created orders: a missing `code` falls back to the first 8 characters of the document id, a missing timeline falls back to "Order Placed", and numbers are read as `num`.
- Revenue is shown as **"order value — not payment-verified"**. The app has no payment provider and order totals are written by the client, so the dashboard cannot honestly call them revenue. Payment confirmation and refunds are not offered, because they would need a payment provider verified on a trusted backend.

### 2.5 Products and categories
- Same `Products` and `Categories` collections and the same schema. Writes go through `ProductModel.toMap()`, so admin-created products parse in the customer app.
- New optional product fields: `stock` (int or null = not tracked), `archived` (hidden from store listings), `description` (shown on product detail when present). Older documents without them still work.
- Validation requires at least one image, size and color, because the customer product page indexes `images[0]`, `sizes[0]` and `colors[0]`.
- Images upload to Storage at `Products/Images/{productId}/…` and are saved as download URLs, which the existing `ImageDisplayHelper` already shows. Adding an image by URL works when Storage is unavailable.

### 2.6 Cloud Functions (optional, Blaze plan)
`setAdminRole`, `setUserAccountStatus`, `deleteUserAccount` (callables, admin-only) and `onOrderCreated` (stamps code, status and timeline, and runs a server-side pricing check). Everything else works without Functions. A local **Admin SDK bootstrap script** (`tool/admin`) sets the first admin claim and works on the free Spark plan.

---

## 3. Work breakdown and agents

| Step | Owner | Files |
|---|---|---|
| 1. Inspection (done) | Agent 1 (Firebase/auth/data), Agent 2a (UI/theme inventory), Agent 4 (security review), Agent 3a (feasibility + requirements review) | read-only |
| 2. Foundation (done) | Lead | theme tokens/themes/cubit/toggle, `main.dart`, auth role use cases, splash/sign-in routing, sign-out, Settings, admin domain contracts, DI, admin shell/guard/shared widgets, tolerant order parsing, product fields, archived filter |
| 3. Light theme migration | Agent 2 (two agents, disjoint files) + audit agent | customer `lib/presentation/**`, `lib/common/widgets/**` |
| 4. Admin data layer | Agent 3 (data) | `lib/data/admin/**`, unit tests |
| 5. Admin dashboard UI | Agent 3 (UI agents per module) | `lib/presentation/admin/{dashboard,orders,products,categories,users}/**` |
| 6. Backend security | Agent 4 (backend: rules → functions → bootstrap, sequential so emulators never collide) | `firestore.rules`, `storage.rules`, `firebase_tests/**`, `functions/**`, `tool/admin/**` |
| 7. Verification | Review agents | screenshots in both themes, adversarial security/regression review, fixes |
| 8. Report | Lead | `IMPLEMENTATION_REPORT.md` |

Agents work on disjoint file sets (no shared git worktrees: the repository root is `D:/` with no commits, so a backup of the original sources is kept outside the project for diffing).

## 4. Dependencies
- Runtime: `shared_preferences` (theme persistence), `firebase_storage` (product images), `image_picker` (pick images), `cloud_functions` (admin callables). Existing Firebase packages were pinned to their locked versions so nothing was upgraded.
- Dev: `fake_cloud_firestore`, `firebase_auth_mocks`, `firebase_storage_mocks` (unit tests without a live project).
- Backend: Node 22+, `firebase-functions` / `firebase-admin` (Functions + bootstrap script), `@firebase/rules-unit-testing` + `firebase-tools` 13.x (emulator tests on Java 17).

## 5. Security considerations
An independent security review (Agent 4) attacked the draft design before implementation. Its findings are folded in below.

1. **Admin = custom claim AND a server-written `role: 'admin'` mirror.** Firestore rules require both. Revoking clears the mirror and takes effect immediately, even though an ID token keeps its claims for up to an hour. Only the Admin SDK (bootstrap script / `setAdminRole`) writes either one. The client never treats an error as "admin" and never reuses a cached token for a revoked session.
2. **Callables re-read the caller on the server** (claim, mirror, disabled flag, token revocation time) and never trust the token alone. Admins cannot change their own role or status, cannot act on other admins' status, and cannot drop the admin count below one.
3. **Rules default to deny.**
   - The catalog (Products, Categories, Ages) is public-read and admin-write, with strict product validation that mirrors the customer parser (types, non-empty images/sizes/colors, RGB triples, `productId` equal to the doc id), because one malformed product would break every customer listing.
   - Profile, cart, favorites and orders are readable only by their owner and admins. The collection-group `Orders` query is admin-only.
4. **Existing customer writes are whitelisted exactly.** That covers signup (with `image` allowed to be null), cart, favorites and the 5-key order. Registration, cart and checkout keep working, while privileged keys (`role`, `accountStatus`, `status`, `code`, `orderStatus`) are rejected.
5. **Account status uses allow-lists.** Cart and favorites accept active/restricted; new orders accept active only. Deletion leaves a `deleted` tombstone, so a still-valid token cannot recreate the profile.
6. **Admin writes carry `updatedAt` (server time) and `updatedBy` (admin uid)** for accountability. Function actions are logged to `AdminAuditLog`.
7. **Orders.** Statuses move forward only, cancelling requires a reason, and the order code cannot change once set. Prices are client-written, so the optional trigger re-prices each order against the catalog and writes the result to an admin-only `OrderAudits` document. The dashboard never presents client totals as revenue.
8. **Storage.** Public get but no public listing. Admin-only uploads of jpeg/png/webp/gif under 5 MB, and admin-only deletes.
9. **Credentials.** The service-account key stays outside the repository and outside `D:\`, which is itself a git working tree on this machine (`GOOGLE_APPLICATION_CREDENTIALS`). The bootstrap script requires `--project` and refuses a mismatched project, and `.gitignore` covers key-file patterns. No credentials are in client code.
10. **Destructive actions** (delete user/product/category, cancel order) require confirmation. Deleting a user also requires typing their email.
11. **Nothing is deployed to production by this work.** Deploying rules and functions, and creating the first admin, are manual steps with exact commands in the report. The current test-mode rules must be replaced as a whole, not merged.

## 6. Testing strategy
- `flutter analyze` with no new issues.
- `flutter test`: theme persistence and contrast, order-status rules, tolerant order parsing, product validation, admin data layer against `fake_cloud_firestore` (including a round trip through the customer `ProductModel.fromMap`), and widget tests rendering screens in both themes with screenshots for visual review.
- Firestore/Storage rules on the local emulator: customer vs admin vs signed-out vs other user, including the existing customer flows.
- Functions build plus tests. `flutter build apk --debug` to confirm native plugin integration.
- Anything that needs the live project (real sign-in as admin, deployed rules/functions, Storage uploads) is listed as manual verification in the report.
