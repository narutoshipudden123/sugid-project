'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');

const ALLOWED_STAFF_ROLES = Object.freeze(['dispatcher', 'admin', 'agency']);

const CANONICAL_AGENCIES = Object.freeze([
  'Bureau of Fire Protection (BFP Iloilo)',
  'Iloilo City Emergency Response (ICER)',
  'Philippine National Police (ICPO)',
  'CDRRMO Iloilo Operations Center',
  'MORE Electric Power Corp (Technical)',
  'Philippine Red Cross - Iloilo Chapter',
]);

const AGENCY_LOOKUP = Object.freeze({
  'bureau of fire protection (bfp iloilo)': 'Bureau of Fire Protection (BFP Iloilo)',
  'bfp': 'Bureau of Fire Protection (BFP Iloilo)',
  'bfp iloilo': 'Bureau of Fire Protection (BFP Iloilo)',

  'iloilo city emergency response (icer)': 'Iloilo City Emergency Response (ICER)',
  'icer': 'Iloilo City Emergency Response (ICER)',

  'philippine national police (icpo)': 'Philippine National Police (ICPO)',
  'icpo': 'Philippine National Police (ICPO)',
  'pnp': 'Philippine National Police (ICPO)',
  'pnp icpo': 'Philippine National Police (ICPO)',

  'cdrrmo iloilo operations center': 'CDRRMO Iloilo Operations Center',
  'cdrrmo': 'CDRRMO Iloilo Operations Center',

  'more electric power corp (technical)': 'MORE Electric Power Corp (Technical)',
  'more': 'MORE Electric Power Corp (Technical)',
  'more power': 'MORE Electric Power Corp (Technical)',
  'more electric power corp': 'MORE Electric Power Corp (Technical)',

  'philippine red cross - iloilo chapter': 'Philippine Red Cross - Iloilo Chapter',
  'red cross': 'Philippine Red Cross - Iloilo Chapter',
  'red_cross': 'Philippine Red Cross - Iloilo Chapter',
  'prc': 'Philippine Red Cross - Iloilo Chapter',
});

const CITIZEN_SYNTHETIC_EMAIL_DOMAINS = Object.freeze([
  '@auth.sugid.ph',
  '@login.sugid.invalid',
]);

const RESERVED_JWT_CLAIM_KEYS = Object.freeze(new Set([
  'acr',
  'amr',
  'at_hash',
  'aud',
  'auth_time',
  'azp',
  'c_hash',
  'cnf',
  'exp',
  'firebase',
  'iat',
  'iss',
  'jti',
  'nbf',
  'nonce',
  'sub',
]));

const MAX_CUSTOM_CLAIMS_BYTES = 1000;
const DEFAULT_EMULATOR_PROJECT_ID = 'demo-sugid';
const DEFAULT_EMULATOR_HOST = '127.0.0.1:9099';

const ALLOWED_COMMANDS = Object.freeze([
  'inspect',
  'set',
  'activate',
  'deactivate',
  'revoke',
]);

const WRITE_COMMANDS = Object.freeze(new Set([
  'set',
  'activate',
  'deactivate',
  'revoke',
]));

class CliValidationError extends Error {
  constructor(message) {
    super(message);
    this.name = 'CliValidationError';
    this.exitCode = 2;
  }
}

class CliOperationalError extends Error {
  constructor(message, cause) {
    super(message);
    this.name = 'CliOperationalError';
    this.exitCode = 1;
    if (cause) {
      this.cause = cause;
    }
  }
}

function validateUid(uid) {
  if (typeof uid !== 'string') {
    throw new CliValidationError('Missing required --uid <uid> argument.');
  }
  const trimmed = uid.trim();
  if (trimmed.length === 0) {
    throw new CliValidationError('--uid must be a non-empty string.');
  }
  if (trimmed.length > 128) {
    throw new CliValidationError('--uid exceeds Firebase Auth 128-character limit.');
  }
  if (/\s/.test(trimmed)) {
    throw new CliValidationError('--uid must not contain whitespace.');
  }
  return trimmed;
}

function validateRole(role) {
  if (typeof role !== 'string' || role.trim().length === 0) {
    throw new CliValidationError(
      `Missing or invalid --role. Allowed values: ${ALLOWED_STAFF_ROLES.join(', ')}.`
    );
  }
  const trimmed = role.trim();
  if (!ALLOWED_STAFF_ROLES.includes(trimmed)) {
    throw new CliValidationError(
      `Invalid role "${trimmed}". Allowed values: ${ALLOWED_STAFF_ROLES.join(', ')}.`
    );
  }
  return trimmed;
}

function parseStrictBooleanFlag(raw, flagName) {
  if (raw === undefined || raw === null || raw === '') {
    throw new CliValidationError(
      `Missing required ${flagName} <true|false> flag.`
    );
  }
  if (typeof raw === 'boolean') {
    return raw;
  }
  const normalized = String(raw).trim().toLowerCase();
  if (normalized === 'true') return true;
  if (normalized === 'false') return false;
  throw new CliValidationError(
    `Invalid ${flagName} value "${raw}". Must be explicitly "true" or "false".`
  );
}

function resolveCanonicalAgency(rawAgency) {
  if (typeof rawAgency !== 'string' || rawAgency.trim().length === 0) {
    throw new CliValidationError(
      `Missing required --agency for role "agency". Allowed agencies:\n  - ${CANONICAL_AGENCIES.join('\n  - ')}`
    );
  }
  const trimmed = rawAgency.trim();
  const normalizedKey = trimmed.replace(/\s+/g, ' ').toLowerCase();
  const canonical = AGENCY_LOOKUP[normalizedKey];
  if (!canonical) {
    throw new CliValidationError(
      `Unknown agency "${trimmed}". Allowed canonical agencies (or short aliases BFP, ICER, ICPO/PNP, CDRRMO, MORE, PRC/RED CROSS):\n  - ${CANONICAL_AGENCIES.join('\n  - ')}`
    );
  }
  return {
    canonical,
    wasAlias: canonical !== trimmed,
  };
}

function isCitizenSyntheticEmail(email) {
  if (typeof email !== 'string' || email.trim().length === 0) {
    return false;
  }
  const normalized = email.trim().toLowerCase();
  return CITIZEN_SYNTHETIC_EMAIL_DOMAINS.some((domain) =>
    normalized.endsWith(domain)
  );
}

function assertNotCitizenAccount(userRecord) {
  if (!userRecord || typeof userRecord !== 'object') {
    throw new CliOperationalError('Firebase Auth returned an empty user record.');
  }
  if (isCitizenSyntheticEmail(userRecord.email)) {
    throw new CliValidationError(
      `Refusing to assign or modify staff claims on citizen account "${userRecord.uid}" (synthetic citizen email domain detected).`
    );
  }
  const existingRole = userRecord.customClaims && userRecord.customClaims.role;
  if (existingRole === 'citizen') {
    throw new CliValidationError(
      `Refusing to modify staff claims on user "${userRecord.uid}" because existing role claim is "citizen".`
    );
  }
}

function cloneSafeExistingClaims(rawClaims) {
  if (!rawClaims || typeof rawClaims !== 'object' || Array.isArray(rawClaims)) {
    return {};
  }
  const copy = {};
  for (const [key, value] of Object.entries(rawClaims)) {
    if (RESERVED_JWT_CLAIM_KEYS.has(key)) {
      throw new CliValidationError(
        `Existing claims contain reserved Firebase JWT claim key "${key}". Refusing to overwrite.`
      );
    }
    copy[key] = value;
  }
  return copy;
}

function assertValidClaimsPayload(claims) {
  if (!claims || typeof claims !== 'object' || Array.isArray(claims)) {
    throw new CliValidationError('Computed custom claims payload must be a plain object.');
  }
  for (const key of Object.keys(claims)) {
    if (RESERVED_JWT_CLAIM_KEYS.has(key)) {
      throw new CliValidationError(
        `Custom claims cannot include reserved Firebase JWT key "${key}".`
      );
    }
  }
  const serialized = JSON.stringify(claims);
  const byteLength = Buffer.byteLength(serialized, 'utf8');
  if (byteLength > MAX_CUSTOM_CLAIMS_BYTES) {
    throw new CliValidationError(
      `Custom claims payload is ${byteLength} bytes, exceeding Firebase Auth's ${MAX_CUSTOM_CLAIMS_BYTES}-byte limit.`
    );
  }
  return byteLength;
}

function computeNextClaims({ command, existingClaims, role, agency, active }) {
  const before = cloneSafeExistingClaims(existingClaims);
  const after = { ...before };
  let aliasInfo = null;
  let shouldRevokeRefreshTokens = false;

  if (command === 'set') {
    const validatedRole = validateRole(role);
    const validatedActive = parseStrictBooleanFlag(active, '--active');

    if (validatedRole === 'agency') {
      aliasInfo = resolveCanonicalAgency(agency);
      after.agency = aliasInfo.canonical;
    } else {
      if (agency !== undefined && agency !== null && String(agency).trim() !== '') {
        throw new CliValidationError(
          `--agency is only allowed when --role is "agency" (received --role "${validatedRole}").`
        );
      }
      delete after.agency;
    }

    after.role = validatedRole;
    after.isActive = validatedActive;
    shouldRevokeRefreshTokens = validatedActive === false;
  } else if (command === 'activate') {
    const existingRole = before.role;
    if (!ALLOWED_STAFF_ROLES.includes(existingRole)) {
      throw new CliValidationError(
        `Cannot activate user without an existing valid staff role (found role: ${JSON.stringify(existingRole ?? null)}). Use "set" instead.`
      );
    }
    if (existingRole === 'agency') {
      aliasInfo = resolveCanonicalAgency(before.agency);
      after.agency = aliasInfo.canonical;
    }
    after.isActive = true;
    shouldRevokeRefreshTokens = false;
  } else if (command === 'deactivate') {
    const existingRole = before.role;
    if (!ALLOWED_STAFF_ROLES.includes(existingRole)) {
      throw new CliValidationError(
        `Cannot deactivate user without an existing valid staff role (found role: ${JSON.stringify(existingRole ?? null)}).`
      );
    }
    after.isActive = false;
    shouldRevokeRefreshTokens = true;
  } else if (command === 'revoke') {
    delete after.role;
    delete after.isActive;
    delete after.agency;
    shouldRevokeRefreshTokens = true;
  } else {
    throw new CliValidationError(`Unsupported mutation command "${command}".`);
  }

  const byteLength = assertValidClaimsPayload(after);
  return {
    before,
    after,
    aliasInfo,
    byteLength,
    shouldRevokeRefreshTokens,
  };
}

function parseCliArgs(argv) {
  const args = Array.isArray(argv) ? [...argv] : [];
  if (args.length === 0 || args.includes('--help') || args.includes('-h')) {
    return { command: 'help' };
  }

  const command = args[0];
  if (!ALLOWED_COMMANDS.includes(command)) {
    throw new CliValidationError(
      `Unknown command "${command}". Allowed commands: ${ALLOWED_COMMANDS.join(', ')}.`
    );
  }

  const options = {
    command,
    uid: undefined,
    role: undefined,
    agency: undefined,
    active: undefined,
    emulator: false,
    emulatorHost: undefined,
    project: undefined,
    confirmProduction: false,
    dryRun: false,
  };

  const valueFlags = new Set([
    '--uid',
    '--role',
    '--agency',
    '--active',
    '--project',
    '--emulator-host',
  ]);
  const booleanFlags = new Set([
    '--emulator',
    '--confirm-production',
    '--dry-run',
  ]);

  const seenFlags = new Set();

  for (let i = 1; i < args.length; i += 1) {
    const token = args[i];
    if (!token.startsWith('--')) {
      throw new CliValidationError(`Unexpected positional argument "${token}".`);
    }

    let flag = token;
    let inlineValue;
    const eqIndex = token.indexOf('=');
    if (eqIndex !== -1) {
      flag = token.slice(0, eqIndex);
      inlineValue = token.slice(eqIndex + 1);
    }

    if (seenFlags.has(flag)) {
      throw new CliValidationError(`Duplicate option "${flag}".`);
    }
    seenFlags.add(flag);

    if (booleanFlags.has(flag)) {
      if (inlineValue !== undefined) {
        throw new CliValidationError(`Flag ${flag} does not accept a value.`);
      }
      if (flag === '--emulator') options.emulator = true;
      if (flag === '--confirm-production') options.confirmProduction = true;
      if (flag === '--dry-run') options.dryRun = true;
      continue;
    }

    if (valueFlags.has(flag)) {
      let value = inlineValue;
      if (value === undefined) {
        if (i + 1 >= args.length || args[i + 1].startsWith('--')) {
          throw new CliValidationError(`Flag ${flag} requires a value.`);
        }
        value = args[i + 1];
        i += 1;
      }

      if (flag === '--uid') options.uid = value;
      if (flag === '--role') options.role = value;
      if (flag === '--agency') options.agency = value;
      if (flag === '--active') options.active = value;
      if (flag === '--project') options.project = value;
      if (flag === '--emulator-host') options.emulatorHost = value;
      continue;
    }

    throw new CliValidationError(`Unknown option "${flag}".`);
  }

  options.uid = validateUid(options.uid);

  if (command === 'inspect') {
    if (options.role !== undefined || options.agency !== undefined || options.active !== undefined) {
      throw new CliValidationError(
        '"inspect" is read-only and does not accept --role, --agency, or --active.'
      );
    }
    if (options.dryRun) {
      throw new CliValidationError('"inspect" is read-only and does not accept --dry-run.');
    }
  } else if (command === 'set') {
    options.role = validateRole(options.role);
    options.active = parseStrictBooleanFlag(options.active, '--active');
    if (options.role === 'agency') {
      resolveCanonicalAgency(options.agency);
    } else if (options.agency !== undefined) {
      throw new CliValidationError(
        `--agency is only allowed when --role is "agency" (received --role "${options.role}").`
      );
    }
  } else {
    if (options.role !== undefined || options.agency !== undefined || options.active !== undefined) {
      throw new CliValidationError(
        `"${command}" does not accept --role, --agency, or --active. Use "set" to change role or agency.`
      );
    }
  }

  return options;
}

function defaultAdcPath(env = process.env, platform = process.platform, homeDir = os.homedir()) {
  if (platform === 'win32' && env.APPDATA) {
    return path.join(env.APPDATA, 'gcloud', 'application_default_credentials.json');
  }
  return path.join(homeDir, '.config', 'gcloud', 'application_default_credentials.json');
}

function assertProductionCredentialsAvailable({ env = process.env, existsSync = fs.existsSync, platform = process.platform, homeDir = os.homedir() } = {}) {
  const gac = env.GOOGLE_APPLICATION_CREDENTIALS;
  if (gac !== undefined && String(gac).trim() !== '') {
    const trimmed = String(gac).trim();
    if (!existsSync(trimmed)) {
      throw new CliOperationalError(
        'GOOGLE_APPLICATION_CREDENTIALS is set, but the referenced credentials file does not exist or is not accessible.'
      );
    }
    return { credentialSource: 'GOOGLE_APPLICATION_CREDENTIALS' };
  }

  const adcPath = defaultAdcPath(env, platform, homeDir);
  if (existsSync(adcPath)) {
    return { credentialSource: 'application_default_credentials' };
  }

  throw new CliOperationalError(
    'Missing Firebase Admin credentials. Set GOOGLE_APPLICATION_CREDENTIALS to a service account JSON file stored outside the repository, or sign in via Application Default Credentials (gcloud auth application-default login). For local development, pass --emulator instead.'
  );
}

function resolveTargetEnvironment(options, deps = {}) {
  const env = deps.env || process.env;
  const existsSync = deps.existsSync || fs.existsSync;
  const platform = deps.platform || process.platform;
  const homeDir = deps.homeDir || os.homedir();
  const isWriteCommand = WRITE_COMMANDS.has(options.command);

  if (options.emulator) {
    if (options.confirmProduction) {
      throw new CliValidationError(
        'Cannot combine --emulator with --confirm-production.'
      );
    }
    const projectId = (options.project || DEFAULT_EMULATOR_PROJECT_ID).trim();
    if (!projectId.startsWith('demo-')) {
      throw new CliValidationError(
        `Refusing to use non-demo project "${projectId}" with --emulator. Emulator project IDs must start with "demo-" (default: ${DEFAULT_EMULATOR_PROJECT_ID}).`
      );
    }
    const emulatorHost = (
      options.emulatorHost ||
      env.FIREBASE_AUTH_EMULATOR_HOST ||
      DEFAULT_EMULATOR_HOST
    ).trim();
    if (!/^[A-Za-z0-9.\-_:\[\]]+:\d+$/.test(emulatorHost)) {
      throw new CliValidationError(
        `Invalid Auth emulator host "${emulatorHost}". Expected host:port (e.g. 127.0.0.1:9099).`
      );
    }
    return {
      mode: 'emulator',
      projectId,
      emulatorHost,
      credentialSource: 'emulator',
    };
  }

  if (options.emulatorHost) {
    throw new CliValidationError(
      '--emulator-host can only be used together with --emulator.'
    );
  }
  if (env.FIREBASE_AUTH_EMULATOR_HOST && String(env.FIREBASE_AUTH_EMULATOR_HOST).trim() !== '') {
    throw new CliValidationError(
      'FIREBASE_AUTH_EMULATOR_HOST is set in your shell environment, but --emulator was not passed. Unset FIREBASE_AUTH_EMULATOR_HOST for live project operations or pass --emulator for local emulator testing.'
    );
  }
  if (!options.project || options.project.trim().length === 0) {
    throw new CliValidationError(
      'Missing target environment. Pass --emulator for local Auth Emulator testing, or --project <projectId> (plus --confirm-production for writes) for a live Firebase project.'
    );
  }

  const projectId = options.project.trim();
  if (projectId.startsWith('demo-')) {
    throw new CliValidationError(
      `Project "${projectId}" looks like an emulator project. Pass --emulator to target the local Auth Emulator.`
    );
  }

  if (isWriteCommand && !options.dryRun && !options.confirmProduction) {
    throw new CliValidationError(
      `Refusing to modify live Firebase project "${projectId}" without --confirm-production. Pass --dry-run to preview changes first, or --emulator for local testing.`
    );
  }

  const { credentialSource } = assertProductionCredentialsAvailable({
    env,
    existsSync,
    platform,
    homeDir,
  });

  return {
    mode: 'production',
    projectId,
    emulatorHost: null,
    credentialSource,
  };
}

function sanitizeUserSummary(userRecord) {
  return {
    uid: userRecord.uid,
    email: userRecord.email || null,
    disabled: Boolean(userRecord.disabled),
    tokensValidAfterTime: userRecord.tokensValidAfterTime || null,
    customClaims: cloneSafeExistingClaims(userRecord.customClaims),
  };
}

function mapAuthError(error, uid) {
  if (error instanceof CliValidationError || error instanceof CliOperationalError) {
    return error;
  }
  const code = error && error.code ? String(error.code) : '';
  if (code === 'auth/user-not-found') {
    return new CliOperationalError(
      `Firebase Auth user "${uid}" was not found. Verify the UID before retrying.`,
      error
    );
  }
  if (code === 'auth/insufficient-permission' || code === 'app/invalid-credential') {
    return new CliOperationalError(
      'Unauthorized: Firebase Admin credentials do not have permission to manage Auth users.',
      error
    );
  }
  return new CliOperationalError(
    `Firebase Auth operation failed${code ? ` (${code})` : ''}: ${error && error.message ? error.message : String(error)}`,
    error
  );
}

async function executeStaffClaimsCommand({ options, target, auth }) {
  if (!auth || typeof auth.getUser !== 'function') {
    throw new CliOperationalError('Firebase Admin Auth client is not initialized.');
  }

  let userRecord;
  try {
    userRecord = await auth.getUser(options.uid);
  } catch (error) {
    throw mapAuthError(error, options.uid);
  }

  if (options.command === 'inspect') {
    return {
      command: 'inspect',
      mode: target.mode,
      projectId: target.projectId,
      dryRun: false,
      changed: false,
      user: sanitizeUserSummary(userRecord),
      tokenRefreshNotice: null,
    };
  }

  assertNotCitizenAccount(userRecord);

  const plan = computeNextClaims({
    command: options.command,
    existingClaims: userRecord.customClaims,
    role: options.role,
    agency: options.agency,
    active: options.active,
  });

  if (options.dryRun) {
    return {
      command: options.command,
      mode: target.mode,
      projectId: target.projectId,
      dryRun: true,
      changed: false,
      uid: userRecord.uid,
      email: userRecord.email || null,
      beforeClaims: plan.before,
      afterClaims: plan.after,
      aliasInfo: plan.aliasInfo,
      byteLength: plan.byteLength,
      willRevokeRefreshTokens: plan.shouldRevokeRefreshTokens,
      tokenRefreshNotice: null,
    };
  }

  try {
    await auth.setCustomUserClaims(userRecord.uid, plan.after);
    if (plan.shouldRevokeRefreshTokens) {
      await auth.revokeRefreshTokens(userRecord.uid);
    }
    const confirmedUser = await auth.getUser(userRecord.uid);
    const confirmedClaims = cloneSafeExistingClaims(confirmedUser.customClaims);

    const tokenRefreshNotice = plan.shouldRevokeRefreshTokens
      ? 'Refresh tokens have been revoked. Note: any already-issued Firebase ID token may remain valid for up to 1 hour until refreshed or expired; the user will be signed out on next refresh/reload.'
      : 'Ask the staff member to sign out and sign back in (or reload the SUGID app, which calls getIdTokenResult(true) on startup) so their Firebase ID token picks up the updated custom claims.';

    return {
      command: options.command,
      mode: target.mode,
      projectId: target.projectId,
      dryRun: false,
      changed: true,
      uid: confirmedUser.uid,
      email: confirmedUser.email || null,
      beforeClaims: plan.before,
      afterClaims: confirmedClaims,
      aliasInfo: plan.aliasInfo,
      byteLength: plan.byteLength,
      revokedRefreshTokens: plan.shouldRevokeRefreshTokens,
      tokensValidAfterTime: confirmedUser.tokensValidAfterTime || null,
      tokenRefreshNotice,
    };
  } catch (error) {
    throw mapAuthError(error, options.uid);
  }
}

function formatResult(result) {
  const lines = [];
  if (result.command === 'inspect') {
    lines.push(`[${result.mode.toUpperCase()} | ${result.projectId}] Staff Account Inspection`);
    lines.push(`UID:                   ${result.user.uid}`);
    lines.push(`Email:                 ${result.user.email || '(none)'}`);
    lines.push(`Auth Disabled:         ${result.user.disabled}`);
    lines.push(`Tokens Valid After:    ${result.user.tokensValidAfterTime || '(not set)'}`);
    lines.push(`Custom Claims:         ${JSON.stringify(result.user.customClaims, null, 2)}`);
    return lines.join('\n');
  }

  const headerTag = result.dryRun ? 'DRY RUN (NO CHANGES WRITTEN)' : 'UPDATED & CONFIRMED';
  lines.push(`[${result.mode.toUpperCase()} | ${result.projectId}] ${result.command.toUpperCase()} — ${headerTag}`);
  lines.push(`UID:                   ${result.uid}`);
  lines.push(`Email:                 ${result.email || '(none)'}`);
  if (result.aliasInfo && result.aliasInfo.wasAlias) {
    lines.push(`Agency Normalized:     -> "${result.aliasInfo.canonical}"`);
  }
  lines.push(`Claims Payload Size:   ${result.byteLength}/${MAX_CUSTOM_CLAIMS_BYTES} bytes`);
  lines.push(`Before Claims:         ${JSON.stringify(result.beforeClaims)}`);
  lines.push(`After Claims:          ${JSON.stringify(result.afterClaims)}`);
  if (result.dryRun) {
    lines.push(`Will Revoke Tokens:    ${result.willRevokeRefreshTokens}`);
  } else {
    lines.push(`Revoked Refresh Token: ${result.revokedRefreshTokens}`);
    if (result.tokensValidAfterTime) {
      lines.push(`Tokens Valid After:    ${result.tokensValidAfterTime}`);
    }
    if (result.tokenRefreshNotice) {
      lines.push('');
      lines.push(`Next step: ${result.tokenRefreshNotice}`);
    }
  }
  return lines.join('\n');
}

function getUsageText() {
  return [
    'SUGID Staff Custom Claims CLI (Firebase Admin SDK)',
    '',
    'Usage:',
    '  node scripts/staff_claims_cli.cjs inspect    --uid <uid> (--emulator | --project <id>)',
    '  node scripts/staff_claims_cli.cjs set        --uid <uid> --role <dispatcher|admin|agency> [--agency <name|alias>] --active <true|false> [--dry-run] (--emulator | --project <id> --confirm-production)',
    '  node scripts/staff_claims_cli.cjs activate   --uid <uid> [--dry-run] (--emulator | --project <id> --confirm-production)',
    '  node scripts/staff_claims_cli.cjs deactivate --uid <uid> [--dry-run] (--emulator | --project <id> --confirm-production)',
    '  node scripts/staff_claims_cli.cjs revoke     --uid <uid> [--dry-run] (--emulator | --project <id> --confirm-production)',
    '',
    'Canonical agency values (short aliases BFP, ICER, ICPO/PNP, CDRRMO, MORE, PRC/RED CROSS normalize to exact canonical values):',
    ...CANONICAL_AGENCIES.map((a) => `  - ${a}`),
    '',
    'Safety flags:',
    '  --emulator                 Target local Firebase Auth Emulator (default host 127.0.0.1:9099, project demo-sugid).',
    '  --emulator-host <h:p>      Override Auth Emulator host:port (requires --emulator).',
    '  --project <projectId>      Target Firebase project ID (required in non-emulator mode).',
    '  --confirm-production       Required for any non-dry-run write against a non-emulator project.',
    '  --dry-run                  Validate and show before/after diff without writing to Firebase Auth.',
  ].join('\n');
}

module.exports = {
  ALLOWED_COMMANDS,
  ALLOWED_STAFF_ROLES,
  CANONICAL_AGENCIES,
  CITIZEN_SYNTHETIC_EMAIL_DOMAINS,
  DEFAULT_EMULATOR_HOST,
  DEFAULT_EMULATOR_PROJECT_ID,
  MAX_CUSTOM_CLAIMS_BYTES,
  RESERVED_JWT_CLAIM_KEYS,
  CliOperationalError,
  CliValidationError,
  assertNotCitizenAccount,
  assertProductionCredentialsAvailable,
  assertValidClaimsPayload,
  cloneSafeExistingClaims,
  computeNextClaims,
  executeStaffClaimsCommand,
  formatResult,
  getUsageText,
  isCitizenSyntheticEmail,
  parseCliArgs,
  parseStrictBooleanFlag,
  resolveCanonicalAgency,
  resolveTargetEnvironment,
  sanitizeUserSummary,
  validateRole,
  validateUid,
};
