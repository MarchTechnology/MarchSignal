using System;
using System.Diagnostics;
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
        public sealed class Result {
            public bool Accepted, Verified;
            public int Attempts;
            public long ElapsedMs;
            public IntPtr InitialForeground, Foreground;
            public string Returns = "", Reason = "";
        }
        public static Result Focus(IntPtr h, uint owner) {
            var r = new Result(); var sw = Stopwatch.StartNew();
            r.InitialForeground = GetForegroundWindow();
            uint initialInput; bool haveInput = Input(out initialInput);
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
                            uint now;
                            if (!haveInput || !Input(out now) || now != initialInput) { r.Reason = "INPUT_CHANGED_OR_UNKNOWN"; break; }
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
                ready.TrySetResult(handler);
                // No PowerShell scriptblock or message pump is required by this MTA thread.
                Thread.Sleep(Timeout.Infinite);
            } catch (Exception ex) {
                WriteRegistrationLog("ERROR TYPE=" + ex.GetBaseException().GetType().Name);
                ready.TrySetException(ex);
            } finally {
                if (initialized) CoUninitialize();
            }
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
                var match = Regex.Match(payload, @"\Amarchsignal-direct:(completion|action|readhost)/([0-9a-f]{32})(?:/(mr-[0-9a-f]{13}))?\z", RegexOptions.CultureInvariant);
                if (!match.Success) return;
                kind = match.Groups[1].Value.ToUpperInvariant();
                if ((kind == "READHOST") != match.Groups[3].Success) return;
                if (match.Groups[3].Success) monitor = match.Groups[3].Value;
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
                            "{0} MODE=DOTNET KIND={1} RECEIVER={2} TARGET_PID={3} TARGET_HWND={4} FocusReturn={5} Foreground={6} VERIFIED={7} ATTEMPTS={8} RETURNS={9} InitialForeground={10} ElapsedMs={11} Reason={12} Received={13} Thread={14} MONITOR={15}",
                            Time(DateTime.Now),kind,receiver,targetPid,hwnd,result.Accepted,result.Foreground,result.Verified,result.Attempts,result.Returns,result.InitialForeground,result.ElapsedMs,result.Reason,Time(received),Environment.CurrentManagedThreadId,monitor));
                    }
                }
            } catch (Exception ex) {
                WriteLog(String.Format(CultureInfo.InvariantCulture,"{0} MODE=DOTNET KIND={1} RECEIVER={2} TARGET_PID={3} MONITOR={4} VERIFIED=False ERROR={5}",Time(DateTime.Now),kind,receiver,targetPid,monitor,ex.GetBaseException().Message.Replace('\r',' ').Replace('\n',' ')));
            }
        }
    }
}

