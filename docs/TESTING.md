# Acceptance tests (Windows interactive console)

1. Verify `MarchSignal status`: version 1.0.2, GitHookActive and CompletionHookActive true, LegacyProtocolRegistered false. Config migrated without loss. Original profile customizations preserved.
2. From an unfocused console run Start-Sleep -Seconds 7; click SUCCESS. Repeat with a script block ending in cmd.exe /d /c exit 7; click FAILED.
3. Run MarchSignal test action, switch away, click ACTION REQUIRED before typing n. Confirm exit code 1 and no repository modifications.
4. Cold start: close all sessions, clear old toasts, start a new session. Repeat first completion activation five times.
5. Two windows: verify cross-window routing, minimized restore and maximized preservation.
6. All busy: first register callback in A with test focus. Run pwsh -NoProfile -Command 'Start-Sleep -Seconds 120' in A; run test action in B; click ACTION while both are blocked and before manually focusing or responding. Require KIND=ACTION and actual focus change, not ALREADY_FOCUSED.
7. Close callback receiver; send new toast from remaining session. Require verified correct target.
8. Check focus.log path: %LOCALAPPDATA%/MarchSignal/callback-focus.log. Require MODE=DOTNET, VERIFIED=True; inspect Reason and timestamps.
9. Verify backup, update from a clean checkout, and rollback in an isolated test profile. Do not overwrite unrelated changes.
10. Read-Host feature branch: ordinary, AsSecureString, MaskInput, Ctrl+C, focused suppression, 60-second reminders, no leaked prompt/answer, completion/Git regression.

Source checks do not establish desktop behavior. Record exact commit and outcomes in milestones.
