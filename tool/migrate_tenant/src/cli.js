// Entry logic of migrate.js. Uses tool/admin's session set-up, so the
// project guard, credentials checks, emulator detection, redaction and exit
// codes are exactly the same as in the admin tool.

import { createIo, executeCommand, printBanner, reportError } from '../../admin/src/cli.js';
import { CliError, ExitCode } from '../../admin/src/errors.js';
import { USAGE_TEXT, parseMigrateArgs } from './args.js';
import { runMigrate } from './migrate.js';
import { runPurge } from './purge.js';

/**
 * @param {{argv: string[], env: object, stdout: NodeJS.WritableStream, stderr: NodeJS.WritableStream,
 *   projectRoot: string, now?: Date}} options
 */
export async function main({ argv, env, stdout, stderr, projectRoot, now }) {
  let args;
  try {
    args = parseMigrateArgs(argv);
  } catch (error) {
    reportError(createIo(stdout, stderr), error instanceof CliError ? error : new CliError(ExitCode.USAGE, 'Could not read the arguments.'), { debug: false });
    return error instanceof CliError ? error.exitCode : ExitCode.USAGE;
  }
  if (args.help) {
    createIo(stdout, stderr).data(USAGE_TEXT);
    return ExitCode.OK;
  }
  const io = createIo(stdout, stderr);
  return executeCommand({
    args, env, io, projectRoot,
    run: async (session) => {
      const title = args.command === 'purge-legacy' ? 'delete the old single-store data' : 'migrate Babli into Businesses/babli';
      printBanner(session, args, `Babli migration tool: ${title}`);
      if (args.command === 'purge-legacy') await runPurge(session, args, { projectRoot, now: now ?? new Date() });
      else await runMigrate(session, args, { projectRoot, now: now ?? new Date() });
    },
  });
}
