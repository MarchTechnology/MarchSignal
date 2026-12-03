# Shared Win32 helpers. No keyboard simulation, no focus-stealing workaround.
if (-not ('MarchSignal.NativeWindowV1' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
namespace MarchSignal {
    public static class NativeWindowV1 {
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] private static extern bool ShowWindowAsync(IntPtr h, int cmd);
        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [StructLayout(LayoutKind.Sequential)] private struct FLASHWINFO {
            public uint cbSize; public IntPtr hwnd; public uint flags; public uint count; public uint timeout;
        }
        [DllImport("user32.dll")] private static extern bool FlashWindowEx(ref FLASHWINFO info);
        public static uint Owner(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }
        public static bool Focus(IntPtr h) {
            if (!IsWindow(h) || !IsWindowVisible(h)) return false;
            if (IsIconic(h)) ShowWindowAsync(h, 9);
            if (GetForegroundWindow() == h || SetForegroundWindow(h)) return true;
            var f = new FLASHWINFO { cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO)), hwnd = h, flags = 3, count = 3, timeout = 0 };
            FlashWindowEx(ref f);
            return false;
        }
        public static Task<string> ReadLineAsync() { return Task.Run(() => Console.ReadLine()); }
    }
}
'@ -ErrorAction Stop
}

function Get-MarchSignalSessionDirectory {
    Join-Path $env:LOCALAPPDATA 'MarchSignal\sessions'
}

function Get-MarchSignalTarget {
    param([string]$Token)
    if ($Token -cnotmatch '^[0-9a-f]{32}$') { return }
    try {
        $path = Join-Path (Get-MarchSignalSessionDirectory) "$Token.json"
        $record = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $p = Get-Process -Id ([int]$record.ProcessId) -ErrorAction Stop
        if ($p.StartTime.ToUniversalTime().Ticks.ToString() -ne [string]$record.StartTicks) { return }
        if ($p.SessionId -ne (Get-Process -Id $PID).SessionId) { return }
        $h = [IntPtr]::new([long]$record.Window)
        if (-not [MarchSignal.NativeWindowV1]::IsWindow($h) -or
            -not [MarchSignal.NativeWindowV1]::IsWindowVisible($h) -or
            [MarchSignal.NativeWindowV1]::Owner($h) -ne [uint32]$record.WindowOwner) { return }
        return $h
    } catch { return }
}

function Test-MarchSignalUnfocused {
    param([IntPtr]$Window)
    return ($Window -ne [IntPtr]::Zero -and [MarchSignal.NativeWindowV1]::IsWindowVisible($Window) -and
        [MarchSignal.NativeWindowV1]::GetForegroundWindow() -ne $Window)
}
