import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { CliError, ExitCode, classifyError, redact, registerSecret } from '../../src/errors.js';
import { FAKE_KEY_BODY, fakeServiceAccountJson } from '../helpers.mjs';

describe('redact', () => {
  test('private keys, also cut off or inside JSON', () => {
    const pem = `-----BEGIN PRIVATE KEY-----\n${FAKE_KEY_BODY}\n-----END PRIVATE KEY-----`;
    assert.equal(redact(`key: ${pem} end`), 'key: [redacted private key] end');
    assert.doesNotMatch(redact(`cut: -----BEGIN RSA PRIVATE KEY-----\n${FAKE_KEY_BODY}`), new RegExp(FAKE_KEY_BODY));
    const json = redact(fakeServiceAccountJson('demo-other-project'));
    assert.doesNotMatch(json, new RegExp(FAKE_KEY_BODY));
    assert.match(json, /"private_key": "\[redacted\]"/);
    assert.match(json, /"private_key_id": "\[redacted\]"/);
    assert.match(json, /demo-other-project/, 'non-secret fields stay readable');
  });

  test('tokens', () => {
    assert.equal(redact('token ya29.a0AfB_byC-xyz.123 used'), 'token [redacted access token] used');
    assert.equal(redact('refresh 1//0gAbCdEfGhIjKlMnOpQrStUvWxYz end'), 'refresh [redacted refresh token] end');
    assert.equal(redact('jwt eyJhbGciOiJub25lIn0.eyJhZG1pbiI6dHJ1ZX0. end'), 'jwt [redacted token] end');
    assert.equal(redact('Authorization: Bearer abcdefghijklmnop'), 'Authorization: Bearer [redacted]');
    assert.equal(redact('{"refresh_token":"abc","client_secret":"def"}'), '{"refresh_token":"[redacted]","client_secret":"[redacted]"}');
  });

  test('registered secrets are masked everywhere', () => {
    registerSecret('Registered-Secret-Value-1');
    assert.equal(redact('the value Registered-Secret-Value-1 was here'), 'the value [redacted] was here');
  });

  test('ordinary text is unchanged', () => {
    const text = 'Done: owner@example.com is now an admin of hrecom-cf66a (uid K3yJ9xQ2LmN8pR4sT6vW1yZ0aB5c).';
    assert.equal(redact(text), text);
  });
});

describe('classifyError', () => {
  const context = { project: 'hrecom-cf66a', emulator: false };

  test('CliErrors pass through', () => {
    const error = new CliError(ExitCode.REFUSED, 'no');
    assert.equal(classifyError(error, context), error);
  });

  test('Firebase Auth error codes', () => {
    const cases = [
      ['auth/user-not-found', ExitCode.USER_NOT_FOUND],
      ['auth/insufficient-permission', ExitCode.CREDENTIALS],
      ['auth/invalid-credential', ExitCode.CREDENTIALS],
      ['app/invalid-credential', ExitCode.CREDENTIALS],
      ['auth/project-not-found', ExitCode.WRONG_PROJECT],
      ['auth/configuration-not-found', ExitCode.WRONG_PROJECT],
      ['auth/email-already-exists', ExitCode.REFUSED],
      ['auth/invalid-password', ExitCode.PASSWORD],
      ['auth/claims-too-large', ExitCode.REFUSED],
      ['app/network-error', ExitCode.UNREACHABLE],
    ];
    for (const [code, exitCode] of cases) {
      const error = Object.assign(new Error(`failure ${code}`), { code });
      assert.equal(classifyError(error, context).exitCode, exitCode, code);
    }
  });

  test('Firestore gRPC codes', () => {
    const permission = classifyError(Object.assign(new Error('7 PERMISSION_DENIED: Missing or insufficient permissions.'), { code: 7 }), context);
    assert.equal(permission.exitCode, ExitCode.CREDENTIALS);
    assert.match(permission.hint, /GOOGLE_APPLICATION_CREDENTIALS/);
    const disabled = classifyError(Object.assign(new Error('7 PERMISSION_DENIED: Cloud Firestore API has not been used in project hrecom-cf66a before or it is disabled.'), { code: 7 }), context);
    assert.match(disabled.hint, /Create the Cloud Firestore database/);
    assert.equal(classifyError(Object.assign(new Error('5 NOT_FOUND: database'), { code: 5 }), context).exitCode, ExitCode.WRONG_PROJECT);
    assert.equal(classifyError(Object.assign(new Error('14 UNAVAILABLE'), { code: 14 }), context).exitCode, ExitCode.UNREACHABLE);
  });

  test('network failures name the emulators when they are the target', () => {
    const refused = Object.assign(new Error('connect ECONNREFUSED 127.0.0.1:9499'), { code: 'ECONNREFUSED' });
    const error = classifyError(refused, { project: 'demo-babli-admin', emulator: true, emulatorHosts: 'Auth 127.0.0.1:9499, Firestore 127.0.0.1:8480' });
    assert.equal(error.exitCode, ExitCode.UNREACHABLE);
    assert.match(error.message, /Firebase emulators \(Auth 127\.0\.0\.1:9499/);
    const wrapped = new Error('fetch failed', { cause: Object.assign(new Error('getaddrinfo ENOTFOUND'), { code: 'ENOTFOUND' }) });
    assert.equal(classifyError(wrapped, context).exitCode, ExitCode.UNREACHABLE);
  });

  test('credential loading problems and unknown errors', () => {
    assert.equal(classifyError(new Error('Could not load the default credentials.'), context).exitCode, ExitCode.CREDENTIALS);
    assert.equal(classifyError(new Error('invalid_grant: Invalid JWT Signature.'), context).exitCode, ExitCode.CREDENTIALS);
    const quota = classifyError(new Error('Your application is authenticating by using local Application Default Credentials. The identitytoolkit.googleapis.com API requires a quota project, which is not set by default.'), context);
    assert.equal(quota.exitCode, ExitCode.CREDENTIALS);
    assert.match(quota.hint, /set-quota-project hrecom-cf66a/);
    assert.equal(classifyError(new Error('boom'), context).exitCode, ExitCode.UNEXPECTED);
  });

  test('messages are redacted', () => {
    const error = classifyError(new Error(`bad key -----BEGIN PRIVATE KEY-----\n${FAKE_KEY_BODY}`), context);
    assert.doesNotMatch(error.message, new RegExp(FAKE_KEY_BODY));
  });
});
