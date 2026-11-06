// Starts the Auth + Firestore emulators, runs the set-admin.js emulator tests
// against them and shuts the emulators down again (firebase emulators:exec).
// Never touches a real Firebase project.
//
// Usage, from the tool/admin folder:
//   npm install               once (installs firebase-tools 13.x locally)
//   npm run test:emulators    this script
//   npm test                  unit tests, then this script
//
// Details:
// - firebase-tools 13.35.1 (devDependency) is used because its emulators run
//   on Java 11 or newer; firebase-tools 15 needs Java 21. Only the Firestore
//   emulator needs Java; the Auth emulator runs in Node.
// - firebase.emulators-test.json uses its own ports (Auth 9499, Firestore
//   8480, hub 4440, logging 4540, websocket 9460), so it does not clash with
//   the project firebase.json emulators, firebase_tests, functions or a local
//   web server on 8080. The Firestore emulator starts without rules (open);
//   one test loads the real ../../firestore.rules itself.
// - The project id must start with "demo-": the Firebase CLI then never
//   contacts a real Firebase project and needs no login.
// - On Windows `java` is often Oracle's javapath launcher, which starts the
//   real JVM as a separate process; stopping the launcher would leave the
//   emulator running. The real JDK bin folder is put first on PATH, and any
//   emulator JVM this run leaves behind is stopped.
//
// Environment overrides:
//   SET_ADMIN_TEST_PROJECT   demo- project id (default demo-babli-admin)
//   JAVA_TOOL_OPTIONS        JVM options for the Firestore emulator (default -Xmx512m)

import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const pkgDir = path.resolve(here, '..');
const configFile = path.join(pkgDir, 'firebase.emulators-test.json');
const config = JSON.parse(readFileSync(configFile, 'utf8'));

const projectId = process.env.SET_ADMIN_TEST_PROJECT || 'demo-babli-admin';
if (!projectId.startsWith('demo-')) {
  console.error(`SET_ADMIN_TEST_PROJECT must start with "demo-" (got "${projectId}").`);
  process.exit(2);
}

const firebaseBin = path.join(pkgDir, 'node_modules', 'firebase-tools', 'lib', 'bin', 'firebase.js');
if (!existsSync(firebaseBin)) {
  console.error(`Missing ${firebaseBin}. Run "npm install" in ${pkgDir} first.`);
  process.exit(2);
}

// Optional argument: another folder of emulator tests (tool/migrate_tenant
// passes its own), resolved against the current directory.
const testDir = process.argv[2] ? path.resolve(process.cwd(), process.argv[2]) : path.join(pkgDir, 'test', 'emulator');
const testFiles = readdirSync(testDir).filter((name) => name.endsWith('.test.mjs')).sort()
  .map((name) => path.relative(pkgDir, path.join(testDir, name)));
if (testFiles.length === 0) {
  console.error(`No emulator tests found in ${testDir}.`);
  process.exit(2);
}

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

/** Firestore emulator JVMs started by this run that are still alive (Windows only). */
function leftoverEmulatorJvms(cliPid) {
  if (process.platform !== 'win32' || !cliPid) return [];
  const script = "Get-CimInstance Win32_Process -Filter \"Name='java.exe'\" | "
    + 'Select-Object ProcessId,ParentProcessId,CommandLine | ConvertTo-Json -Compress';
  const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], { encoding: 'utf8' });
  if (result.status !== 0 || !result.stdout.trim()) return [];
  let processes = JSON.parse(result.stdout);
  if (!Array.isArray(processes)) processes = [processes];
  const firestorePort = `--port ${config.emulators.firestore.port}`;
  return processes.filter((p) => {
    const cmd = p.CommandLine || '';
    return cmd.includes('cloud-firestore-emulator')
      && (p.ParentProcessId === cliPid || (cmd.includes(firestorePort) && cmd.includes(projectId)));
  });
}

// The CLI runs the test command through a shell; quote paths with spaces.
const quote = (s) => (/[\s"]/.test(s) ? `"${s.replace(/"/g, '\\"')}"` : s);
const testCommand = [
  process.execPath,
  '--test',
  '--test-concurrency=1',
  '--test-timeout=240000',
  '--test-reporter=spec',
  ...testFiles,
].map(quote).join(' ');

const env = { ...process.env, SET_ADMIN_TEST_PROJECT: projectId };
// Never let a credential from the caller's shell reach the tests.
delete env.GOOGLE_APPLICATION_CREDENTIALS;
delete env.SET_ADMIN_TEST_PASSWORD;
if (!env.JAVA_TOOL_OPTIONS) env.JAVA_TOOL_OPTIONS = '-Xmx512m';
if (!env.METADATA_SERVER_DETECTION) env.METADATA_SERVER_DETECTION = 'none';
const javaBin = realJavaBinDir();
if (javaBin) {
  const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH';
  env[pathKey] = `${javaBin}${path.delimiter}${env[pathKey] ?? ''}`;
}

const only = 'auth,firestore';
const args = [firebaseBin, 'emulators:exec', '--config', configFile, '--project', projectId, '--only', only, testCommand];

console.log(`> firebase emulators:exec --only ${only} --project ${projectId} (config ${path.basename(configFile)}${javaBin ? `, java from ${javaBin}` : ''})`);
const child = spawn(process.execPath, args, { cwd: pkgDir, env, stdio: 'inherit' });

// Ctrl+C reaches the CLI directly; wait for it to shut the emulators down.
process.on('SIGINT', () => {});

child.on('exit', (code, signal) => {
  for (const p of leftoverEmulatorJvms(child.pid)) {
    spawnSync('taskkill', ['/PID', String(p.ProcessId), '/T', '/F'], { stdio: 'ignore' });
    console.log(`Stopped emulator JVM left behind by this run (pid ${p.ProcessId}).`);
  }
  // The Firestore emulator's own log; firebase-debug.log is kept by the CLI only when the run failed.
  rmSync(path.join(pkgDir, 'firestore-debug.log'), { force: true });
  if (code !== 0 && existsSync(path.join(pkgDir, 'firebase-debug.log'))) {
    console.error(`Details: ${path.join(pkgDir, 'firebase-debug.log')} (delete it when done; it lists the environment variables of this run).`);
  }
  if (signal) {
    console.error(`Emulator run stopped by signal ${signal}.`);
    process.exit(1);
  }
  process.exit(code ?? 1);
});
