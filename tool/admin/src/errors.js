// Exit codes, the error type the CLI reports, secret redaction and the
// mapping of Firebase / Google Cloud errors to helpful messages.

/** Process exit codes (documented in README.md and --help). */
export const ExitCode = Object.freeze({
  OK: 0,
  UNEXPECTED: 1,
  USAGE: 2,
  WRONG_PROJECT: 3,
  CREDENTIALS: 4,
  USER_NOT_FOUND: 5,
  REFUSED: 6,
  PASSWORD: 7,
  UNREACHABLE: 8,
});

/** An error with a message meant for the store owner and a fixed exit code. */
export class CliError extends Error {
  /**
   * @param {number} exitCode one of ExitCode
   * @param {string} message what went wrong, in plain words
   * @param {{hint?: string, cause?: unknown}} [options] hint: what to do about it
   */
  constructor(exitCode, message, { hint, cause } = {}) {
    super(message, cause === undefined ? undefined : { cause });
    this.name = 'CliError';
    this.exitCode = exitCode;
    this.hint = hint;
  }
}

// ---------------------------------------------------------------------------
//  Redaction: every line the tool prints goes through redact(), so keys,
//  tokens and the password typed for --create can never reach the terminal,
//  even inside an error message from a library.
// ---------------------------------------------------------------------------

const secrets = new Set();

/** Registers a value (e.g. the password typed for --create) to be masked in all output. */
export function registerSecret(value) {
  if (typeof value === 'string' && value.length > 0) secrets.add(value);
}

const PATTERNS = [
  // PEM private keys, also when cut off.
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|$)/g, '[redacted private key]'],
  // JSON fields that hold secrets, e.g. from a quoted credentials file.
  [/("(?:private_key|private_key_id|client_secret|refresh_token|access_token|id_token|password)"\s*:\s*)"(?:[^"\\]|\\.)*"?/gi, '$1"[redacted]"'],
  // Google OAuth access tokens and refresh tokens.
  [/\bya29\.[\w.-]+/g, '[redacted access token]'],
  [/\b1\/\/[\w-]{20,}/g, '[redacted refresh token]'],
  // JWTs: ID tokens, signed assertions, emulator tokens (unsigned, empty third part).
  [/\beyJ[\w-]{6,}\.[\w-]{6,}\.[\w-]*/g, '[redacted token]'],
  // Bearer headers.
  [/(\bBearer\s+)[\w.~+/-]{8,}=*/gi, '$1[redacted]'],
];

/** The text with registered secrets, private keys and tokens masked. */
export function redact(text) {
  let out = String(text);
  for (const secret of secrets) out = out.split(secret).join('[redacted]');
  for (const [pattern, replacement] of PATTERNS) out = out.replace(pattern, replacement);
  return out;
}

// ---------------------------------------------------------------------------
//  Mapping library errors to CliErrors.
// ---------------------------------------------------------------------------

const NETWORK_CODES = new Set([
  'ECONNREFUSED', 'ECONNRESET', 'ENOTFOUND', 'EAI_AGAIN', 'ETIMEDOUT', 'EHOSTUNREACH',
  'ENETUNREACH', 'EPIPE', 'UND_ERR_CONNECT_TIMEOUT', 'UND_ERR_SOCKET',
]);

// gRPC status codes used by the Firestore client.
const GRPC = { INVALID_ARGUMENT: 3, DEADLINE_EXCEEDED: 4, NOT_FOUND: 5, PERMISSION_DENIED: 7, UNAVAILABLE: 14, UNAUTHENTICATED: 16 };

function networkCode(error) {
  for (let e = error, depth = 0; e && depth < 5; e = e.cause, depth += 1) {
    if (typeof e.code === 'string' && NETWORK_CODES.has(e.code)) return e.code;
    if (typeof e.errno === 'string' && NETWORK_CODES.has(e.errno)) return e.errno;
  }
  return null;
}

/**
 * Turns any error into a CliError with a helpful message and exit code.
 * @param {unknown} error
 * @param {{project: string, emulator: boolean, emulatorHosts?: string}} context
 */
export function classifyError(error, { project, emulator, emulatorHosts }) {
  if (error instanceof CliError) return error;
  const code = error?.code ?? error?.errorInfo?.code;
  const message = redact(error?.message ?? String(error)).split('\n')[0].slice(0, 600);
  const credentialHint = emulator
    ? undefined
    : `Check that GOOGLE_APPLICATION_CREDENTIALS points to a service-account key of project "${project}" that is still active (README step 2), or that your gcloud login can manage that project.`;

  const network = networkCode(error);
  if (network || code === 'app/network-error' || code === 'app/network-timeout'
    || code === GRPC.UNAVAILABLE || code === GRPC.DEADLINE_EXCEEDED) {
    return new CliError(ExitCode.UNREACHABLE,
      emulator
        ? `Could not reach the Firebase emulators (${emulatorHosts}): ${message}`
        : `Could not reach Firebase (${message}).`,
      {
        hint: emulator
          ? 'Start the emulators first, or clear FIREBASE_AUTH_EMULATOR_HOST and FIRESTORE_EMULATOR_HOST to work on the live project.'
          : 'Check the internet connection, proxy and firewall, then run the command again. It is safe to repeat.',
        cause: error,
      });
  }

  switch (code) {
    case 'auth/user-not-found':
      return new CliError(ExitCode.USER_NOT_FOUND, `No sign-in account was found in project "${project}".`, { cause: error });
    case 'auth/insufficient-permission':
    case 'auth/invalid-credential':
    case 'app/invalid-credential':
      return new CliError(ExitCode.CREDENTIALS, `Firebase refused the credentials: ${message}`, { hint: credentialHint, cause: error });
    case 'auth/project-not-found':
      return new CliError(ExitCode.WRONG_PROJECT, `Firebase project "${project}" was not found: ${message}`, {
        hint: 'Check the project id in Firebase console > Project settings > General (it is "hrecom-cf66a" for Babli Fashions).',
        cause: error,
      });
    case 'auth/configuration-not-found':
      return new CliError(ExitCode.WRONG_PROJECT, `Firebase Authentication is not set up in project "${project}".`, {
        hint: 'Enable it in Firebase console > Authentication > Get started, with the Email/Password provider.',
        cause: error,
      });
    case 'auth/email-already-exists':
      return new CliError(ExitCode.REFUSED, 'An account with this email address already exists.', { cause: error });
    case 'auth/invalid-password':
      return new CliError(ExitCode.PASSWORD, `Firebase rejected the password: ${message}`, { cause: error });
    case 'auth/invalid-email':
      return new CliError(ExitCode.USAGE, `Firebase rejected the email address: ${message}`, { cause: error });
    case 'auth/claims-too-large':
    case 'auth/invalid-claims':
      return new CliError(ExitCode.REFUSED, `Firebase rejected the custom claims: ${message}`, { cause: error });
    case GRPC.PERMISSION_DENIED:
    case GRPC.UNAUTHENTICATED:
      return new CliError(ExitCode.CREDENTIALS, `Cloud Firestore refused the request: ${message}`, {
        hint: /has not been used|is disabled/i.test(message)
          ? `Create the Cloud Firestore database for "${project}" in Firebase console > Firestore Database, wait a few minutes, then run again.`
          : credentialHint,
        cause: error,
      });
    case GRPC.NOT_FOUND:
      return new CliError(ExitCode.WRONG_PROJECT, `Cloud Firestore was not found in project "${project}": ${message}`, {
        hint: 'Check --project, and that the project has a Cloud Firestore database (Firebase console > Firestore Database).',
        cause: error,
      });
    default:
      break;
  }

  if (/could not load the default credentials|could not refresh access token|invalid_grant|unauthorized_client|invalid_rapt|reauth/i.test(message)) {
    return new CliError(ExitCode.CREDENTIALS, `The credentials could not be used: ${message}`, { hint: credentialHint, cause: error });
  }
  if (/requires a quota project|quota project/i.test(message)) {
    return new CliError(ExitCode.CREDENTIALS, `Google Cloud needs a quota project for your gcloud credentials: ${message}`, {
      hint: `Run: gcloud auth application-default set-quota-project ${project}`,
      cause: error,
    });
  }
  return new CliError(ExitCode.UNEXPECTED, message || 'Unexpected error.', { cause: error });
}
