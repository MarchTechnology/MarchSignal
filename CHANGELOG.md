# Changelog

## 1.1.0-rc.4 (experimental)

- Serialize WinRT toast creation, Show and exact tag/group removal on the persistent MTA registrar.
- Add bounded caller waits (5 s send, 1.5 s remove), cancellation/late cleanup and per-stage transport diagnostics.
- Keep callback foreground/routing algorithm and native Read-Host unchanged.
- Add fake WinRT transport contract tests. Actual Windows retest pending.

## 1.1.0-rc.3 (experimental)

- Initialize Toolkit activation manager and subscribe on a dedicated process-lifetime MTA thread.
- Add host and registrar apartment/thread status and registration log.
- Test independent MTA registration and idempotence with a fake manager.
- Preserve native Read-Host, monitor, notification payloads and foreground algorithm. Windows STA retest pending.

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
