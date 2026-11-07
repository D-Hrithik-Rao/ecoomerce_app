# Babli migration tool (`tool/migrate_tenant`)

`migrate.js` copies today's single-store data into business **`babli`** (`Businesses/babli/...`) for the multi-business platform (`MULTI_BUSINESS_SPEC.md` §0, §3). It uses the Firebase Admin SDK on your own PC, so it works on the free Spark plan.

It reuses `tool/admin`: the same installation, project guard, credentials, emulator detection, secret masking and exit codes. Install `tool/admin` once; this folder has no packages of its own.

```powershell
cd D:\Ecommerce-App-With-Flutter-main\Ecommerce-App-With-Flutter-main\tool\admin
npm install --omit=dev
cd ..\migrate_tenant
$env:GOOGLE_APPLICATION_CREDENTIALS = "$env:USERPROFILE\.secrets\<the key file>.json"   # tool/admin README, steps 2 and 4
node migrate.js --help
```

## Migrate

**1. Dry run (the default).** It reads everything, writes a backup, and shows the plan. It writes nothing to Firebase.

```powershell
node migrate.js --project hrecom-cf66a --admin-email owner@example.com
```

**2. Migrate for real.**

```powershell
node migrate.js --project hrecom-cf66a --admin-email owner@example.com --apply
```

What a run does:

1. **Preflight.** It prints the source counts and warns about unknown root collections, which are left alone.
   - It writes a JSON backup of every source collection to `<your home>\babli-migration-backups\<project>-<runId>\` and prints the path. Use `--backup-dir` to choose another folder; it must be outside the project and outside any git working tree.
   - With `--tenant-id`, the backup also includes `auth-users.json` (accounts without password hashes).
2. **Business documents.**
   - It writes `Businesses/babli` (name "Babli Fashions", status `active`, lockMode `''`, `tenantId`, `amc.state 'none'`), `Public/profile`, `Settings/store` (`shippingFee 99`, `freeShippingAbove null`), `Integrations/cod` (allowed and enabled, `keysManagedBy 'admin'`) and `Tenants/_default` (or `Tenants/{tenantId}`) → `babli`.
   - It creates `IntegrationCatalog` (cod available; razorpay, shiprocket and unicommerce coming soon) and `PlatformSettings/branding` and `/defaults` only if they are absent.
3. **Data copy.** Ids and fields stay identical:

   | Source | Target |
   |---|---|
   | `Categories`, `Products`, `Banners` | `Businesses/babli/…` |
   | `Users/{uid}` + `Cart` + `Favorites` | `Businesses/babli/Users/{uid}/…` |
   | `Users/{uid}/Orders/{oid}` | `Businesses/babli/Orders/{oid}`, with `userId` always set to the path owner `{uid}` (a different stored value is reported), plus `businessId: 'babli'`, and `paymentMethod: 'cod'`, `shippingFee: 99` and `codCharge: 0` when missing |
   | `OrderAudits` | `Businesses/babli/OrderAudits`, with `orderPath` rewritten from `Users/{uid}/Orders/{oid}` to the order's new path `Businesses/babli/Orders/{oid}` (or `{oid}_{uid}` after a clash rename) |
   | `AdminAuditLog` | `Businesses/babli/AuditLog` |

   When two users have an order with the same id, the smallest uid keeps the id. The others get `{oid}_{uid}`. Every rename is printed and recorded.
4. **Admins.**
   - Current admins and every `--admin-email` get `role: 'admin'` in their copied profile, plus `Businesses/babli/Admins/{uid}` (`keyId: 'migrated'`). The registry entry is only created when absent, so a record from a later key activation is never replaced.
   - A current admin is what the old rules accepted: the custom claim `admin: true` **and** `Users.role == 'admin'`, with an enabled sign-in account. A profile with only the role (for example written while the database was open, or left by a half-finished revoke) is copied with `role: ''`. An account with only the claim is not made an admin. Both are printed as warnings and recorded (`legacyRoleOnly`, `legacyClaimOnly`). Use `--admin-email` for anyone who should still be an admin.
   - On the project pool (no `--tenant-id`), an account with a `PlatformAdmins` record is never made an admin of babli, because a Super Admin would then read Babli's shoppers. A legacy admin who is a Super Admin is copied with `role: ''` and a warning; `--admin-email` for such an account is refused (exit 6). Use a separate account for each role.
   - `--admin-email` may be repeated. An account without a profile gets a complete one.
5. **Sign-in accounts (only with `--tenant-id`).**
   - Every project-level account except the active Super Admins is imported into the tenant with the same uid.
   - Accounts already in the tenant are **never imported again**, not even with `--force`: the tenant record (for example a password changed in the new app) is the newer one. To import one again, delete it from the tenant first.
   - With the Firebase **SCRYPT** parameters, passwords keep working. Get them in Firebase console > Authentication > Users > ⋮ > *Password hash parameters*:

     ```powershell
     node migrate.js --project hrecom-cf66a --tenant-id <id> --hash-key <base64_signer_key> --salt-separator <base64_salt_separator> --rounds 8 --mem-cost 14 --apply
     ```

   - Without them, accounts are imported without passwords, and the tool lists who must use "Forgot password".
   - With them, the run is refused (exit 6) when a password account came without a readable hash (`listUsers` returns the placeholder `UkVEQUNURUQ=` when the credential may not read hashes, for example some gcloud logins). Use a service-account key, or leave the hash parameters out.
   - The hash key is masked in all output, but it stays in your PowerShell history. Run `Clear-History` and delete `(Get-PSReadLineOption).HistorySavePath` afterwards.
6. **Verify.**
   - It checks that every source document has its copy (or had one that the new app deleted since, see below), that `Businesses/babli.tenantId` and `Tenants/{key}` match the run, and compares the source count with the target count for each collection.
   - It writes `MigrationRuns/{runId}`: status `success` or `mismatch`, counts, renames, admins, account import results and the backup path. It also adds a `PlatformAuditLog` entry.
   - It records the copy ledger `MigrationRuns/{runId}/CopiedPaths/{n}`: every target path that has its copy after the run.
   - A mismatch ends with exit code 1. Run again to fill the gaps.

**Re-running is safe.**
- Identical targets are skipped. New source documents (late changes) are copied.
- **Documents deleted in the new app stay deleted.** A missing target that an earlier run recorded in its ledger (a bag line bought at checkout, a removed favourite, a product, category or banner an admin deleted) is reported under "deleted in the new app since" and never created again, not even with `--force`.
- Targets that differ, for example orders changed in the new app after go-live, are **reported and kept**. `--force` overwrites them with the source. Read the "Targets that differ" list before you use it. Before it writes, `--force` saves the current versions of the documents it replaces to `targets-replaced.json` in the run's backup folder. `--force` changes only copied data: never the tenant id and never sign-in accounts.
- Only `businessId` of `Businesses/babli` is ever compared or changed by the copy, so a lock or the Super Admin's edits survive `--force`. Its `tenantId` changes only with `--switch-tenant` (below).
- **Roles are never changed by a re-run.** When `Businesses/babli/Users/{uid}` already exists, its `role` is kept exactly as it is, even with `--force` or `--admin-email`: an admin removed by the Super Admin (role `''`) does not get admin back, and an admin activated with a key in the new app stays admin. The run prints a warning for each kept role and records them (`rolesKept`) in `MigrationRuns`. To make someone an admin again, use an admin key.
- `Businesses/babli/Admins/{uid}` entries with `status: 'removed'` are never written again, and such a user gets no admin role.
- `Public/profile`, `Settings/store` and `Integrations/cod` are never overwritten.
- The source is **never deleted** by the migration.

**Refusals (exit 6):**
- `--tenant-id` names a tenant that does not exist. Create it with `node ..\admin\admin.js tenant create babli`.
- `Tenants/_default` already belongs to another business.
- `Businesses/babli` exists with another `tenantId` than this run's (`--tenant-id`, or `''` without it), and `--switch-tenant` is not given. Nothing is written and no account is imported.
- `--admin-email` names a Super Admin account on the project pool.
- The hash parameters are given, but a password account came without a readable hash.

**Tenant or project pool.**
- Without `--tenant-id`, Babli stays on the project pool (`tenantId ''`, Spark legacy mode) and keeps its logins.
- To move Babli into its own tenant later:
  1. Run `node ..\admin\admin.js tenant create babli --force`. It creates the tenant, sets `Businesses/babli.tenantId` and frees `Tenants/_default`.
  2. Run the migration with `--tenant-id <id>` (no `--force`). It imports the sign-in accounts and copies late changes; documents changed in the new app are kept.
- If the tenant was created in the Cloud console instead, run the migration with `--tenant-id <id> --switch-tenant`. That sets `Businesses/babli.tenantId` and frees `Tenants/_default` in the same run.

## Delete the old data: `purge-legacy`

```powershell
node migrate.js purge-legacy --project hrecom-cf66a            # shows what would be deleted
node migrate.js purge-legacy --project hrecom-cf66a --apply    # deletes
```

It deletes `Categories`, `Products`, `Banners`, `Users` (with `Cart`, `Favorites` and `Orders`), `OrderAudits` and `AdminAuditLog` at the root. It refuses (exit 6) unless all of these hold:
- a `MigrationRuns` entry with `status: 'success'` finished at least `--min-age-days` ago (default 30);
- every legacy document still has its copy under `Businesses/babli`, or had one that the new app deleted since (recorded in a run's `CopiedPaths` ledger). Otherwise, re-run the migration first.

It writes a fresh backup before deleting and records `MigrationRuns/{runId}` (`kind: 'purge'`). Project-level sign-in accounts are not deleted.

## Tests

```powershell
cd tool\migrate_tenant
npm run test:unit        # planning (clashes, kept roles, audit paths), arguments, account import plan, backup location, purge age
npm run test:emulators   # uses tool/admin's emulator runner (demo-babli-admin, Auth + Firestore)
```

The emulator tests cover:
- dry run versus `--apply`;
- the idempotent re-run, differing targets and `--force`;
- `--force` after an admin removal (the role and the removed registry entry stay), and `OrderAudits` paths;
- the clash rename;
- verification counts and the `MigrationRuns` record;
- `--admin-email`;
- the account import into a tenant, with and without hash parameters;
- refusals;
- legacy admins need the claim and the role; a Super Admin on the project pool is never made an admin;
- documents deleted in the new app stay deleted on re-runs (and purge-legacy accepts them);
- the tenant move (`tenant create --force`, then `--tenant-id`), `--switch-tenant`, the backup of what `--force` replaces, and no re-import of tenant accounts;
- the `Admins` registry entry is never merged over a key-activated record;
- `purge-legacy`: its refusals and the deletion.

They never touch a real project.

## Files

| File | Purpose |
|---|---|
| `migrate.js` | Entry point (checks that tool/admin is installed). |
| `src/cli.js` | Arguments, then tool/admin's session set-up and error handling. |
| `src/args.js` | Command-line parsing and `--help`. |
| `src/plan.js` | Pure planning: target documents, order stamping, id clashes, admins, verification. |
| `src/source.js` | Reading the legacy data and the project-level accounts. |
| `src/migrate.js` | The migration run. |
| `src/auth-import.js` | Account import into the tenant (SCRYPT hashes or reset list). |
| `src/backup.js` | JSON backup outside the repository. |
| `src/purge.js` | `purge-legacy`. |
