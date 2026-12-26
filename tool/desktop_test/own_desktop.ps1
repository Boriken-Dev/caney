# For the scripts beside it: `. "$PSScriptRoot\own_desktop.ps1"` gives [CaneyDesktop], which starts a program on a desktop that is never shown:
# nothing of it is on the screen, and it can have no keyboard. The clipboard is the same as the screen's.
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class CaneyDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Startup {
        public int size; public string reserved, desktop, title;
        public int x, y, width, height, columns, rows, fill, flags;
        public short show, more; public IntPtr moreBytes, input, output, error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Started { public IntPtr process, thread; public int processId, threadId; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcessW(string app, string line, IntPtr process, IntPtr thread, bool inherit, int flags, IntPtr environment, string folder, ref Startup startup, out Started started);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateDesktopW(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
    [DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr desktop);

    /// A desktop beside the one on the screen, which nothing here ever switches to.
    public static IntPtr NewDesktop(string name) {
        // GENERIC_ALL.
        IntPtr desktop = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new Win32Exception();
        return desktop;
    }
    /// Starts app with this process's environment, on the desktop of that name; null for the one of this script.
    public static int Start(string app, string desktop) {
        Startup startup = new Startup();
        startup.size = Marshal.SizeOf(typeof(Startup));
        startup.desktop = desktop;
        Started started;
        if (!CreateProcessW(app, null, IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, null, ref startup, out started)) throw new Win32Exception();
        CloseHandle(started.process);
        CloseHandle(started.thread);
        return started.processId;
    }
}
'@
