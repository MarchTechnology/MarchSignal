'use strict';
// Isolated synthetic negative control. No npm install, no actual CLI modification.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const temp = fs.mkdtempSync(path.join(os.tmpdir(),'MarchSignal-child-test-'));
const env = {...process.env};
for (const key of Object.keys(env)) {
  if (/^(NODE_OPTIONS$|MARCHSIGNAL_PROBE_)/i.test(key)) delete env[key];
}
try {
  const context = path.join(temp,'context.env');
  const preload = path.join(__dirname,'NpmChildPreload.cjs');
  const trace = path.join(temp,'trace.jsonl');
  const entry = path.join(temp,'check.cjs');
  const values = {
    MARCHSIGNAL_PROBE_NPM_ROOT:temp,
    MARCHSIGNAL_PROBE_TRACE:trace,
    MARCHSIGNAL_PROBE_FIXTURE:path.join(temp,'fixture.tgz'),
    MARCHSIGNAL_PROBE_ENV_FILE:context,
    MARCHSIGNAL_PROBE_PRELOAD:preload
  };
  fs.writeFileSync(context,Object.entries(values).map(([k,v])=>k+'="'+v+'"').join('\n')+'\n');
  fs.writeFileSync(entry,"const assert=require('node:assert/strict'); assert(!Object.keys(process.env).some(k=>/^MARCHSIGNAL_PROBE_/i.test(k))); assert(!process.execArgv.some(a=>a.startsWith('--env-file=')||a.startsWith('--require='))); console.log('native executed once');");
  const result=spawnSync(process.execPath,['--env-file='+context,'--require='+preload,entry],{env,encoding:'utf8'});
  assert.ifError(result.error);
  assert.equal(result.status,0,result.stderr);
  assert.equal(result.stdout.trim(),'native executed once');
  assert.equal(fs.existsSync(trace),false);
  console.log('PASS: Per-child context cleanup, ineligible entry passthrough and no trace.');
} finally {
  fs.rmSync(temp,{recursive:true,force:true});
}
