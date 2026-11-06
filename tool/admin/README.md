# Babli Fashions: first-admin tool (`tool/admin`)

`set-admin.js` makes an account a store admin. It also removes admins and lists them. It uses the Firebase Admin SDK on your own computer, so it works on the free Spark plan and does not need Cloud Functions.

An account is an admin only when it has **both** of these. The security rules in `firestore.rules` check both:

1. the custom claim `admin: true` on the sign-in account. Only the Admin SDK can set it, and
2. `role: 'admin'` on its `Users/{uid}` document (the "role mirror"). No app can write this field.

The tool always sets or removes the two together.

---

## Make the first admin, step by step (Windows)

You need:

- **PowerShell** or **Windows Terminal**. Use one of these for `--create`, not Git Bash.
- **Node.js 22 or newer.** Check with `node --version`. If it is missing or older, install the LTS version from https://nodejs.org and open a new PowerShell window.
- **Owner access** to the Firebase project **hrecom-cf66a**.

### 1. Register the admin account in the app

Open the Babli Fashions app and register with the email address you want to use as the admin. Choose a strong password of at least 12 characters.

This is the recommended way: the tool then never sees your password. If you would rather create the account with the tool, skip this step and use `--create` in step 5.

### 2. Get credentials safely

**Option A: a service-account key.** This is the easiest option and needs no extra software.

1. Open the Firebase console, select **hrecom-cf66a** and go to **Project settings** (the gear icon next to *Project Overview*). Open the **Service accounts** tab.
2. Under *Firebase Admin SDK*, click **Generate new private key**, then **Generate key**. A `.json` file downloads.
3. Move the file to a private folder **outside `D:\`**. Run these two commands in PowerShell:

   ```powershell
   New-Item -ItemType Directory -Force "$env:USERPROFILE\.secrets" | Out-Null
   Move-Item "$env:USERPROFILE\Downloads\hrecom-cf66a-firebase-adminsdk-*.json" "$env:USERPROFILE\.secrets\"
   ```

   - **Never keep the key on `D:\`.** On this computer, `D:\` itself is a git repository, so a key anywhere on `D:\` could be committed by mistake. Never keep it in the project folder either. The tool prints a warning if the key is in either place.
   - Treat the file like a master password. Anyone who has it can read and change all data and all accounts in the project.

**Option B: your Google login (gcloud).** Use this only if the Google Cloud CLI is installed:

```powershell
gcloud auth application-default login
gcloud auth application-default set-quota-project hrecom-cf66a
$env:GOOGLE_CLOUD_PROJECT = "hrecom-cf66a"
```

gcloud credentials are not tied to one project. The tool therefore needs `GOOGLE_CLOUD_PROJECT` to confirm that you mean `hrecom-cf66a`.

### 3. Install the tool

```powershell
cd D:\Ecommerce-App-With-Flutter-main\Ecommerce-App-With-Flutter-main\tool\admin
npm install --omit=dev
```

A plain `npm install` also works. It additionally downloads the emulator test tools, about 700 packages.

### 4. Point the tool at the key (in this PowerShell window)

```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS = "$env:USERPROFILE\.secrets\hrecom-cf66a-firebase-adminsdk-XXXX-XXXXXXXXXX.json"
```

- Use the real file name. Press Tab after `.secrets\` to complete it.
- The setting lasts only until you close this window, which is what you want. Do not use `setx`: it would store the setting permanently for every program.
- Skip this step if you used Option B.

Then check that no emulator settings are active. This command must print nothing:

```powershell
Get-ChildItem Env:*EMULATOR*
```

### 5. Make the account an admin

First, preview what will change. `--dry-run` writes nothing:

```powershell
node set-admin.js --project hrecom-cf66a --email you@example.com --dry-run
```

**Check the `Account` block.** *Created* must be the time you registered. Anyone can register any email address in the app, so if you do not recognise the account, **stop**: someone else registered your address before you did. In that case, delete that account in Firebase console > **Authentication** > **Users** and register again, or use `--create`.

Then run it for real:

```powershell
node set-admin.js --project hrecom-cf66a --email you@example.com
```

Expected output (shortened):

```
Babli Fashions admin tool: make an account an admin
  Project   hrecom-cf66a (LIVE project)
  Using     firebase-adminsdk-xxxxx@hrecom-cf66a.iam.gserviceaccount.com
...
Changes:
  - set Users/AbC123....role = 'admin' (the other profile fields stay as they are)
  - add the custom claim admin: true

Done: you@example.com is now an admin of hrecom-cf66a.
```

**Alternative: create the account with the tool.**

```powershell
node set-admin.js --project hrecom-cf66a --email you@example.com --create
```

- The tool asks for the password twice. Nothing is shown while you type, and it must be at least 12 characters.
- The password is never accepted as a command-line argument.
- If an account with that email already exists, `--create` refuses, because anyone can register any email address. If the account is yours, use the command without `--create`.

### 6. Sign out and sign in again in the app

The admin claim is stored in the sign-in token, and the app only gets a new token when you sign in. Sign out (Settings > Sign out) and sign in with the admin account; the admin dashboard opens. Closing the app completely and reopening it also works.

### 7. Delete the key

1. Delete the local copy and forget the setting:

   ```powershell
   Remove-Item "$env:USERPROFILE\.secrets\hrecom-cf66a-firebase-adminsdk-*.json"
   Remove-Item Env:GOOGLE_APPLICATION_CREDENTIALS
   ```

2. Delete the key in Google Cloud too. Until you do, a copy of the file (in a backup, for example) still works.
   1. In Firebase console > Project settings > **Service accounts**, click **Manage service account permissions**. This opens the Google Cloud console.
   2. Go to **IAM & Admin** > **Service accounts** and click the `firebase-adminsdk-...` account.
   3. Open the **Keys** tab and find the key created today. Its *Key ID* starts with the 10 characters at the end of the file name.
   4. Click the trash icon and confirm.

Next time you need the tool, generate a new key.

---

## Other commands

| What | Command |
|---|---|
| Make another account an admin | `node set-admin.js --project hrecom-cf66a --email them@example.com` |
| Remove admin from an account | `node set-admin.js --project hrecom-cf66a --email them@example.com --revoke` |
| Remove the last admin on purpose | `... --revoke --force` |
| Clean up a role mirror whose sign-in account was deleted | `node set-admin.js --project hrecom-cf66a --uid <uid> --revoke` |
| List admins | `node set-admin.js --project hrecom-cf66a --list` (add `--json` for JSON output) |
| Preview any change | add `--dry-run` to the grant, `--create` or `--revoke` commands |
| Help | `node set-admin.js --help` |

`--uid <uid>` can replace `--email` for the grant and `--revoke` commands.

**`--revoke`** works in this order:

1. It removes `Users/{uid}.role`, so the security rules stop treating the account as an admin at once.
2. It removes the `admin` claim and keeps every other claim.
3. It revokes the refresh tokens, so the app signs the account out within an hour.

It refuses to remove the **last working admin** (claim, role mirror and an enabled sign-in) unless you add `--force`.

**`--list`** goes through every sign-in account (1000 per page) to find admin claims, and through `Users` to find role mirrors. It shows one of these states for each account:

| State | Meaning | Fix |
|---|---|---|
| `ok` | A working admin. | None needed. |
| `role mirror missing` | Has the claim but no role, so it is **not** an admin under the rules. | Run the grant again, or `--revoke`. |
| `claim missing` | Has the role but no claim, so it is **not** an admin. | Run the grant again, or `--revoke`. |
| `sign-in disabled` | Has both, but the sign-in account is disabled. | Enable it in the console, or `--revoke`. |
| `no sign-in account` | A role mirror is left on a deleted account. | `--uid <uid> --revoke` |

## What the tool changes and checks

**Grant** (the default command):

- Sets only `Users/{uid}.role = 'admin'`. The other profile fields are left as they are.
- If the account has no profile, it creates a complete one so the customer screens can load it: `{firstName, lastName, email, gender: 1, age: '', image: null, userId, role: 'admin'}`. The names come from the account's display name, or "Store" / "Admin" when there is none.
- Merges the claim into the existing claims: `{...existing, admin: true}`. If the claim cannot be set, the role written by this run is undone.
- Refuses disabled sign-in accounts, deleted-account tombstones, and profiles whose `accountStatus` is not `active`. Fix the status in Firebase console > Firestore first: an admin's status cannot be changed from the dashboard later.

**Audit:** every grant or revoke adds an entry to `AdminAuditLog`:

```
{action: 'setAdminRole', actorUid: null, actor: 'tool/admin/set-admin.js',
 actorPrincipal: <service-account email>, targetUid, details, createdAt}
```

**Project safety:**

- `--project` is required.
- Before anything is read or written, the tool compares `--project` with:
  - the key's `project_id` (service-account keys);
  - `GOOGLE_CLOUD_PROJECT` / `GCLOUD_PROJECT` when set. gcloud credentials are not tied to a project, so with them this variable is required;
  - the project Google's auth library finds for the key;
  - the project the Firebase app was initialised with. The app is always pinned to `--project`, so no request can go to another project.
- Any mismatch stops the tool with exit code 3 and changes nothing. Every write is guarded by the same check again.
- With the emulators, `--project` must match the project they were started with (`GCLOUD_PROJECT`).

**Emulators:** when `FIREBASE_AUTH_EMULATOR_HOST` and `FIRESTORE_EMULATOR_HOST` are both set, everything goes to the local emulators, and the banner says so. If only one of them is set, the tool refuses to run; otherwise half of the changes would go to the live project.

**Secrets:**

- Keys, tokens and passwords are never printed. All output is filtered.
- A password is accepted only from the hidden prompt. It is never read from arguments, files or pipes.
- The tool warns when the key file is inside `D:\` (a git repository on this computer) or inside the project folder.

**Re-running is safe.** Running the same command twice changes nothing the second time and exits with 0.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Done, or nothing needed to change. |
| 1 | Unexpected error. The message says what failed. Add `--debug` to see details (secrets are still hidden). |
| 2 | Usage error, packages not installed, or only one emulator variable set. |
| 3 | Wrong or unconfirmed project: the key, `GOOGLE_CLOUD_PROJECT` or the emulators belong to a different project than `--project`. |
| 4 | No credentials, an unreadable or broken key, or Google refused the credentials (permission denied). |
| 5 | No account with that email or uid. |
| 6 | Refused: the last admin, or a disabled, deleted or restricted account, or `--create` for an email that is already registered. |
| 7 | No password was set: not an interactive terminal, too short, the two entries did not match, or you cancelled. |
| 8 | Firebase or the emulators could not be reached. |

## Troubleshooting

- **`npm.ps1 cannot be loaded because running scripts is disabled`:** run `npm.cmd install --omit=dev` instead. Or allow scripts for your user once with `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
- **`'node' is not recognized`:** install Node.js 22 or newer and open a new window.
- **"the tool's packages are not installed" (2):** run step 3 again.
- **"No credentials found" (4):** run step 4 in the same window you run the tool in. `$env:` settings belong to one window only.
- **"Firebase refused the credentials" or PERMISSION_DENIED (4):** the key was deleted or disabled, or it is not from hrecom-cf66a. Generate a new key (step 2). The `firebase-adminsdk-...` service account must keep its default roles.
- **"belongs to project ..." (3):** the key comes from another project, for example the original tutorial project `ecommerce-0101`. Generate a key in **hrecom-cf66a**.
- **"GOOGLE_CLOUD_PROJECT is set to ..." (3):** clear it with `Remove-Item Env:GOOGLE_CLOUD_PROJECT`, or set it to `hrecom-cf66a`.
- **"not tied to one project" (3, gcloud credentials):** run `$env:GOOGLE_CLOUD_PROJECT = "hrecom-cf66a"`.
- **"requires a quota project" (4):** run `gcloud auth application-default set-quota-project hrecom-cf66a`.
- **"No sign-in account with the email ..." (5):** register in the app first (step 1) and check the spelling. The app must use hrecom-cf66a: `android/app/google-services.json` has `"project_id": "hrecom-cf66a"`.
- **"last working admin" (6):** make another account an admin first. Use `--force` only if you really want no admins.
- **"accountStatus "restricted"" or "disabled" (6):** in Firebase console > Firestore Database > `Users` > the uid, delete the `accountStatus` field (or set it to `active`), then run the tool again.
- **"already exists ... never takes over" (6):** see the note in step 5.
- **"not an interactive terminal" (7):** run `--create` in PowerShell or Windows Terminal. In Git Bash, use `winpty node set-admin.js ...`.
- **"Could not reach the Firebase emulators" (8):** emulator settings are active in this window. Clear them with `Remove-Item Env:FIREBASE_AUTH_EMULATOR_HOST, Env:FIRESTORE_EMULATOR_HOST`.
- **"Cloud Firestore API has not been used" or "database not found":** create the Firestore database in Firebase console > Firestore Database first.
- **"Firebase Authentication is not set up":** enable Authentication with the Email/Password provider.
- **The dashboard does not appear after the grant:**
  - Sign out and sign in again.
  - Check that `--list` shows the account as `ok`.
  - Check that `firestore.rules` from this repository is deployed. The rules need both the claim and the role.

---

## For developers: tests

```powershell
cd tool\admin
npm install          # the full install, including firebase-tools 13.35.1 for the emulators
npm test             # unit tests, then the emulator tests
npm run test:unit
npm run test:emulators
```

**Unit tests** (`test/unit`) run without any emulator or network access. They cover:

- argument parsing;
- credentials inspection and key-location warnings;
- redaction and error mapping;
- the hidden password prompt, using scripted keystrokes on a fake terminal;
- the rollback when the claim update fails;
- the CLI as a process, on every path that must stop before contacting Firebase. These runs use obviously fake keys, and every proxy points at a closed local port.

**Emulator tests** (`test/emulator`):

- `scripts/run-emulator-tests.mjs` starts the Auth and Firestore emulators with `firebase emulators:exec`, using the project id `demo-babli-admin` and `firebase.emulators-test.json`.
- That config uses its own ports (Auth 9499, Firestore 8480, websocket 9460, hub 4440, logging 4540), so the run does not clash with `firebase_tests`, `functions` or a web server on 8080.
- firebase-tools 13.x runs on Java 11 or newer. The script puts the real JDK first on `PATH` and stops any emulator JVM left behind.
- The tests cover:
  - grant, the idempotent re-run and `--dry-run`;
  - profile creation and `--uid`;
  - refusals, `--create`, `--revoke`, the last-admin guard and `--force`;
  - `--list` (JSON, text and paging);
  - wrong `--project` refusals and the key-location warning;
  - an end-to-end check with the real `firestore.rules`. An account made admin by the tool can list `Users` after signing in again. After `--revoke`, its old token, which still has the claim, is denied at once because the role mirror is gone.

**Test-only password variable:** `SET_ADMIN_TEST_PASSWORD` is honoured only when both emulator hosts are local (loopback) addresses and the project id starts with `demo-`. In every other case it is ignored, with a warning, and the hidden prompt is used. A real pseudo-terminal would need a native module on Windows, so the prompt is tested with scripted keystrokes on a fake terminal, in-process against the emulators.

## Files

| File | Purpose |
|---|---|
| `set-admin.js` | Entry point (Node version and installation check). |
| `src/cli.js` | Arguments, target, credentials and project checks, Firebase app set-up. |
| `src/operations.js` | Grant, `--create`, `--revoke`, `--list`. |
| `src/admin-model.js` | Claims, role mirror and profile helpers. These match `firestore.rules` and `functions/src/lib`. |
| `src/environment.js` | Emulator detection, credentials inspection, key-location checks. |
| `src/password.js` | The hidden password prompt and the test-only variable. |
| `src/errors.js` | Exit codes, redaction, Firebase error mapping. |
| `src/args.js` | Command-line parsing and `--help`. |
| `scripts/run-emulator-tests.mjs`, `firebase.emulators-test.json` | The emulator test run. |
| `test/` | Unit and emulator tests. |
