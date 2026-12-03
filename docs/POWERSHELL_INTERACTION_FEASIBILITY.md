# M3 — PowerShell interaction feasibility

Target: 1.2.0. Explicit-scope runtime acceptance passed; final version verification passed; tag pending. This document preserves historical feasibility and candidate evidence.

## API boundaries

- Read-Host is a command and can be proxied. Module-qualified invocation bypasses the proxy.
- Mandatory parameter prompting occurs during parameter binding, potentially before a function body begins. A wrapper around the body cannot reliably observe it.
- ShouldProcess and ShouldContinue use engine/host confirmation paths; the presence of -Confirm alone does not prove that a prompt will appear (e.g. WhatIf, preferences, confirmation state).
- PSHostUserInterface.Prompt and PromptForChoice are host methods, not commands that command-name proxies intercept.
- No documented general prompt-entry callback has been established for the existing ConsoleHost. Do not infer a prompt merely from lack of keyboard input, long command duration or a blocked thread.

References: [PSHostUserInterface](https://learn.microsoft.com/en-us/dotnet/api/system.management.automation.host.pshostuserinterface), [mandatory parameters](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_functions_advanced_parameters), [confirmation semantics](https://learn.microsoft.com/en-us/powershell/scripting/learn/deep-dives/everything-about-shouldprocess).

## Phase M3-A — Baseline and cooperative boundary

Run tests/Invoke-InteractionProbe.ps1 in the already installed ordinary v1.1.0 ConsoleHost, not in a child process or dot-sourced. Run each case independently. Switch to a browser once the prompt appears. If no action toast appears within 10 seconds, return manually. Ignore completion toasts after the prompt exits. Report whether the ACTION toast appeared and whether clicking alone restored focus while the prompt was open.

Cases:
- ReadHost: positive control; type OK. Expected one monitor and action notification.
- NativeConfirm: choose No for a unique temporary fixture. Native cmdlet semantics unchanged; no user files targeted. Expected no monitor with existing proxy.
- Mandatory: type OK at missing parameter prompt. Expected no monitor with existing proxy.
- Choice: choose No in native host PromptForChoice. Expected no monitor.
- ScopedChoice: choose No; an explicitly started existing monitor surrounds only the known host call. Expect one monitor, action notification and cleanup. Existing READHOST text/kind are reused solely for this probe; not a production implementation.
- Prompt and ShouldContinue: additional baseline cases if needed. Type OK or choose No respectively.

All expected outcomes are hypotheses until observed. NativeResultAccepted should be True and RemainingMonitorRunspaces should be 0. MonitorStarts measures START_REQUEST records in the current PID before/after each case. It does not prove toast delivery. Logs may contain command metadata depending on pre-existing user configuration; use synthetic input only.

## Decision gate

If the positive control and explicit scoped case succeed but uninstrumented native prompts do not, classify cooperative instrumentation as feasible and generic interception as not demonstrated. Investigate documented extension points first. Do not patch PowerShell internals, replace host, hook console I/O globally or intercept credentials. Do not automatically answer any prompt. If automatic generic support cannot be established safely, narrow M3 to explicit opt-in adapters and clearly document unsupported cases before changing production code. No GitHub Actions needed.

## M3-A observed result (2026-12-03)

Windows PowerShell 7.6.10 STA, stable 1.1.0, commit 5c04cb8: source validation five groups PASS. P01 ReadHost and P05 ScopedChoice notified and restored focus per operator; both started one monitor. P02 NativeConfirm, P03 Mandatory and P04 Choice did not notify and started zero monitors, as predicted. All five ended with zero named monitor runspaces. P03 entered NOT PASS instead of OK and P05 chose Yes instead of No, so the expected-value checks were False; no claim that those checks passed. The detection matrix is confirmed; generic native prompt interception is not demonstrated.

## M3-B — Explicit-scope prototype

The probe now centralizes explicit scope in a local helper that starts the existing stable monitor, invokes the supplied operation synchronously, and stops it in finally. No installed source, profile, callback, version, or workflow change. Run ScopedConfirm (N), ScopedMandatory (OK), ScopedPrompt (OK), ScopedShouldContinue (N), and ScopedError (remain focused; synthetic exception is caught only outside the scope). Optional ScopedChoice retest with N corrects the earlier expected-value check. For each real prompt, switch away and click ACTION before responding. Expect native result True, one monitor, zero leftovers. ScopedError has no prompt and must propagate the expected synthetic exception, with one monitor and cleanup. The scope starts before the operation, not at a detected host prompt; do not wrap lengthy general-purpose commands or assume that -Confirm guarantees a prompt. A scope can produce false alerts if the operation does not actually wait for input. Existing READHOST label is intentionally reused only for this non-installed prototype. No credentials or real data. No automatic detection claim. If accepted, decide whether explicit adapters justify a product feature or leave M3 limited/deferred rather than presenting it as transparent detection.

### M3-B acceptance and M3-C candidate

Operator checklist 10/10 PASS on bbc9c9c and installed stable 1.1.0. Five explicit prompts verified first-attempt foreground in 26, 27, 30, 27, 18 ms (mean 25.6); all six scoped probes returned expected native results and zero remaining runspaces. Exception scope disposed in 32 ms with no send. M3-A mandatory baseline expected-value check remains False due to supplied dummy answer, not a detection failure. No documented generic host prompt-enter/leave event was established; defer transparent automatic detection rather than rely on heuristics or internal hooks. Candidate 1.2.0-rc.1 introduces explicit Invoke-MarchSignalInteraction scriptblock scope, separate InteractionEnabled setting (default true, no automatic wrapping), scoped notification label/mi ID/INTERACTION callback, nested scope coalescing in the same runspace, and mocked contract tests. Native input/output/error behavior and existing MTA transport/focus logic retained. Scope monitors the operation, not a confirmed prompt; can notify during noninteractive work. Only use for expected interactive operations. Windows source and runtime tests pending. Main and published tag unchanged; no hosted CI.

## Candidate verification

After installing 1.2.0-rc.1 and restarting every console, the same scoped probe cases call the public Invoke-MarchSignalInteraction adapter, rather than the internal helper. Check INTERACTION callback with mi- monitor ID, one monitor and native result True. Ordinary ReadHost remains READHOST/mr-. In addition test nested scope around native Read-Host: only one mi- monitor should start, no inner mr- monitor. A scope with no actual prompt may notify if unfocused; this is an intentional limitation, not automatic detection. Leave native unwrapped commands unchanged. Test completion and Git action as regressions. Scope mock tests must pass before installation. Do not use real credentials. No hosted CI.

### M3-C candidate acceptance — 2026-12-03

Tested a636e1f on PowerShell 7.6.10 STA. Six source test groups and installer PASS, operator checklist 17/17 PASS. C01–C05 native results True; C06 exception result True; each starts one mi monitor and leaves zero runspaces. C07 nested scoped Read-Host creates one mi monitor without an inner mr monitor, native result True. C08 ordinary Read-Host retains mr/READHOST; C09 completion and C10 Git action pass. Nine distinct callbacks first-attempt FOCUSED: 17,23,28,25,25,23,17,22,30 ms (mean 23.33 ms, range 17–30). Seven mi and one mr lifecycle disposed; exception scope no send, disposed 40 ms after START_REQUEST. Nine sends completed, eight exact removals completed (including Git child), no timeout/error/duplicate in candidate log slice. MTA registrar confirmed. All callback receivers in this run equal target; cross-process INTERACTION and receiver failover not yet demonstrated. Keep runtime frozen, perform focused final regression (cross-process blocking/failover, session-only disabled scope, secure/masked native Read-Host, cancellation) before promotion. No need to repeat C01–C10 or unchanged installer rollback suite. Automatic generic host detection remains deferred; no hosted Actions.

## M3-D focused release regression

Use the installed rc.1, no reinstall. Two fresh consoles of the same version: initialize completion callbacks in A then B, verify receiver A for both. Block A with a native child sleep 120 seconds; in B invoke a scoped Read-Host, switch away and click INTERACTION before answering. Require receiver A != target B, verified foreground while both are blocked. When A finishes, close it; in B repeat scope and require receiver B. Test session-only InteractionEnabled=false in try/finally (restore original in-memory value), with module-qualified native Read-Host inside scope to avoid independent automatic proxy; no mi monitor or toast, native answer preserved. Test ordinary secure and masked Read-Host (dummy inputs only), and cancel a scope with Ctrl+C after clicking; no leftover monitor. Check current log slices by IDs, not earlier records. Scope may notify when an operation does not prompt; this is documented and intentional. No runtime changes or new hosted CI.

### M3-D acceptance and v1.2.0 promotion — 2026-12-03

Operator checklist 9/9 PASS with installed rc.1 runtime a636e1f. Eight distinct callbacks in the submitted D-stage interval (including three completion controls) verified FOCUSED on first attempt: 30,26,23,28,18,29,17,25 ms; mean 24.5 ms. D01 confirmed receiver different from target while operator ran a native 120-second child sleep and target awaited input: callback 23 ms, native send 11 ms, disposal 49 ms after stop. D02 after receiver exit: target takes over, activation 18 ms, send 9 ms, disposal 31 ms. D03 in-memory disable/native module-qualified input returned True, no scoped monitor in the interval, setting restored. D04 secure result type and masked display, D05 masked string result, D06 Ctrl+C cancellation and cleanup accepted. Five monitor lifecycles disposed, five exact removals, eight sends; no duplicate, timeout/error in the D-stage interval. C+D evidence: 17 distinct verified callbacks, mean 23.88 ms, range 17–30, on the tested Windows setup only. All planned M3 local runtime gates passed. Prepare v1.2.0 by changing only two runtime version labels; test probe accepts final version, documentation updated. Final source validation, installation and short smoke on version 1.2.0 remain pending before tag. Installer unchanged from 1.1.0; no repeat of earlier rollback suite required. Generic automatic detection deferred, not a completed feature. Actions remains manual-only; no hosted run requested.

### v1.2.0 final acceptance — 2026-12-03

Operator tested main commit 2cc0c1383166e820a6e516cbce7f01b3f32d6396: clean checkout, fast-forward, diff check, all six local source test groups, installer and reopened version 1.2.0 status PASS. Final smoke 3/3: INTERACTION 17 ms, READHOST 30 ms, COMPLETION 25 ms, all VERIFIED=True, ATTEMPTS=1, FOCUSED. Native dummy input preserved, MTA registrar active under STA host, no remaining monitor runspaces. Combined C/D/final evidence: 20 distinct verified callbacks, mean 23.9 ms (17–30 ms), not a universal guarantee. Explicit-scope M3 acceptance complete, generic automatic host detection deferred. This follow-up changes documentation only. Ready for annotated v1.2.0 tag; publication not yet confirmed. Actions manual-only, no hosted run requested.
