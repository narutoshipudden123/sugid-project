const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const bridgeSource = fs.readFileSync(
  path.join(__dirname, '..', 'web', 'js', 'sugid_bridge.js'),
  'utf8',
);

test('clears legacy incident cache without exposing report persistence APIs', () => {
  const removedKeys = [];
  const window = {
    localStorage: {
      removeItem(key) {
        removedKeys.push(key);
      },
    },
  };
  const context = {
    window,
    console: { log() {}, warn() {}, error() {} },
  };

  vm.runInNewContext(bridgeSource, context);

  assert.deepEqual(removedKeys, ['sugid_offline_reports']);
  assert.equal(window.sugidBridge.saveReportOffline, undefined);
  assert.equal(window.sugidBridge.getOfflineReports, undefined);
});

test('initializes the bridge when browser storage is unavailable', () => {
  const window = {
    localStorage: {
      removeItem() {
        throw new Error('storage unavailable');
      },
    },
  };
  const warnings = [];
  const context = {
    window,
    console: {
      log() {},
      warn(message) {
        warnings.push(message);
      },
      error() {},
    },
  };

  vm.runInNewContext(bridgeSource, context);

  assert.ok(window.sugidBridge);
  assert.equal(warnings.length, 1);
});
