#!/usr/bin/env node
'use strict';

const {
  applicationDefault,
  deleteApp,
  initializeApp,
} = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const {
  CliOperationalError,
  CliValidationError,
  executeStaffClaimsCommand,
  formatResult,
  getUsageText,
  parseCliArgs,
  resolveTargetEnvironment,
} = require('./staff_claims_lib.cjs');

async function runCli(argv, io = { stdout: process.stdout, stderr: process.stderr }) {
  let app = null;
  const previousEmulatorHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
  let mutatedEmulatorHost = false;

  try {
    const options = parseCliArgs(argv);
    if (options.command === 'help') {
      io.stdout.write(`${getUsageText()}\n`);
      return 0;
    }

    const target = resolveTargetEnvironment(options);
    const appName = `sugid-staff-claims-${process.pid}-${Date.now()}`;

    if (target.mode === 'emulator') {
      process.env.FIREBASE_AUTH_EMULATOR_HOST = target.emulatorHost;
      mutatedEmulatorHost = true;
      app = initializeApp({ projectId: target.projectId }, appName);
    } else {
      app = initializeApp(
        {
          credential: applicationDefault(),
          projectId: target.projectId,
        },
        appName
      );
    }

    const result = await executeStaffClaimsCommand({
      options,
      target,
      auth: getAuth(app),
    });
    io.stdout.write(`${formatResult(result)}\n`);
    return 0;
  } catch (error) {
    if (error instanceof CliValidationError || error instanceof CliOperationalError) {
      io.stderr.write(`Error: ${error.message}\n`);
      return error.exitCode;
    }
    io.stderr.write(`Error: ${error && error.message ? error.message : String(error)}\n`);
    return 1;
  } finally {
    if (app) {
      try {
        await deleteApp(app);
      } catch (_) {
      }
    }
    if (mutatedEmulatorHost) {
      if (previousEmulatorHost === undefined) {
        delete process.env.FIREBASE_AUTH_EMULATOR_HOST;
      } else {
        process.env.FIREBASE_AUTH_EMULATOR_HOST = previousEmulatorHost;
      }
    }
  }
}

if (require.main === module) {
  runCli(process.argv.slice(2)).then((code) => {
    process.exitCode = code;
  });
}

module.exports = { runCli };
