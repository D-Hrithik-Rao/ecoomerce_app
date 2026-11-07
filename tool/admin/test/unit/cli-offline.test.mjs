// set-admin.js as a process, on every path that must stop BEFORE talking to
// Firebase: usage errors, credentials problems and project mismatches.
// The environment has no emulator variables, no real credentials, and all
// proxies point at a closed local port, so nothing can leave the machine.

import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { after, describe, test } from 'node:test';

import {
  FAKE_KEY_BODY,
  fakeServiceAccountJson,
  makeTempDir,
  makeTempDirInsideProject,
  offlineEnv,
  projectRoot,
  removeDir,
  runCli,
  writeFile,
} from '../helpers.mjs';

const PROJECT = 'demo-babli-admin';
const tempDirs = [];
after(() => tempDirs.forEach(removeDir));

function keyOutsideProject(projectId) {
  const dir = makeTempDir();
  tempDirs.push(dir);
  return writeFile(dir, 'service-account-test.json', fakeServiceAccountJson(projectId));
}

describe('set-admin.js before any Firebase call', () => {
  test('--help prints the usage and exit codes', async () => {
    const result = await runCli(['--help'], { env: offlineEnv() });
    assert.equal(result.code, 0);
    assert.match(result.stdout, /Usage/);
    assert.match(result.stdout, /Exit codes/);
  });

  test('usage errors exit with 2', async () => {
    for (const args of [[], ['--email', 'a@b.co', '--legacy'], ['--project', PROJECT], ['--project', PROJECT, '--email', 'a@b.co', '--bogus']]) {
      const result = await runCli(args, { env: offlineEnv() });
      assert.equal(result.code, 2, `${args.join(' ')}\n${result.output}`);
    }
  });

  test('a password argument is refused (exit 2) and not echoed', async () => {
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--create', '--legacy', '--password', 'Cmd-Line-Secret-1'], { env: offlineEnv() });
    assert.equal(result.code, 2);
    assert.match(result.stderr, /Passwords are never accepted on the command line/);
    assert.doesNotMatch(result.output, /Cmd-Line-Secret-1/);
  });

  test('only one emulator variable set: refused (exit 2)', async () => {
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], { env: offlineEnv({ FIRESTORE_EMULATOR_HOST: '127.0.0.1:8480' }) });
    assert.equal(result.code, 2);
    assert.match(result.stderr, /FIREBASE_AUTH_EMULATOR_HOST is not/);
  });

  test('no credentials: exit 4 with instructions', async () => {
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], { env: offlineEnv() });
    assert.equal(result.code, 4, result.output);
    assert.match(result.stderr, /No credentials found/);
    assert.match(result.stderr, /GOOGLE_APPLICATION_CREDENTIALS/);
  });

  test('a missing key file: exit 4', async () => {
    const dir = makeTempDir();
    tempDirs.push(dir);
    const result = await runCli(['--project', PROJECT, '--list'], {
      env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: path.join(dir, 'nope.json') }),
    });
    assert.equal(result.code, 4);
    assert.match(result.stderr, /was not found/);
  });

  test('a malformed key file: exit 4, its content is never printed', async () => {
    const dir = makeTempDir();
    tempDirs.push(dir);
    const broken = writeFile(dir, 'service-account-broken.json', `{"type":"service_account","private_key":"-----BEGIN PRIVATE KEY-----\\n${FAKE_KEY_BODY}`);
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], { env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: broken }) });
    assert.equal(result.code, 4);
    assert.match(result.stderr, /is not valid JSON/);
    assert.doesNotMatch(result.output, new RegExp(FAKE_KEY_BODY));
    assert.doesNotMatch(result.output, /PRIVATE KEY/);
  });

  test('a key from another project: exit 3, nothing done, the key is never printed', async () => {
    for (const args of [['--email', 'a@b.co', '--legacy'], ['--email', 'a@b.co', '--revoke'], ['--email', 'a@b.co', '--create', '--legacy'], ['--list']]) {
      const result = await runCli(['--project', PROJECT, ...args], {
        env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: keyOutsideProject('demo-other-project') }),
      });
      assert.equal(result.code, 3, `${args.join(' ')}\n${result.output}`);
      assert.match(result.stderr, /belongs to project "demo-other-project", but --project is "demo-babli-admin"/);
      assert.doesNotMatch(result.output, new RegExp(FAKE_KEY_BODY));
      assert.doesNotMatch(result.output, /unsafe place/, 'a key under the temp folder is not flagged');
    }
  });

  test('a key for the right project that cannot sign: passes the project checks, then exit 4 without leaving the machine', async () => {
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], {
      env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: keyOutsideProject(PROJECT) }),
    });
    assert.equal(result.code, 4, result.output);
    assert.match(result.stdout, /Project {3}demo-babli-admin \(LIVE project\)/);
    assert.match(result.stdout, /Using {5}fake-test-sa@demo-babli-admin\.iam\.gserviceaccount\.com/);
    assert.match(result.stderr, /refused the credentials|could not be used/);
    assert.doesNotMatch(result.output, new RegExp(FAKE_KEY_BODY));
  });

  test('GOOGLE_CLOUD_PROJECT naming another project: exit 3', async () => {
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], {
      env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: keyOutsideProject(PROJECT), GOOGLE_CLOUD_PROJECT: 'demo-somewhere-else' }),
    });
    assert.equal(result.code, 3);
    assert.match(result.stderr, /GOOGLE_CLOUD_PROJECT is set to "demo-somewhere-else"/);
  });

  test('gcloud user credentials without a confirmed project: exit 3', async () => {
    const dir = makeTempDir();
    tempDirs.push(dir);
    const userCredentials = writeFile(dir, 'adc.json', JSON.stringify({
      type: 'authorized_user', client_id: 'fake', client_secret: 'fake-secret-value', refresh_token: 'fake-refresh-value',
    }));
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], { env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: userCredentials }) });
    assert.equal(result.code, 3);
    assert.match(result.stderr, /not tied to one project/);
    assert.match(result.stderr, /\$env:GOOGLE_CLOUD_PROJECT = "demo-babli-admin"/);
    assert.doesNotMatch(result.output, /fake-secret-value|fake-refresh-value/);
  });

  test('a key stored inside the project folder (and D:\\ repository) is warned about', async () => {
    const dir = makeTempDirInsideProject();
    tempDirs.push(dir);
    const key = writeFile(dir, 'service-account-test.json', fakeServiceAccountJson('demo-other-project'));
    const result = await runCli(['--project', PROJECT, '--email', 'a@b.co', '--legacy'], { env: offlineEnv({ GOOGLE_APPLICATION_CREDENTIALS: key }) });
    assert.equal(result.code, 3, 'still refused: the key is from another project');
    assert.match(result.stderr, /WARNING: The credentials file .* is stored in an unsafe place/);
    assert.match(result.stderr, new RegExp(`inside the project folder ${projectRoot.replace(/[\\^$.*+?()[\]{}|]/g, '\\$&')}`));
    if (existsSync(path.join(path.parse(projectRoot).root, '.git'))) {
      assert.match(result.stderr, /inside the git working tree/);
    }
    assert.doesNotMatch(result.output, new RegExp(FAKE_KEY_BODY));
  });
});
