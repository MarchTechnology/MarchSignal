'use strict';
// Diagnostic adapter only. A temporary NODE_OPTIONS may reach other Node processes;
// only the exact synthetic fixture invocation is eligible. Never inspect answers.
(() => {
  const root = process.env.MARCHSIGNAL_PROBE_NPM_ROOT;
  const trace = process.env.MARCHSIGNAL_PROBE_TRACE;
  const tar = process.env.MARCHSIGNAL_PROBE_FIXTURE;
  const options = process.env.MARCHSIGNAL_PROBE_NODE_OPTIONS;
  if (!root || !trace || !tar || !options || process.env.NODE_OPTIONS !== options) return;
  const fs = require('node:fs');
  const path = require('node:path');
  let eligible = false;
  try {
    if (!process.argv[1] || !process.stdin.isTTY || !process.stdout.isTTY) return;
    const entry = fs.realpathSync(process.argv[1]);
    const npm = fs.realpathSync(path.join(root,'bin','npm-cli.js'));
    const npx = fs.realpathSync(path.join(root,'bin','npx-cli.js'));
    if (!(entry === npx || (entry === npm && process.argv[2] === 'exec'))) return;
    if (!process.argv.includes('--package='+tar) ||
        !process.argv.includes('--call=echo MARCHSIGNAL_FIXTURE_EXECUTED') ||
        !process.argv.includes('--offline') || !process.argv.includes('--ignore-scripts')) return;
    eligible = true;
    // The accepted target must not propagate our preload to package children.
    delete process.env.NODE_OPTIONS;
    require('./NpmPromptBoundary.cjs');
  } catch {
    // Unsupported implementation or diagnostic failure must not abort npm.
    // The parent expects READY, so a silent bypass is a test failure, not success.
  } finally {
    if (eligible) {
      for (const key of ['MARCHSIGNAL_PROBE_NPM_ROOT','MARCHSIGNAL_PROBE_TRACE',
        'MARCHSIGNAL_PROBE_FIXTURE','MARCHSIGNAL_PROBE_NODE_OPTIONS']) delete process.env[key];
    }
  }
})();
