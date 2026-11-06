import assert from 'node:assert/strict';
import { existsSync, mkdirSync } from 'node:fs';
import path from 'node:path';
import { after, describe, test } from 'node:test';

import {
  describeCredentials,
  detectTarget,
  findGitWorkTree,
  inspectCredentials,
  isInside,
  isLoopbackHost,
  keyLocationProblems,
  projectFromEnv,
  readCredentialsFile,
  wellKnownAdcPath,
} from '../../src/environment.js';
import { CliError, ExitCode } from '../../src/errors.js';
import {
  FAKE_KEY_BODY,
  fakeServiceAccountJson,
  makeTempDir,
  projectRoot,
  removeDir,
  writeFile,
} from '../helpers.mjs';

const tempDirs = [];
function tempDir() {
  const dir = makeTempDir();
  tempDirs.push(dir);
  return dir;
}
after(() => tempDirs.forEach(removeDir));

function expectCliError(fn, exitCode) {
  try {
    fn();
  } catch (error) {
    assert.ok(error instanceof CliError, `expected CliError, got ${error}`);
    assert.equal(error.exitCode, exitCode);
    return error;
  }
  assert.fail('expected an error');
}

describe('detectTarget', () => {
  test('no emulator variables: live project', () => {
    assert.deepEqual(detectTarget({}), { emulator: false });
    assert.deepEqual(detectTarget({ FIREBASE_AUTH_EMULATOR_HOST: '  ', FIRESTORE_EMULATOR_HOST: '' }), { emulator: false });
  });

  test('both variables: emulators', () => {
    assert.deepEqual(
      detectTarget({ FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9499', FIRESTORE_EMULATOR_HOST: 'localhost:8480' }),
      { emulator: true, authHost: '127.0.0.1:9499', firestoreHost: 'localhost:8480', loopback: true },
    );
    assert.equal(detectTarget({ FIREBASE_AUTH_EMULATOR_HOST: '10.0.0.5:9099', FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080' }).loopback, false);
  });

  test('only one variable is refused (half the writes would go live)', () => {
    const error = expectCliError(() => detectTarget({ FIRESTORE_EMULATOR_HOST: '127.0.0.1:8480' }), ExitCode.USAGE);
    assert.match(error.message, /FIRESTORE_EMULATOR_HOST is set but FIREBASE_AUTH_EMULATOR_HOST is not/);
    expectCliError(() => detectTarget({ FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9499' }), ExitCode.USAGE);
  });

  test('isLoopbackHost', () => {
    for (const ok of ['127.0.0.1:9099', 'localhost:1', '[::1]:9099', '127.1.2.3', 'http://127.0.0.1:8080']) assert.ok(isLoopbackHost(ok), ok);
    for (const bad of ['10.0.0.1:9099', 'example.com:9099', '', '0.0.0.0:9099', 'localhost.example.com:1']) assert.ok(!isLoopbackHost(bad), bad);
  });
});

describe('projectFromEnv', () => {
  test('unset, set, agreeing and disagreeing variables', () => {
    assert.equal(projectFromEnv({}), null);
    assert.deepEqual(projectFromEnv({ GCLOUD_PROJECT: 'demo-x1y2z3' }), { name: 'GCLOUD_PROJECT', value: 'demo-x1y2z3' });
    assert.deepEqual(projectFromEnv({ GOOGLE_CLOUD_PROJECT: 'abcdef', GCLOUD_PROJECT: 'abcdef' }), { name: 'GOOGLE_CLOUD_PROJECT', value: 'abcdef' });
    const error = expectCliError(() => projectFromEnv({ GOOGLE_CLOUD_PROJECT: 'abcdef', GCLOUD_PROJECT: 'ghijkl' }), ExitCode.WRONG_PROJECT);
    assert.match(error.message, /different projects/);
  });
});

describe('credentials', () => {
  test('service-account key: project and principal, never the key', () => {
    const description = describeCredentials(JSON.parse(fakeServiceAccountJson('demo-other-project')));
    assert.deepEqual(description, {
      type: 'service_account',
      projectId: 'demo-other-project',
      principal: 'fake-test-sa@demo-other-project.iam.gserviceaccount.com',
      quotaProjectId: null,
    });
    assert.doesNotMatch(JSON.stringify(description), new RegExp(FAKE_KEY_BODY));
  });

  test('incomplete or unknown files are refused', () => {
    expectCliError(() => describeCredentials({ type: 'service_account', project_id: 'abcdef' }), ExitCode.CREDENTIALS);
    expectCliError(() => describeCredentials({ type: 'something_else' }), ExitCode.CREDENTIALS);
    expectCliError(() => describeCredentials([]), ExitCode.CREDENTIALS);
    expectCliError(() => describeCredentials(null), ExitCode.CREDENTIALS);
  });

  test('gcloud user credentials are not tied to a project', () => {
    assert.deepEqual(describeCredentials({ type: 'authorized_user', client_id: 'x', client_secret: 'y', refresh_token: 'z', quota_project_id: 'abcdef' }), {
      type: 'authorized_user',
      projectId: null,
      principal: 'your Google account (gcloud application-default login)',
      quotaProjectId: 'abcdef',
    });
    const impersonated = describeCredentials({
      type: 'impersonated_service_account',
      service_account_impersonation_url: 'https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/admin-tool@abcdef.iam.gserviceaccount.com:generateAccessToken',
    });
    assert.equal(impersonated.principal, 'admin-tool@abcdef.iam.gserviceaccount.com');
    assert.equal(impersonated.projectId, null);
  });

  test('readCredentialsFile: valid file, BOM, missing file, folder', () => {
    const dir = tempDir();
    const keyPath = writeFile(dir, 'service-account-test.json', `\uFEFF${fakeServiceAccountJson('demo-other-project')}`);
    assert.equal(readCredentialsFile(keyPath).projectId, 'demo-other-project');
    assert.match(expectCliError(() => readCredentialsFile(path.join(dir, 'missing.json')), ExitCode.CREDENTIALS).message, /was not found/);
    assert.match(expectCliError(() => readCredentialsFile(dir), ExitCode.CREDENTIALS).message, /is a folder/);
  });

  test('a malformed key file is refused without quoting its content', () => {
    const dir = tempDir();
    const broken = `{"type": "service_account", "private_key": "-----BEGIN PRIVATE KEY-----\\n${FAKE_KEY_BODY}`;
    const error = expectCliError(() => readCredentialsFile(writeFile(dir, 'service-account-broken.json', broken)), ExitCode.CREDENTIALS);
    assert.match(error.message, /is not valid JSON/);
    assert.doesNotMatch(`${error.message} ${error.hint}`, new RegExp(FAKE_KEY_BODY));
    assert.doesNotMatch(`${error.message} ${error.hint}`, /PRIVATE KEY/);
  });

  test('inspectCredentials: GOOGLE_APPLICATION_CREDENTIALS, gcloud ADC file, nothing', () => {
    const dir = tempDir();
    const keyPath = writeFile(dir, 'service-account-test.json', fakeServiceAccountJson('demo-other-project'));
    const fromEnv = inspectCredentials({ GOOGLE_APPLICATION_CREDENTIALS: keyPath, APPDATA: dir });
    assert.equal(fromEnv.source, 'GOOGLE_APPLICATION_CREDENTIALS');
    assert.equal(fromEnv.path, path.resolve(keyPath));
    assert.equal(fromEnv.projectId, 'demo-other-project');

    const gcloudDir = path.join(dir, 'gcloud');
    mkdirSync(gcloudDir);
    writeFile(gcloudDir, 'application_default_credentials.json', JSON.stringify({ type: 'authorized_user', client_id: 'x', client_secret: 'y', refresh_token: 'z' }));
    const adc = inspectCredentials({ APPDATA: dir }, { platform: 'win32' });
    assert.equal(adc.source, 'gcloud application-default login');
    assert.equal(adc.type, 'authorized_user');

    const empty = tempDir();
    const error = expectCliError(() => inspectCredentials({ APPDATA: empty }, { platform: 'win32' }), ExitCode.CREDENTIALS);
    assert.match(error.message, /No credentials found/);
  });

  test('wellKnownAdcPath', () => {
    assert.equal(wellKnownAdcPath({ APPDATA: 'C:\\Users\\me\\AppData\\Roaming' }, { platform: 'win32' }),
      path.join('C:\\Users\\me\\AppData\\Roaming', 'gcloud', 'application_default_credentials.json'));
    assert.equal(wellKnownAdcPath({ CLOUDSDK_CONFIG: '/cfg' }, { platform: 'linux' }), path.join('/cfg', 'application_default_credentials.json'));
    assert.equal(wellKnownAdcPath({ HOME: '/home/me' }, { platform: 'linux' }),
      path.join('/home/me', '.config', 'gcloud', 'application_default_credentials.json'));
    assert.equal(wellKnownAdcPath({}, { platform: 'win32' }), null);
    assert.equal(wellKnownAdcPath({}, { platform: 'linux' }), null);
  });
});

describe('key file location', () => {
  test('isInside', () => {
    assert.ok(isInside(path.join(projectRoot, 'a', 'b.json'), projectRoot));
    assert.ok(isInside(projectRoot, projectRoot));
    assert.ok(!isInside(path.dirname(projectRoot), projectRoot));
    assert.ok(!isInside(`${projectRoot}-other${path.sep}k.json`, projectRoot));
    if (process.platform === 'win32') {
      assert.ok(isInside('d:\\Projects\\APP\\key.json', 'D:\\projects\\app'), 'Windows paths compare case-insensitively');
      assert.ok(!isInside('C:\\Users\\me\\key.json', 'D:\\'), 'other drive');
    }
  });

  test('findGitWorkTree walks up to the closest .git', () => {
    const dir = tempDir();
    const repo = path.join(dir, 'repo');
    mkdirSync(path.join(repo, '.git'), { recursive: true });
    mkdirSync(path.join(repo, 'deep', 'er'), { recursive: true });
    assert.equal(findGitWorkTree(path.join(repo, 'deep', 'er')), repo);
    assert.equal(findGitWorkTree(dir, (p) => existsSync(p) && p.startsWith(repo)), null);
  });

  test('a key inside the project folder or any git working tree is reported', () => {
    const exists = (p) => p === path.join(path.parse(projectRoot).root, '.git');
    const insideProject = keyLocationProblems(path.join(projectRoot, 'tool', 'admin', 'service-account.json'), { projectRoot, exists });
    assert.equal(insideProject.problems.length, 2);
    assert.match(insideProject.problems[0], /inside the project folder/);
    assert.match(insideProject.problems[1], /inside the git working tree/);

    // A drive-root repository (D:\ on the store owner's machine): any key on that drive is reported.
    const driveRoot = path.parse(projectRoot).root;
    const elsewhereOnDrive = keyLocationProblems(path.join(driveRoot, 'keys', 'service-account.json'), { projectRoot, exists });
    assert.deepEqual(elsewhereOnDrive.problems, [`it is inside the git working tree ${driveRoot} (a "git add" there would pick it up)`]);
    assert.equal(elsewhereOnDrive.gitRoot, driveRoot);

    const safe = keyLocationProblems(path.join(tempDir(), 'service-account.json'), { projectRoot, exists: () => false });
    assert.deepEqual(safe.problems, []);
  });

  test('on this machine a path anywhere under the repository root is reported (real file system)', { skip: !existsSync(path.join(path.parse(projectRoot).root, '.git')) && 'no .git at the drive root here' }, () => {
    const driveRoot = path.parse(projectRoot).root;
    const result = keyLocationProblems(path.join(driveRoot, 'no-such-folder-set-admin-test', 'key.json'), { projectRoot });
    assert.equal(result.gitRoot, driveRoot);
    assert.equal(result.problems.length, 1);
  });

  test('a key under the temp folder is not reported (real file system)', () => {
    const result = keyLocationProblems(path.join(tempDir(), 'service-account.json'), { projectRoot });
    assert.deepEqual(result.problems, [], `unexpected: ${result.problems.join('; ')}`);
  });
});
