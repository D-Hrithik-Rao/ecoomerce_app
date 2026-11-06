// Entry logic of set-admin.js: parse the arguments, work out the target
// (live project or emulators), check the project and the credentials, set up
// the Firebase Admin SDK and run the command.
//
// main() takes its environment and streams as parameters so the tests can run
// it in-process; set-admin.js passes the real process values.

import { randomUUID } from 'node:crypto';

import { applicationDefault, deleteApp, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

import { USAGE_TEXT, parseCliArgs } from './args.js';
import {
  detectTarget,
  inspectCredentials,
  keyLocationProblems,
  projectFromEnv,
} from './environment.js';
import { CliError, ExitCode, classifyError, redact } from './errors.js';
import { runCreate, runGrant, runList, runRevoke } from './operations.js';
import { PLATFORM_USAGE_TEXT, isPlatformCommand, parsePlatformArgs } from './platform-args.js';
import {
  runSeed,
  runSuperAdminGrant,
  runSuperAdminList,
  runSuperAdminRevoke,
  runTenantCreate,
  runTenantList,
} from './platform-ops.js';

const PLATFORM_RUNNERS = {
  'super-admin grant': runSuperAdminGrant,
  'super-admin revoke': runSuperAdminRevoke,
  'super-admin list': runSuperAdminList,
  'tenant create': runTenantCreate,
  'tenant list': runTenantList,
  seed: runSeed,
};

/** The platform subcommands: super-admin, tenant, seed. */
async function mainPlatform({ argv, env, stdout, stderr, projectRoot }) {
  let args;
  try {
    args = parsePlatformArgs(argv);
  } catch (error) {
    reportError(createIo(stdout, stderr), error instanceof CliError ? error : new CliError(ExitCode.USAGE, 'Could not read the arguments.'), { debug: false });
    return error instanceof CliError ? error.exitCode : ExitCode.USAGE;
  }
  if (args.help) {
    createIo(stdout, stderr).data(PLATFORM_USAGE_TEXT);
    return ExitCode.OK;
  }
  const io = createIo(stdout, stderr, { json: args.json });
  return executeCommand({
    args, env, io, projectRoot,
    run: async (session) => {
      printBanner(session, args, `Platform admin tool: ${args.title}`);
      await PLATFORM_RUNNERS[args.mode](session, args);
    },
  });
}

const TITLES = {
  grant: 'make an account an admin',
  create: 'create an admin account',
  revoke: 'remove admin',
  list: 'list admins',
};

/**
 * Output helpers. Every line is redacted. info() is normal output (stderr
 * when --json is used, so stdout stays pure JSON); data() is the JSON itself.
 */
export function createIo(stdout, stderr, { json = false } = {}) {
  const write = (stream, text) => stream.write(`${redact(text)}\n`);
  return {
    info: (text = '') => write(json ? stderr : stdout, text),
    data: (text) => write(stdout, text),
    warn: (text) => write(stderr, `WARNING: ${text}`),
    error: (text) => write(stderr, text),
  };
}

function withTimeout(promise, ms) {
  let timer;
  const timeout = new Promise((resolve) => {
    timer = setTimeout(() => resolve(null), ms);
    timer.unref?.();
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

/**
 * The project google-auth-library detects for the credential the app was
 * initialised with (env vars, then the key file), or null if it cannot tell.
 * Only used for service-account keys, where this is a local file read.
 */
async function credentialProject(credential) {
  if (typeof credential?.getProjectId !== 'function') return null;
  try {
    return (await withTimeout(credential.getProjectId(), 10_000)) ?? null;
  } catch {
    return null;
  }
}

function warnAboutKeyLocation(io, keyPath, projectRoot) {
  const location = keyLocationProblems(keyPath, { projectRoot });
  if (location.problems.length === 0) return;
  io.warn(`The credentials file ${location.path} is stored in an unsafe place:`);
  for (const problem of location.problems) io.error(`  - ${problem}`);
  const outside = location.gitRoot ?? projectRoot;
  io.error(`  Move it outside ${outside} (for example to C:\\Users\\<you>\\.secrets\\), point GOOGLE_APPLICATION_CREDENTIALS at the new place and delete this copy.`);
}

/**
 * Checks the target, credentials and project, then initialises a Firebase app
 * pinned to --project. Nothing is read from or written to Firebase before the
 * project checks pass.
 */
export async function openSession({ args, env, io, projectRoot }) {
  const target = detectTarget(env);
  const keyPath = env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  if (keyPath) warnAboutKeyLocation(io, keyPath, projectRoot);

  const envProject = projectFromEnv(env);
  let credentials = null;
  if (target.emulator) {
    if (envProject && envProject.value !== args.project) {
      throw new CliError(ExitCode.WRONG_PROJECT,
        `The emulators were started for project "${envProject.value}" (${envProject.name}), but --project is "${args.project}". Nothing was done.`,
        { hint: `Use --project ${envProject.value}, or start the emulators with --project ${args.project}.` });
    }
  } else {
    credentials = inspectCredentials(env);
    if (envProject && envProject.value !== args.project) {
      throw new CliError(ExitCode.WRONG_PROJECT,
        `${envProject.name} is set to "${envProject.value}", but --project is "${args.project}". Nothing was done.`,
        { hint: `Fix it with $env:${envProject.name} = "${args.project}", or clear it with Remove-Item Env:${envProject.name}.` });
    }
    if (credentials.type === 'service_account' && credentials.projectId !== args.project) {
      throw new CliError(ExitCode.WRONG_PROJECT,
        `The service-account key ${credentials.path} belongs to project "${credentials.projectId}", but --project is "${args.project}". Nothing was done.`,
        { hint: `Generate a key in the "${args.project}" project (Firebase console > Project settings > Service accounts), or check --project.` });
    }
    if (credentials.type !== 'service_account' && !envProject) {
      throw new CliError(ExitCode.WRONG_PROJECT,
        `Your ${credentials.source} credentials are not tied to one project, so the tool cannot confirm that "${args.project}" is the project you mean. Nothing was done.`,
        { hint: `Confirm it in this PowerShell window with $env:GOOGLE_CLOUD_PROJECT = "${args.project}" and run again.` });
    }
  }

  const options = { projectId: args.project };
  if (!target.emulator) options.credential = applicationDefault();
  const app = initializeApp(options, `set-admin-${randomUUID()}`);
  try {
    // The initialised app must target --project, and so must the credential
    // it was initialised with (google-auth-library's own detection).
    if (app.options.projectId !== args.project) {
      throw new CliError(ExitCode.WRONG_PROJECT, `The Firebase app was initialised for "${app.options.projectId}", not "${args.project}". Nothing was done.`);
    }
    if (credentials?.type === 'service_account') {
      const detected = await credentialProject(app.options.credential);
      if (detected && detected !== args.project) {
        throw new CliError(ExitCode.WRONG_PROJECT,
          `The credentials resolve to project "${detected}", but --project is "${args.project}". Nothing was done.`);
      }
    }
    let principal = 'Firebase emulators';
    if (credentials) principal = credentials.principal;
    return {
      app,
      auth: getAuth(app),
      db: getFirestore(app),
      project: args.project,
      verifiedProject: args.project,
      target,
      credentials,
      principal,
      io,
    };
  } catch (error) {
    await deleteApp(app).catch(() => {});
    throw error;
  }
}

export function printBanner(session, args, heading = `Babli Fashions admin tool: ${TITLES[args.mode]}`) {
  const { io, target, credentials } = session;
  io.info(heading);
  if (target.emulator) {
    io.info(`  Project   ${session.project} on the local emulators (Auth ${target.authHost}, Firestore ${target.firestoreHost})`);
    io.info('            The live project is not touched.');
  } else {
    io.info(`  Project   ${session.project} (LIVE project)`);
    io.info(`  Using     ${credentials.principal}`);
    io.info(`            from ${credentials.path}`);
    if (credentials.quotaProjectId && credentials.quotaProjectId !== session.project) {
      io.warn(`Your gcloud credentials use the quota project "${credentials.quotaProjectId}". If Google reports a quota or API error, run: gcloud auth application-default set-quota-project ${session.project}`);
    }
  }
  if (args.dryRun) io.info('  Mode      dry run: nothing will be changed');
  io.info('');
}

export function reportError(io, error, { debug, original }) {
  io.error(`Error: ${error.message}`);
  if (error.hint) io.error(error.hint);
  if (debug) {
    const source = original ?? error;
    if (source?.stack) io.error(redact(source.stack));
    if (source?.cause?.stack) io.error(`Caused by: ${redact(source.cause.stack)}`);
  }
}

function safeTarget(env) {
  try {
    return detectTarget(env);
  } catch {
    return { emulator: false };
  }
}

/**
 * Runs the CLI and resolves to the process exit code.
 * @param {{argv: string[], env: Record<string, string|undefined>, stdin: NodeJS.ReadStream,
 *   stdout: NodeJS.WritableStream, stderr: NodeJS.WritableStream, projectRoot: string}} options
 */
export async function main({ argv, env, stdin, stdout, stderr, projectRoot }) {
  if (isPlatformCommand(argv)) return mainPlatform({ argv, env, stdout, stderr, projectRoot });
  let args;
  try {
    args = parseCliArgs(argv);
  } catch (error) {
    reportError(createIo(stdout, stderr), error instanceof CliError ? error : new CliError(ExitCode.USAGE, 'Could not read the arguments.'), { debug: false });
    return error instanceof CliError ? error.exitCode : ExitCode.USAGE;
  }
  if (args.help) {
    createIo(stdout, stderr).data(`${USAGE_TEXT}\n\n${PLATFORM_USAGE_TEXT}`);
    return ExitCode.OK;
  }

  const io = createIo(stdout, stderr, { json: args.json });
  return executeCommand({
    args, env, io, projectRoot,
    run: async (session) => {
      printBanner(session, args);
      switch (args.mode) {
        case 'grant':
          return runGrant(session, args);
        case 'create':
          return runCreate(session, args, { env, stdin, stderr });
        case 'revoke':
          return runRevoke(session, args);
        case 'list':
          return runList(session, args);
        default:
          throw new CliError(ExitCode.USAGE, `Unknown command ${args.mode}.`);
      }
    },
  });
}

/**
 * Opens a session (all project and credential checks), runs [run] with it,
 * maps any error to a message and an exit code, and always closes the app.
 * Shared by the legacy commands, the platform commands and tool/migrate_tenant.
 * @returns {Promise<number>} the exit code
 */
export async function executeCommand({ args, env, io, projectRoot, run }) {
  let session = null;
  try {
    session = await openSession({ args, env, io, projectRoot });
    await run(session);
    return ExitCode.OK;
  } catch (error) {
    const target = session?.target ?? safeTarget(env);
    const emulatorHosts = target.emulator ? `Auth ${target.authHost}, Firestore ${target.firestoreHost}` : undefined;
    const cliError = classifyError(error, { project: args.project, emulator: target.emulator, emulatorHosts });
    reportError(io, cliError, { debug: args.debug, original: error });
    return cliError.exitCode;
  } finally {
    if (session) await deleteApp(session.app).catch(() => {});
  }
}
