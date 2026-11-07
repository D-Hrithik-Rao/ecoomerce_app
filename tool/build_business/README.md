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
   Options: `--debug`, `--profile`, `--release` (default), and `--aab` for a Play Store app bundle (`flutter build appbundle`, copied to `build/outputs/<businessId>-<mode>.aab`).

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
The web build goes to `build/web/`, the folder every `flutter build web` uses.

**Hosting the Super Admin web app (Firebase Hosting, free on Spark).** `firebase.json` has a `hosting` target that serves `build/web_super_admin` (with a single-page rewrite to `/index.html`), so a store-app web build in `build/web` can never be published as the Super Admin app. From the project root:

```powershell
flutter build web --release -t lib/main_super_admin.dart -o "$PWD\build\web_super_admin"   # -o needs an absolute path
npx.cmd --yes firebase-tools@13.35.1 deploy --only hosting --project hrecom-cf66a
```

The app is then at `https://hrecom-cf66a.web.app`. Always deploy with `--only hosting`: a bare `firebase deploy` would also try Cloud Functions (Blaze only) and Storage (no bucket on Spark). Full order of steps: the owner runbook in [IMPLEMENTATION_REPORT.md](../../IMPLEMENTATION_REPORT.md#multi-business-v1--owner-setup-runbook), step 11.
Sign in with an account made a Super Admin by `node tool/admin/admin.js super-admin grant <email>`.

## Register every new application id in Firebase (free)

The Google Services Gradle plugin **fails the build** when `android/app/google-services.json` has no client for the application id. So for each new business, and once for `com.hr.com.superadmin`:

1. Firebase console > Project settings > Your apps > **Add app** > Android. Enter the application id. Adding apps is free on the Spark plan.
2. Download the new `google-services.json`, which lists every registered app, and replace `android/app/google-services.json`.
3. For Google sign-in or App Check, also add the SHA-1/SHA-256 of the signing key to that app.

The web app uses the existing web config in `lib/firebase_options.dart`. If your web domain is not `localhost` or the Firebase Hosting domain, add it under Authentication > Settings > Authorized domains.

## Launcher icon and splash per business

Put the business's own Android resources in `businesses/<businessId>/res/`, laid out like `android/app/src/main/res/`, for example:

```
businesses/acme/res/mipmap-mdpi/ic_launcher.png
businesses/acme/res/mipmap-hdpi/ic_launcher.png
businesses/acme/res/mipmap-xhdpi/ic_launcher.png
businesses/acme/res/mipmap-xxhdpi/ic_launcher.png
businesses/acme/res/mipmap-xxxhdpi/ic_launcher.png
businesses/acme/res/drawable/launch_background.xml      (optional splash)
```

With `--run`, those files replace the shared ones for that build only. The shared files are put back afterwards (even when the build fails), so a later Babli build keeps Babli's icon.
If a build is killed half way, restore the shared folder with `git checkout -- android/app/src/main/res`.
Without a `res` folder the business gets the shared (Babli) icon.

## Publishing on Google Play

Google Play needs an **app bundle** signed with **your upload key**, one Play listing per business (each with its own `androidApplicationId`).

1. **Make an upload key once** (keep it and its passwords safe and outside the project; losing it means asking Google for a key reset):

   ```powershell
   keytool -genkey -v -keystore $env:USERPROFILE\.secrets\upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. **Create `android/key.properties`** (ignored by git; never commit it):

   ```
   storePassword=<the keystore password>
   keyPassword=<the key password>
   keyAlias=upload
   storeFile=C:\\Users\\<you>\\.secrets\\upload-keystore.jks
   ```

3. **Release signing in `android/app/build.gradle.kts`.** Today it signs release builds with the debug key, and `build.mjs` warns about that.
   Replace the `release` block's `signingConfig` with a config read from `key.properties`, as in https://docs.flutter.dev/deployment/android#configure-signing-in-gradle (keep the debug key as the fallback when the file is missing, so test builds still work).
   This is an app-build change, outside this tool.

4. **Build the bundle:** `node tool/build_business/build.mjs acme --aab --run` writes `build/outputs/acme-release.aab`.
   Bump `version:` in `pubspec.yaml` (e.g. `1.0.1+2`) before every upload: Play refuses a version code it has seen.

5. **Play Console:** create the app (one per business) > Production (or Internal testing) > Create release > upload the `.aab`.
   Turn on **Play App Signing** (default). Add the Play app-signing SHA-1 to the Firebase Android app if you use Google sign-in.
   Fill in the store listing, content rating, data safety and privacy policy URL (the platform settings' privacy URL can be reused).

APKs (`build/outputs/<id>-release.apk`) stay useful for direct installs and testing.

## Tests

```
node --test tool/build_business/build.test.mjs
```
