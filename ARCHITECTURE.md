# Architecture

MarchSignal is a local Windows utility. MarchSignal.ps1 is loaded after Oh My Posh. It chains the documented Set-PoshContext hook, deduplicates finished history IDs, applies the duration/focus filters and renders completion toasts. Existing custom aliases and foreign Git hooks are preserved.

GitAskYesNo.ps1 is invoked by Git for Windows through GIT_ASK_YESNO and the shell bridge. It preserves interactive answers; notification failure must not automatically confirm an operation.

Interaction.ps1 validates configuration, creates BurntToast notifications and lazily registers a direct .NET activation callback. NativeCallback103.cs processes foreground activation outside the PowerShell runspace. Its payload uses an opaque session token. Session records contain PID, start time, window handle and owner. The callback verifies session identity and uses bounded Win32 foreground attempts, terminating on competing user input or window changes. The recipient process need not be the sender.

ConsoleWindow.ps1 provides native console and session helpers. No generic native stdout wrapper, service, URI handler, or foreground-policy modification. Classic visible console only; pseudoconsole hosts are deliberately skipped.

The tested baseline was MarchNotify 1.0.2. This import renames the namespace, command, payload and paths but preserves the callback algorithm. A Windows regression test is required.

Read-Host candidate rc.2: native cmdlet proxy starts an independent MTA runspace inside the interactive process, not a hidden pwsh process. The process-wide C# activation delegate is registered before the prompt blocks; monitor receives only session token, monitor ID and stop signal. It imports runspace-local BurntToast commands, polls focus and posts/removes toasts. Monitor disposal occurs after native prompt return or cancellation; if graceful stop exceeds two seconds, Stop() is attempted. Callback payload adds a strictly validated Read-Host monitor ID; the foreground algorithm remains unchanged. Diagnostic traces intentionally contain no input or prompt text. Windows testing pending.

rc.3 registration: DirectToast103 starts a native background MTA thread on first demand. It initializes COM, forces Toolkit manager static initialization there, subscribes once, signals readiness, and remains alive until process exit. Registration failures do not trigger duplicate registrar creation. The caller waits up to eight seconds for readiness; failure handling remains in existing callers. The renderer and monitor runspaces remain unchanged. This assumes no earlier Toolkit manager initialization by a third party. See Microsoft Learn COM apartments and Windows Community Toolkit ToastNotificationManagerCompat static initialization. Registrar diagnostics identify our thread, not a direct measurement of the Toolkit COM class factory.
