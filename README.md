# MarchSignal

Windows PowerShell command completion and interaction notifications by MarchTech.

## Status

Version 1.0.2 imports the runtime-tested MarchNotify baseline with a new product identity. The renamed installation and migration must pass Windows acceptance tests before this repository revision is treated as a verified release. Read-Host is developed on a separate feature branch.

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

Run `pwsh -NoProfile -File tests/Test-Source.ps1` and the manual tests in [docs/TESTING.md](docs/TESTING.md). No live desktop automation is claimed in CI.

See [PROJECT_CONTEXT.md](PROJECT_CONTEXT.md) and [MILESTONES.md](MILESTONES.md).
