// Starts the Firebase emulators, runs the security-rules tests against them and
// shuts the emulators down again (firebase emulators:exec).
//
// Usage, from the firebase_tests folder:
//   npm install               once (installs firebase-tools 13.x locally)
//   npm test                  Firestore + Storage emulators, all rules tests
//   npm run test:firestore    Firestore emulator only (firestore.rules)
//   npm run test:storage      Storage emulator only (storage.rules)
//
// Emulators already running? Start them with this folder's config, e.g.
//   npx firebase emulators:start --config firebase.rules-test.json --project demo-babli-test --only firestore,storage
// and run `npm run test:attached` in a second terminal.
//
// Details:
// - firebase-tools 13.x is used because its emulators run on Java 11 or newer
//   (firebase-tools 14+ need Java 21). The system Java is not changed.
// - firebase.rules-test.json starts the emulators on non-default ports
//   (Firestore 8180, Storage 9299, hub 4410), so the tests do not clash with
//   other emulators or a local web server on port 8080. It boots them with
//   deny-all placeholder rules (the CLI only accepts rules files inside this
//   folder); every test suite then loads the real ../firestore.rules and
//   ../storage.rules into the emulator before its first test.
// - The project id must start with "demo-": the Firebase CLI then never
//   contacts a real Firebase project and needs no login.
// - On Windows `java` is often Oracle's javapath launcher, which starts the
//   real JVM as a separate process; stopping the launcher would leave the
//   emulator running. The real JDK bin folder is therefore put first on PATH,
//   and any emulator JVM this run leaves behind is stopped at the end.
//
// Environment overrides:
//   RULES_TEST_PROJECT   demo- project id (default demo-babli-test)
//   JAVA_TOOL_OPTIONS    JVM options for the emulators (default -Xmx512m)

import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const pkgDir = path.resolve(here, '..');
const configFile = path.join(pkgDir, 'firebase.rules-test.json');
const config = JSON.parse(readFileSync(configFile, 'utf8'));

const projectId = process.env.RULES_TEST_PROJECT || 'demo-babli-test';
if (!projectId.startsWith('demo-')) {
  console.error(`RULES_TEST_PROJECT must start with "demo-" (got "${projectId}").`);
  process.exit(2);
}

const SPECS = {
  firestore: ['test/firestore.rules.test.mjs', 'test/firestore.platform.test.mjs', 'test/firestore.superadmin.test.mjs', 'test/firestore.store.test.mjs'],
  storage: ['test/storage.rules.test.mjs'],
};

const only = (process.argv[2] || 'firestore,storage').split(',').map((s) => s.trim()).filter(Boolean);
for (const emulator of only) {
  if (!SPECS[emulator]) {
    console.error(`Unknown emulator "${emulator}". Use firestore, storage or firestore,storage.`);
    process.exit(2);
  }
}

const firebaseBin = path.join(pkgDir, 'node_modules', 'firebase-tools', 'lib', 'bin', 'firebase.js');
const mochaBin = path.join(pkgDir, 'node_modules', 'mocha', 'bin', 'mocha.js');
for (const bin of [firebaseBin, mochaBin]) {
  if (!existsSync(bin)) {
    console.error(`Missing ${bin}. Run "npm install" in ${pkgDir} first.`);
    process.exit(2);
  }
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

/** Emulator JVMs started by this run that are still alive (Windows only). */
function leftoverEmulatorJvms(cliPid) {
  if (process.platform !== 'win32' || !cliPid) return [];
  const script = "Get-CimInstance Win32_Process -Filter \"Name='java.exe'\" | " +
    'Select-Object ProcessId,ParentProcessId,CommandLine | ConvertTo-Json -Compress';
  const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], { encoding: 'utf8' });
  if (result.status !== 0 || !result.stdout.trim()) return [];
  let processes = JSON.parse(result.stdout);
  if (!Array.isArray(processes)) processes = [processes];
  const firestorePort = `--port ${config.emulators.firestore.port}`;
  return processes.filter((p) => {
    const cmd = p.CommandLine || '';
    const isEmulator = /cloud-firestore-emulator|cloud-storage-rules-runtime/.test(cmd);
    const ours = p.ParentProcessId === cliPid ||
      (cmd.includes('cloud-firestore-emulator') && cmd.includes(firestorePort) && cmd.includes(projectId));
    return isEmulator && ours;
  });
}

// The CLI runs the test command through a shell; quote paths with spaces.
const quote = (s) => (/[\s"]/.test(s) ? `"${s.replace(/"/g, '\\"')}"` : s);
const testCommand = [process.execPath, mochaBin, ...only.flatMap((e) => SPECS[e])].map(quote).join(' ');

const env = { ...process.env, RULES_TEST_PROJECT: projectId };
if (!env.JAVA_TOOL_OPTIONS) env.JAVA_TOOL_OPTIONS = '-Xmx512m';
const javaBin = realJavaBinDir();
if (javaBin) {
  const pathKey = Object.keys(env).find((key) => key.toUpperCase() === 'PATH') || 'PATH';
  env[pathKey] = `${javaBin}${path.delimiter}${env[pathKey] ?? ''}`;
}

const args = [
  firebaseBin,
  'emulators:exec',
  '--config', configFile,
  '--project', projectId,
  '--only', only.join(','),
  testCommand,
];

console.log(`> firebase emulators:exec --only ${only.join(',')} --project ${projectId} (config ${path.basename(configFile)}${javaBin ? `, java from ${javaBin}` : ''})`);
const child = spawn(process.execPath, args, { cwd: pkgDir, env, stdio: 'inherit' });

// Ctrl+C reaches the CLI directly; wait for it to shut the emulators down.
process.on('SIGINT', () => {});

child.on('exit', (code, signal) => {
  const leftovers = leftoverEmulatorJvms(child.pid);
  for (const p of leftovers) {
    spawnSync('taskkill', ['/PID', String(p.ProcessId), '/T', '/F'], { stdio: 'ignore' });
    console.log(`Stopped emulator JVM left behind by this run (pid ${p.ProcessId}).`);
  }
  if (signal) {
    console.error(`Emulator run stopped by signal ${signal}.`);
    process.exit(1);
  }
  process.exit(code ?? 1);
});
