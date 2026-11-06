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
   | `Users/{uid}/Orders/{oid}` | `Businesses/babli/Orders/{oid}`, adding `userId` (if missing), `businessId: 'babli'`, `paymentMethod: 'cod'`, `shippingFee: 99` and `codCharge: 0` when missing |
   | `OrderAudits` | `Businesses/babli/OrderAudits`, with `orderPath` rewritten from `Users/{uid}/Orders/{oid}` to the order's new path `Businesses/babli/Orders/{oid}` (or `{oid}_{uid}` after a clash rename) |
   | `AdminAuditLog` | `Businesses/babli/AuditLog` |

   When two users have an order with the same id, the smallest uid keeps the id. The others get `{oid}_{uid}`. Every rename is printed and recorded.
4. **Admins.**
   - Current admins (`Users.role == 'admin'`) and every `--admin-email` get `role: 'admin'` in their copied profile, plus `Businesses/babli/Admins/{uid}` (`keyId: 'migrated'`).
   - `--admin-email` may be repeated. An account without a profile gets a complete one.
5. **Sign-in accounts (only with `--tenant-id`).**
   - Every project-level account except the active Super Admins is imported into the tenant with the same uid.
   - With the Firebase **SCRYPT** parameters, passwords keep working. Get them in Firebase console > Authentication > Users > ⋮ > *Password hash parameters*:

     ```powershell
     node migrate.js --project hrecom-cf66a --tenant-id <id> --hash-key <base64_signer_key> --salt-separator <base64_salt_separator> --rounds 8 --mem-cost 14 --apply
     ```

   - Without them, accounts are imported without passwords, and the tool lists who must use "Forgot password".
   - The hash key is masked in all output, but it stays in your PowerShell history. Run `Clear-History` and delete `(Get-PSReadLineOption).HistorySavePath` afterwards.
6. **Verify.**
   - It checks that every source document has its copy, and compares the source count with the target count for each collection.
   - It writes `MigrationRuns/{runId}`: status `success` or `mismatch`, counts, renames, admins, account import results and the backup path. It also adds a `PlatformAuditLog` entry.
   - A mismatch ends with exit code 1. Run again to fill the gaps.

**Re-running is safe.**
- Identical targets are skipped. New source documents (late changes) are copied.
- Targets that differ, for example orders changed in the new app after go-live, are **reported and kept**. `--force` overwrites them with the source. Read the "Targets that differ" list before you use it.
- Only `businessId` and `tenantId` of `Businesses/babli` are ever compared or changed, so a lock or the Super Admin's edits survive `--force`.
- **Roles are never changed by a re-run.** When `Businesses/babli/Users/{uid}` already exists, its `role` is kept exactly as it is, even with `--force` or `--admin-email`: an admin removed by the Super Admin (role `''`) does not get admin back, and an admin activated with a key in the new app stays admin. The run prints a warning for each kept role and records them (`rolesKept`) in `MigrationRuns`. To make someone an admin again, use an admin key.
- `Businesses/babli/Admins/{uid}` entries with `status: 'removed'` are never written again, and such a user gets no admin role.
- `Public/profile`, `Settings/store` and `Integrations/cod` are never overwritten.
- The source is **never deleted** by the migration.

**Refusals (exit 6):**
- `--tenant-id` names a tenant that does not exist. Create it with `node ..\admin\admin.js tenant create babli`.
- `Tenants/_default` already belongs to another business.

**Tenant or project pool.**
- Without `--tenant-id`, Babli stays on the project pool (`tenantId ''`, Spark legacy mode) and keeps its logins.
- To move Babli into its own tenant later:
  1. Run `node ..\admin\admin.js tenant create babli --force`.
  2. Run the migration with `--tenant-id <id> --force`. `--force` changes `Businesses/babli.tenantId`.

## Delete the old data: `purge-legacy`

```powershell
node migrate.js purge-legacy --project hrecom-cf66a            # shows what would be deleted
node migrate.js purge-legacy --project hrecom-cf66a --apply    # deletes
```

It deletes `Categories`, `Products`, `Banners`, `Users` (with `Cart`, `Favorites` and `Orders`), `OrderAudits` and `AdminAuditLog` at the root. It refuses (exit 6) unless all of these hold:
- a `MigrationRuns` entry with `status: 'success'` finished at least `--min-age-days` ago (default 30);
- every legacy document still has its copy under `Businesses/babli`. Otherwise, re-run the migration first.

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
