'use strict';

const { assert } = require('chai');
const { deleteApp, initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { runCli } = require('../../scripts/staff_claims_cli.cjs');

const EMULATOR_HOST = '127.0.0.1:9099';
const EMULATOR_PROJECT_ID = 'demo-sugid';

function captureIo() {
  let stdout = '';
  let stderr = '';
  return {
    io: {
      stdout: { write(chunk) { stdout += String(chunk); } },
      stderr: { write(chunk) { stderr += String(chunk); } },
    },
    getStdout: () => stdout,
    getStderr: () => stderr,
  };
}

describe('Staff Claims CLI (Firebase Auth Emulator)', function() {
  this.timeout(30000);

  let previousEmulatorHost;
  let adminApp;
  let adminAuth;
  const createdUids = [];
  let uidCounter = 0;

  function nextUid(prefix) {
    uidCounter += 1;
    return `${prefix}-${process.pid}-${Date.now()}-${uidCounter}`;
  }

  async function createTestUser({ uid, email, customClaims }) {
    const record = await adminAuth.createUser({
      uid,
      email,
      password: 'TestPassword123!',
    });
    createdUids.push(record.uid);
    if (customClaims) {
      await adminAuth.setCustomUserClaims(record.uid, customClaims);
    }
    return record;
  }

  before(function() {
    previousEmulatorHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
    process.env.FIREBASE_AUTH_EMULATOR_HOST = EMULATOR_HOST;
    const appName = `staff-claims-emu-suite-${process.pid}-${Date.now()}`;
    adminApp = initializeApp({ projectId: EMULATOR_PROJECT_ID }, appName);
    adminAuth = getAuth(adminApp);
  });

  afterEach(async function() {
    while (createdUids.length > 0) {
      const uid = createdUids.pop();
      try {
        await adminAuth.deleteUser(uid);
      } catch (_) {
      }
    }
  });

  after(async function() {
    if (adminApp) {
      await deleteApp(adminApp);
    }
    if (previousEmulatorHost === undefined) {
      delete process.env.FIREBASE_AUTH_EMULATOR_HOST;
    } else {
      process.env.FIREBASE_AUTH_EMULATOR_HOST = previousEmulatorHost;
    }
  });

  it('sets valid dispatcher claims, removes stale agency, and preserves unrelated claims', async function() {
    const uid = nextUid('emu-disp');
    await createTestUser({
      uid,
      email: `${uid}@iloilocity.gov.ph`,
      customClaims: {
        role: 'agency',
        agency: 'Iloilo City Emergency Response (ICER)',
        isActive: false,
        name: 'Officer Dan Ramirez',
        department: 'CDRRMO Operations',
      },
    });

    const cap = captureIo();
    const code = await runCli([
      'set',
      '--uid', uid,
      '--role', 'dispatcher',
      '--active', 'true',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 0, cap.getStderr());
    assert.include(cap.getStdout(), 'UPDATED & CONFIRMED');
    assert.include(cap.getStdout(), 'sign out and sign back in');

    const updated = await adminAuth.getUser(uid);
    assert.deepEqual(updated.customClaims, {
      role: 'dispatcher',
      isActive: true,
      name: 'Officer Dan Ramirez',
      department: 'CDRRMO Operations',
    });
  });

  it('sets valid admin claims on emulator user', async function() {
    const uid = nextUid('emu-admin');
    await createTestUser({
      uid,
      email: `${uid}@iloilocity.gov.ph`,
    });

    const cap = captureIo();
    const code = await runCli([
      'set',
      '--uid', uid,
      '--role', 'admin',
      '--active', 'true',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 0, cap.getStderr());
    const updated = await adminAuth.getUser(uid);
    assert.deepEqual(updated.customClaims, {
      role: 'admin',
      isActive: true,
    });
  });

  it('sets agency claims and normalizes short alias ICER to exact canonical agency string', async function() {
    const uid = nextUid('emu-agency');
    await createTestUser({
      uid,
      email: `${uid}@icer.gov.ph`,
      customClaims: { badge: 'ICER-04' },
    });

    const cap = captureIo();
    const code = await runCli([
      'set',
      '--uid', uid,
      '--role', 'agency',
      '--agency', 'ICER',
      '--active', 'true',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 0, cap.getStderr());
    assert.include(cap.getStdout(), 'Iloilo City Emergency Response (ICER)');

    const updated = await adminAuth.getUser(uid);
    assert.deepEqual(updated.customClaims, {
      role: 'agency',
      agency: 'Iloilo City Emergency Response (ICER)',
      isActive: true,
      badge: 'ICER-04',
    });
  });

  it('inspects existing claims read-only without mutating the user', async function() {
    const uid = nextUid('emu-inspect');
    await createTestUser({
      uid,
      email: `${uid}@bfp-iloilo.gov.ph`,
      customClaims: {
        role: 'agency',
        agency: 'Bureau of Fire Protection (BFP Iloilo)',
        isActive: true,
      },
    });

    const cap = captureIo();
    const code = await runCli([
      'inspect',
      '--uid', uid,
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 0, cap.getStderr());
    assert.include(cap.getStdout(), 'Staff Account Inspection');
    assert.include(cap.getStdout(), 'Bureau of Fire Protection (BFP Iloilo)');

    const after = await adminAuth.getUser(uid);
    assert.deepEqual(after.customClaims, {
      role: 'agency',
      agency: 'Bureau of Fire Protection (BFP Iloilo)',
      isActive: true,
    });
  });

  it('performs zero writes in --dry-run mode on Auth Emulator', async function() {
    const uid = nextUid('emu-dry');
    await createTestUser({
      uid,
      email: `${uid}@iloilocity.gov.ph`,
      customClaims: {
        role: 'dispatcher',
        isActive: true,
        name: 'Dry Test',
      },
    });

    const cap = captureIo();
    const code = await runCli([
      'deactivate',
      '--uid', uid,
      '--dry-run',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 0, cap.getStderr());
    assert.include(cap.getStdout(), 'DRY RUN (NO CHANGES WRITTEN)');

    const after = await adminAuth.getUser(uid);
    assert.deepEqual(after.customClaims, {
      role: 'dispatcher',
      isActive: true,
      name: 'Dry Test',
    });
  });

  it('deactivates, reactivates, and revokes staff claims while preserving unrelated claims', async function() {
    const uid = nextUid('emu-lifecycle');
    await createTestUser({
      uid,
      email: `${uid}@icpo.gov.ph`,
      customClaims: {
        role: 'agency',
        agency: 'Philippine National Police (ICPO)',
        isActive: true,
        unit: 'ICPO-ALPHA',
      },
    });

    const deactCap = captureIo();
    const deactCode = await runCli([
      'deactivate',
      '--uid', uid,
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], deactCap.io);
    assert.equal(deactCode, 0, deactCap.getStderr());
    assert.include(deactCap.getStdout(), 'Revoked Refresh Token: true');

    const afterDeact = await adminAuth.getUser(uid);
    assert.deepEqual(afterDeact.customClaims, {
      role: 'agency',
      agency: 'Philippine National Police (ICPO)',
      isActive: false,
      unit: 'ICPO-ALPHA',
    });
    assert.isString(afterDeact.tokensValidAfterTime);

    const actCap = captureIo();
    const actCode = await runCli([
      'activate',
      '--uid', uid,
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], actCap.io);
    assert.equal(actCode, 0, actCap.getStderr());

    const afterAct = await adminAuth.getUser(uid);
    assert.deepEqual(afterAct.customClaims, {
      role: 'agency',
      agency: 'Philippine National Police (ICPO)',
      isActive: true,
      unit: 'ICPO-ALPHA',
    });

    const revCap = captureIo();
    const revCode = await runCli([
      'revoke',
      '--uid', uid,
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], revCap.io);
    assert.equal(revCode, 0, revCap.getStderr());
    assert.include(revCap.getStdout(), 'Revoked Refresh Token: true');

    const afterRev = await adminAuth.getUser(uid);
    assert.deepEqual(afterRev.customClaims, { unit: 'ICPO-ALPHA' });
  });

  it('rejects citizen synthetic-email accounts on Auth Emulator with zero claims written', async function() {
    const uid = nextUid('emu-citizen');
    await createTestUser({
      uid,
      email: '639171234567@auth.sugid.ph',
    });

    const cap = captureIo();
    const code = await runCli([
      'set',
      '--uid', uid,
      '--role', 'dispatcher',
      '--active', 'true',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], cap.io);

    assert.equal(code, 2);
    assert.include(cap.getStderr(), 'synthetic citizen email');

    const after = await adminAuth.getUser(uid);
    assert.isUndefined(after.customClaims);
  });

  it('fails closed for nonexistent UID, invalid role, unknown agency, and non-demo project ID in emulator mode', async function() {
    const missingCap = captureIo();
    const missingCode = await runCli([
      'set',
      '--uid', 'nonexistent-uid-404',
      '--role', 'admin',
      '--active', 'true',
      '--emulator',
      '--emulator-host', EMULATOR_HOST,
    ], missingCap.io);
    assert.equal(missingCode, 1);
    assert.include(missingCap.getStderr(), 'was not found');

    const badRoleCap = captureIo();
    const badRoleCode = await runCli([
      'set',
      '--uid', 'any-uid',
      '--role', 'superadmin',
      '--active', 'true',
      '--emulator',
    ], badRoleCap.io);
    assert.equal(badRoleCode, 2);

    const badAgencyCap = captureIo();
    const badAgencyCode = await runCli([
      'set',
      '--uid', 'any-uid',
      '--role', 'agency',
      '--agency', 'Nonexistent Agency',
      '--active', 'true',
      '--emulator',
    ], badAgencyCap.io);
    assert.equal(badAgencyCode, 2);

    const prodGuardCap = captureIo();
    const prodGuardCode = await runCli([
      'set',
      '--uid', 'any-uid',
      '--role', 'admin',
      '--active', 'true',
      '--emulator',
      '--project', 'sugid-5f349',
    ], prodGuardCap.io);
    assert.equal(prodGuardCode, 2);
    assert.include(prodGuardCap.getStderr(), 'non-demo project');
  });
});
