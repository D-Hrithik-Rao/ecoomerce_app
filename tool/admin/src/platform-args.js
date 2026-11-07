// Parsing for the multi-business (platform) subcommands of admin.js:
//   super-admin grant|revoke <email>, super-admin list,
//   tenant create <businessId>, tenant list,
//   seed --business <bid> [--tenant-id <id>].

import { parseArgs } from 'node:util';

import { isValidProjectId } from './args.js';
import { CliError, ExitCode } from './errors.js';
import { isValidBusinessId, isValidTenantId } from './platform-model.js';

export const PLATFORM_COMMANDS = Object.freeze(['super-admin', 'tenant', 'seed']);

export const PLATFORM_USAGE_TEXT = `Platform tools (multi-business, free Spark plan): Super Admins, tenants, demo seed.

Usage
  node admin.js super-admin grant <email>  --project <id> [--dry-run] [--force]   make a project-level account the Super Admin
  node admin.js super-admin revoke <email> --project <id> [--dry-run]   remove a Super Admin (never the last active one)
  node admin.js super-admin list           --project <id> [--json]
  node admin.js tenant create <businessId> --project <id> [--dry-run] [--force]
  node admin.js tenant list                --project <id> [--json]
  node admin.js seed --business <bid> [--tenant-id <id>] --project <id> [--dry-run] [--force] [--allow-live]

Options
  --project <id>     REQUIRED. The Firebase project; the tool refuses credentials of another project.
  --dry-run          Show what would change; change nothing.
  --force            super-admin grant: accept that an account with a Babli shopper profile can no longer
                     use the Babli app. tenant create: also move a business that uses the project pool (tenantId '') to the
                     new tenant. seed: overwrite demo documents that differ.
  --business <bid>   seed: the business id (lower-case, 3-30 letters, digits, hyphens).
  --tenant-id <id>   seed: the Identity Platform tenant of the business ('' = project pool, babli only).
  --allow-live       seed: allow seeding demo data into a project that is not on the emulators.
  --json             list commands: print JSON.
  --debug            Print stack traces for errors (secrets are still masked).

The legacy single-store commands (--list, --revoke; grant and --create only with --legacy, because
v1 ignores the admin claim) are described by node set-admin.js --help.`;

const OPTIONS = {
  project: { type: 'string' },
  business: { type: 'string' },
  'tenant-id': { type: 'string' },
  'dry-run': { type: 'boolean' },
  force: { type: 'boolean' },
  'allow-live': { type: 'boolean' },
  json: { type: 'boolean' },
  debug: { type: 'boolean' },
  help: { type: 'boolean', short: 'h' },
};

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function usageError(message) {
  return new CliError(ExitCode.USAGE, message, { hint: 'Run node admin.js --help for the usage.' });
}

export function isPlatformCommand(argv) {
  return PLATFORM_COMMANDS.includes(argv?.[0]);
}

const TITLES = {
  'super-admin grant': 'make an account the Super Admin',
  'super-admin revoke': 'remove a Super Admin',
  'super-admin list': 'list Super Admins',
  'tenant create': 'create a business tenant',
  'tenant list': 'list tenants',
  seed: 'seed demo data',
};

/**
 * @returns {{help: true} | {help: false, command: string, action: string|null, mode: string, title: string,
 *   project: string, email: string|null, businessId: string|null, tenantId: string, dryRun: boolean,
 *   force: boolean, json: boolean, debug: boolean, allowLive: boolean}}
 */
export function parsePlatformArgs(argv) {
  for (const arg of argv) {
    if (/^-{1,2}(pw|pwd|pass|passwd|password)(=|$)/i.test(arg) || /^--[^=]*pass/i.test(arg)) {
      throw new CliError(ExitCode.USAGE, 'Passwords are never accepted on the command line.');
    }
  }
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
    if (token.kind !== 'option' || OPTIONS[token.name]?.type !== 'string') continue;
    if (seen.has(token.name)) throw usageError(`--${token.name} was given more than once.`);
    seen.add(token.name);
  }

  const [command, ...rest] = positionals;
  if (!PLATFORM_COMMANDS.includes(command)) throw usageError(`Unknown command "${String(command).slice(0, 40)}".`);

  let action = null;
  let operand = null;
  if (command === 'seed') {
    if (rest.length > 0) throw usageError('seed takes no extra words; use --business <bid>.');
  } else {
    [action, operand = null] = rest;
    const actions = command === 'super-admin' ? ['grant', 'revoke', 'list'] : ['create', 'list'];
    if (!actions.includes(action)) throw usageError(`${command} needs one of: ${actions.join(', ')}.`);
    if (rest.length > 2) throw usageError('Too many words after the command.');
    if (action === 'list' && operand !== null) throw usageError(`${command} list takes no ${command === 'tenant' ? 'business id' : 'email'}.`);
    if (action !== 'list' && operand === null) {
      throw usageError(command === 'tenant' ? 'tenant create needs the business id, e.g. tenant create acme.' : `super-admin ${action} needs the email address.`);
    }
  }
  const mode = action ? `${command} ${action}` : command;

  const project = values.project?.trim();
  if (!project) throw usageError('--project is required, for example --project hrecom-cf66a.');
  if (!isValidProjectId(project)) throw usageError(`"${project.slice(0, 64)}" is not a valid project id.`);

  const dryRun = Boolean(values['dry-run']);
  const force = Boolean(values.force);
  const json = Boolean(values.json);
  const allowLive = Boolean(values['allow-live']);
  if (action === 'list' && dryRun) throw usageError('list never changes anything, so --dry-run is not needed.');
  if (json && action !== 'list') throw usageError('--json only works with the list commands.');
  if (force && !(mode === 'tenant create' || mode === 'seed' || mode === 'super-admin grant')) throw usageError('--force only works with super-admin grant, tenant create and seed.');
  if (allowLive && mode !== 'seed') throw usageError('--allow-live only works with seed.');
  if ((values.business !== undefined || values['tenant-id'] !== undefined) && mode !== 'seed') {
    throw usageError('--business and --tenant-id only work with seed.');
  }

  let email = null;
  let businessId = null;
  let tenantId = '';
  if (command === 'super-admin' && operand !== null) {
    email = operand.trim().toLowerCase();
    if (email.length > 320 || !EMAIL.test(email)) throw usageError(`"${email.slice(0, 80)}" is not a valid email address.`);
  }
  if (mode === 'tenant create') businessId = operand.trim();
  if (mode === 'seed') {
    businessId = values.business?.trim() ?? '';
    if (!businessId) throw usageError('seed needs --business <bid>, e.g. --business babli.');
    tenantId = values['tenant-id']?.trim() ?? '';
    if (tenantId && !isValidTenantId(tenantId)) throw usageError(`"${tenantId.slice(0, 64)}" is not a valid tenant id.`);
  }
  if (businessId !== null && !isValidBusinessId(businessId)) {
    throw usageError(`"${businessId.slice(0, 64)}" is not a valid business id (3-30 lower-case letters, digits and hyphens, starting with a letter).`);
  }

  return {
    help: false, command, action, mode, title: TITLES[mode], project, email, businessId, tenantId,
    dryRun, force, json, debug: Boolean(values.debug), allowLive,
  };
}
