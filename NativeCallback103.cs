using System;
using System.Diagnostics;
using System.Text;
using System.Runtime.InteropServices;
using System.Threading;
using System.IO;
using System.Reflection;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Globalization;
namespace MarchSignal {
    public static class NativeActivation103 {
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        static extern int GetClassName(IntPtr h, StringBuilder name, int capacity);
        [StructLayout(LayoutKind.Sequential)] struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
        [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO info);
        [StructLayout(LayoutKind.Sequential)] struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint flags; public uint count; public uint timeout; }
        [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO info);
        static bool Input(out uint t) {
            var info = new LASTINPUTINFO { cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO)) };
            bool ok = GetLastInputInfo(ref info); t = info.dwTime; return ok;
        }
        static bool Valid(IntPtr h, uint owner) {
            uint p; GetWindowThreadProcessId(h, out p);
            return owner != 0 && p == owner && IsWindow(h) && IsWindowVisible(h);
        }
        // Fixed classifications only: no arbitrary window titles, class strings,
        // executable paths, keyboard/mouse contents, or raw last-input timestamps.
        static string ClassifyForeground(string value) {
            if (String.Equals(value, "ApplicationManager_DesktopShellWindow", StringComparison.Ordinal)) return "DESKTOP_SHELL";
            if (String.Equals(value, "Windows.UI.Core.CoreWindow", StringComparison.Ordinal)) return "CORE_WINDOW";
            if (String.Equals(value, "ConsoleWindowClass", StringComparison.Ordinal)) return "CONSOLE";
            if (String.Equals(value, "Chrome_WidgetWin_1", StringComparison.Ordinal)) return "CHROMIUM_WINDOW";
            return String.IsNullOrEmpty(value) ? "UNKNOWN" : "OTHER";
        }
        static void DescribeInitialForeground(Result result) {
            try {
                IntPtr hwnd = result.InitialForeground;
                if (hwnd == IntPtr.Zero) return;
                uint owner, again;
                uint thread = GetWindowThreadProcessId(hwnd, out owner);
                var name = new StringBuilder(256);
                int length = GetClassName(hwnd, name, name.Capacity);
                uint threadAgain = GetWindowThreadProcessId(hwnd, out again);
                if (thread != 0 && owner != 0 && owner == again && thread == threadAgain && IsWindow(hwnd)) {
                    result.InitialOwnerPid = owner;
                    result.InitialClass = ClassifyForeground(length > 0 ? name.ToString() : null);
                }
            } catch { /* optional metadata must not abort activation */ }
        }
        static string ClassifyInputGuard(bool initialKnown, bool retryKnown, uint initial, uint current) {
            if (!initialKnown) return "INITIAL_UNKNOWN";
            if (!retryKnown) return "RETRY_UNKNOWN";
            return initial == current ? "UNCHANGED" : "CHANGED";
        }
        public sealed class Result {
            public bool Accepted, Verified, FlashRequested, InitialInputKnown;
            public uint InitialOwnerPid;
            public string InitialClass = "UNKNOWN", InputGuard = "NOT_CHECKED";
            public int Attempts;
            public long ElapsedMs;
            public IntPtr InitialForeground, Foreground;
            public string Returns = "", Reason = "";
        }
        public static Result Focus(IntPtr h, uint owner) {
            var r = new Result(); var sw = Stopwatch.StartNew();
            r.InitialForeground = GetForegroundWindow();
            uint initialInput; bool haveInput = Input(out initialInput);
            r.InitialInputKnown = haveInput;
            DescribeInitialForeground(r);
            int[] due = {0, 80, 200, 400};
            int next = 0;
            try {
                if (!Valid(h, owner)) { r.Reason = "INVALID_TARGET"; return r; }
                if (r.InitialForeground == h) { r.Verified = true; r.Reason = "ALREADY_FOCUSED"; return r; }
                if (IsIconic(h)) ShowWindowAsync(h, 9);
                while (sw.ElapsedMilliseconds < 650) {
                    if (!Valid(h, owner)) { r.Reason = "TARGET_CLOSED"; break; }
                    IntPtr fg = GetForegroundWindow();
                    if (fg == h) { r.Verified = true; r.Reason = "FOCUSED"; break; }
                    if (fg != IntPtr.Zero && fg != r.InitialForeground) { r.Reason = "FOREGROUND_CHANGED"; break; }
                    if (next < due.Length && sw.ElapsedMilliseconds >= due[next]) {
                        if (next > 0) {
                            uint now = 0;
                            bool retryKnown = haveInput && Input(out now);
                            r.InputGuard = ClassifyInputGuard(haveInput, retryKnown, initialInput, now);
                            if (r.InputGuard != "UNCHANGED") { r.Reason = "INPUT_CHANGED_OR_UNKNOWN"; break; }
                        }
                        bool ok = SetForegroundWindow(h);
                        r.Accepted |= ok; r.Attempts++;
                        r.Returns += (r.Returns.Length == 0 ? "" : ",") + (ok ? "1" : "0");
                        next++;
                    }
                    Thread.Sleep(15);
                }
                if (GetForegroundWindow() == h && Valid(h, owner)) { r.Verified = true; r.Reason = "FOCUSED"; }
                if (!r.Verified && String.IsNullOrEmpty(r.Reason)) r.Reason = "TIMEOUT";
                if (!r.Verified && Valid(h, owner)) {
                    var f = new FLASHWINFO { cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO)), hwnd = h, flags = 3, count = 3, timeout = 0 };
                    r.FlashRequested = true;
                    FlashWindowEx(ref f);
                }
                return r;
            } finally { r.Foreground = GetForegroundWindow(); r.ElapsedMs = sw.ElapsedMilliseconds; }
        }
    }
}

namespace MarchSignal {
    public static class DirectToast103 {
        static readonly object Gate = new object();
        static readonly object LogGate = new object();
        // Keep the COM apartment alive until process exit, independently of the host runspace.
        static System.Threading.Tasks.Task<Delegate> registration;
        static string directory;
        static string registrationApartment = "Not initialized";
        static int registrationThreadId;
        static Type transportManager;
        static readonly System.Collections.Concurrent.BlockingCollection<TransportRequest> TransportQueue =
            new System.Collections.Concurrent.BlockingCollection<TransportRequest>(32);

        sealed class TransportRequest {
            public string Id, Operation;
            public Action Work, LateCleanup;
            // 0 pending, 1 caller cancelled/timed out, 2 work committed.
            public int State;
            public readonly System.Threading.Tasks.TaskCompletionSource<bool> Completion =
                new System.Threading.Tasks.TaskCompletionSource<bool>(
                    System.Threading.Tasks.TaskCreationOptions.RunContinuationsAsynchronously);
        }
        [DllImport("ole32.dll")] static extern int CoInitializeEx(IntPtr reserved, uint coInit);
        [DllImport("ole32.dll")] static extern void CoUninitialize();
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint owner);
        public static bool Registered {
            get { lock (Gate) return registration != null && registration.Status == System.Threading.Tasks.TaskStatus.RanToCompletion; }
        }
        public static string RegistrationApartment { get { return Registered ? registrationApartment : "Not initialized"; } }
        public static int RegistrationThreadId { get { return Registered ? registrationThreadId : 0; } }

        public static void Register(Type manager, string dataDirectory) {
            System.Threading.Tasks.Task<Delegate> pending;
            lock (Gate) {
                if (registration == null) {
                    directory = Path.GetFullPath(dataDirectory);
                    Directory.CreateDirectory(directory);
                    var ready = new System.Threading.Tasks.TaskCompletionSource<Delegate>(
                        System.Threading.Tasks.TaskCreationOptions.RunContinuationsAsynchronously);
                    var worker = new Thread(() => RegisterOnMta(manager, ready));
                    worker.Name = "MarchSignal.COM.MTA";
                    worker.IsBackground = true;
                    worker.SetApartmentState(ApartmentState.MTA);
                    registration = ready.Task;
                    try { worker.Start(); }
                    catch (Exception ex) { ready.TrySetException(ex); }
                }
                pending = registration;
            }
            // A failure or timeout does not start a second registrar in the same process.
            if (!pending.Wait(TimeSpan.FromSeconds(8)))
                throw new TimeoutException("MarchSignal MTA registration did not become ready. Restart PowerShell if registration remains unavailable.");
            pending.GetAwaiter().GetResult();
        }

        static void RegisterOnMta(Type manager, System.Threading.Tasks.TaskCompletionSource<Delegate> ready) {
            bool initialized = false;
            try {
                // COINIT_MULTITHREADED = 0. S_OK and S_FALSE both require balancing.
                int hr = CoInitializeEx(IntPtr.Zero, 0);
                if (hr < 0) Marshal.ThrowExceptionForHR(hr);
                initialized = true;
                if (Thread.CurrentThread.GetApartmentState() != ApartmentState.MTA)
                    throw new InvalidOperationException("Registration thread is not MTA.");
                // Toolkit static initialization can itself register the COM class factory.
                // The caller must not have initialized the Toolkit manager earlier.
                System.Runtime.CompilerServices.RuntimeHelpers.RunClassConstructor(manager.TypeHandle);
                var ev = manager.GetEvent("OnActivated", BindingFlags.Public | BindingFlags.Static);
                if (ev == null) throw new InvalidOperationException("Toolkit OnActivated event missing.");
                var invoke = ev.EventHandlerType.GetMethod("Invoke");
                var parameters = invoke.GetParameters();
                if (invoke.ReturnType != typeof(void) || parameters.Length != 1 || parameters[0].ParameterType.GetProperty("Argument") == null)
                    throw new InvalidOperationException("Unexpected toolkit activation delegate signature.");
                var method = typeof(DirectToast103).GetMethod("Handle", BindingFlags.Public | BindingFlags.Static);
                var handler = Delegate.CreateDelegate(ev.EventHandlerType, method, true);
                ev.AddEventHandler(null, handler);
                registrationApartment = Thread.CurrentThread.GetApartmentState().ToString();
                registrationThreadId = Environment.CurrentManagedThreadId;
                WriteRegistrationLog("REGISTERED APARTMENT=" + registrationApartment + " THREAD=" + registrationThreadId);
                transportManager = manager;
                ready.TrySetResult(handler);
                // Native work items only. All WinRT toast creation, submission and
                // history removal happen on this same persistent MTA thread.
                foreach (var request in TransportQueue.GetConsumingEnumerable())
                    ExecuteTransport(request);
            } catch (Exception ex) {
                WriteRegistrationLog("ERROR TYPE=" + ex.GetBaseException().GetType().Name);
                ready.TrySetException(ex);
            } finally {
                if (initialized) CoUninitialize();
            }
        }
        static void TransportLog(string id, string op, string stage) {
            lock (LogGate) {
                for (int i = 0; i < 3; i++) {
                    try {
                        File.AppendAllText(Path.Combine(directory, "toast-transport.log"),
                            Time(DateTime.Now) + " PID=" + Environment.ProcessId + " ID=" + id +
                            " OP=" + op + " THREAD=" + Environment.CurrentManagedThreadId +
                            " APARTMENT=" + Thread.CurrentThread.GetApartmentState() +
                            " STAGE=" + stage + Environment.NewLine);
                        return;
                    } catch (IOException) { if (i < 2) Thread.Sleep(20); }
                    catch { return; }
                }
            }
        }

        static void ValidateToastId(string id) {
            if (String.IsNullOrEmpty(id) || !Regex.IsMatch(id, @"\Am[acfirt]-[0-9a-f]{13}\z"))
                throw new ArgumentException("Invalid MarchSignal toast ID.");
        }

        static void ExecuteTransport(TransportRequest request) {
            Exception failure = null;
            try {
                if (Volatile.Read(ref request.State) != 1) {
                    TransportLog(request.Id, request.Operation, "BEGIN");
                    request.Work();
                } else TransportLog(request.Id, request.Operation, "SKIPPED_CANCELLED");
            } catch (Exception ex) {
                failure = ex.GetBaseException();
                TransportLog(request.Id, request.Operation, "ERROR_TYPE=" + failure.GetType().Name);
            } finally {
                // Publish a completed state only when no slow cleanup remains.
                // A timeout must never wait on an in-flight history removal.
                if (failure != null) CleanupTransport(request);
                int prior = Interlocked.CompareExchange(ref request.State, 2, 0);
                if (prior == 1) {
                    request.Completion.TrySetCanceled();
                    if (failure == null) CleanupTransport(request);
                } else if (failure != null) request.Completion.TrySetException(failure);
                else request.Completion.TrySetResult(true);
            }
        }

        static void CleanupTransport(TransportRequest request) {
            if (request.LateCleanup == null) return;
            try {
                request.LateCleanup();
                TransportLog(request.Id, request.Operation, "LATE_CLEANUP_DONE");
            } catch (Exception ex) {
                TransportLog(request.Id, request.Operation, "LATE_CLEANUP_ERROR_TYPE=" + ex.GetBaseException().GetType().Name);
            }
        }

        static void WaitTransport(TransportRequest request, int timeoutMs, ManualResetEventSlim stop, bool cancelOnTimeout) {
            if (!Registered) throw new InvalidOperationException("MTA toast transport not initialized.");
            if (timeoutMs < 1 || timeoutMs > 30000) throw new ArgumentOutOfRangeException(nameof(timeoutMs));
            if (stop != null && stop.IsSet) throw new OperationCanceledException();
            if (!TransportQueue.TryAdd(request)) throw new InvalidOperationException("MTA toast transport queue is full.");
            var clock = Stopwatch.StartNew();
            while (!request.Completion.Task.IsCompleted) {
                bool stopped = stop != null && stop.IsSet;
                if (stopped || clock.ElapsedMilliseconds >= timeoutMs) {
                    if (cancelOnTimeout || stopped) {
                        int prior = Interlocked.CompareExchange(ref request.State, 1, 0);
                        if (prior == 2) {
                            // Work committed before cancellation; completion is now imminent.
                            request.Completion.Task.GetAwaiter().GetResult();
                            return;
                        }
                    }
                    TransportLog(request.Id, request.Operation, stopped ? "CALLER_CANCELLED" : "CALLER_TIMEOUT");
                    if (stopped) throw new OperationCanceledException();
                    throw new TimeoutException("MarchSignal toast transport did not finish within the configured deadline.");
                }
                if (stop == null) Thread.Sleep(25);
                else stop.Wait(25);
            }
            request.Completion.Task.GetAwaiter().GetResult();
        }

        static void RemoveExact(string id) {
            var history = transportManager.GetProperty("History", BindingFlags.Public | BindingFlags.Static).GetValue(null);
            history.GetType().GetMethod("Remove", new Type[] { typeof(string), typeof(string) })
                .Invoke(history, new object[] { id, id });
        }

        // Reflection keeps Add-Type independent of BurntToast's Windows SDK assemblies.
        // Type resolution happens in PowerShell, but instances are created only in MTA.
        public static void SubmitToast(Type xmlType, Type toastType, string xmlText, string id,
            int timeoutMs, ManualResetEventSlim stop) {
            ValidateToastId(id);
            bool showEntered = false;
            var request = new TransportRequest { Id = id, Operation = "SEND" };
            request.Work = () => {
                TransportLog(id, "SEND", "CREATE_XML");
                var xml = Activator.CreateInstance(xmlType);
                xmlType.GetMethod("LoadXml", new Type[] { typeof(string) }).Invoke(xml, new object[] { xmlText });
                if (Volatile.Read(ref request.State) == 1) return;
                TransportLog(id, "SEND", "CREATE_TOAST");
                var toast = Activator.CreateInstance(toastType, new object[] { xml });
                toastType.GetProperty("Tag").SetValue(toast, id);
                toastType.GetProperty("Group").SetValue(toast, id);
                toastType.GetProperty("ExpirationTime").SetValue(toast, (DateTimeOffset?)DateTimeOffset.Now.AddHours(12));
                if (Volatile.Read(ref request.State) == 1) return;
                TransportLog(id, "SEND", "CREATE_NOTIFIER");
                var notifier = transportManager.GetMethod("CreateToastNotifier", Type.EmptyTypes).Invoke(null, null);
                if (Volatile.Read(ref request.State) == 1) return;
                TransportLog(id, "SEND", "SHOW");
                showEntered = true;
                notifier.GetType().GetMethod("Show", new Type[] { toastType }).Invoke(notifier, new object[] { toast });
                TransportLog(id, "SEND", "SHOW_DONE");
            };
            request.LateCleanup = () => {
                if (showEntered) RemoveExact(id);
            };
            WaitTransport(request, timeoutMs, stop, true);
        }

        public static void RemoveToast(string id, int timeoutMs) {
            ValidateToastId(id);
            var request = new TransportRequest { Id = id, Operation = "REMOVE" };
            request.Work = () => {
                TransportLog(id, "REMOVE", "HISTORY_REMOVE");
                RemoveExact(id);
                TransportLog(id, "REMOVE", "HISTORY_REMOVE_DONE");
            };
            // A caller timeout must not discard a queued cleanup operation.
            WaitTransport(request, timeoutMs, null, false);
        }

        static void WriteRegistrationLog(string message) {
            try {
                File.AppendAllText(Path.Combine(directory, "callback-registration.log"),
                    Time(DateTime.Now) + " PID=" + Environment.ProcessId + " EVENT=" + message + Environment.NewLine);
            } catch {}
        }
        static void WriteLog(string message) {
            lock (LogGate) {
                for (int i = 0; i < 3; i++) {
                    try {
                        File.AppendAllText(Path.Combine(directory, "callback-focus.log"), message + Environment.NewLine);
                        return;
                    } catch (IOException) { if (i < 2) Thread.Sleep(20); }
                    catch { return; }
                }
            }
        }
        static string Time(DateTime time) { return time.ToString("yyyy-MM-dd HH:mm:ss.fff", CultureInfo.InvariantCulture); }
        static long ReadLong(JsonElement element) {
            return element.ValueKind == JsonValueKind.String ? long.Parse(element.GetString(), CultureInfo.InvariantCulture) : element.GetInt64();
        }
        public static void Handle(object args) {
            var received = DateTime.Now;
            int receiver = Environment.ProcessId;
            int targetPid = 0;
            string kind = "UNKNOWN";
            string monitor = "-";
            try {
                if (args == null) return;
                string payload = args.GetType().GetProperty("Argument").GetValue(args) as string;
                if (payload == null) return;
                var match = Regex.Match(payload, @"\Amarchsignal-direct:(completion|action|readhost|interaction)/([0-9a-f]{32})(?:/(m[ri]-[0-9a-f]{13}))?\z", RegexOptions.CultureInvariant);
                if (!match.Success) return;
                kind = match.Groups[1].Value.ToUpperInvariant();
                bool scoped = kind == "INTERACTION";
                if (((kind == "READHOST") || scoped) != match.Groups[3].Success) return;
                if (match.Groups[3].Success) {
                    monitor = match.Groups[3].Value;
                    if (!monitor.StartsWith(scoped ? "mi-" : "mr-", StringComparison.Ordinal)) return;
                }
                string token = match.Groups[2].Value;
                string recordPath = Path.Combine(directory, "sessions", token + ".json");
                using (var json = JsonDocument.Parse(File.ReadAllText(recordPath))) {
                    var record = json.RootElement;
                    targetPid = checked((int)ReadLong(record.GetProperty("ProcessId")));
                    long ticks = ReadLong(record.GetProperty("StartTicks"));
                    var hwnd = new IntPtr(ReadLong(record.GetProperty("Window")));
                    uint expectedOwner = checked((uint)ReadLong(record.GetProperty("WindowOwner")));
                    using (var target = Process.GetProcessById(targetPid))
                    using (var current = Process.GetCurrentProcess()) {
                        uint owner;
                        GetWindowThreadProcessId(hwnd, out owner);
                        if (!String.Equals(target.ProcessName, "pwsh", StringComparison.OrdinalIgnoreCase) || target.StartTime.ToUniversalTime().Ticks != ticks || target.SessionId != current.SessionId || hwnd == IntPtr.Zero || expectedOwner == 0 || owner != expectedOwner || !IsWindow(hwnd) || !IsWindowVisible(hwnd))
                            throw new InvalidOperationException("Invalid or expired target session.");
                        // No PowerShell commands, scriptblocks or runspace are invoked here.
                        var result = NativeActivation103.Focus(hwnd, expectedOwner);
                        WriteLog(String.Format(CultureInfo.InvariantCulture,
                            "{0} MODE=DOTNET KIND={1} RECEIVER={2} TARGET_PID={3} TARGET_HWND={4} FocusReturn={5} Foreground={6} VERIFIED={7} ATTEMPTS={8} RETURNS={9} InitialForeground={10} ElapsedMs={11} Reason={12} Received={13} Thread={14} MONITOR={15} InitialOwnerPid={16} InitialClass={17} InitialInputKnown={18} InputGuard={19} FlashRequested={20}",
                            Time(DateTime.Now),kind,receiver,targetPid,hwnd,result.Accepted,result.Foreground,result.Verified,result.Attempts,result.Returns,result.InitialForeground,result.ElapsedMs,result.Reason,Time(received),Environment.CurrentManagedThreadId,monitor,result.InitialOwnerPid,result.InitialClass,result.InitialInputKnown,result.InputGuard,result.FlashRequested));
                    }
                }
            } catch (Exception ex) {
                WriteLog(String.Format(CultureInfo.InvariantCulture,"{0} MODE=DOTNET KIND={1} RECEIVER={2} TARGET_PID={3} MONITOR={4} VERIFIED=False ERROR={5}",Time(DateTime.Now),kind,receiver,targetPid,monitor,ex.GetBaseException().Message.Replace('\r',' ').Replace('\n',' ')));
            }
        }
    }
}

