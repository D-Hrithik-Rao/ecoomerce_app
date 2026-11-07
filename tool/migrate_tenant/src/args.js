// Command-line parsing for migrate.js: `migrate` (default) and `purge-legacy`.

import { parseArgs } from 'node:util';

import { isValidProjectId } from '../../admin/src/args.js';
import { CliError, ExitCode, registerSecret } from '../../admin/src/errors.js';
import { isValidTenantId } from '../../admin/src/platform-model.js';

export const USAGE_TEXT = `Babli migration: copy today's single-store data into business "babli" (Firebase Admin SDK).

Usage
  node migrate.js --project <id> [options]                 dry run (default): reads, backs up, plans; writes nothing
  node migrate.js --project <id> --apply [options]         migrate for real
  node migrate.js purge-legacy --project <id> [--apply]    delete the old top-level data (only after a successful
                                                           migration at least --min-age-days ago)

Migrate options
  --apply                  Write. Without it the run is a dry run (--dry-run is the default).
  --dry-run                Explicit dry run (cannot be combined with --apply).
  --force                  Overwrite copied documents that differ from the source (they are only reported
                           otherwise). The documents it replaces are backed up first (targets-replaced.json).
                           It never changes the tenant and never re-imports sign-in accounts.
  --tenant-id <id>         Babli's Identity Platform tenant. Default '' = the project-level pool (Spark legacy mode).
                           With a tenant id, the sign-in accounts are also copied into that tenant (same uids).
                           Must match Businesses/babli.tenantId once that exists, unless --switch-tenant.
  --switch-tenant          Change Businesses/babli.tenantId to the --tenant-id of this run (for a tenant made in
                           the Cloud console; admin.js tenant create babli --force already does it).
  --admin-email <email>    Make this account an admin of babli (repeatable). Existing admins (admin claim AND
                           Users.role 'admin', enabled sign-in) stay admins anyway. On the project pool, a
                           Super Admin account is refused.
  --hash-key <base64>      Firebase SCRYPT password hash parameters (Firebase console > Authentication > Users >
  --salt-separator <b64>   menu > Password hash parameters). Only with --tenant-id. Without them the accounts are
  --rounds <n>             imported without passwords and the tool lists who must reset their password.
  --mem-cost <n>
  --backup-dir <folder>    Where the JSON backup goes (default: <your home>\\babli-migration-backups). Must be
                           outside the project and outside any git working tree.

Purge options
  --apply                  Delete for real (otherwise only shows what would be deleted).
  --min-age-days <n>       Required age of the last successful migration run (default 30).
  --backup-dir <folder>    As above; a fresh backup is written before anything is deleted.

Common
  --project <id>           REQUIRED. The tool refuses credentials of another project.
  --debug                  Print stack traces for errors (secrets are still masked).
  -h, --help               Show this help.

Credentials and emulators work exactly as in tool/admin (GOOGLE_APPLICATION_CREDENTIALS, or both
FIREBASE_AUTH_EMULATOR_HOST and FIRESTORE_EMULATOR_HOST for the emulators). Exit codes are the same.`;

const OPTIONS = {
  project: { type: 'string' },
  apply: { type: 'boolean' },
  'dry-run': { type: 'boolean' },
  force: { type: 'boolean' },
  'switch-tenant': { type: 'boolean' },
  'tenant-id': { type: 'string' },
  'admin-email': { type: 'string', multiple: true },
  'hash-key': { type: 'string' },
  'salt-separator': { type: 'string' },
  rounds: { type: 'string' },
  'mem-cost': { type: 'string' },
  'backup-dir': { type: 'string' },
  'min-age-days': { type: 'string' },
  debug: { type: 'boolean' },
  help: { type: 'boolean', short: 'h' },
};

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const BASE64 = /^[A-Za-z0-9+/_-]+={0,2}$/;
const HASH_FLAGS = ['hash-key', 'salt-separator', 'rounds', 'mem-cost'];
const MIGRATE_ONLY = ['force', 'switch-tenant', 'tenant-id', 'admin-email', ...HASH_FLAGS];

function usageError(message) {
  return new CliError(ExitCode.USAGE, message, { hint: 'Run node migrate.js --help for the usage.' });
}

function intOption(name, raw, min, max) {
  if (!/^\d+$/.test(raw ?? '')) throw usageError(`--${name} must be a whole number from ${min} to ${max}.`);
  const value = Number(raw);
  if (value < min || value > max) throw usageError(`--${name} must be a whole number from ${min} to ${max}.`);
  return value;
}

/**
 * @returns {{help: true} | {help: false, command: 'migrate'|'purge-legacy', mode: string, project: string, dryRun: boolean,
 *   force: boolean, switchTenant: boolean, tenantId: string, adminEmails: string[], hash: null|{key: string, saltSeparator: string, rounds: number, memoryCost: number},
 *   backupDir: string|null, minAgeDays: number, debug: boolean, json: false}}
 */
export function parseMigrateArgs(argv) {
  let values;
  let positionals;
  let tokens;
  try {
    ({ values, positionals, tokens } = parseArgs({ args: argv, options: OPTIONS, strict: true, allowPositionals: true, tokens: true }));
  } catch (error) {
    const match = /'([^']+)'/.exec(error?.message ?? '');
    if (error?.code === 'ERR_PARSE_ARGS_UNKNOWN_OPTION') throw usageError(`Unknown option ${match ? match[1].split('=')[0].slice(0, 40) : ''}.`);
    if (error?.code === 'ERR_PARSE_ARGS_INVALID_OPTION_VALUE') throw usageError(`${match ? match[1].split(' ')[0] : 'An option'} needs a value or does not take one.`);
    throw usageError('Could not read the arguments.');
  }
  if (values.help) return { help: true };

  const seen = new Set();
  for (const token of tokens) {
    if (token.kind !== 'option' || OPTIONS[token.name]?.type !== 'string' || OPTIONS[token.name]?.multiple) continue;
    if (seen.has(token.name)) throw usageError(`--${token.name} was given more than once.`);
    seen.add(token.name);
  }

  if (positionals.length > 1) throw usageError('Too many words; options are written as --name value.');
  const command = positionals[0] ?? 'migrate';
  if (command !== 'migrate' && command !== 'purge-legacy') throw usageError(`Unknown command "${command.slice(0, 40)}" (use migrate or purge-legacy).`);

  const project = values.project?.trim();
  if (!project) throw usageError('--project is required, for example --project hrecom-cf66a.');
  if (!isValidProjectId(project)) throw usageError(`"${project.slice(0, 64)}" is not a valid project id.`);
  if (values.apply && values['dry-run']) throw usageError('Choose --apply or --dry-run, not both.');
  const dryRun = !values.apply;

  if (command === 'purge-legacy') {
    const misplaced = MIGRATE_ONLY.find((name) => values[name] !== undefined);
    if (misplaced) throw usageError(`--${misplaced} only works with the migration, not purge-legacy.`);
  } else if (values['min-age-days'] !== undefined) {
    throw usageError('--min-age-days only works with purge-legacy.');
  }

  const tenantId = values['tenant-id']?.trim() ?? '';
  if (tenantId && !isValidTenantId(tenantId)) throw usageError(`"${tenantId.slice(0, 64)}" is not a valid tenant id.`);

  const adminEmails = [...new Set((values['admin-email'] ?? []).map((email) => email.trim().toLowerCase()))];
  for (const email of adminEmails) {
    if (email.length > 320 || !EMAIL.test(email)) throw usageError(`"${email.slice(0, 80)}" is not a valid email address.`);
  }

  const given = HASH_FLAGS.filter((name) => values[name] !== undefined);
  let hash = null;
  if (given.length > 0) {
    if (given.length < HASH_FLAGS.length) {
      throw usageError(`The password hash parameters go together: also give ${HASH_FLAGS.filter((name) => !given.includes(name)).map((name) => `--${name}`).join(', ')}.`);
    }
    if (!tenantId) throw usageError('The password hash parameters are only used when the accounts move into a tenant (--tenant-id).');
    const key = values['hash-key'].trim();
    const saltSeparator = values['salt-separator'].trim();
    registerSecret(key);
    if (!BASE64.test(key)) throw usageError('--hash-key must be the base64 "base64_signer_key" from the Firebase console.');
    if (!BASE64.test(saltSeparator)) throw usageError('--salt-separator must be the base64 "base64_salt_separator" from the Firebase console.');
    hash = { key, saltSeparator, rounds: intOption('rounds', values.rounds, 1, 8), memoryCost: intOption('mem-cost', values['mem-cost'], 1, 14) };
  }

  const minAgeDays = values['min-age-days'] === undefined ? 30 : intOption('min-age-days', values['min-age-days'], 0, 3650);
  const backupDir = values['backup-dir']?.trim() || null;

  return {
    help: false, command, mode: command, project, dryRun, force: Boolean(values.force), switchTenant: Boolean(values['switch-tenant']), tenantId, adminEmails, hash,
    backupDir, minAgeDays, debug: Boolean(values.debug), json: false,
  };
}
