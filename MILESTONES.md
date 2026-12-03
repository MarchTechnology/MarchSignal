# Milestones

| ID | Scope | Status |
|---|---|---|
| M0 | MarchNotify 1.0.2 completion, Git interaction, direct callback, multi-window routing, failover, cleanup | Runtime PASS on original name |
| M1 | MarchSignal repository bootstrap, namespace migration, Git updater, installer and rollback | Source import; Windows acceptance pending |
| M2 | Read-Host ordinary, secure and masked input, reminders, cancellation and regression | Candidate; not stable |
| M3 | PowerShell confirmation and mandatory parameters | Planned; host-specific feasibility required |
| M4 | npm/pnpm, SSH, Python and other CLI interaction | Planned; per-application detection, not universal |

M1 acceptance: F11 cold start 5/5, F13 receiver failover, F14 completion, F15 single-session action, F16 all sessions blocked, plus migration and rollback. Old-name evidence does not prove the renamed package.

Feature branch feat/read-host contains the experimental implementation. F17–F22 and regression remain pending. Keep main on the baseline until acceptance.
