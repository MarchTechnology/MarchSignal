'use strict';
// Diagnostic only: one explicitly launched npm process, exact dependency, no input capture.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { createRequire } = require('node:module');
const root = process.env.MARCHSIGNAL_PROBE_NPM_ROOT;
const trace = process.env.MARCHSIGNAL_PROBE_TRACE;
if (!root || !trace) throw new Error('Missing diagnostic context');
const real = fs.realpathSync;
if (![real(path.join(root, 'bin', 'npm-cli.js')), real(path.join(root, 'bin', 'npx-cli.js'))].includes(real(process.argv[1]))) {
  throw new Error('Diagnostic restricted to npm CLI entry');
}
const entry = path.join(root, 'node_modules', 'libnpmexec', 'lib', 'index.js');
const req = createRequire(entry);
const resolved = req.resolve('read');
const expected = path.join(root, 'node_modules', 'read', 'dist', 'commonjs', 'read.js');
if (real(resolved) !== real(expected)) throw new Error('Unexpected read resolution');
const hash = p => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex').toUpperCase();
if (hash(entry) !== 'DB1E32411BC527705303FDC71B3C9A513A325C4CF9D491DDD6D2B2970DA2A2D0' ||
    hash(resolved) !== '292B39AB83B7D0D5279C680C2E63FD686F9FDA88B83B0010DF370DD38300D7A9') {
  throw new Error('Unsupported source fingerprint; no instrumentation installed');
}
const actual = req('read');
if (typeof actual.read !== 'function' || !require.cache[resolved]) throw new Error('Unexpected read export');
let sequence = 0;
function record(event, id) {
  // Trace failures must not alter the native answer or rejection.
  // Missing records fail diagnostic acceptance.
  try { fs.appendFileSync(trace, JSON.stringify({ event, id, pid: process.pid, utc: new Date().toISOString() }) + '\n'); }
  catch { /* fail open for the native operation */ }
}
record('READY', 0);
require.cache[resolved].exports = {
  ...actual,
  async read(...args) {
    // Do not examine options, prompt, input, return value or rejection text.
    // Only interactive terminal calls are eligible for this diagnostic.
    if (!process.stdin.isTTY || !process.stdout.isTTY) return Reflect.apply(actual.read, this, args);
    const id = ++sequence;
    record('BEGIN', id);
    try { return await Reflect.apply(actual.read, this, args); }
    finally { record('END', id); }
  }
};
