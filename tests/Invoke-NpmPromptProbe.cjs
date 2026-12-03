'use strict';
// Fresh local fixture and private cache for every invocation. No remote package downloads.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const [root, mode, bridgeTrace] = process.argv.slice(2);
if (!root || !['BaselineDecline','Decline','No','Yes','Accept'].includes(mode)) throw new Error('Invalid probe mode');
if (process.platform !== 'win32' || !process.stdin.isTTY || !process.stdout.isTTY) throw new Error('Interactive Windows console required');
if (process.env.NODE_OPTIONS || process.env.CI) throw new Error('Expected no NODE_OPTIONS or CI for this probe');
const cli = path.join(root, 'bin', 'npm-cli.js');
const meta = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
if (meta.name !== 'npm' || meta.version !== '11.19.0') throw new Error('Expected npm 11.19.0');
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'MarchSignal-npm-probe-'));
const env = { ...process.env };
for (const k of Object.keys(env)) {
  if (/^npm_config_/i.test(k) || /^MARCHSIGNAL_PROBE_/i.test(k)) delete env[k];
}
const userconfig = path.join(work,'user.npmrc');
const globalconfig = path.join(work,'global.npmrc');
const fixture = path.join(work,'fixture');
const cwd = path.join(work,'project');
const trace = bridgeTrace ? path.resolve(bridgeTrace) : path.join(work,'trace.jsonl');
const common = [
  '--offline','--ignore-scripts','--no-audit','--no-fund','--no-update-notifier',
  '--userconfig='+userconfig,'--globalconfig='+globalconfig,
  '--cache='+path.join(work,'cache')
];
function run(args, childEnv = env) {
  const r = spawnSync(process.execPath, args, { cwd, env: childEnv, stdio: 'inherit', windowsHide: false });
  if (r.error) throw r.error;
  return r;
}
try {
  fs.mkdirSync(fixture);
  fs.mkdirSync(cwd);
  fs.writeFileSync(userconfig,'');
  fs.writeFileSync(globalconfig,'');
  fs.writeFileSync(path.join(fixture,'package.json'), JSON.stringify({name:'marchsignal-local-probe',version:'1.0.0',description:'Synthetic offline fixture'}));
  fs.writeFileSync(path.join(cwd,'package.json'), JSON.stringify({name:'marchsignal-probe-project',version:'1.0.0',private:true}));
  const pack = run([cli,...common,'pack',fixture,'--pack-destination='+work,'--quiet']);
  if (pack.status !== 0) throw new Error('Local pack failed: '+pack.status);
  const tar = path.join(work,'marchsignal-local-probe-1.0.0.tgz');
  if (!fs.existsSync(tar)) throw new Error('Fixture tarball not found');
  const instrumented = mode !== 'BaselineDecline';
  const args = instrumented ? ['--require',path.join(__dirname,'NpmPromptBoundary.cjs'),cli] : [cli];
  const childEnv = instrumented ? {...env,MARCHSIGNAL_PROBE_NPM_ROOT:root,MARCHSIGNAL_PROBE_TRACE:trace} : env;
  const choice = mode === 'No' ? ['--no'] : mode === 'Yes' ? ['--yes'] : [];
  console.log('Probe '+mode+' | Node '+process.version+' | npm '+meta.version);
  if (mode.endsWith('Decline') || mode === 'Accept') console.log('At native confirmation, type '+(mode==='Accept'?'y':'n')+'. '+(bridgeTrace?'Switch away and click INTERACTION before answering.':'No notification is expected in this diagnostic.'));
  const result = run([...args,...common,'exec',...choice,'--package='+tar,'--call=echo MARCHSIGNAL_FIXTURE_EXECUTED'],childEnv);
  const events = fs.existsSync(trace) ? fs.readFileSync(trace,'utf8').trim().split(/\r?\n/).filter(Boolean).map(JSON.parse) : [];
  const count = e => events.filter(x=>x.event===e).length;
  const begin = events.filter(e=>e.event==='BEGIN');
  const end = events.filter(e=>e.event==='END');
  const paired = begin.every(e=>end.filter(x=>x.id===e.id&&x.pid===e.pid).length===1) && begin.length===end.length;
  const expected = ['Decline','Accept'].includes(mode) ? 1 : 0;
  const expectedExit = ['Yes','Accept'].includes(mode) ? result.status===0 : Number.isInteger(result.status)&&result.status!==0;
  const pass = expectedExit && !result.signal && count('READY')===(instrumented?1:0) && count('BEGIN')===expected && count('END')===expected && paired;
  console.log(JSON.stringify({ case:mode, node:process.version, npm:meta.version, exitCode:result.status, signal:result.signal, ready:count('READY'), begins:count('BEGIN'), ends:count('END'), paired, pass, events },null,2));
  process.exitCode = pass ? 0 : 1;
} finally {
  fs.rmSync(work,{recursive:true,force:true,maxRetries:3,retryDelay:100});
}
