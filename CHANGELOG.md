# Changelog

## 1.1.0-rc.2 (experimental)

- Replace hidden Read-Host monitor process with an isolated in-process runspace.
- Add monitor lifecycle, focus transition, send and removal diagnostics; correlate readhost activation using monitor ID.
- Preserve existing completion/Git payloads and foreground algorithm.
- rc.1 native input semantics passed; notification behavior failed. Runtime retest required.

## 1.1.0-rc.1 (experimental)

- Add Read-Host proxy and isolated input monitor; preserve native secure/masked input.
- Add ReadHostEnabled and ReadHostHookActive status.
- Keep direct callback unchanged. Windows tests pending.

## 1.0.2 (MarchSignal migration; acceptance pending)

- Import the previously tested MarchNotify 1.0.2 source with MarchSignal identity.
- Preserve direct .NET callback, session routing, Git retry behavior and bounded focus retries.
- Migrate marked legacy loader and configuration; retain old files.
- Add explicit Git checkout updater, source validation and project documentation.
- No Read-Host feature in the baseline.
