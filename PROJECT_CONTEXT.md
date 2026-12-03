# Project context

Product: MarchSignal (formerly MarchNotify). Repository: MarchTechnology/MarchSignal. Platform: Windows 11 and PowerShell 7. Original runtime baseline: MarchNotify 1.0.2 on PowerShell 7.6.10 with BurntToast 1.1.0, Oh My Posh, PSReadLine and Git for Windows.

Original evidence: stable installer smoke tests 3/3, all foreground activations verified, 17–31 ms; rc.2 direct .NET callback 5/5, including a Git retry while all sessions were blocked. rc.1 cold start 5/5. Prior URI handlers failed foreground activation; they are retired. PowerShell scriptblock event callbacks could be delayed while native commands blocked the runspace.

Current phase: v1.1.0 stable, annotated tag published at 2ffb0eb. M3-A confirmed existing detection boundaries; M3-B explicit-scope feasibility tests on feat/powershell-interaction only. Stable runtime unchanged. Local-first validation, Actions manual-only. Preserve profile customizations and do not publish input, credentials or local logs.

On feat/read-host: candidate 1.1.0-rc.1 adds the native Read-Host proxy and isolated lifetime monitor. No Windows runtime result for this candidate yet.

M2 update: rc.1 runtime 9/15 PASS, F17–F22 failed. Candidate rc.2 uses a separate runspace inside the interactive process rather than hidden child pwsh. Focus algorithm unchanged; callback payload extended only for Read-Host. Inspect readhost-monitor.log and callback-focus.log for correlated MONITOR IDs. No user input contents in monitor logs. Runtime acceptance pending.

Latest M2 evidence: rc.2 ee9d0d5 installs and runs; monitor lifecycle and notification submission pass. Callback receipt is delayed until prompt cleanup in the submitted sample; focus provenance is unknown. Diagnose apartment and receiver placement before changing runtime code. Do not treat ALREADY_FOCUSED as proof of focus movement.

M2 rc.2 differential: explicit MTA passed F17 (22 ms while prompt remained open); default STA had delayed duplicate callbacks. rc.3 moves first Toolkit manager initialization and activation subscription to a dedicated MTA thread, logs registration apartment/thread, and leaves host apartment, native input and monitor unchanged. Requires clean process: another application/module initializing the same Toolkit manager first may prevent the change from taking effect. New Windows runtime validation pending.

Latest M2: rc.3 500b8f1 passed ordinary STA F17 gate 11/11. Dedicated MTA registrar worked in a fresh STA host, one verified activation in 24 ms before prompt completion, no duplicate callback or leftover monitor. Continue F18–F22 and regression on same runtime source; no merge or release tag yet.

Latest M2: rc.3 functional/regression checklist 15/15 PASS; ten logged activations all first-attempt FOCUSED, mean 24.6 ms. F21 no sends while focused, F22 repeat interval 60.034 s, all seven logged rc.3 monitors disposed. R04 self-receiver success and separate cross-process completion verified; blocked cross-process READHOST still needs isolation. Complete cold-start/window-state/failover tests and rollback/CI gates before stable merge.

Latest M2: rc.3 final runtime 9/11 PASS; R06/R09 stalled inside toast submission until Read-Host returned, no matching callbacks. rc.4 candidate routes WinRT creation/submission/removal for all kinds through the persistent MTA registrar and adds toast-transport.log. Native callback focus/routing and Read-Host proxy unchanged. Validate source, first F17, completion/Git and R06/R09. No release tag; CI/rollback open.

Latest M2: rc.4 84a6b26 transport diagnostic gate 15/15 PASS; nine first-attempt activations, R06/R09 resolved on retest, no transport timeout. Complete remaining rc.4 regression, exact removal isolation and rollback before promotion. Hosted CI still fails without accessible step/log details. Main stays 1.0.2.

Latest M2: rc.4 final regression operator checklist 22/22 PASS, R10 supported by screenshot and exact-ID logs. Ten distinct rc.4 activations verified, mean 23.7 ms, 11 sends and five removals in evidence. Some repeated tests have manual acceptance only. Runtime frozen at 84a6b26; next controlled rollback/reinstall and hosted CI investigation. Main stays 1.0.2 until release gates addressed.

Latest M2: rollback acceptance 16/16 PASS, reinstall SHA256 15/15, post-reinstall smoke 3/3 first-attempt verified. Local acceptance complete on unchanged rc.4 runtime. CI run 47038008197 failed without accessible steps/logs; cause unknown. Next inspect Actions UI, not speculative runtime changes.

Current release policy supersedes earlier historical CI gates: do not add automatic hosted CI without a concrete project need. Keep local tests and record evidence. No account billing or organization settings were modified. The accepted runtime is unchanged except the displayed v1.1.0 version. Final verification and tag pending.

Latest release evidence: final v1.1.0 smoke 2/2 PASS, 24/20 ms, both first-attempt verified. All local gates closed; documentation-only finalization. Exact shell hook blob passed independent POSIX syntax validation. Tag publication pending. No new hosted CI execution requested.

Final M2: operator confirmed successful publication of v1.1.0 annotated Git tag, pointing to 2ffb0eb. No separate GitHub Release object is asserted. M3 begins as opt-in diagnostic probes only.

M3-A: use tests/Invoke-InteractionProbe.ps1 in the already installed stable console. The explicit ScopedChoice case reuses the existing monitor only as a feasibility control. No version increment or runtime installation; collect native outcome, monitor start count, click behavior and cleanup. No hosted CI.

M3-A detection matrix matched expectations; P03 and P05 expected-value checks False due to operator answers. M3-B extends explicit cooperative scope probes; do not describe these as automatic native host detection. No installation.
