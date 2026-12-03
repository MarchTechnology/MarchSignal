# Changelog

## 1.3.0-rc.2 (experimental)

- Optional hash-gated persistent npm profile integration, preserving native and MarchJson branches. Tested installed acceptance 15/15 PASS.
- Actual MarchJson/native regression and rollback preflight added as local tests; automatic npx and shared foreground reliability remain open.

## 1.3.0-rc.1 (experimental)

- Explicit cooperative npm/npx native launch adapter, exact-version and fingerprint gates, isolated per-invocation context, existing interaction monitor reuse and metadata-only lifecycle logging. No automatic launcher replacement.
- Foreground diagnostics distinguish input guard status and fixed window classes; existing focus policy retained.
- Explicit runtime acceptance 18/18 PASS; launcher integration, installer rollback and intermittent foreground reliability remain pending.

## 1.2.0

- Add opt-in `Invoke-MarchSignalInteraction` for caller-declared scopes, independent `InteractionEnabled` configuration, neutral INTERACTION notifications and nested-scope coalescing.
- Support monitoring around native confirmation, mandatory binding and direct host calls without replacing the host or modifying native answers. Generic automatic prompt detection is deferred; a scope can notify even if there is no actual prompt.
- Candidate local acceptance: M3-B 10/10, M3-C 17/17, M3-D 9/9. Cross-process routing, receiver failover, secure/masked Read-Host and cancellation verified. Final version label/installation check and smoke tests passed; annotated v1.2.0 tag published.
- Preserve the existing installer and MTA transport/focus algorithm. Restart every console after updating. Local-first validation; no hosted Actions required.

## 1.2.0-rc.1 (experimental)

- Add opt-in Invoke-MarchSignalInteraction scope, separate enable setting, neutral interaction toast, correlated INTERACTION callback and nested scope coalescing.
- Preserve native input and existing MTA transport/focus. Generic automatic native prompt detection deferred; source and runtime acceptance subsequently passed.

## 1.1.0

- Add native Read-Host, SecureString and MaskInput interaction notifications, reminders, focus suppression and cancellation cleanup.
- Use a dedicated process-lifetime MTA registrar and native toast transport with bounded caller waits, cancellation, exact removal and late cleanup.
- Preserve completion/Git notifications, multi-session routing and foreground safeguards.
- Local acceptance and controlled rollback/reinstall passed on the tested Windows configuration. Runtime logic unchanged from accepted rc.4; final v1.1.0 installation and smoke tests passed.
- Adopt local-first validation; GitHub Actions is optional manual dispatch only (hosted job was blocked by account billing before execution).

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
