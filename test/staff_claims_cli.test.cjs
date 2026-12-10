'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const {
  CANONICAL_AGENCIES,
  CliOperationalError,
  CliValidationError,
  executeStaffClaimsCommand,
  formatResult,
  parseCliArgs,
  resolveCanonicalAgency,
  resolveTargetEnvironment,
} = require('../scripts/staff_claims_lib.cjs');

function createFakeAuth(initialUsers = {}) {
  const users = new Map();
  for (const [uid, record] of Object.entries(initialUsers)) {
    users.set(uid, {
      uid,
      email: record.email ?? `${uid}@iloilocity.gov.ph`,
      disabled: Boolean(record.disabled),
      tokensValidAfterTime: record.tokensValidAfterTime ?? '2026-12-01T00:00:00.000Z',
      customClaims: record.customClaims ? { ...record.customClaims } : undefined,
    });
  }

  const calls = {
    getUser: [],
    setCustomUserClaims: [],
    revokeRefreshTokens: [],
  };

  return {
    calls,
    users,
    async getUser(uid) {
      calls.getUser.push(uid);
      const user = users.get(uid);
      if (!user) {
        const err = new Error(`There is no user record corresponding to the provided identifier: ${uid}`);
        err.code = 'auth/user-not-found';
        throw err;
      }
      return {
        ...user,
        customClaims: user.customClaims ? { ...user.customClaims } : undefined,
      };
    },
    async setCustomUserClaims(uid, claims) {
      calls.setCustomUserClaims.push({ uid, claims: claims ? { ...claims } : claims });
      const user = users.get(uid);
      if (!user) {
        const err = new Error(`No user ${uid}`);
        err.code = 'auth/user-not-found';
        throw err;
      }
      user.customClaims = claims ? { ...claims } : undefined;
    },
    async revokeRefreshTokens(uid) {
      calls.revokeRefreshTokens.push(uid);
      const user = users.get(uid);
      if (!user) {
        const err = new Error(`No user ${uid}`);
        err.code = 'auth/user-not-found';
        throw err;
      }
      user.tokensValidAfterTime = '2026-12-06T09:15:00.000Z';
    },
  };
}

const EMULATOR_TARGET = {
  mode: 'emulator',
  projectId: 'demo-sugid',
  emulatorHost: '127.0.0.1:9099',
  credentialSource: 'emulator',
};

test('assigns valid dispatcher claims, removes stale agency, and preserves unrelated claims', async () => {
  const auth = createFakeAuth({
    'disp-001': {
      email: 'dan.ramirez@iloilocity.gov.ph',
      customClaims: {
        role: 'agency',
        agency: 'Iloilo City Emergency Response (ICER)',
        isActive: false,
        name: 'Officer Dan Ramirez',
        department: 'CDRRMO Operations',
      },
    },
  });

  const options = parseCliArgs([
    'set',
    '--uid', 'disp-001',
    '--role', 'dispatcher',
    '--active', 'true',
    '--emulator',
  ]);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.changed, true);
  assert.equal(result.revokedRefreshTokens, false);
  assert.deepEqual(result.afterClaims, {
    role: 'dispatcher',
    isActive: true,
    name: 'Officer Dan Ramirez',
    department: 'CDRRMO Operations',
  });
  assert.equal('agency' in result.afterClaims, false);
  assert.equal(auth.calls.setCustomUserClaims.length, 1);
  assert.equal(auth.calls.revokeRefreshTokens.length, 0);
  assert.match(result.tokenRefreshNotice, /sign out and sign back in/i);
});

test('assigns valid admin claims with explicit --active true', async () => {
  const auth = createFakeAuth({
    'admin-001': {
      email: 'elena.gomez@iloilocity.gov.ph',
      customClaims: { name: 'Director Elena Gomez' },
    },
  });

  const options = parseCliArgs([
    'set',
    '--uid', 'admin-001',
    '--role', 'admin',
    '--active', 'true',
    '--emulator',
  ]);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.changed, true);
  assert.deepEqual(result.afterClaims, {
    role: 'admin',
    isActive: true,
    name: 'Director Elena Gomez',
  });
  assert.equal(auth.calls.revokeRefreshTokens.length, 0);
});

test('assigns valid agency claims with exact canonical name', async () => {
  const auth = createFakeAuth({
    'agency-bfp-001': {
      email: 'ops@bfp-iloilo.gov.ph',
    },
  });

  const canonical = 'Bureau of Fire Protection (BFP Iloilo)';
  const options = parseCliArgs([
    'set',
    '--uid', 'agency-bfp-001',
    '--role', 'agency',
    '--agency', canonical,
    '--active', 'true',
    '--emulator',
  ]);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.changed, true);
  assert.equal(result.aliasInfo.wasAlias, false);
  assert.deepEqual(result.afterClaims, {
    role: 'agency',
    agency: canonical,
    isActive: true,
  });
});

test('normalizes approved short agency aliases into exact canonical values before saving', async () => {
  const aliasPairs = [
    ['BFP', 'Bureau of Fire Protection (BFP Iloilo)'],
    ['icer', 'Iloilo City Emergency Response (ICER)'],
    ['ICPO', 'Philippine National Police (ICPO)'],
    ['PNP', 'Philippine National Police (ICPO)'],
    ['CDRRMO', 'CDRRMO Iloilo Operations Center'],
    ['MORE', 'MORE Electric Power Corp (Technical)'],
    ['RED CROSS', 'Philippine Red Cross - Iloilo Chapter'],
    ['PRC', 'Philippine Red Cross - Iloilo Chapter'],
  ];

  for (const [alias, expectedCanonical] of aliasPairs) {
    assert.ok(CANONICAL_AGENCIES.includes(expectedCanonical));
    const resolved = resolveCanonicalAgency(alias);
    assert.equal(resolved.canonical, expectedCanonical);
    assert.equal(resolved.wasAlias, true);
  }

  const auth = createFakeAuth({
    'agency-icer-001': { email: 'responder@icer.gov.ph', customClaims: { badge: 'ICER-07' } },
  });
  const options = parseCliArgs([
    'set',
    '--uid', 'agency-icer-001',
    '--role', 'agency',
    '--agency', 'ICER',
    '--active', 'true',
    '--emulator',
  ]);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.aliasInfo.wasAlias, true);
  assert.equal(result.afterClaims.agency, 'Iloilo City Emergency Response (ICER)');
  assert.equal(result.afterClaims.badge, 'ICER-07');
  assert.match(formatResult(result), /Agency Normalized:/);
});

test('rejects invalid roles (citizen, superadmin, empty, wrong case)', () => {
  for (const badRole of ['citizen', 'superadmin', 'staff', 'ADMIN', '']) {
    assert.throws(
      () => parseCliArgs(['set', '--uid', 'u1', '--role', badRole, '--active', 'true', '--emulator']),
      CliValidationError
    );
  }
});

test('rejects missing or unknown agency for agency role and forbids --agency for dispatcher/admin', () => {
  assert.throws(
    () => parseCliArgs(['set', '--uid', 'u1', '--role', 'agency', '--active', 'true', '--emulator']),
    CliValidationError
  );
  assert.throws(
    () => parseCliArgs(['set', '--uid', 'u1', '--role', 'agency', '--agency', 'Unknown Squad', '--active', 'true', '--emulator']),
    CliValidationError
  );
  assert.throws(
    () => parseCliArgs(['set', '--uid', 'u1', '--role', 'dispatcher', '--agency', 'ICER', '--active', 'true', '--emulator']),
    CliValidationError
  );
  assert.throws(
    () => parseCliArgs(['set', '--uid', 'u1', '--role', 'admin', '--agency', 'ICER', '--active', 'true', '--emulator']),
    CliValidationError
  );
});

test('requires explicit --active true|false on set and rejects malformed booleans/flags', () => {
  assert.throws(
    () => parseCliArgs(['set', '--uid', 'u1', '--role', 'dispatcher', '--emulator']),
    CliValidationError
  );
  for (const badBool of ['yes', '1', '0', 'maybe']) {
    assert.throws(
      () => parseCliArgs(['set', '--uid', 'u1', '--role', 'dispatcher', '--active', badBool, '--emulator']),
      CliValidationError
    );
  }
  assert.throws(() => parseCliArgs(['unknown-cmd', '--uid', 'u1', '--emulator']), CliValidationError);
  assert.throws(() => parseCliArgs(['inspect', '--uid', 'u1', '--unknown-flag', '--emulator']), CliValidationError);
  assert.throws(() => parseCliArgs(['inspect', '--uid', 'bad uid', '--emulator']), CliValidationError);
  assert.throws(() => parseCliArgs(['inspect', '--uid', 'u1', '--dry-run', '--emulator']), CliValidationError);
  assert.throws(() => parseCliArgs(['set', '--uid', 'u1', '--role', 'dispatcher', '--role', 'admin', '--active', 'true', '--emulator']), CliValidationError);
});

test('fails closed for nonexistent Firebase UID without writing', async () => {
  const auth = createFakeAuth({});
  const options = parseCliArgs([
    'set',
    '--uid', 'does-not-exist',
    '--role', 'dispatcher',
    '--active', 'true',
    '--emulator',
  ]);

  await assert.rejects(
    () => executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth }),
    (err) => err instanceof CliOperationalError && /was not found/i.test(err.message)
  );
  assert.equal(auth.calls.setCustomUserClaims.length, 0);
  assert.equal(auth.calls.revokeRefreshTokens.length, 0);
});

test('rejects citizen synthetic-email accounts (@auth.sugid.ph and @login.sugid.invalid)', async () => {
  const auth = createFakeAuth({
    'cit-new': { email: '639171234567@auth.sugid.ph' },
    'cit-legacy': { email: 'citizen.639171234567@login.sugid.invalid' },
    'cit-role': { email: 'someone@example.com', customClaims: { role: 'citizen' } },
  });

  for (const uid of ['cit-new', 'cit-legacy', 'cit-role']) {
    const options = parseCliArgs([
      'set',
      '--uid', uid,
      '--role', 'dispatcher',
      '--active', 'true',
      '--emulator',
    ]);
    await assert.rejects(
      () => executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth }),
      CliValidationError
    );
  }

  assert.equal(auth.calls.setCustomUserClaims.length, 0);
});

test('rejects reserved JWT claim keys and enforces 1000-byte Firebase custom claims limit', async () => {
  const auth = createFakeAuth({
    'reserved-u': { customClaims: { sub: 'bad' } },
    'huge-u': { customClaims: { blob: 'x'.repeat(980) } },
  });

  await assert.rejects(
    () => executeStaffClaimsCommand({
      options: parseCliArgs(['set', '--uid', 'reserved-u', '--role', 'admin', '--active', 'true', '--emulator']),
      target: EMULATOR_TARGET,
      auth,
    }),
    CliValidationError
  );

  await assert.rejects(
    () => executeStaffClaimsCommand({
      options: parseCliArgs(['set', '--uid', 'huge-u', '--role', 'admin', '--active', 'true', '--emulator']),
      target: EMULATOR_TARGET,
      auth,
    }),
    (err) => err instanceof CliValidationError && /1000-byte limit/.test(err.message)
  );
  assert.equal(auth.calls.setCustomUserClaims.length, 0);
});

test('deactivate sets isActive: false, preserves role/agency/unrelated claims, and revokes refresh tokens', async () => {
  const auth = createFakeAuth({
    'agency-001': {
      email: 'unit1@icer.gov.ph',
      customClaims: {
        role: 'agency',
        agency: 'Iloilo City Emergency Response (ICER)',
        isActive: true,
        name: 'ICER Lead',
      },
    },
  });

  const options = parseCliArgs(['deactivate', '--uid', 'agency-001', '--emulator']);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.changed, true);
  assert.equal(result.revokedRefreshTokens, true);
  assert.deepEqual(result.afterClaims, {
    role: 'agency',
    agency: 'Iloilo City Emergency Response (ICER)',
    isActive: false,
    name: 'ICER Lead',
  });
  assert.deepEqual(auth.calls.revokeRefreshTokens, ['agency-001']);
  assert.match(result.tokenRefreshNotice, /1 hour/i);
});

test('set --active false also revokes refresh tokens', async () => {
  const auth = createFakeAuth({
    'disp-002': { email: 'disp2@iloilocity.gov.ph' },
  });

  const options = parseCliArgs([
    'set',
    '--uid', 'disp-002',
    '--role', 'dispatcher',
    '--active', 'false',
    '--emulator',
  ]);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.afterClaims.isActive, false);
  assert.equal(result.revokedRefreshTokens, true);
  assert.deepEqual(auth.calls.revokeRefreshTokens, ['disp-002']);
});

test('activate requires valid existing staff role/agency and fails closed otherwise', async () => {
  const auth = createFakeAuth({
    'unprovisioned': { email: 'new@iloilocity.gov.ph' },
    'agency-missing': {
      email: 'broken@icer.gov.ph',
      customClaims: { role: 'agency', isActive: false },
    },
    'disp-valid': {
      email: 'disp@iloilocity.gov.ph',
      customClaims: { role: 'dispatcher', isActive: false, department: 'CDRRMO' },
    },
  });

  await assert.rejects(
    () => executeStaffClaimsCommand({
      options: parseCliArgs(['activate', '--uid', 'unprovisioned', '--emulator']),
      target: EMULATOR_TARGET,
      auth,
    }),
    CliValidationError
  );

  await assert.rejects(
    () => executeStaffClaimsCommand({
      options: parseCliArgs(['activate', '--uid', 'agency-missing', '--emulator']),
      target: EMULATOR_TARGET,
      auth,
    }),
    CliValidationError
  );

  const ok = await executeStaffClaimsCommand({
    options: parseCliArgs(['activate', '--uid', 'disp-valid', '--emulator']),
    target: EMULATOR_TARGET,
    auth,
  });
  assert.deepEqual(ok.afterClaims, {
    role: 'dispatcher',
    isActive: true,
    department: 'CDRRMO',
  });
  assert.equal(auth.calls.revokeRefreshTokens.length, 0);
});

test('revoke removes role/isActive/agency while preserving unrelated claims and revoking refresh tokens', async () => {
  const auth = createFakeAuth({
    'agency-offboard': {
      email: 'former@bfp-iloilo.gov.ph',
      customClaims: {
        role: 'agency',
        agency: 'Bureau of Fire Protection (BFP Iloilo)',
        isActive: true,
        name: 'Former Responder',
      },
    },
  });

  const options = parseCliArgs(['revoke', '--uid', 'agency-offboard', '--emulator']);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.changed, true);
  assert.equal(result.revokedRefreshTokens, true);
  assert.deepEqual(result.afterClaims, { name: 'Former Responder' });
  assert.deepEqual(auth.calls.revokeRefreshTokens, ['agency-offboard']);
});

test('dry-run validates and computes diff with zero writes and zero token revocations', async () => {
  const auth = createFakeAuth({
    'disp-dry': {
      email: 'dry@iloilocity.gov.ph',
      customClaims: { role: 'dispatcher', isActive: true, name: 'Dry Run' },
    },
  });

  const options = parseCliArgs(['deactivate', '--uid', 'disp-dry', '--dry-run', '--emulator']);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });

  assert.equal(result.dryRun, true);
  assert.equal(result.changed, false);
  assert.equal(result.beforeClaims.isActive, true);
  assert.equal(result.afterClaims.isActive, false);
  assert.equal(result.willRevokeRefreshTokens, true);
  assert.equal(auth.calls.setCustomUserClaims.length, 0);
  assert.equal(auth.calls.revokeRefreshTokens.length, 0);
  assert.equal(auth.users.get('disp-dry').customClaims.isActive, true);
  assert.match(formatResult(result), /DRY RUN \(NO CHANGES WRITTEN\)/);
});

test('inspect displays existing claims safely without exposing secrets or mutating user', async () => {
  const auth = createFakeAuth({
    'admin-inspect': {
      email: 'director@iloilocity.gov.ph',
      customClaims: { role: 'admin', isActive: true, name: 'Director' },
    },
  });

  const options = parseCliArgs(['inspect', '--uid', 'admin-inspect', '--emulator']);
  const result = await executeStaffClaimsCommand({ options, target: EMULATOR_TARGET, auth });
  const output = formatResult(result);

  assert.equal(result.changed, false);
  assert.deepEqual(result.user.customClaims, { role: 'admin', isActive: true, name: 'Director' });
  assert.equal(auth.calls.setCustomUserClaims.length, 0);
  assert.match(output, /Staff Account Inspection/);
  assert.match(output, /admin-inspect/);
  assert.doesNotMatch(output, /private_key|passwordHash/i);
});

test('enforces strict emulator vs production target separation and --confirm-production', () => {
  const noTarget = parseCliArgs(['inspect', '--uid', 'u1']);
  assert.throws(() => resolveTargetEnvironment(noTarget, { env: {} }), CliValidationError);

  const emuProd = parseCliArgs(['inspect', '--uid', 'u1', '--emulator', '--project', 'sugid-5f349']);
  assert.throws(() => resolveTargetEnvironment(emuProd, { env: {} }), CliValidationError);

  const conflict = parseCliArgs(['set', '--uid', 'u1', '--role', 'admin', '--active', 'true', '--emulator', '--confirm-production']);
  assert.throws(() => resolveTargetEnvironment(conflict, { env: {} }), CliValidationError);

  const prodWriteNoConfirm = parseCliArgs(['set', '--uid', 'u1', '--role', 'admin', '--active', 'true', '--project', 'sugid-5f349']);
  assert.throws(
    () => resolveTargetEnvironment(prodWriteNoConfirm, {
      env: { GOOGLE_APPLICATION_CREDENTIALS: '/fake/key.json' },
      existsSync: () => true,
    }),
    (err) => err instanceof CliValidationError && /--confirm-production/.test(err.message)
  );

  const envBleed = parseCliArgs(['inspect', '--uid', 'u1', '--project', 'sugid-5f349']);
  assert.throws(
    () => resolveTargetEnvironment(envBleed, {
      env: { FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099', GOOGLE_APPLICATION_CREDENTIALS: '/fake/key.json' },
      existsSync: () => true,
    }),
    CliValidationError
  );

  const prodWriteConfirmed = parseCliArgs([
    'set', '--uid', 'u1', '--role', 'admin', '--active', 'true', '--project', 'sugid-5f349', '--confirm-production',
  ]);
  assert.throws(
    () => resolveTargetEnvironment(prodWriteConfirmed, {
      env: {},
      existsSync: () => false,
    }),
    (err) => err instanceof CliOperationalError && /Missing Firebase Admin credentials/i.test(err.message)
  );

  assert.throws(
    () => resolveTargetEnvironment(prodWriteConfirmed, {
      env: { GOOGLE_APPLICATION_CREDENTIALS: 'C:\\secret\\missing-key.json' },
      existsSync: () => false,
    }),
    (err) => err instanceof CliOperationalError
      && /does not exist/i.test(err.message)
      && !err.message.includes('missing-key.json')
  );

  const prodTarget = resolveTargetEnvironment(prodWriteConfirmed, {
    env: { GOOGLE_APPLICATION_CREDENTIALS: 'C:\\outside-repo\\sa.json' },
    existsSync: () => true,
  });
  assert.equal(prodTarget.mode, 'production');
  assert.equal(prodTarget.projectId, 'sugid-5f349');

  const prodDryRun = parseCliArgs([
    'set', '--uid', 'u1', '--role', 'admin', '--active', 'true', '--project', 'sugid-5f349', '--dry-run',
  ]);
  const prodDryTarget = resolveTargetEnvironment(prodDryRun, {
    env: { GOOGLE_APPLICATION_CREDENTIALS: 'C:\\outside-repo\\sa.json' },
    existsSync: () => true,
  });
  assert.equal(prodDryTarget.mode, 'production');
});
