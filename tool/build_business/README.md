# Per-business builds

One codebase builds every business's branded store app and the Super Admin app.
`build.mjs` (Node, no dependencies) prints the right `flutter build` command, or runs it with `--run`.

## Store app for one business

1. Create `businesses/<businessId>.json` (copy `businesses/babli.json`):

   ```json
   {
     "businessId": "acme",
     "tenantId": "acme-t1",
     "appName": "Acme Fashion",
     "androidApplicationId": "com.yourplatform.acme"
   }
   ```

   - `businessId`: the business's id in the Super Admin app (`Businesses/{businessId}`).
   - `tenantId`: its Identity Platform tenant (Super Admin app > business > Profile). Only `babli` may leave it empty (the project pool).
   - `appName`: the name under the launcher icon.
   - `androidApplicationId`: the Play Store package name. It must be unique and can never change after publishing.

2. Print or run the build:

   ```
   node tool/build_business/build.mjs acme          # prints the commands (PowerShell and bash)
   node tool/build_business/build.mjs acme --run    # builds it and copies the APK to build/outputs/acme-release.apk
   ```

   It runs `flutter build apk --release --dart-define=BUSINESS_ID=acme --dart-define=TENANT_ID=acme-t1`
   with the environment variables `ORG_GRADLE_PROJECT_appId` and `ORG_GRADLE_PROJECT_appName`.
   `android/app/build.gradle.kts` reads them as the Gradle properties `appId` and `appName`.
   Options: `--debug`, `--profile`, `--release` (default).

   Every `flutter build apk` writes the same `build/app/outputs/flutter-apk/app-<mode>.apk`, so the next build (another business or the Super Admin app) overwrites it.
   With `--run` the script copies it to `build/outputs/<businessId>-<mode>.apk` (`superadmin-<mode>.apk` for the Super Admin app) and prints that path. Hand out only those files.

   `tenantId` is trimmed, and must be letters, digits and `-` (as Identity Platform makes them). The config may be saved with or without a UTF-8 BOM.

A plain `flutter build apk` (no properties) still builds Babli exactly as before: `com.hr.com`, "Babli Fashions", `BUSINESS_ID=babli`, `TENANT_ID=''`.

## Super Admin app

```
node tool/build_business/build.mjs superadmin          # Android (com.hr.com.superadmin) and web
node tool/build_business/build.mjs superadmin --web    # web only
```

These are `flutter build apk -t lib/main_super_admin.dart` (with `appId=com.hr.com.superadmin`, `appName=Super Admin`) and `flutter build web -t lib/main_super_admin.dart`.
The web build goes to `build/web/`. It can be hosted on Firebase Hosting (free plan) or opened with any static server.
Sign in with an account made a Super Admin by `node tool/admin/admin.js super-admin grant <email>`.

## Register every new application id in Firebase (free)

The Google Services Gradle plugin **fails the build** when `android/app/google-services.json` has no client for the application id. So for each new business, and once for `com.hr.com.superadmin`:

1. Firebase console > Project settings > Your apps > **Add app** > Android. Enter the application id. Adding apps is free on the Spark plan.
2. Download the new `google-services.json`, which lists every registered app, and replace `android/app/google-services.json`.
3. For Google sign-in or App Check, also add the SHA-1/SHA-256 of the signing key to that app.

The web app uses the existing web config in `lib/firebase_options.dart`. If your web domain is not `localhost` or the Firebase Hosting domain, add it under Authentication > Settings > Authorized domains.

## Still per business (not automated yet)

- Launcher icon and splash: replace `android/app/src/main/res/mipmap-*` before building, or add a flavour later.
- Signing: `build.gradle.kts` signs release builds with the debug key. Set up a release keystore before publishing to the Play Store.

## Tests

```
node --test tool/build_business/build.test.mjs
```
