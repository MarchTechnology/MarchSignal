# Deployment

Local per-user Windows installation only; no staging server, cPanel, or deployment environment. Main is the stable-intended branch; feature branches are for validation. Clone the official repository, review changes, and invoke Install.ps1 in a new PowerShell process without profiles. Install BurntToast 1.1.0 first. Do not change execution policy globally.

User configuration and runtime logs are outside the checkout. The installer creates a backup before modifying package files and the profile. Legacy MarchNotify files remain intact. Update is an explicit Git fast-forward of the recorded checkout followed by installation. No remote code executes at shell startup.

Release gates: source validation, Windows interactive smoke test, multi-window and blocked-runspace regression, migration/rollback. Tags and releases are created only after gates pass. Rollback restores the exact saved profile and package files; preserve later user edits before rollback.
