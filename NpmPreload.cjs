'use strict';
// Opt-in per-invocation instrumentation of the exact tested npm exec confirmation.
// No input interception, options inspection, automatic answer, or native retry.
(() => {
  const { isMainThread } = require('node:worker_threads');
  if (!isMainThread) return;
  const keys = ['MARCHSIGNAL_NPM_ROOT','MARCHSIGNAL_NPM_TRACE','MARCHSIGNAL_NPM_CONTEXT','MARCHSIGNAL_NPM_PRELOAD'];
  const [root,trace,context,preload] = keys.map(k=>process.env[k]);
  if (!root || !trace || !context || !preload) return;
  const flags = ['--env-file='+context,'--require='+preload];
  if (!flags.every(flag=>process.execArgv.includes(flag))) return;
  try {
    const fs = require('node:fs');
    const path = require('node:path');
    const crypto = require('node:crypto');
    const {createRequire} = require('node:module');
    if (process.version !== 'v24.21.0' || Object.hasOwn(process.env,'NODE_OPTIONS') ||
        !process.argv[1] || !process.stdin.isTTY || !process.stdout.isTTY ||
        [root,trace,context,preload].some(v=>/[\x00\r\n]/.test(v))) return;
    const real = fs.realpathSync;
    if (real(preload) !== real(__filename)) return;
    const cli = real(process.argv[1]);
    if (!(cli === real(path.join(root,'bin','npx-cli.js')) ||
        (cli === real(path.join(root,'bin','npm-cli.js')) && process.argv[2] === 'exec'))) return;
    const manifest = JSON.parse(fs.readFileSync(path.join(root,'package.json'),'utf8'));
    if (manifest.name !== 'npm' || manifest.version !== '11.19.0') return;
    const entry = path.join(root,'node_modules','libnpmexec','lib','index.js');
    const req = createRequire(entry);
    const resolved = req.resolve('read');
    if (real(resolved) !== real(path.join(root,'node_modules','read','dist','commonjs','read.js'))) return;
    const hash = p=>crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex').toUpperCase();
    if (hash(entry) !== 'DB1E32411BC527705303FDC71B3C9A513A325C4CF9D491DDD6D2B2970DA2A2D0' ||
        hash(resolved) !== '292B39AB83B7D0D5279C680C2E63FD686F9FDA88B83B0010DF370DD38300D7A9') return;
    const actual = req('read');
    if (typeof actual.read !== 'function' || !require.cache[resolved]) return;
    const norm = p=>p.replace(/\\/g,'/').toLowerCase();
    const callers = [norm(entry),norm(real(entry))];
    const initialFormatter = Error.prepareStackTrace;
    const initialCapture = Error.captureStackTrace;
    let sequence = 0;
    let recording = true;
    function record(event,id) {
      if (!recording) return;
      try {
        fs.appendFileSync(trace,JSON.stringify({event,id,pid:process.pid,utc:new Date().toISOString()})+'\n');
      } catch { recording = false; }
    }
    // Only the fingerprinted libnpmexec call site (line 302). If V8 stack
    // formatting differs, skip rather than observe other read() consumers.
    function wrappedRead(...args) {
      let eligible = false;
      try {
        if (Error.prepareStackTrace === initialFormatter && Error.captureStackTrace === initialCapture &&
            recording && sequence < 64 &&
            process.stdin.isTTY && process.stdout.isTTY) {
          const stack = {};
          Error.captureStackTrace(stack,wrappedRead);
          const frame = norm(String(stack.stack).split('\n')[1] || '').trim();
          const m = frame.match(/:302:\d+\)?$/);
          if (m) {
            const location = frame.slice(0,m.index);
            eligible = callers.some(p=>location === 'at '+p || location.endsWith(' ('+p));
          }
        }
      } catch {}
      if (!eligible) return Reflect.apply(actual.read,this,args);
      const id = ++sequence;
      record('BEGIN',id);
      return (async()=>{try { return await Reflect.apply(actual.read,this,args); } finally {record('END',id);}})();
    }
    require.cache[resolved].exports = {...actual,read:wrappedRead};
    record('READY',0);
  } catch {
    // Native execution continues without instrumentation if a guard or setup fails.
  } finally {
    for (let i=process.execArgv.length-1;i>=0;i--) if (flags.includes(process.execArgv[i])) process.execArgv.splice(i,1);
    for (const key of keys) delete process.env[key];
  }
})();
