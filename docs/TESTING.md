# Acceptance tests (Windows interactive console)

1. Verify `MarchSignal status`: version 1.0.2, GitHookActive and CompletionHookActive true, LegacyProtocolRegistered false. Config migrated without loss. Original profile customizations preserved.
2. From an unfocused console run Start-Sleep -Seconds 7; click SUCCESS. Repeat with a script block ending in cmd.exe /d /c exit 7; click FAILED.
3. Run MarchSignal test action, switch away, click ACTION REQUIRED before typing n. Confirm exit code 1 and no repository modifications.
4. Cold start: close all sessions, clear old toasts, start a new session. Repeat first completion activation five times.
5. Two windows: verify cross-window routing, minimized restore and maximized preservation.
6. All busy: first register callback in A with test focus. Run pwsh -NoProfile -Command 'Start-Sleep -Seconds 120' in A; run test action in B; click ACTION while both are blocked and before manually focusing or responding. Require KIND=ACTION and actual focus change, not ALREADY_FOCUSED.
7. Receiver failover: initialize two visible consoles using Start-Sleep -Seconds 7 and click each completion toast. Confirm the same receiver serves both. Close that receiver, clear older toasts without closing the remaining console, then run Start-Sleep -Seconds 7 in the remaining console. Switch away, click the new completion toast once, avoid additional input until focus changes or 2 seconds elapse. Require receiver handover and VERIFIED=True with the correct target. Record handover separately from foreground success. Prefer Start-Sleep rather than test focus here because test focus may also trigger automatic completion at the 5-second threshold.
8. Check focus.log path: %LOCALAPPDATA%/MarchSignal/callback-focus.log. Require MODE=DOTNET, VERIFIED=True; inspect Reason and timestamps.
9. Verify backup, update from a clean checkout, and rollback in an isolated test profile. Do not overwrite unrelated changes.
10. Read-Host feature branch: ordinary, AsSecureString, MaskInput, Ctrl+C, focused suppression, 60-second reminders, no leaked prompt/answer, completion/Git regression.

Source checks do not establish desktop behavior. Record exact commit and outcomes in milestones.

## rc.2 Read-Host diagnostic gate

Restart all consoles and clear old notifications. Run one plain Read-Host test, switch to a browser, click the new ACTION REQUIRED toast before returning manually or typing, and verify the answer. If no toast or no focus, record which. Inspect readhost-monitor.log (START_REQUEST, STARTED, READY, FOCUS, SENT, STOP_REQUEST, REMOVED, STOPPED, DISPOSED) and callback-focus.log (KIND=READHOST, same MONITOR ID, VERIFIED and Reason). An ALREADY_FOCUSED record alone does not prove the click moved focus. Get-Runspace should show no MarchSignal.ReadHost.* runspaces after the prompt; repeat F18–F22 and completion/Git regression only after F17 passes. Use dummy secrets only. Do not expose prompt or answer text in diagnostics.

### rc.2 F17 follow-up: activation delivery isolation

With all other PowerShell consoles closed, clear old toasts, record PID, [Threading.Thread]::CurrentThread.GetApartmentState() and MarchSignal status in an ordinary fresh console. Test a plain Read-Host prompt, switch away and click the new toast once. Record whether the console becomes foreground solely from the click; if not, wait 10 seconds before returning manually. In either case keep the prompt open another 10 seconds before typing an answer, so callback delivery can be distinguished from cleanup. Collect both monitor and callback logs for the same MONITOR ID. Close the console and repeat in a fresh standalone pwsh -MTA session with the normal profile. Do not alter the user's normal launch configuration. If both are inconclusive or fail, use two fresh consoles: initialize receiver A using a completion toast, keep A idle, and test Read-Host in B; inspect RECEIVER and TARGET_PID separately. Compare timing relative to STOP_REQUEST; duplicate records are not independent trials. Avoid starting other notification producers during the tests. Only promote F17 after observed click-to-focus while the prompt remains open; investigate any delayed or duplicate callback independently.

### rc.3 default STA gate

Run source tests in a disposable pwsh -NoProfile -STA process; the fake manager test proves first initialization and subscription in MTA, distinct registrar thread and idempotence, not live COM toast activation. Restart all consoles and clear old notifications. Start ordinary PowerShell (do not use -MTA). Verify HostApartment=STA and initial DirectCallbackRegistered=False. Repeat isolated F17; require one matching READHOST callback with FOCUSED while prompt is open. Keep prompt open for 10 seconds after click. Check status after input: CallbackRegistrationApartment=MTA, positive CallbackRegistrationThread, DirectCallbackRegistered=True; registration log one successful entry for current PID. Require monitor cleanup. If successful, test F18–F22 and completion, failed, Git, cold start, multi-window routing/failover and blocked-session action. Do not merge candidate before acceptance.
