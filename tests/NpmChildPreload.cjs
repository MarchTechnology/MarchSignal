'use strict';
// Diagnostic only: context arrives via Node's per-invocation --env-file,
// not via any change to the PowerShell process environment.
(() => {
  const { isMainThread } = require('node:worker_threads');
  if (!isMainThread) return;
  const root = process.env.MARCHSIGNAL_PROBE_NPM_ROOT;
  const trace = process.env.MARCHSIGNAL_PROBE_TRACE;
  const tar = process.env.MARCHSIGNAL_PROBE_FIXTURE;
  const context = process.env.MARCHSIGNAL_PROBE_ENV_FILE;
  const preload = process.env.MARCHSIGNAL_PROBE_PRELOAD;
  if (!root || !trace || !tar || !context || !preload) return;
  const flags = ['--env-file='+context, '--require='+preload];
  if (!flags.every(flag => process.execArgv.includes(flag))) return;
  const fs = require('node:fs');
  const path = require('node:path');
  try {
    if (fs.realpathSync(preload) !== fs.realpathSync(__filename)) return;
    if (Object.hasOwn(process.env,'NODE_OPTIONS')) return;
    if (!process.argv[1] || !process.stdin.isTTY || !process.stdout.isTTY) return;
    const entry = fs.realpathSync(process.argv[1]);
    const npm = fs.realpathSync(path.join(root,'bin','npm-cli.js'));
    const npx = fs.realpathSync(path.join(root,'bin','npx-cli.js'));
    if (!(entry === npx || (entry === npm && process.argv[2] === 'exec'))) return;
    if (!process.argv.includes('--package='+tar) ||
        !process.argv.includes('--call=node child-check.cjs') ||
        !process.argv.includes('--offline') || !process.argv.includes('--ignore-scripts')) return;
    require('./NpmPromptBoundary.cjs');
  } catch {
    // Unsupported fingerprint or instrumentation error: native command continues.
    // Missing READY fails the diagnostic harness rather than triggering a retry.
  } finally {
    // Avoid forwarding diagnostic options through conventional fork()/Worker execArgv
    // or through the inherited environment. Do not touch unrelated options.
    for (let i=process.execArgv.length-1; i>=0; i--) {
      if (flags.includes(process.execArgv[i])) process.execArgv.splice(i,1);
    }
    for (const key of ['MARCHSIGNAL_PROBE_NPM_ROOT','MARCHSIGNAL_PROBE_TRACE',
      'MARCHSIGNAL_PROBE_FIXTURE','MARCHSIGNAL_PROBE_ENV_FILE','MARCHSIGNAL_PROBE_PRELOAD']) {
      delete process.env[key];
    }
  }
})();
