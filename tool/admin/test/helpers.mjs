// Shared test helpers: run set-admin.js as a child process, fake terminals,
// temporary folders and obviously fake credentials files.
//
// Nothing here uses real credentials or contacts a real Firebase project.

import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { PassThrough, Writable } from 'node:stream';
import { fileURLToPath } from 'node:url';

export const toolDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const projectRoot = path.resolve(toolDir, '..', '..');
export const setAdminScript = path.join(toolDir, 'set-admin.js');
export const adminScript = path.join(toolDir, 'admin.js');

/** The base64 body of the fake private key below; tests assert it is never printed. */
export const FAKE_KEY_BODY = 'Tk9UIEEgUkVBTCBLRVkgLSBURVNUIEZJWFRVUkUgT05MWQ==';

/** An obviously fake service-account key. Its private key cannot sign anything and token_uri is a closed local port. */
export function fakeServiceAccountJson(projectId) {
  return JSON.stringify({
    type: 'service_account',
    project_id: projectId,
    private_key_id: '0000-not-a-real-key',
    private_key: `-----BEGIN PRIVATE KEY-----\n${FAKE_KEY_BODY}\n-----END PRIVATE KEY-----\n`,
    client_email: `fake-test-sa@${projectId}.iam.gserviceaccount.com`,
    client_id: '0',
    token_uri: 'http://127.0.0.1:9/token',
  }, null, 2);
}

/** A temporary folder under the OS temp dir (outside D:\ and the project). */
export function makeTempDir(prefix = 'set-admin-test-') {
  return mkdtempSync(path.join(os.tmpdir(), prefix));
}

/**
 * A temporary folder inside tool/admin/test (inside the project folder and
 * its git working tree). Files written there are named service-account-*.json,
 * which .gitignore covers, and the folder is removed by the caller.
 */
export function makeTempDirInsideProject() {
  const dir = path.join(toolDir, 'test', `tmp-${randomUUID()}`);
  mkdirSync(dir, { recursive: true });
  return dir;
}

export function writeFile(dir, name, content) {
  const filePath = path.join(dir, name);
  writeFileSync(filePath, content, 'utf8');
  return filePath;
}

export function removeDir(dir) {
  rmSync(dir, { recursive: true, force: true });
}

const STRIPPED_FOR_OFFLINE = [
  'FIREBASE_AUTH_EMULATOR_HOST', 'FIRESTORE_EMULATOR_HOST', 'FIREBASE_FIRESTORE_EMULATOR_ADDRESS',
  'GOOGLE_APPLICATION_CREDENTIALS', 'GOOGLE_CLOUD_PROJECT', 'GCLOUD_PROJECT', 'CLOUDSDK_CONFIG',
  'FIREBASE_CONFIG', 'SET_ADMIN_TEST_PASSWORD',
];

let emptyAppData = null;

/**
 * An environment for live-project code paths that must refuse BEFORE any
 * network request: no emulator variables, no credentials, gcloud's config
 * folder pointed at an empty temp dir, and every proxy pointed at a closed
 * local port so an accidental request could never leave the machine.
 */
export function offlineEnv(overrides = {}) {
  const env = {};
  for (const [key, value] of Object.entries(process.env)) {
    if (!STRIPPED_FOR_OFFLINE.some((name) => name.toUpperCase() === key.toUpperCase())) env[key] = value;
  }
  if (!emptyAppData) {
    emptyAppData = makeTempDir('set-admin-appdata-');
    process.once('exit', () => rmSync(emptyAppData, { recursive: true, force: true }));
  }
  Object.assign(env, {
    APPDATA: emptyAppData,
    HOME: emptyAppData,
    HTTPS_PROXY: 'http://127.0.0.1:9',
    HTTP_PROXY: 'http://127.0.0.1:9',
    https_proxy: 'http://127.0.0.1:9',
    http_proxy: 'http://127.0.0.1:9',
    NO_PROXY: '',
    no_proxy: '',
    METADATA_SERVER_DETECTION: 'none',
  }, overrides);
  return env;
}

/**
 * Runs `node set-admin.js ...args` and resolves to {code, stdout, stderr}.
 * @param {string[]} args
 * @param {{env?: Record<string, string>, stdin?: 'ignore'|'pipe', input?: string, timeoutMs?: number, script?: string}} [options]
 */
export function runCli(args, { env = process.env, stdin = 'ignore', input, timeoutMs = 90_000, script = setAdminScript } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [script, ...args], {
      cwd: toolDir,
      env,
      stdio: [input === undefined ? stdin : 'pipe', 'pipe', 'pipe'],
      windowsHide: true,
    });
    let stdout = '';
    let stderr = '';
    child.stdout.setEncoding('utf8').on('data', (chunk) => { stdout += chunk; });
    child.stderr.setEncoding('utf8').on('data', (chunk) => { stderr += chunk; });
    if (input !== undefined) child.stdin.end(input);
    const timer = setTimeout(() => {
      child.kill();
      reject(new Error(`${path.basename(script)} ${args.join(' ')} did not finish within ${timeoutMs} ms.\n${stdout}\n${stderr}`));
    }, timeoutMs);
    child.on('error', (error) => {
      clearTimeout(timer);
      reject(error);
    });
    child.on('close', (code) => {
      clearTimeout(timer);
      resolve({ code, stdout, stderr, output: `${stdout}\n${stderr}` });
    });
  });
}

/** A writable stream that keeps what is written (for in-process main() calls). */
export function captureStream() {
  const chunks = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      chunks.push(chunk.toString());
      callback();
    },
  });
  stream.text = () => chunks.join('');
  return stream;
}

/**
 * A stand-in for a terminal stdin. Each time a prompt switches it to raw mode,
 * the next scripted keystroke chunk is "typed".
 */
export class FakeTTY extends PassThrough {
  constructor(chunks = []) {
    super();
    this.isTTY = true;
    this.isRaw = false;
    this.pending = [...chunks];
    this.rawModes = [];
  }

  setRawMode(mode) {
    this.isRaw = mode;
    this.rawModes.push(mode);
    if (mode && this.pending.length > 0) {
      const next = this.pending.shift();
      setImmediate(() => this.write(next));
    }
    return this;
  }
}

/** Decodes the payload of a JWT (the Auth emulator issues unsigned ones). */
export function decodeJwtPayload(token) {
  const [, payload] = token.split('.');
  return JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
}
