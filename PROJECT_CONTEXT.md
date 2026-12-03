# Project context

Product: MarchSignal (formerly MarchNotify). Repository: MarchTechnology/MarchSignal. Platform: Windows 11 and PowerShell 7. Original runtime baseline: MarchNotify 1.0.2 on PowerShell 7.6.10 with BurntToast 1.1.0, Oh My Posh, PSReadLine and Git for Windows.

Original evidence: stable installer smoke tests 3/3, all foreground activations verified, 17–31 ms; rc.2 direct .NET callback 5/5, including a Git retry while all sessions were blocked. rc.1 cold start 5/5. Prior URI handlers failed foreground activation; they are retired. PowerShell scriptblock event callbacks could be delayed while native commands blocked the runspace.

Current phase: renamed baseline migration, updater, cold start and blocked-session action tests PASS through commit baf989d. Receiver handover works but one post-failover foreground request failed; isolate F13 before promoting baseline or testing Read-Host. Rollback remains unverified. See MILESTONES.md for evidence. Keep unrelated profile customizations (MarchJson, FNM, Oh My Posh) intact. Use this document and milestones for cross-session context. Do not publish local profile contents, credentials or user logs.
