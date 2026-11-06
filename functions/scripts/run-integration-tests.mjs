// Runs the integration tests against the local Firebase emulators (Auth,
// Firestore, Functions) and shuts the emulators down again
// (firebase emulators:exec). Never touches a real Firebase project.
//
// Usage, from the functions folder:
//   npm install                  once
//   npm run test:integration     build, start the emulators, run test/integration, stop
//   npm run serve                build and keep the same emulators running (Ctrl+C stops them)
//
// Options:
//   --serve        emulators:start instead of emulators:exec (no tests)
//   --cli <path>   use another firebase-tools entry point (lib/bin/firebase.js)
//
// Details:
// - firebase-tools comes from this folder's devDependencies (14.27.0): the
//   newest CLI whose emulators still run on Java 17 (it only warns below
//   Java 21; 15.x refuses) and the first line that supports
//   firebase-functions v7 in the Functions emulator (13.x calls the removed
//   functions.config() and every function crashes).
// - firebase.emulators-test.json uses its own ports (Auth 9399, Firestore
//   8380, Functions 5301, hub 4430, ...) so it does not clash with the project
//   firebase.json emulators, the rules tests (firebase_tests) or a local web
//   server on 8080. The Firestore emulator starts without rules (open); the
//   tests use the Admin SDK and load ../firestore.rules themselves when they
//   check a customer write.
// - The project id must start with "demo-": the CLI then never contacts a
//   real project and needs no login.
// - On Windows `java` is often Oracle's javapath launcher, which starts the
//   real JVM as a separate process; stopping the launcher would leave the
//   emulator running. The real JDK bin folder is put first on PATH, and any
//   emulator JVM or functions worker this run leaves behind is stopped.
//
// Environment overrides:
//   FUNCTIONS_TEST_PROJECT   demo- project id (default demo-babli-functions)
//   JAVA_TOOL_OPTIONS        JVM options for the Firestore emulator (default -Xmx512m)

import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const pkgDir = path.resolve(here, '..');
const configFile = path.join(pkgDir, 'firebase.emulators-test.json');
const config = JSON.parse(readFileSync(configFile, 'utf8'));

const args = process.argv.slice(2);
const serve = args.includes('--serve');
const cliIndex = args.indexOf('--cli');
const firebaseBin = cliIndex >= 0
  ? path.resolve(args[cliIndex + 1] ?? '')
  : path.join(pkgDir, 'node_modules', 'firebase-tools', 'lib', 'bin', 'firebase.js');

const projectId = process.env.FUNCTIONS_TEST_PROJECT || 'demo-babli-functions';
if (!projectId.startsWith('demo-')) {
  console.error(`FUNCTIONS_TEST_PROJECT must start with "demo-" (got "${projectId}").`);
  process.exit(2);
}

function fail(message) {
  console.error(message);
  process.exit(2);
}

if (!existsSync(firebaseBin)) fail(`Missing ${firebaseBin}. Run "npm install" in ${pkgDir} first.`);
if (!existsSync(path.join(pkgDir, 'lib', 'index.js'))) fail('Missing lib/index.js. Run "npm run build" first.');

const integrationDir = path.join(pkgDir, 'test', '.build', 'test', 'integration');
const testFiles = existsSync(integrationDir)
  ? readdirSync(integrationDir).filter((name) => name.endsWith('.test.js')).sort()
    .map((name) => path.join('test', '.build', 'test', 'integration', name))
  : [];
if (!serve && testFiles.length === 0) fail('No compiled integration tests. Run "npm run build:test" first.');

/** Folder of the real java executable (not a launcher stub), if it can be found. */
function realJavaBinDir() {
  const exe = process.platform === 'win32' ? 'java.exe' : 'java';
  const candidates = [];
  const probe = spawnSync('java', ['-XshowSettings:properties', '-version'], { encoding: 'utf8' });
  const match = /java\.home = (.+)/.exec(`${probe.stderr ?? ''}${probe.stdout ?? ''}`);
  if (match) candidates.push(path.join(match[1].trim(), 'bin'));
  if (process.env.JAVA_HOME) candidates.push(path.join(process.env.JAVA_HOME, 'bin'));
  return candidates.find((dir) => existsSync(path.join(dir, exe)));
}

/** Emulator JVMs and functions workers of this run that are still alive (Windows only). */
function leftoverProcesses(cliPid) {
  if (process.platform !== 'win32' || !cliPid) return [];
  const script = "Get-CimInstance Win32_Process -Filter \"Name='java.exe' OR Name='node.exe'\" | " +
    'Select-Object ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json -Compress';
  const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], { encoding: 'utf8' });
  if (result.status !== 0 || !result.stdout.trim()) return [];
  let processes = JSON.parse(result.stdout);
  if (!Array.isArray(processes)) processes = [processes];
  const firestorePort = `--port ${config.emulators.firestore.port}`;
  const ourDir = pkgDir.toLowerCase();
  return processes.filter((p) => {
    const cmd = p.CommandLine || '';
    if (p.Name === 'java.exe') {
      return cmd.includes('cloud-firestore-emulator') &&
        (p.ParentProcessId === cliPid || (cmd.includes(firestorePort) && cmd.includes(projectId)));
    }
    return cmd.includes('functionsEmulatorRuntime') && cmd.toLowerCase().includes(ourDir);
  });
}

// The CLI runs the test command through a shell; quote paths with spaces.
const quote = (s) => (/[\s"]/.test(s) ? `"${s.replace(/"/g, '\\"')}"` : s);
const testCommand = [
  process.execPath,
  '--test',
  '--test-concurrency=1',
  '--test-timeout=180000',
  '--test-force-exit',
  '--test-reporter=spec',
  ...testFiles,
].map(quote).join(' ');

const env = {
  ...process.env,
  FUNCTIONS_TEST_PROJECT: projectId,
  FUNCTIONS_TEST_CONFIG: configFile,
  FUNCTIONS_DIR: pkgDir,
};
if (!env.JAVA_TOOL_OPTIONS) env.JAVA_TOOL_OPTIONS = '-Xmx512m';
// No Google Cloud metadata server here; skip the lookup (and its warning).
if (!env.METADATA_SERVER_DETECTION) env.METADATA_SERVER_DETECTION = 'none';
const javaBin = realJavaBinDir();
if (javaBin) {
  const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH';
  env[pathKey] = `${javaBin}${path.delimiter}${env[pathKey] ?? ''}`;
}

const only = 'auth,firestore,functions';
const cliArgs = serve
  ? [firebaseBin, 'emulators:start', '--config', configFile, '--project', projectId, '--only', only]
  : [firebaseBin, 'emulators:exec', '--config', configFile, '--project', projectId, '--only', only, testCommand];

console.log(`> firebase ${serve ? 'emulators:start' : 'emulators:exec'} --only ${only} --project ${projectId}` +
  ` (config ${path.basename(configFile)}, cli ${path.relative(pkgDir, firebaseBin)}${javaBin ? `, java from ${javaBin}` : ''})`);
const child = spawn(process.execPath, cliArgs, { cwd: pkgDir, env, stdio: 'inherit' });

// Ctrl+C reaches the CLI directly; wait for it to shut the emulators down.
process.on('SIGINT', () => {});

child.on('exit', (code, signal) => {
  for (const p of leftoverProcesses(child.pid)) {
    spawnSync('taskkill', ['/PID', String(p.ProcessId), '/T', '/F'], { stdio: 'ignore' });
    console.log(`Stopped ${p.Name} left behind by this run (pid ${p.ProcessId}).`);
  }
  if (signal) {
    console.error(`Emulator run stopped by signal ${signal}.`);
    process.exit(1);
  }
  process.exit(code ?? 1);
});
