// Command-line parsing and validation for set-admin.js.

import { parseArgs } from 'node:util';

import { CliError, ExitCode } from './errors.js';

export const USAGE_TEXT = `Babli Fashions: LEGACY single-store admins (custom claim + root Users role, Firebase Admin SDK).

The multi-business app (v1) ignores the admin claim and the root Users collection: a business admin
comes from a licence key (Super Admin app, Admins & keys) or from tool/migrate_tenant --admin-email.
Granting here therefore needs --legacy and only helps the old single-store app before the cutover.

Usage
  node set-admin.js --project <id> --list                     list legacy admins (read-only; for migration checks)
  node set-admin.js --project <id> --email <email> --revoke   remove the legacy claim + role (ends legacy reads)
  node set-admin.js --project <id> --email <email> --legacy            pre-v1 only: make an existing account a legacy admin
  node set-admin.js --project <id> --email <email> --create --legacy   pre-v1 only: create the account, then the same

Options
  --project <id>   REQUIRED. The Firebase project to change, e.g. hrecom-cf66a. The tool refuses
                   to run if your credentials belong to a different project.
  --email <email>  The account to change.
  --uid <uid>      The account to change, by uid instead of --email (not with --create).
  --dry-run        Show what would change; change nothing.
  --force          With --revoke: allow removing the last admin.
  --legacy         Required for the grant and --create commands (old single-store app only).
  --json           With --list: print the result as JSON.
  --debug          Print stack traces for errors (secrets are still masked).
  -h, --help       Show this help.

Credentials (live project)
  $env:GOOGLE_APPLICATION_CREDENTIALS = "C:\\Users\\<you>\\.secrets\\<key>.json"
  (a service-account key kept OUTSIDE D:\\ and outside the project folder), or gcloud
  application-default credentials plus $env:GOOGLE_CLOUD_PROJECT = "<id>". See README.md.
  Passwords are never accepted on the command line: --create asks for one with hidden input.

Emulators
  When FIREBASE_AUTH_EMULATOR_HOST and FIRESTORE_EMULATOR_HOST are both set, everything goes
  to the local emulators instead of the live project.

Exit codes
  0 done (or nothing to change)   1 unexpected error        2 usage error
  3 wrong or unconfirmed project  4 credentials/permission  5 account not found
  6 refused (last admin, disabled/deleted/restricted account, existing account on --create)
  7 password not set (no terminal, too short, mismatch, cancelled)
  8 Firebase or the emulators could not be reached`;

const OPTIONS = {
  project: { type: 'string' },
  email: { type: 'string' },
  uid: { type: 'string' },
  create: { type: 'boolean' },
  revoke: { type: 'boolean' },
  list: { type: 'boolean' },
  'dry-run': { type: 'boolean' },
  force: { type: 'boolean' },
  legacy: { type: 'boolean' },
  json: { type: 'boolean' },
  debug: { type: 'boolean' },
  help: { type: 'boolean', short: 'h' },
};

const PASSWORD_REFUSAL = 'Passwords are never accepted on the command line (they would stay in your shell '
  + 'history). Use --create and type the password when the tool asks for it.';

/** Google Cloud project id: 6-30 characters, lowercase letters, digits and hyphens, starts with a letter. */
const PROJECT_ID = /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/** True for a Google Cloud project id such as "hrecom-cf66a" or "demo-babli-admin". */
export function isValidProjectId(value) {
  return typeof value === 'string' && PROJECT_ID.test(value);
}

/** True for a Firebase Authentication uid usable as a Users/{uid} document id. */
export function isValidUid(value) {
  return typeof value === 'string'
    && value.length >= 1 && value.length <= 128
    && !/[/\s]/.test(value)
    && value !== '.' && value !== '..'
    && !/^__.*__$/.test(value);
}

/** Option name of an argument such as "--foo=bar" -> "--foo" (never echoes a value). */
function optionName(arg) {
  return String(arg).split('=')[0].slice(0, 40);
}

function usageError(message) {
  return new CliError(ExitCode.USAGE, message, { hint: 'Run node set-admin.js --help for the usage.' });
}

/**
 * Parses and validates the arguments.
 * @param {string[]} argv process.argv.slice(2)
 * @returns {{help: true} | {help: false, mode: 'grant'|'create'|'revoke'|'list', project: string,
 *   email: string|null, uid: string|null, dryRun: boolean, force: boolean, json: boolean, debug: boolean}}
 */
export function parseCliArgs(argv) {
  // Refuse anything that looks like a password option before parsing, so the
  // value is never echoed back in an error message.
  for (const arg of argv) {
    if (/^-{1,2}(pw|pwd|pass|passwd|password)(=|$)/i.test(arg) || /^--[^=]*pass/i.test(arg)) {
      throw new CliError(ExitCode.USAGE, PASSWORD_REFUSAL);
    }
  }

  let values;
  let tokens;
  try {
    ({ values, tokens } = parseArgs({ args: argv, options: OPTIONS, strict: true, allowPositionals: false, tokens: true }));
  } catch (error) {
    switch (error?.code) {
      case 'ERR_PARSE_ARGS_UNEXPECTED_POSITIONAL':
        // The value may be a password typed after --create: do not repeat it.
        throw usageError(`Unexpected extra argument. Options are written as --name value. ${PASSWORD_REFUSAL}`);
      case 'ERR_PARSE_ARGS_UNKNOWN_OPTION': {
        const match = /'([^']+)'/.exec(error.message ?? '');
        throw usageError(`Unknown option ${match ? optionName(match[1]) : ''}.`.replace(/ \.$/, '.'));
      }
      case 'ERR_PARSE_ARGS_INVALID_OPTION_VALUE': {
        const match = /'(--?[a-z-]+)/.exec(error.message ?? '');
        const name = match ? match[1] : 'An option';
        if (/does not take an argument/i.test(error.message ?? '')) throw usageError(`${name} does not take a value.`);
        const examples = { '--project': '--project hrecom-cf66a', '--email': '--email you@example.com', '--uid': '--uid <uid>' };
        throw usageError(`${name} needs a value, for example ${examples[name] ?? `${name} <value>`}.`);
      }
      default:
        throw usageError('Could not read the arguments.');
    }
  }

  if (values.help) return { help: true };

  // A repeated value option (e.g. two --project) would silently use the last one.
  const seen = new Set();
  for (const token of tokens) {
    if (token.kind !== 'option' || OPTIONS[token.name]?.type !== 'string') continue;
    if (seen.has(token.name)) throw usageError(`--${token.name} was given more than once.`);
    seen.add(token.name);
  }

  const modes = ['create', 'revoke', 'list'].filter((name) => values[name]);
  if (modes.length > 1) throw usageError('Choose only one of --create, --revoke and --list.');
  const mode = modes[0] ?? 'grant';

  const project = values.project?.trim();
  if (!project) {
    throw usageError('--project is required, for example --project hrecom-cf66a. It names the Firebase project you mean to change.');
  }
  if (!isValidProjectId(project)) {
    throw usageError(`"${project.slice(0, 64)}" is not a valid project id (6-30 lowercase letters, digits and hyphens, e.g. hrecom-cf66a).`);
  }

  const email = values.email === undefined ? null : values.email.trim().toLowerCase();
  const uid = values.uid === undefined ? null : values.uid.trim();
  const dryRun = Boolean(values['dry-run']);
  const force = Boolean(values.force);
  const json = Boolean(values.json);

  if (mode === 'list') {
    if (email !== null || uid !== null) throw usageError('--list shows every admin; leave out --email and --uid.');
    if (force) throw usageError('--force only works with --revoke.');
    if (dryRun) throw usageError('--list never changes anything, so --dry-run is not needed.');
  } else {
    if (json) throw usageError('--json only works with --list.');
    if (force && mode !== 'revoke') throw usageError('--force only works with --revoke.');
    if (mode === 'create') {
      if (uid !== null) throw usageError('--create needs --email (Firebase picks the uid of the new account).');
      if (email === null) throw usageError('--create needs --email, the address for the new admin account.');
    } else if ((email === null) === (uid === null)) {
      throw usageError('Give exactly one of --email or --uid to choose the account.');
    }
  }

  if (email !== null && (email.length > 320 || !EMAIL.test(email))) {
    throw usageError(`"${email.slice(0, 80)}" is not a valid email address.`);
  }
  if (uid !== null && !isValidUid(uid)) {
    throw usageError('--uid must be a Firebase Authentication uid (1-128 characters, no slashes or spaces).');
  }

  // consistency-legacy-set-admin-grant: v1 never reads what grant/--create
  // write, so they would report success without making a business admin.
  if ((mode === 'grant' || mode === 'create') && !values.legacy) {
    throw new CliError(ExitCode.REFUSED,
      `${mode === 'create' ? '--create' : 'Granting'} writes the legacy admin claim and the root Users role, which the multi-business app (v1) ignores, so the account would NOT become a business admin. Nothing changed.`,
      { hint: 'For a v1 business admin: generate a licence key in the Super Admin app (Business > Admins & keys), or run tool/migrate_tenant with --admin-email during the Babli migration. Only for the old single-store app before the cutover, add --legacy.' });
  }

  return { help: false, mode, project, email, uid, dryRun, force, json, legacy: Boolean(values.legacy), debug: Boolean(values.debug) };
}
