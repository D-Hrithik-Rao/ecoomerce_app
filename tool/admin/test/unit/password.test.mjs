import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { createIo } from '../../src/cli.js';
import { CliError, ExitCode, redact } from '../../src/errors.js';
import {
  MIN_PASSWORD_LENGTH,
  TEST_PASSWORD_ENV,
  obtainPassword,
  passwordProblem,
  promptHidden,
  testPasswordAllowed,
} from '../../src/password.js';
import { FakeTTY, captureStream } from '../helpers.mjs';

const EMULATOR = { emulator: true, authHost: '127.0.0.1:9499', firestoreHost: '127.0.0.1:8480', loopback: true };

async function expectPasswordError(promise, pattern) {
  await assert.rejects(promise, (error) => {
    assert.ok(error instanceof CliError, `expected CliError, got ${error}`);
    assert.equal(error.exitCode, ExitCode.PASSWORD);
    if (pattern) assert.match(error.message, pattern);
    return true;
  });
}

describe('passwordProblem', () => {
  test('length, spaces and the email address', () => {
    assert.equal(passwordProblem('x'.repeat(MIN_PASSWORD_LENGTH), 'a@b.co'), null);
    assert.match(passwordProblem('x'.repeat(MIN_PASSWORD_LENGTH - 1), 'a@b.co'), /at least 12 characters/);
    assert.match(passwordProblem(' '.repeat(20), 'a@b.co'), /only spaces/);
    assert.match(passwordProblem('Long.Name@Example.com', 'long.name@example.com'), /email address/);
    assert.match(passwordProblem('x'.repeat(4097), 'a@b.co'), /at most 4096/);
    // Counted in characters, not UTF-16 units.
    assert.match(passwordProblem('\u{1F511}'.repeat(11), 'a@b.co'), /at least 12/);
  });
});

describe('testPasswordAllowed', () => {
  test('only loopback emulators with a demo- project id', () => {
    assert.equal(testPasswordAllowed(EMULATOR, 'demo-babli-admin'), true);
    assert.equal(testPasswordAllowed(EMULATOR, 'hrecom-cf66a'), false);
    assert.equal(testPasswordAllowed({ ...EMULATOR, loopback: false }, 'demo-babli-admin'), false);
    assert.equal(testPasswordAllowed({ emulator: false }, 'demo-babli-admin'), false);
  });
});

describe('promptHidden', () => {
  test('reads a line without echoing it; backspace and arrow keys work', async () => {
    const input = new FakeTTY(['Secret-Passx\u007f\u001b[Dword-1\r']);
    const output = captureStream();
    const value = await promptHidden('Password: ', { input, output });
    assert.equal(value, 'Secret-Password-1');
    assert.equal(output.text(), 'Password: \n', 'only the question and a newline are written');
    assert.deepEqual(input.rawModes, [true, false], 'raw mode is switched on and restored');
  });

  test('Ctrl+U clears, Ctrl+C cancels, Ctrl+D on an empty line cancels', async () => {
    assert.equal(await promptHidden('? ', { input: new FakeTTY(['wrong\u0015right-one\n']), output: captureStream() }), 'right-one');
    await expectPasswordError(promptHidden('? ', { input: new FakeTTY(['abc\u0003']), output: captureStream() }), /cancelled/);
    await expectPasswordError(promptHidden('? ', { input: new FakeTTY(['\u0004']), output: captureStream() }), /cancelled/);
  });

  test('input that ends early cancels', async () => {
    const input = new FakeTTY(['partial']);
    const promise = promptHidden('? ', { input, output: captureStream() });
    setImmediate(() => setImmediate(() => input.end()));
    await expectPasswordError(promise, /cancelled/);
  });

  test('refuses a stream that is not a terminal', async () => {
    const notATerminal = new FakeTTY([]);
    notATerminal.isTTY = false;
    await expectPasswordError(promptHidden('? ', { input: notATerminal, output: captureStream() }), /not an interactive terminal/);
  });
});

describe('obtainPassword', () => {
  function setup(chunks, env = {}, target = EMULATOR, project = 'demo-babli-admin') {
    const stdout = captureStream();
    const stderr = captureStream();
    const input = new FakeTTY(chunks);
    const io = createIo(stdout, stderr);
    const run = () => obtainPassword({ email: 'new.admin@example.com', env, target, project, input, output: stderr, io });
    return { run, stdout, stderr, input };
  }

  test('typed twice with hidden input', async () => {
    const { run, stderr, stdout } = setup(['Typed-Password-2026\r', 'Typed-Password-2026\r']);
    assert.equal(await run(), 'Typed-Password-2026');
    assert.doesNotMatch(stderr.text() + stdout.text(), /Typed-Password-2026/);
    assert.match(stderr.text(), /Type the same password again/);
    assert.equal(redact('Typed-Password-2026'), '[redacted]', 'the accepted password is masked in all later output');
  });

  test('a short password and a mismatch are retried', async () => {
    const { run, stderr } = setup(['short\r', 'Mismatch-Pass-1111\r', 'Mismatch-Pass-2222\r', 'Second-Try-Pass-3333\r', 'Second-Try-Pass-3333\r']);
    assert.equal(await run(), 'Second-Try-Pass-3333');
    assert.match(stderr.text(), /at least 12 characters/);
    assert.match(stderr.text(), /did not match/);
  });

  test('gives up after three failed attempts', async () => {
    const { run } = setup(['short\r', 'short2\r', 'short3\r']);
    await expectPasswordError(run(), /after 3 attempts/);
  });

  test(`${TEST_PASSWORD_ENV} is used with local emulators and a demo- project`, async () => {
    const { run, stdout, input } = setup([], { [TEST_PASSWORD_ENV]: 'Env-Test-Password-99' });
    assert.equal(await run(), 'Env-Test-Password-99');
    assert.match(stdout.text(), /Using the test password/);
    assert.doesNotMatch(stdout.text(), /Env-Test-Password-99/);
    assert.deepEqual(input.rawModes, [], 'no prompt');
  });

  test(`a too short ${TEST_PASSWORD_ENV} is refused`, async () => {
    const { run } = setup([], { [TEST_PASSWORD_ENV]: 'too-short' });
    await expectPasswordError(run(), /at least 12 characters/);
  });

  test(`${TEST_PASSWORD_ENV} is ignored for a live project or a non-demo id`, async () => {
    for (const [target, project] of [[{ emulator: false }, 'hrecom-cf66a'], [EMULATOR, 'hrecom-cf66a'], [{ ...EMULATOR, loopback: false }, 'demo-babli-admin']]) {
      // With a terminal it falls back to the hidden prompt...
      const typed = setup(['Prompted-Password-77\r', 'Prompted-Password-77\r'], { [TEST_PASSWORD_ENV]: 'Ignored-Env-Password-1' }, target, project);
      assert.equal(await typed.run(), 'Prompted-Password-77');
      assert.match(typed.stderr.text(), /SET_ADMIN_TEST_PASSWORD is ignored/);
      assert.doesNotMatch(typed.stderr.text() + typed.stdout.text(), /Ignored-Env-Password-1/);
      // ...and without one it refuses.
      const noTerminal = setup([], { [TEST_PASSWORD_ENV]: 'Ignored-Env-Password-1' }, target, project);
      noTerminal.input.isTTY = false;
      await expectPasswordError(noTerminal.run(), /not an interactive terminal/);
    }
  });
});
