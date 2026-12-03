# Milestones

| ID | Scope | Status |
|---|---|---|
| M0 | MarchNotify 1.0.2 completion, Git interaction, direct callback, multi-window routing, failover, cleanup | Runtime PASS on original name |
| M1 | MarchSignal repository bootstrap, namespace migration, Git updater, installer and rollback | Windows migration and smoke test PASS; remaining regression and updater/rollback pending |
| M2 | Read-Host ordinary, secure and masked input, reminders, cancellation and regression | Candidate; not stable |
| M3 | PowerShell confirmation and mandatory parameters | Planned; host-specific feasibility required |
| M4 | npm/pnpm, SSH, Python and other CLI interaction | Planned; per-application detection, not universal |

M1 acceptance: F11 cold start 5/5, F13 receiver failover, F14 completion, F15 single-session action, F16 all sessions blocked, plus migration and rollback. Old-name evidence does not prove the renamed package.

## 2026-12-03 — M1 migration evidence

Tested source commit: `8b92c29a370c939941d7bd2f6850f5b9ea59984f` on PowerShell 7.6.10. Clone, source parser/default-config/C# compilation, installer migration and backup, status hooks, and three foreground activations passed. Completion activation durations: 18 and 25 ms; Git action: 24 ms; all VERIFIED=True, ATTEMPTS=1, Reason=FOCUSED. LegacyProtocolRegistered=False. Remaining: renamed cold-start, cross-session blocking/failover, updater, and rollback verification. No release tag yet. GitHub Actions remains independently unverified; local source test passed.
