// Test-only preload for an explicitly launched Node process. No prompt interception.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const cp = require('node:child_process')
const { syncBuiltinESMExports } = require('node:module')

const target = process.env.MARCHSIGNAL_PNPM_TEST_TARGET
const trace = process.env.MARCHSIGNAL_PNPM_TEST_TRACE
delete process.env.MARCHSIGNAL_PNPM_TEST_TARGET
delete process.env.MARCHSIGNAL_PNPM_TEST_TRACE
if (!target || !trace || !path.isAbsolute(target) || !path.isAbsolute(trace)) {
  throw new Error('Missing private pnpm version probe configuration')
}
const samePath = (a, b) => process.platform === 'win32'
  ? path.resolve(a).toLowerCase() === path.resolve(b).toLowerCase()
  : path.resolve(a) === path.resolve(b)
const emit = (event) => fs.appendFileSync(trace, JSON.stringify(event) + '\n', { encoding: 'utf8' })
const original = cp.spawnSync
emit({ event: 'READY' })
cp.spawnSync = function (file, args, options) {
  // This is intentionally NOT a general launcher or prompt adapter.
  const match = typeof file === 'string' && path.isAbsolute(file) && samePath(file, target)
    && Array.isArray(args) && args.length === 1 && args[0] === '--version'
    && options?.stdio === 'inherit'
  if (!match) {
    emit({ event: 'UNEXPECTED_SPAWN' })
    throw new Error('Unexpected child in fixed pnpm version diagnostic')
  }
  emit({ event: 'SPAWN_BEGIN', targetMatched: true, versionOnly: true, inheritedStdio: true })
  try {
    const result = Reflect.apply(original, this, arguments)
    emit({ event: 'SPAWN_END', status: result.status, signal: result.signal, hasError: Boolean(result.error) })
    return result
  } catch (err) {
    emit({ event: 'SPAWN_THROW' })
    throw err
  }
}
syncBuiltinESMExports()
