# Deployment

Local per-user Windows installation only; no staging server, cPanel, or deployment environment. Main is the stable-intended branch; feature branches are for validation. Clone the official repository, review changes, and invoke Install.ps1 in a new PowerShell process without profiles. Install BurntToast 1.1.0 first. Do not change execution policy globally.

User configuration and runtime logs are outside the checkout. The installer creates a backup before modifying package files and the profile. Legacy MarchNotify files remain intact. Update is an explicit Git fast-forward of the recorded checkout followed by installation. No remote code executes at shell startup.

Release gates: source validation, Windows interactive smoke test, multi-window and blocked-runspace regression, migration/rollback. Tags and releases are created only after gates pass. Rollback restores the exact saved profile and package files; preserve later user edits before rollback.

Validation is local-first. Run `pwsh -NoProfile -STA -File ./tests/Test-Source.ps1` from a Windows checkout in a disposable process. The shell hook can be syntax-checked with `sh -n git-ask-yesno.sh` in Git Bash. Repeat targeted runtime checks when behavior changes. The optional Source validation workflow is manual-dispatch only and does not replace interactive acceptance; no hosted CI run is required to release this utility. Keep the accepted commit and evidence in MILESTONES.md. No automatic deployment.
