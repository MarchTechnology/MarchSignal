# M3 — PowerShell interaction feasibility

Target: 1.2.0, subject to evidence. Stable v1.1.0 is unchanged. These probes are not a new runtime release.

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
