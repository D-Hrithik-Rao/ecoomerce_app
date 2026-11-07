import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { isValidProjectId, isValidUid, parseCliArgs } from '../../src/args.js';
import { CliError, ExitCode } from '../../src/errors.js';

function usageError(argv) {
  try {
    parseCliArgs(argv);
  } catch (error) {
    assert.ok(error instanceof CliError, `expected a CliError, got ${error}`);
    assert.equal(error.exitCode, ExitCode.USAGE);
    return error;
  }
  assert.fail(`expected a usage error for ${argv.join(' ')}`);
}

describe('parseCliArgs', () => {
  test('grant is the default command', () => {
    assert.deepEqual(parseCliArgs(['--project', 'hrecom-cf66a', '--email', 'You@Example.com', '--legacy']), {
      help: false,
      mode: 'grant',
      project: 'hrecom-cf66a',
      email: 'you@example.com',
      uid: null,
      dryRun: false,
      force: false,
      json: false,
      legacy: true,
      debug: false,
    });
  });

  test('accepts --name=value and every command', () => {
    assert.equal(parseCliArgs(['--project=demo-babli-admin', '--email=a@b.co', '--create', '--legacy']).mode, 'create');
    const revoke = parseCliArgs(['--project', 'demo-babli-admin', '--uid', 'abcDEF123', '--revoke', '--force', '--dry-run']);
    assert.equal(revoke.mode, 'revoke');
    assert.equal(revoke.uid, 'abcDEF123');
    assert.equal(revoke.force, true);
    assert.equal(revoke.dryRun, true);
    const list = parseCliArgs(['--project', 'demo-babli-admin', '--list', '--json']);
    assert.equal(list.mode, 'list');
    assert.equal(list.json, true);
  });

  test('grant and --create need --legacy (v1 ignores the claim and the root role)', () => {
    for (const argv of [['--email', 'a@b.co'], ['--email', 'a@b.co', '--create'], ['--uid', 'abc', '--dry-run']]) {
      try {
        parseCliArgs(['--project', 'hrecom-cf66a', ...argv]);
        assert.fail('expected a refusal');
      } catch (error) {
        assert.ok(error instanceof CliError);
        assert.equal(error.exitCode, ExitCode.REFUSED);
        assert.match(error.message, /would NOT become a business admin/);
        assert.match(error.hint, /licence key/);
      }
    }
    // --list and --revoke stay available without it.
    assert.equal(parseCliArgs(['--project', 'hrecom-cf66a', '--list']).mode, 'list');
    assert.equal(parseCliArgs(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--revoke']).mode, 'revoke');
  });

  test('--help and -h', () => {
    assert.deepEqual(parseCliArgs(['--help']), { help: true });
    assert.deepEqual(parseCliArgs(['-h']), { help: true });
  });

  test('--project is required and must be a project id', () => {
    assert.match(usageError(['--email', 'a@b.co']).message, /--project is required/);
    assert.match(usageError(['--project', 'HRECOM', '--email', 'a@b.co']).message, /not a valid project id/);
    assert.match(usageError(['--project', '--email', 'a@b.co']).message, /--project needs a value/);
  });

  test('exactly one target account for grant and revoke', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a']).message, /exactly one of --email or --uid/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--uid', 'abc']).message, /exactly one/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--revoke']).message, /exactly one/);
  });

  test('commands cannot be combined', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', '--revoke']).message, /only one/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--list', '--revoke']).message, /only one/);
  });

  test('option combinations that make no sense are refused', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a', '--list', '--email', 'a@b.co']).message, /leave out --email/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--list', '--dry-run']).message, /never changes anything/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--list', '--force']).message, /--force only works with --revoke/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--force']).message, /--force only works with --revoke/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--json']).message, /--json only works with --list/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--uid', 'abc', '--create']).message, /--create needs --email/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--create']).message, /--create needs --email/);
  });

  test('a password is never accepted as an argument, and never echoed back', () => {
    for (const argv of [
      ['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', '--password', 'Sup3r-Secret-Pass'],
      ['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', '--password=Sup3r-Secret-Pass'],
      ['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', '--pass', 'Sup3r-Secret-Pass'],
      ['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', '--admin-password=Sup3r-Secret-Pass'],
      ['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create', 'Sup3r-Secret-Pass'],
    ]) {
      const error = usageError(argv);
      assert.match(error.message, /Passwords are never accepted on the command line/);
      assert.doesNotMatch(`${error.message} ${error.hint ?? ''}`, /Sup3r-Secret-Pass/);
    }
  });

  test('unknown options are named without their value', () => {
    const error = usageError(['--project', 'hrecom-cf66a', '--emial=secret-value@x.co']);
    assert.match(error.message, /Unknown option --emial/);
    assert.doesNotMatch(error.message, /secret-value/);
  });

  test('boolean options do not take a value', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--create=yes']).message, /--create does not take a value/);
  });

  test('a value option given twice is refused', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a', '--project', 'demo-other-1', '--email', 'a@b.co']).message, /--project was given more than once/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--email=c@d.co']).message, /--email was given more than once/);
    assert.equal(parseCliArgs(['--project', 'hrecom-cf66a', '--email', 'a@b.co', '--dry-run', '--dry-run', '--legacy']).dryRun, true);
  });

  test('email and uid are validated', () => {
    assert.match(usageError(['--project', 'hrecom-cf66a', '--email', 'not-an-email']).message, /not a valid email/);
    assert.match(usageError(['--project', 'hrecom-cf66a', '--uid', 'a/b']).message, /--uid must be/);
  });
});

describe('validators', () => {
  test('project ids', () => {
    for (const ok of ['hrecom-cf66a', 'demo-babli-admin', 'abcdef']) assert.ok(isValidProjectId(ok), ok);
    for (const bad of ['', 'abc', 'Hrecom-cf66a', '1abcdef', 'abcdef-', 'a'.repeat(31), 'demo_babli']) {
      assert.ok(!isValidProjectId(bad), bad);
    }
  });

  test('uids', () => {
    for (const ok of ['abc', 'K3yJ9xQ2LmN8pR4sT6vW1yZ0aB5c', 'a'.repeat(128), 'user-1_x']) assert.ok(isValidUid(ok), ok);
    for (const bad of ['', 'a/b', 'a b', '.', '..', '__x__', 'a'.repeat(129)]) assert.ok(!isValidUid(bad), bad);
  });
});
