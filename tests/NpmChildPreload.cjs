'use strict';
// Diagnostic only: context arrives via Node's per-invocation --env-file.
// Fixed status codes only; never print paths, prompt, options, or answers.
(() => {
  const { isMainThread } = require('node:worker_threads');
  if (!isMainThread) return;
  const root = process.env.MARCHSIGNAL_PROBE_NPM_ROOT;
  const trace = process.env.MARCHSIGNAL_PROBE_TRACE;
  const tar = process.env.MARCHSIGNAL_PROBE_FIXTURE;
  const context = process.env.MARCHSIGNAL_PROBE_ENV_FILE;
  const preload = process.env.MARCHSIGNAL_PROBE_PRELOAD;
  const report = status => {
    try { process.stderr.write('[MarchSignal child probe] '+status+'\n'); } catch {}
  };
  if (!root || !trace || !tar || !context || !preload) {
    report('SKIP_CONTEXT_MISSING');
    return;
  }
  const flags = ['--env-file='+context, '--require='+preload];
  if (!flags.every(flag => process.execArgv.includes(flag))) {
    report('SKIP_FLAG_MISMATCH');
    return;
  }
  const fs = require('node:fs');
  const path = require('node:path');
  let status = 'SKIP_PATH_CONTROL';
  try {
    if ([root,trace,tar,context,preload].some(v=>/[\x00\r\n]/.test(v))) return;
    status = 'SKIP_PRELOAD_PATH';
    if (fs.realpathSync(preload) !== fs.realpathSync(__filename)) return;
    status = 'SKIP_NODE_OPTIONS';
    if (Object.hasOwn(process.env,'NODE_OPTIONS')) return;
    status = 'SKIP_NON_TTY';
    if (!process.argv[1] || !process.stdin.isTTY || !process.stdout.isTTY) return;
    status = 'SKIP_ENTRY';
    const entry = fs.realpathSync(process.argv[1]);
    const npm = fs.realpathSync(path.join(root,'bin','npm-cli.js'));
    const npx = fs.realpathSync(path.join(root,'bin','npx-cli.js'));
    if (!(entry === npx || (entry === npm && process.argv[2] === 'exec'))) return;
    status = 'SKIP_FIXTURE';
    if (!process.argv.includes('--package='+tar) ||
        !process.argv.includes('--call=node child-check.cjs') ||
        !process.argv.includes('--offline') || !process.argv.includes('--ignore-scripts')) return;
    status = 'BOUNDARY_ERROR';
    require('./NpmPromptBoundary.cjs');
    status = 'BOUNDARY_LOADED';
  } catch {
    // Preserve native execution. The current fixed stage identifies the failed guard.
  } finally {
    for (let i=process.execArgv.length-1; i>=0; i--) {
      if (flags.includes(process.execArgv[i])) process.execArgv.splice(i,1);
    }
    for (const key of ['MARCHSIGNAL_PROBE_NPM_ROOT','MARCHSIGNAL_PROBE_TRACE',
      'MARCHSIGNAL_PROBE_FIXTURE','MARCHSIGNAL_PROBE_ENV_FILE','MARCHSIGNAL_PROBE_PRELOAD']) {
      delete process.env[key];
    }
    report(status);
  }
})();
