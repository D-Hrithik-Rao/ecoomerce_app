// Password entry for --create: hidden typing in a terminal, typed twice.
// A password is never accepted from arguments, files or pipes. The only other
// source is SET_ADMIN_TEST_PASSWORD, which is honoured exclusively by local
// emulators with a demo- project id (for the automated tests).

import { CliError, ExitCode, registerSecret } from './errors.js';

export const MIN_PASSWORD_LENGTH = 12;
/** Firebase Authentication accepts passwords up to 4096 characters. */
export const MAX_PASSWORD_LENGTH = 4096;
export const MAX_ATTEMPTS = 3;
export const TEST_PASSWORD_ENV = 'SET_ADMIN_TEST_PASSWORD';

/** Why a password is not acceptable, or null when it is. Never includes the password or its length. */
export function passwordProblem(password, email) {
  const length = Array.from(password).length;
  if (length < MIN_PASSWORD_LENGTH) return `The password must be at least ${MIN_PASSWORD_LENGTH} characters long.`;
  if (length > MAX_PASSWORD_LENGTH) return `The password must be at most ${MAX_PASSWORD_LENGTH} characters long.`;
  if (password.trim() === '') return 'The password cannot be only spaces.';
  if (email && password.trim().toLowerCase() === email.trim().toLowerCase()) return 'Do not use the email address as the password.';
  return null;
}

/** SET_ADMIN_TEST_PASSWORD is honoured only with loopback emulators and a demo- project id. */
export function testPasswordAllowed(target, project) {
  return Boolean(target?.emulator && target.loopback && typeof project === 'string' && project.startsWith('demo-'));
}

function noTerminalError() {
  return new CliError(ExitCode.PASSWORD,
    '--create asks for the password with hidden typing, but this is not an interactive terminal. Nothing was created.',
    { hint: 'Run it in PowerShell or Windows Terminal (in Git Bash: winpty node set-admin.js ...). '
      + 'Passwords are never read from arguments, files or pipes.' });
}

function cancelledError() {
  return new CliError(ExitCode.PASSWORD, 'Password entry cancelled. Nothing was created.');
}

/**
 * Reads one line from a terminal in raw mode without echoing it. Backspace
 * and Ctrl+U edit, Enter finishes, Ctrl+C (or Ctrl+D on an empty line)
 * cancels; arrow keys and other escape sequences are ignored.
 * @param {string} question shown before the input (written to [output])
 * @param {{input: NodeJS.ReadStream, output: NodeJS.WritableStream}} streams
 * @returns {Promise<string>}
 */
export function promptHidden(question, { input, output }) {
  return new Promise((resolve, reject) => {
    if (!input?.isTTY || typeof input.setRawMode !== 'function') {
      reject(noTerminalError());
      return;
    }
    const wasRaw = Boolean(input.isRaw);
    let value = '';
    let escape = 0; // 0: normal, 1: after ESC, 2: inside an escape sequence

    const finish = (error) => {
      input.removeListener('data', onData);
      input.removeListener('end', onEnd);
      try {
        input.setRawMode(wasRaw);
      } catch {
        // The terminal is gone; nothing to restore.
      }
      input.pause();
      output.write('\n');
      if (error) {
        value = '';
        reject(error);
      } else {
        resolve(value);
      }
    };
    const onEnd = () => finish(cancelledError());
    const onData = (chunk) => {
      const text = typeof chunk === 'string' ? chunk : chunk.toString('utf8');
      for (const ch of text) {
        if (escape === 1) {
          escape = ch === '[' || ch === 'O' ? 2 : 0;
          continue;
        }
        if (escape === 2) {
          if (ch >= '@' && ch <= '~') escape = 0;
          continue;
        }
        switch (ch) {
          case '\r':
          case '\n':
            finish();
            return;
          case '\u0003': // Ctrl+C
            finish(cancelledError());
            return;
          case '\u0004': // Ctrl+D
            if (value === '') {
              finish(cancelledError());
              return;
            }
            break;
          case '\u007f': // Backspace (most terminals)
          case '\b': // Backspace (some Windows consoles)
            value = Array.from(value).slice(0, -1).join('');
            break;
          case '\u0015': // Ctrl+U: clear the line
            value = '';
            break;
          case '\u001b': // ESC: start of an arrow key or other escape sequence
            escape = 1;
            break;
          default:
            if (ch >= ' ') value += ch;
        }
      }
    };

    output.write(question);
    if (typeof input.setEncoding === 'function') input.setEncoding('utf8');
    input.setRawMode(true);
    input.on('data', onData);
    input.on('end', onEnd);
    input.resume();
  });
}

/**
 * The password for a new account: SET_ADMIN_TEST_PASSWORD when the target is
 * a local emulator with a demo- project, otherwise typed twice with hidden
 * input. The accepted password is registered for redaction.
 * @param {{email: string, env: Record<string, string|undefined>, target: object, project: string,
 *   input: NodeJS.ReadStream, output: NodeJS.WritableStream, io: object}} options
 */
export async function obtainPassword({ email, env, target, project, input, output, io }) {
  const testPassword = env[TEST_PASSWORD_ENV];
  if (typeof testPassword === 'string' && testPassword !== '') {
    registerSecret(testPassword);
    if (testPasswordAllowed(target, project)) {
      io.info(`Using the test password from ${TEST_PASSWORD_ENV} (accepted only by local emulators with a demo- project).`);
      const problem = passwordProblem(testPassword, email);
      if (problem) throw new CliError(ExitCode.PASSWORD, `${problem} Nothing was created.`);
      return testPassword;
    }
    io.warn(`${TEST_PASSWORD_ENV} is ignored: it is only accepted by local emulators with a demo- project id.`);
  }

  if (!input?.isTTY || typeof input.setRawMode !== 'function') throw noTerminalError();

  for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt += 1) {
    const first = await promptHidden(
      `Password for the new admin account ${email} (at least ${MIN_PASSWORD_LENGTH} characters, typing is hidden): `,
      { input, output });
    const problem = passwordProblem(first, email);
    if (problem) {
      io.error(problem);
      continue;
    }
    const second = await promptHidden('Type the same password again: ', { input, output });
    if (second !== first) {
      io.error('The two passwords did not match.');
      continue;
    }
    registerSecret(first);
    return first;
  }
  throw new CliError(ExitCode.PASSWORD, `No password was set after ${MAX_ATTEMPTS} attempts. Nothing was created.`);
}
