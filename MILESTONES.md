# Milestones

| ID | Scope | Status |
|---|---|---|
| M0 | MarchNotify 1.0.2 completion, Git interaction, direct callback, multi-window routing, failover, cleanup | Runtime PASS on original name |
| M1 | MarchSignal repository bootstrap, namespace migration, Git updater, installer and rollback | Nine primary acceptance checks PASS after isolated F13 retest; rollback and hosted CI pending |
| M2 | Read-Host ordinary, secure and masked input, reminders, cancellation and regression | Candidate; not stable |
| M3 | PowerShell confirmation and mandatory parameters | Planned; host-specific feasibility required |
| M4 | npm/pnpm, SSH, Python and other CLI interaction | Planned; per-application detection, not universal |

M1 acceptance: F11 cold start 5/5, F13 receiver failover, F14 completion, F15 single-session action, F16 all sessions blocked, plus migration and rollback. Old-name evidence does not prove the renamed package.

## 2026-12-03 — M1 migration evidence

Tested source commit: `8b92c29a370c939941d7bd2f6850f5b9ea59984f` on PowerShell 7.6.10. Clone, source parser/default-config/C# compilation, installer migration and backup, status hooks, and three foreground activations passed. Completion activation durations: 18 and 25 ms; Git action: 24 ms; all VERIFIED=True, ATTEMPTS=1, Reason=FOCUSED. LegacyProtocolRegistered=False. Remaining: renamed cold-start, cross-session blocking/failover, updater, and rollback verification. No release tag yet. GitHub Actions remains independently unverified; local source test passed.

## 2026-12-03 — M1 regression evidence

Tested commit `baf989d1444e0291caf7c344f16b663f908593e4` with PowerShell 7.6.10. Explicit update from an unrelated working directory succeeded (fast-forward and installer backup); checkout clean. F11: five independent cold-start activations verified (20, 24, 24, 17, 27 ms). F16: two cross-process ACTION activations verified (23 and 24 ms); user confirmed blocked-session test PASS. F13: receiver successfully changed from the closed process to the remaining session, but foreground activation failed (three false API returns, 407 ms, INPUT_CHANGED_OR_UNKNOWN). Therefore end-to-end F13 FAIL, receiver handover itself PASS. Across the supplied MarchSignal log: 13/14 verified; successful focus durations 17–28 ms, mean 22.8 ms. No source change in response to this single failure: repeat isolated F13 with Start-Sleep -Seconds 7, one completion toast per command, no competing input after click. The existing test focus command may emit a manual toast and an automatic completion toast at the 5-second default threshold. Windows foreground restrictions are documented in Microsoft Learn SetForegroundWindow; do not bypass input/focus safeguards. Rollback and GitHub Actions remain unverified; no release tag yet.

## 2026-12-03 — M1 isolated F13 retest

No callback code changed since the tested baseline. Two initial activations succeeded (24 and 21 ms); after the original receiver exited, the remaining console received its own callback and obtained foreground in 21 ms (VERIFIED=True, ATTEMPTS=1). Operator checklist reports all three post-failover activations PASS; only one is present in the submitted log. F13 retest PASS; prior failure retained as historical evidence. All nine primary checks now pass. Cumulative distinct submitted log records: 16/17 verified; successful mean 22.6 ms (17–28 ms). Proceed with M2 candidate testing on feat/read-host without promoting it to main. Rollback and hosted CI are still open release gates; no stable tag yet.

Feature branch feat/read-host contains the experimental implementation. F17–F22 and regression remain pending. Keep main on the baseline until acceptance.

## M2 — rc.1 runtime result and rc.2 candidate

On commit 1203cffa, source validation and installation passed, proxy active, native plain/secure/masked output types verified. Operator checklist 9/15 PASS; F17–F22 all NOT PASS. Completion and Git action regression 3/3 PASS (25, 30, 15 ms). Eleven ACTION records in the Read-Host test interval reported ALREADY_FOCUSED, with several near-simultaneous duplicates; rc.1 cannot correlate these to individual prompts. No leftover child processes observed. Cause not established. rc.2 replaces the child pwsh monitor with an independent in-process MTA runspace and explicit stop signal, preserving the native proxy and foreground algorithm. Add privacy-safe lifecycle logging and KIND=READHOST/MONITOR correlation. Repeat F17 first, then remaining tests if successful. Hosted CI and rollback remain open; main untouched.

### rc.2 source-validation blocker

Commit 6d7dbac failed the PowerShell parser before installation: a malformed replacement duplicated the tail of Interaction.ps1 inside the monitor ID regex. The follow-up repairs that block, adds line/column parser diagnostics and mocked renderer payload-contract checks. No change to callback, monitor architecture or version. Re-run source validation and then F17. rc.2 runtime not yet tested.

### rc.2 F17 diagnostic result

Commit ee9d0d5: parser, C# compilation, mocked payload contracts and installation PASS. Native input result correct. One correlated monitor reached READY, detected focus loss, submitted one toast, detected return to foreground, then removed the toast and disposed without remaining monitor runspaces. Two matching READHOST callback records arrived approximately 14 ms after STOP_REQUEST and about 7.3 s after the monitor observed return to foreground; both ALREADY_FOCUSED, zero native focus attempts. Whether return to foreground was caused by the click or manual navigation is not established by the log. F17 notification/focus acceptance remains open. Candidate hypothesis: COM activation delivery can depend on the apartment where Toolkit first registers its COM activator (see Microsoft Learn Single-Threaded Apartments and Toolkit ToastNotificationManagerCompat source). The duplicate callbacks are not yet explained. No runtime code change: compare clean explicit MTA and ordinary console sessions, and if needed a distinct idle receiver, before changing COM registration. Preserve native Read-Host and baseline completion/Git behavior.

### rc.2 STA/MTA differential and rc.3 candidate

Same installed source, PowerShell 7.6.10: default ConsoleHost confirmed STA/ReuseThread. Explicit MTA test on a fresh console succeeded: one READHOST callback, FocusReturn=True, VERIFIED=True, ATTEMPTS=1, FOCUSED in 22 ms; received about 28 s before prompt completion. Native answer and disposal PASS. This supports but does not prove the apartment hypothesis. rc.3 moves Toolkit manager static initialization and event subscription onto a dedicated persistent native MTA thread per process, keeps lazy initialization, and adds registration diagnostics and fake-manager tests. Foreground retry and monitor source unchanged. Validate from a fresh ordinary STA console, then run full regression including Git and multi-window cases. No stable merge yet.

### rc.3 ordinary STA F17 acceptance

Commit 500b8f1, PowerShell 7.6.10: source parser, compilation, mocked payload contracts, fake-manager MTA registrar/idempotence tests, and installer passed. Operator STA gate 11/11 PASS. Host STA, registrar MTA, one registration. One matching READHOST callback received while prompt remained open, FocusReturn=True, VERIFIED=True, ATTEMPTS=1, FOCUSED in 24 ms. Callback completed about 18.25 seconds before STOP_REQUEST. Monitor READY after 130 ms; DISPOSED 26 ms after STOP_REQUEST, no remaining named monitor runspaces. Native answer and notification click-to-focus confirmed. No runtime changes needed before F18–F22. Remaining: secure/masked input, cancellation, focus suppression, reminders, privacy and cleanup, completion/Git regression under new registrar, cold starts, concurrent Read-Host/native blocking, receiver failover. Rollback and hosted CI remain open release gates. Main remains 1.0.2.

### rc.3 functional and regression acceptance

Tested runtime commit 500b8f1, PowerShell 7.6.10 ordinary STA host. Operator checklist 15/15 PASS, including F17–F22, R01–R04, masked/secure input semantics, cancellation, no duplicate callback, no transient window, cleanup and privacy. Ten distinct rc.3 activations in the submitted log: 24, 29, 23, 21, 31, 17, 27, 28, 16, 30 ms; 10/10 FOCUSED, VERIFIED=True, one attempt, mean 24.6 ms (16–31). F21 remained foreground for 17.832 s with no sends. F22 SENT SEQ=1 and SEQ=2 separated by 60.034 s; cleanup followed. Seven rc.3 monitor IDs reached DISPOSED; no remaining named runspaces or monitor processes in final inspection. R04 foreground succeeded while two sessions were busy, but receiver was the Read-Host target itself. Cross-process completion was separately verified. Remaining runtime gates: five cold-start trials, blocked cross-process Read-Host receiver (receiver PID differs from target while both are blocked), minimized/maximized preservation, receiver failover. Rollback and hosted CI remain open. No runtime changes or stable merge yet.

### rc.3 final runtime result and rc.4 candidate

Final checklist 9/11 PASS: cold start 5/5 (20, 26, 28, 21, 21 ms), minimized/maximized 29/23 ms with cross-process READHOST receiver, no duplicate callbacks or remaining monitors. R06 and R09 FAIL before callback delivery: SEND_REQUEST to SENT took 129.935 and 160.558 seconds; SENT followed STOP_REQUEST by 17 and 21 ms. No corresponding callback. Hypothesis: WinRT construction/notification submission on different apartments or runspaces can stall; exact blocking operation not yet proven. BurntToast 1.1.0 source also shows Remove-BTNotification -UniqueIdentifier can fall through to History.Clear; avoid it. rc.4 keeps registrar and focus algorithm, routes WinRT construction, Show, and exact History.Remove(tag,group) through the same MTA registrar thread, with bounded caller waits, cancellation and stage-only diagnostics. All notification types now use this transport, so repeat targeted R06/R09 and completion/Git regression before further acceptance. Timeout cannot forcibly cancel an in-flight WinRT call; cancelled sends are skipped or cleaned if Show eventually returns. Source and Windows runtime validation pending. Main unchanged.
