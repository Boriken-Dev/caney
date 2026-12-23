# Runs the test app's own checks of drops and pastes (app/lib/check.dart) and calls its drop targets from this process.
#
#   flutter build windows        (in tool/desktop_test/app, with windowing on)
#   powershell -ExecutionPolicy Bypass -File tool/desktop_test/check.ps1 [-Runs 20]
#
# Each run starts the app with CANEY_DESKTOP_CHECK naming a new folder, sends its windows behind the others without activating them,
# waits for the targets the app marshals there, and calls DragEnter, DragOver and Drop on each window's target through COM with a
# data object the shell makes for real files: the calls reach the app through its message loop, as a drag from another program
# does. No pointer moves and no key is pressed. The clipboard's text is put back at the end. A run passes when every line of the
# app's results passes and the app ends with exit code 0.
param(
    [int]$Runs = 1,
    [string]$App = "$PSScriptRoot\app\build\windows\arm64\runner\Release\caney_desktop_test.exe"
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

[StructLayout(LayoutKind.Sequential)] public struct POINTL { public int x; public int y; }

[ComImport, Guid("00000122-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IDropTargetCall {
    [PreserveSig] int DragEnter(IntPtr data, int keys, POINTL at, ref int effect);
    [PreserveSig] int DragOver(int keys, POINTL at, ref int effect);
    [PreserveSig] int DragLeave();
    [PreserveSig] int Drop(IntPtr data, int keys, POINTL at, ref int effect);
}

public static class CaneyCheck {
    [DllImport("ole32.dll")] static extern int CreateStreamOnHGlobal(IntPtr global, bool free, out IStream stream);
    [DllImport("ole32.dll")] static extern int CoUnmarshalInterface(IStream stream, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object found);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHParseDisplayName(string name, IntPtr context, out IntPtr pidl, uint want, out uint got);
    [DllImport("shell32.dll")] static extern int SHCreateDataObject(IntPtr folder, uint count, IntPtr[] children, IntPtr inner, ref Guid iid, out IntPtr data);
    [DllImport("shell32.dll")] static extern IntPtr ILClone(IntPtr pidl);
    [DllImport("shell32.dll")] static extern bool ILRemoveLastID(IntPtr pidl);
    [DllImport("shell32.dll")] static extern IntPtr ILFindLastID(IntPtr pidl);
    [DllImport("shell32.dll")] static extern void ILFree(IntPtr pidl);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr data);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    delegate bool EnumProc(IntPtr window, IntPtr data);

    // Every visible top-level window of the process, sent to the bottom of the order without being activated.
    public static int SendBack(int process) {
        int count = 0;
        EnumWindows((window, data) => {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner == (uint)process && IsWindowVisible(window)) {
                SetWindowPos(window, new IntPtr(1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010);
                count++;
            }
            return true;
        }, IntPtr.Zero);
        return count;
    }

    static IntPtr DataObject(string[] paths) {
        IntPtr[] absolute = new IntPtr[paths.Length];
        IntPtr[] children = new IntPtr[paths.Length];
        for (int i = 0; i < paths.Length; i++) {
            uint got;
            Marshal.ThrowExceptionForHR(SHParseDisplayName(paths[i], IntPtr.Zero, out absolute[i], 0, out got));
            children[i] = ILFindLastID(absolute[i]);
        }
        IntPtr folder = ILClone(absolute[0]);
        ILRemoveLastID(folder);
        Guid iid = new Guid("0000010e-0000-0000-C000-000000000046");
        IntPtr data;
        int result = SHCreateDataObject(folder, (uint)paths.Length, children, IntPtr.Zero, ref iid, out data);
        ILFree(folder);
        foreach (IntPtr pidl in absolute) ILFree(pidl);
        Marshal.ThrowExceptionForHR(result);
        return data;
    }

    static IDropTargetCall Target(byte[] bytes) {
        IStream stream;
        Marshal.ThrowExceptionForHR(CreateStreamOnHGlobal(IntPtr.Zero, true, out stream));
        stream.Write(bytes, bytes.Length, IntPtr.Zero);
        stream.Seek(0, 0, IntPtr.Zero);
        Guid iid = new Guid("00000122-0000-0000-C000-000000000046");
        object found;
        Marshal.ThrowExceptionForHR(CoUnmarshalInterface(stream, ref iid, out found));
        return (IDropTargetCall)found;
    }

    static POINTL At(int x, int y) { POINTL p; p.x = x; p.y = y; return p; }

    // Enter over the inner area, over the outer one, back over the inner one, and drop there: each result and effect.
    public static string Drag(byte[] marshalled, string[] paths, int innerX, int innerY, int outerX, int outerY) {
        IDropTargetCall target = Target(marshalled);
        IntPtr data = DataObject(paths);
        try {
            int effect = 7;
            string said = "enter " + target.DragEnter(data, 1, At(innerX, innerY), ref effect).ToString("x") + "/" + effect;
            effect = 7;
            said += " over-outer " + target.DragOver(1, At(outerX, outerY), ref effect).ToString("x") + "/" + effect;
            effect = 7;
            said += " over-inner " + target.DragOver(1, At(innerX, innerY), ref effect).ToString("x") + "/" + effect;
            effect = 7;
            said += " drop " + target.Drop(data, 1, At(innerX, innerY), ref effect).ToString("x") + "/" + effect;
            return said;
        } finally {
            Marshal.Release(data);
            Marshal.ReleaseComObject(target);
        }
    }
}
'@

function Invoke-Clipboard([scriptblock]$Call) {
    # Another program may hold the clipboard a moment.
    for ($attempt = 1; ; $attempt++) {
        try { return & $Call } catch { if ($attempt -ge 20) { throw } ; Start-Sleep -Milliseconds 100 }
    }
}
# Where this process may not read the clipboard (a job object that limits it), the app may not either: it uses a stand-in for the
# clipboard's calls and leaves the person's clipboard alone, so there is nothing to put back.
$clipboardReachable = $true
try { $savedText = Invoke-Clipboard { Get-Clipboard -Raw } } catch {
    $clipboardReachable = $false
    Write-Output 'the clipboard cannot be opened from this process: it is left as it is'
}
$failedRuns = 0
try {
    for ($run = 1; $run -le $Runs; $run++) {
        $folder = Join-Path $env:TEMP "caney-desktop-check-$PID-$run"
        if (Test-Path $folder) { Remove-Item -Recurse -Force $folder }
        New-Item -ItemType Directory $folder | Out-Null
        $env:CANEY_DESKTOP_CHECK = $folder
        $process = Start-Process -FilePath $App -PassThru
        $sentBack = 0
        $points = Join-Path $folder 'points.txt'
        $deadline = (Get-Date).AddSeconds(90)
        while (-not (Test-Path $points) -and -not $process.HasExited -and (Get-Date) -lt $deadline) {
            if ($sentBack -lt 2) { $sentBack = [CaneyCheck]::SendBack($process.Id) }
            Start-Sleep -Milliseconds 100
        }
        [CaneyCheck]::SendBack($process.Id) | Out-Null
        $remote = @()
        if (Test-Path $points) {
            Start-Sleep -Milliseconds 300
            $paths = (Get-Content -Encoding UTF8 (Join-Path $folder 'files.txt'))
            foreach ($line in Get-Content $points) {
                $v = $line -split ' '
                $bytes = [IO.File]::ReadAllBytes((Join-Path $folder "target-$($v[0]).bin"))
                $remote += "view $($v[0]): " + [CaneyCheck]::Drag($bytes, $paths, [int]$v[1], [int]$v[2], [int]$v[3], [int]$v[4])
            }
            Set-Content -Encoding UTF8 (Join-Path $folder 'remote-done.txt') ($remote -join '; ')
        }
        if (-not $process.WaitForExit(120000)) {
            Stop-Process -Id $process.Id -Force
            Write-Output "run ${run}: the app did not end; stopped"
        }
        $results = @(Get-Content -Encoding UTF8 (Join-Path $folder 'results.txt') -ErrorAction SilentlyContinue)
        $fails = @($results | Where-Object { $_ -like 'FAIL *' })
        $done = @($results | Where-Object { $_ -like 'DONE *' })
        $ok = $fails.Count -eq 0 -and $done.Count -eq 1 -and $process.ExitCode -eq 0
        if (-not $ok) { $failedRuns++ }
        Write-Output ("run {0}: {1}, exit code {2}, {3}" -f $run, ($(if ($done) { $done[0] } else { 'no DONE' })), $process.ExitCode, $(if ($ok) { 'ok' } else { 'FAILED' }))
        if ($run -eq 1 -or -not $ok) { $results | Where-Object { $_ -notlike 'DONE *' } | ForEach-Object { "  $_" } }
        Remove-Item -Recurse -Force $folder
    }
} finally {
    if ($clipboardReachable) {
        if ($null -ne $savedText) { Invoke-Clipboard { Set-Clipboard -Value $savedText } } else { Invoke-Clipboard { Set-Clipboard -Value $null } }
    }
}
Write-Output "$Runs run(s), $failedRuns failed"
if ($failedRuns -gt 0) { exit 1 }
