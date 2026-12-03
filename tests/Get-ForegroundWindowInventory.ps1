# Read-only live HWND lookup; handles in old logs may be invalid or reused.
# Never inspect window titles, executable paths, arguments, or user input.
[CmdletBinding()]
param([Parameter(Mandatory)][long[]]$Handle)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'Windows required.' }
if ($Handle.Count -gt 16 -or @($Handle | Where-Object { $_ -le 0 }).Count) {
    throw 'Supply 1 to 16 positive decimal HWNDs.'
}
if (-not ('MarchSignal.Diagnostics.WindowInventory' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
namespace MarchSignal.Diagnostics {
    public static class WindowInventory {
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint owner);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        static extern int GetClassName(IntPtr hwnd, StringBuilder value, int capacity);
        public static string ClassName(IntPtr hwnd) {
            var value = new StringBuilder(256);
            return GetClassName(hwnd,value,value.Capacity)>0 ? value.ToString() : null;
        }
    }
}
'@
}
$observed = [DateTimeOffset]::Now.ToString('o')
$foreground = [MarchSignal.Diagnostics.WindowInventory]::GetForegroundWindow().ToInt64()
$records = foreach ($value in ($Handle | Select-Object -Unique)) {
    $hwnd = [IntPtr]::new([long]$value)
    $valid = [MarchSignal.Diagnostics.WindowInventory]::IsWindow($hwnd)
    $ownerId = [uint32]0
    $threadId = [uint32]0
    $class = $null
    $name = $null
    $visible = $null
    $consistent = $false
    if ($valid) {
        $threadId = [MarchSignal.Diagnostics.WindowInventory]::GetWindowThreadProcessId($hwnd,[ref]$ownerId)
        $class = [MarchSignal.Diagnostics.WindowInventory]::ClassName($hwnd)
        $visible = [MarchSignal.Diagnostics.WindowInventory]::IsWindowVisible($hwnd)
        if ($ownerId -gt 0) {
            try { $name = (Get-Process -Id ([int]$ownerId) -ErrorAction Stop).ProcessName } catch {}
        }
        $ownerAgain = [uint32]0
        $threadAgain = [MarchSignal.Diagnostics.WindowInventory]::GetWindowThreadProcessId($hwnd,[ref]$ownerAgain)
        $consistent = $ownerId -gt 0 -and $threadId -ne 0 -and $ownerAgain -eq $ownerId -and $threadAgain -eq $threadId -and [MarchSignal.Diagnostics.WindowInventory]::IsWindow($hwnd)
        if (-not $consistent) { $name = $null; $class = $null; $visible = $null }
    }
    [pscustomobject]@{
        Hwnd = $value
        ValidAtRead = $valid
        ConsistentDuringRead = $consistent
        OwnerPid = if ($consistent) { $ownerId } else { $null }
        OwnerProcess = $name
        WindowClass = $class
        Visible = $visible
        ForegroundAtSnapshotStart = ($foreground -eq $value)
    }
}
[pscustomobject]@{
    ObservedAt = $observed
    ObserverPid = $PID
    CurrentForeground = $foreground
    HistoricalIdentityVerified = $false
    Windows = @($records)
} | ConvertTo-Json -Depth 4
