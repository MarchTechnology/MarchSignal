# Decisions

- D001: direct .NET OnActivated delegate, not Register-ObjectEvent or an external URI protocol; prior Windows tests supported this decision.
- D002: opaque token routing with PID/start-time/HWND/owner validation; callback can arrive in a different process.
- D003: avoid simulated keyboard input, permanent hotkeys, foreground-lock registry changes and administrator rights.
- D004: keep profile loader modular and preserve existing configuration; legacy files retained for rollback.
- D005: main holds renamed stable-intended baseline; feature branch for Read-Host. Do not promote candidate until Windows tests pass.
- D006: repository checkout is the update source; explicit fast-forward only. No remote script execution at startup.
