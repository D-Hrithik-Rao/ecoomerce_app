// Where the tool's requests go (live project or local emulators), which
// credentials it uses, and checks on where a key file is stored.
//
// Nothing here makes a network request or prints a secret.

import fs from 'node:fs';
import path from 'node:path';

import { CliError, ExitCode } from './errors.js';

// ---------------------------------------------------------------------------
//  Emulators
// ---------------------------------------------------------------------------

/** True for 127.x.x.x, ::1 and localhost (with or without a port). */
export function isLoopbackHost(hostPort) {
  let host = String(hostPort ?? '').trim().replace(/^https?:\/\//i, '');
  if (host.startsWith('[')) {
    host = host.slice(1, Math.max(1, host.indexOf(']')));
  } else {
    host = host.split(':')[0];
  }
  host = host.toLowerCase();
  return host === 'localhost' || host === '::1' || /^127(\.\d{1,3}){3}$/.test(host);
}

/**
 * Live project or local emulators. Both FIREBASE_AUTH_EMULATOR_HOST and
 * FIRESTORE_EMULATOR_HOST must be set (or neither): with only one, half of the
 * changes would go to the live project.
 * @returns {{emulator: false} | {emulator: true, authHost: string, firestoreHost: string, loopback: boolean}}
 */
export function detectTarget(env) {
  const authHost = env.FIREBASE_AUTH_EMULATOR_HOST?.trim() || null;
  const firestoreHost = env.FIRESTORE_EMULATOR_HOST?.trim() || null;
  if (!authHost && !firestoreHost) return { emulator: false };
  if (!authHost || !firestoreHost) {
    const set = authHost ? 'FIREBASE_AUTH_EMULATOR_HOST' : 'FIRESTORE_EMULATOR_HOST';
    const missing = authHost ? 'FIRESTORE_EMULATOR_HOST' : 'FIREBASE_AUTH_EMULATOR_HOST';
    throw new CliError(ExitCode.USAGE,
      `${set} is set but ${missing} is not. Half of the changes would go to an emulator and half to the live project, so nothing was done.`,
      { hint: `Set both to use the emulators, or clear it to work on the live project (PowerShell: Remove-Item Env:${set}).` });
  }
  return { emulator: true, authHost, firestoreHost, loopback: isLoopbackHost(authHost) && isLoopbackHost(firestoreHost) };
}

// ---------------------------------------------------------------------------
//  Project named by the environment
// ---------------------------------------------------------------------------

/** Variables Google libraries read the project id from (also the lowercase forms google-auth-library accepts). */
export const PROJECT_ENV_VARS = ['GOOGLE_CLOUD_PROJECT', 'GCLOUD_PROJECT', 'google_cloud_project', 'gcloud_project'];

/**
 * The project id set in GOOGLE_CLOUD_PROJECT / GCLOUD_PROJECT, or null.
 * Throws when they name different projects.
 * @returns {{name: string, value: string} | null}
 */
export function projectFromEnv(env) {
  const found = [];
  for (const name of PROJECT_ENV_VARS) {
    const value = typeof env[name] === 'string' ? env[name].trim() : '';
    if (value) found.push({ name, value });
  }
  const distinct = [...new Set(found.map((entry) => entry.value))];
  if (distinct.length > 1) {
    throw new CliError(ExitCode.WRONG_PROJECT,
      `GOOGLE_CLOUD_PROJECT / GCLOUD_PROJECT name different projects (${distinct.join(', ')}).`,
      { hint: 'Clear them (PowerShell: Remove-Item Env:GOOGLE_CLOUD_PROJECT, Env:GCLOUD_PROJECT) or set them to the same project.' });
  }
  return found[0] ?? null;
}

// ---------------------------------------------------------------------------
//  Credentials (live project only)
// ---------------------------------------------------------------------------

const MAX_CREDENTIALS_BYTES = 256 * 1024;

const NEW_KEY_HINT = 'Generate a new key in Firebase console > Project settings > Service accounts > '
  + 'Generate new private key, and do not edit the file.';

/**
 * The gcloud application-default credentials file, or null when its location
 * is unknown. Same lookup as google-auth-library: CLOUDSDK_CONFIG, else
 * %APPDATA%\gcloud on Windows, else $HOME/.config/gcloud.
 */
export function wellKnownAdcPath(env, { platform = process.platform } = {}) {
  const fileName = 'application_default_credentials.json';
  const configDir = env.CLOUDSDK_CONFIG?.trim();
  if (configDir) return path.join(configDir, fileName);
  if (platform === 'win32') {
    const appData = env.APPDATA?.trim();
    return appData ? path.join(appData, 'gcloud', fileName) : null;
  }
  const home = env.HOME?.trim();
  return home ? path.join(home, '.config', 'gcloud', fileName) : null;
}

/**
 * Describes parsed credentials JSON without keeping or returning any secret.
 * @returns {{type: string, projectId: string|null, principal: string, quotaProjectId: string|null}}
 */
export function describeCredentials(json, filePath = 'The credentials file') {
  if (!json || typeof json !== 'object' || Array.isArray(json)) {
    throw new CliError(ExitCode.CREDENTIALS, `${filePath} is not a Google credentials file.`, { hint: NEW_KEY_HINT });
  }
  const text = (value) => (typeof value === 'string' && value.trim() ? value.trim() : null);
  const type = text(json.type) ?? '';
  switch (type) {
    case 'service_account': {
      const projectId = text(json.project_id);
      const principal = text(json.client_email);
      if (!projectId || !principal || !text(json.private_key)) {
        throw new CliError(ExitCode.CREDENTIALS,
          `${filePath} is an incomplete service-account key (project_id, client_email or private_key is missing).`,
          { hint: NEW_KEY_HINT });
      }
      return { type, projectId, principal, quotaProjectId: null };
    }
    case 'authorized_user':
      return {
        type,
        projectId: null,
        principal: 'your Google account (gcloud application-default login)',
        quotaProjectId: text(json.quota_project_id),
      };
    case 'impersonated_service_account': {
      const match = /serviceAccounts\/([^:/]+):generateAccessToken/.exec(String(json.service_account_impersonation_url ?? ''));
      return {
        type,
        projectId: null,
        principal: match ? decodeURIComponent(match[1]) : 'an impersonated service account',
        quotaProjectId: text(json.quota_project_id),
      };
    }
    case 'external_account':
    case 'external_account_authorized_user':
      return { type, projectId: null, principal: 'identity federation credentials', quotaProjectId: text(json.quota_project_id) };
    default:
      throw new CliError(ExitCode.CREDENTIALS, `${filePath} is not a Google credentials file (unknown "type").`, { hint: NEW_KEY_HINT });
  }
}

/**
 * Reads and describes a credentials file. Error messages never quote the
 * file: a JSON parse error message can contain part of a private key.
 */
export function readCredentialsFile(filePath) {
  let stat;
  try {
    stat = fs.statSync(filePath);
  } catch (error) {
    throw new CliError(ExitCode.CREDENTIALS, `The credentials file ${filePath} was not found (${error?.code ?? 'error'}).`, {
      hint: 'Check the path in GOOGLE_APPLICATION_CREDENTIALS: the full path to the .json key, in quotes.',
    });
  }
  if (!stat.isFile()) {
    throw new CliError(ExitCode.CREDENTIALS, `${filePath} is a folder, not a credentials file.`, {
      hint: 'GOOGLE_APPLICATION_CREDENTIALS must be the full path of the .json key file itself.',
    });
  }
  if (stat.size > MAX_CREDENTIALS_BYTES) {
    throw new CliError(ExitCode.CREDENTIALS, `${filePath} is too large to be a credentials file.`, { hint: NEW_KEY_HINT });
  }
  let json;
  try {
    json = JSON.parse(fs.readFileSync(filePath, 'utf8').replace(/^\uFEFF/, ''));
  } catch (error) {
    const reason = error?.code ? `cannot be read (${error.code})` : 'is not valid JSON';
    throw new CliError(ExitCode.CREDENTIALS, `The credentials file ${filePath} ${reason}.`, { hint: NEW_KEY_HINT });
  }
  return describeCredentials(json, filePath);
}

/**
 * The credentials the Admin SDK will use for the live project:
 * GOOGLE_APPLICATION_CREDENTIALS, else gcloud application-default login.
 */
export function inspectCredentials(env, options = {}) {
  const fromEnv = env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  if (fromEnv) {
    const filePath = path.resolve(fromEnv);
    return { source: 'GOOGLE_APPLICATION_CREDENTIALS', path: filePath, ...readCredentialsFile(filePath) };
  }
  const adcPath = wellKnownAdcPath(env, options);
  if (adcPath && fs.existsSync(adcPath)) {
    return { source: 'gcloud application-default login', path: adcPath, ...readCredentialsFile(adcPath) };
  }
  throw new CliError(ExitCode.CREDENTIALS,
    'No credentials found: GOOGLE_APPLICATION_CREDENTIALS is not set and there is no gcloud application-default login.',
    { hint: 'Download a service-account key (README step 2), then in this PowerShell window run: '
      + '$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\\Users\\<you>\\.secrets\\<key>.json"' });
}

// ---------------------------------------------------------------------------
//  Where the key file is stored
// ---------------------------------------------------------------------------

function realOrResolved(filePath) {
  try {
    return fs.realpathSync.native(filePath);
  } catch {
    return path.resolve(filePath);
  }
}

/** True when [child] is [parent] or inside it (case-insensitive on Windows). */
export function isInside(child, parent) {
  const relative = path.relative(parent, child);
  return relative === ''
    || (relative !== '..' && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative));
}

/** The closest folder at or above [startDir] that contains .git, or null. */
export function findGitWorkTree(startDir, exists = fs.existsSync) {
  let dir = path.resolve(startDir);
  for (let depth = 0; depth < 256; depth += 1) {
    if (exists(path.join(dir, '.git'))) return dir;
    const parent = path.dirname(dir);
    if (parent === dir) return null;
    dir = parent;
  }
  return null;
}

/**
 * Why a key file is stored somewhere unsafe: inside the project folder, or
 * inside any git working tree (on the store owner's machine D:\ itself is one).
 * Only looks at the path; the file does not have to exist.
 * @returns {{path: string, problems: string[], gitRoot: string|null}}
 */
export function keyLocationProblems(keyPath, { projectRoot, exists = fs.existsSync, resolve = realOrResolved } = {}) {
  const resolved = resolve(keyPath);
  const problems = [];
  if (projectRoot) {
    const root = resolve(projectRoot);
    if (isInside(resolved, root)) problems.push(`it is inside the project folder ${root}`);
  }
  const gitRoot = findGitWorkTree(path.dirname(resolved), exists);
  if (gitRoot) problems.push(`it is inside the git working tree ${gitRoot} (a "git add" there would pick it up)`);
  return { path: resolved, problems, gitRoot };
}
