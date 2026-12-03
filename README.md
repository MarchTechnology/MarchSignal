# MarchSignal

Windows PowerShell command completion and interaction notifications by MarchTech.

## Status

Version 1.2.0 contains the locally accepted 1.2.0-rc.1 runtime: automatic Read-Host and Git retry notifications, completion notifications, and opt-in explicit interaction scopes. Final version installation and local smoke tests passed; the annotated [v1.2.0 tag](https://github.com/MarchTechnology/MarchSignal/tree/v1.2.0) identifies the accepted source. The annotated [v1.1.0 tag](https://github.com/MarchTechnology/MarchSignal/tree/v1.1.0) remains the prior stable baseline. Windows can still restrict foreground activation, and other hosts/configurations are not guaranteed.

Candidate branch v1.3.0-rc.1 (not released): explicit cooperative `Invoke-MarchSignalNpm -NodeExe <absolute node.exe> -CliPath <absolute npm/npx CLI> -ArgumentList <array>` for exact tested npm exec/npx versions. Existing launchers are not replaced. Explicit adapter runtime acceptance 18/18 passed on the tested Windows environment; launcher wiring, rollback and shared foreground reliability gates remain open. Stable remains v1.2.0.

Candidate v1.3.0-rc.2: optional hash-gated npm profile integration using `Install.ps1 -NpmProfileBodySHA256 <audited hash>`. Persistent acceptance 15/15 PASS on the tested profile. Default install does not edit the npm function. Automatic npx, actual MarchJson regression, rollback and shared foreground reliability remain pending. Stable is v1.2.0.

## Requirements

- Windows, PowerShell 7 with a visible ConsoleHost window, BurntToast 1.1.0 (the tested version), and Oh My Posh for the completion hook.
- Git for Windows for retry confirmations and repository updates.
- No administrator permission, URI protocol, synthetic input or global foreground policy changes.

## Install or migrate

Clone this repository, enter the checkout, and run:

    git clone https://github.com/MarchTechnology/MarchSignal.git
    cd MarchSignal
    pwsh -NoProfile -File ./Install.ps1

Install BurntToast first if absent: `Install-Module BurntToast -RequiredVersion 1.1.0 -Scope CurrentUser`.

The installer checks syntax and callback compatibility, backs up the profile and package-owned files, replaces a single marked MarchNotify loader with the MarchSignal loader, and copies the previous configuration only when no MarchSignal configuration exists. It leaves the old MarchNotify folder and logs intact. The previous stable installer must already have retired its legacy URI handler. Unmarked/custom legacy loaders require manual inspection. Save work, close every PowerShell session and clear old toasts, then reopen. Never load both products simultaneously.

## Usage

    MarchSignal status
    MarchSignal enable
    MarchSignal disable
    MarchSignal edit
    MarchSignal reload
    MarchSignal update
    MarchSignal test success
    MarchSignal test failed
    MarchSignal test action
    MarchSignal test focus

Update uses the original Git checkout, requires a clean working tree, validates origin, and pulls the current branch with --ff-only. It invokes the installer explicitly and does not auto-switch branches. Review upstream changes before updating. Keep the checkout. Restart all sessions after update.

## Configuration and diagnostics

Configuration: `~/.config/powershell/MarchSignal/config.json`.
Logs: `%LOCALAPPDATA%/MarchSignal/callback-focus.log`.
Default completion threshold: 5 seconds; reminders: 60 seconds. Full commands and Git questions are hidden by default. Click a toast to focus its source session. Windows can still deny foreground activation; taskbar flashing is a fallback.

## Rollback/uninstall

Use the backup path printed by the installer. From the checkout:

    pwsh -NoProfile -File ./Install.ps1 -Rollback "<backup-path>"
    pwsh -NoProfile -File ./Install.ps1 -Uninstall

Rollback restores the saved profile, potentially including the original MarchNotify loader. Back up any subsequent profile changes before restoring. Uninstall removes only the MarchSignal loader and retains local files/config. Restart all sessions.

## Validation

Run `pwsh -NoProfile -STA -File tests/Test-Source.ps1` and the relevant manual tests in [docs/TESTING.md](docs/TESTING.md). Use `sh -n git-ask-yesno.sh` from Git Bash for shell syntax. Local validation is required; hosted GitHub Actions is optional, manual-dispatch only, and does not validate interactive desktop behavior.

See [PROJECT_CONTEXT.md](PROJECT_CONTEXT.md) and [MILESTONES.md](MILESTONES.md).

## Read-Host interaction notifications

The proxy derives native cmdlet parameter metadata and delegates input to Microsoft.PowerShell.Utility\\Read-Host. An independent in-process runspace receives only a session token, a monitor ID and a stop signal. It detects loss of console focus, posts an action toast and repeats it using ReminderSeconds. The proxy signals completion/cancellation and disposes the monitor. No hidden PowerShell child process and no prompt text or answer is passed to the monitor. Diagnostics are in `%LOCALAPPDATA%/MarchSignal/readhost-monitor.log`; callback lines have KIND=READHOST and MONITOR. Local runtime acceptance passed on the tested Windows/PowerShell configuration. Existing custom Read-Host commands are preserved. Set ReadHostEnabled to false in config.json and run MarchSignal reload to suppress the feature. Module-qualified Read-Host bypasses the proxy. Confirmation prompts and mandatory-parameter prompts are not automatically detected by the Read-Host proxy; use an explicit interaction scope when appropriate. See F17–F22 in the test plan when changing this feature.

The activation registrar initializes the Toolkit manager and subscribes from a dedicated background MTA thread, which remains alive until process exit. The normal console can remain STA. Registration is lazy and process-wide; `MarchSignal status` reports host and registrar apartment/thread, and `callback-registration.log` records registration. Another module initializing the same Toolkit manager before MarchSignal can defeat first-initialization placement; restart and test with a clean console. The status reports MarchSignal registration thread, not an independently measured COM class factory apartment.

Version 1.1.0 uses BurntToast for content building and assembly loading, but constructs WinRT XML and toast instances, creates the notifier, calls Show, and removes exact tag/group pairs on the process-lifetime MTA registrar. Calls use a bounded queue and caller deadlines; a blocked WinRT call cannot be forcibly cancelled, but cancelled sends are skipped or removed if the call later returns. `%LOCALAPPDATA%/MarchSignal/toast-transport.log` records operation stages without XML or input contents. Local Windows acceptance passed; a non-returning WinRT operation remains a limitation.

## Explicit interaction scope (1.2.0)

`Invoke-MarchSignalInteraction { <operation> }` runs a caller-selected scriptblock synchronously with an opt-in monitor. Example: `Invoke-MarchSignalInteraction { $Host.UI.PromptForChoice($caption,$message,$choices,0) }`. Use only around operations expected to prompt; the monitor cannot distinguish a native prompt from ordinary processing. Notifications say INTERACTION, not a confirmed input wait. `InteractionEnabled` defaults to true but no operations are automatically wrapped; setting false leaves explicit operations executing normally without a scope monitor. Native Read-Host remains automatic under its existing setting; nested scopes in the same runspace use the outer monitor. No automatic replies, no prompt/answer capture, no host replacement. Generic native -Confirm/mandatory prompt detection is not supported outside explicit scopes. Candidate source and runtime acceptance passed. Final version verification passed and v1.2.0 tag published. Restart all PowerShell consoles when updating: older callback receivers do not support the INTERACTION payload.

## Candidate v1.3.0-rc.3 — opt-in npx routing (not released)

`NpxLookupEnabled` defaults to false, including when upgrading a config without that key. Set it to true using `MarchSignal edit`, save, then run `MarchSignal reload` or reopen an installed candidate console. `MarchSignal status` reports nested NpxLookup status and session counters. `MarchSignal disable` or setting `NpxLookupEnabled` false followed by reload removes only the owned handler; other sessions require reload/restart. A pre-existing lookup handler is preserved and prevents registration. No npm/node function, PATH, alias or vendor modifications. Only audited Node 24.21.0 and npm 11.19.0 FNM launcher are eligible; unknown runtime identity bypasses natively. Return to the original audited runtime re-enables routing when its identity matches; other roots need explicit reload. Candidate scripts are per-process, removed on disable/reload and stale owner files are cleaned at a later enabled registration; abrupt exit may leave inert generated files. No automatic replies or new foreground workarounds. Source and installed lifecycle acceptance pending; stable remains 1.2.0. Historical rc.2 MarchJson and rollback gates have passed.


## Candidate v1.3.0-rc.4 — explicit cooperative Python (not released)

The tested rc.3 npm/npx integration is unchanged. Python integration is opt-in, defaults to off even for an older config with no PythonIntegrationEnabled key, and requires a cooperating application. The installer copies MarchSignalPython.py and PythonIntegration.ps1 and includes both in its rollback inventory. It does not install Python packages, edit PATH/PYTHONPATH, replace python/py, or add sitecustomize. Use the rc.4 checkout installer to roll back the rc.4 install snapshot (older installers do not track both new files).

For a trusted application, explicitly copy the installed MarchSignalPython.py into the application directory (or manage that module in the application itself). Import it using `from MarchSignalPython import Interaction` and initialize `interaction = Interaction.from_environment()`; call `interaction.input(...)` or `interaction.getpass(...)` instead of the corresponding original callable. Without an eligible context, these calls delegate normally. No monkeypatch or automatic arbitrary-script interception.

Set `PythonIntegrationEnabled` to true in MarchSignal config.json and run `MarchSignal reload` in the desired session. Use the explicit launcher with absolute regular python.exe and .py paths:

    Invoke-MarchSignalPython -PythonExe $pythonExe -ScriptPath $scriptPath -ArgumentList @('example')

`MarchSignal status` shows PythonIntegrationEnabled and PythonLauncherAvailable. Global disable, feature disable, or the per-call -DisableInteraction switch prevents the trace bridge. The launcher is a standalone native-console operation, not a transparent replacement for PowerShell pipeline/redirection, Python -m/-c or REPL. Use native Python for those modes. The launcher inherits the console and working directory; no automatic retry, native exit code is preserved when the child finishes normally. Context is child-only and consumed at explicit adapter initialization. Do not launch untrusted applications with the bridge. The trace contains metadata only; it is not authentication or a sandbox. Monitoring is main-thread/TTY gated with a bounded 64-pair budget. An END write failure can leave a monitor until parent cleanup. Parent crash resilience and shared CORE_WINDOW foreground reliability remain open. Source-stage contract and native acceptance passed; installed rc.4 and rollback acceptance are pending. Stable remains v1.2.0.
