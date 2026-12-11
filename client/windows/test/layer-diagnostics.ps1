# Test-only helpers for test/windows.cjs when the desktop text check fails. Not used by the product.
#   layer-diagnostics.ps1 -Command print -Hwnd <n> -Path <png>        PrintWindow(PW_RENDERFULLCONTENT) of the HWND into a PNG
#   layer-diagnostics.ps1 -Command attach-legacy -Hwnd <n> -Left -Top -Width -Height
#        re-parents the window the way bridge.ps1 did before b4e3df6 (no WS_CHILD, no layered attributes, HWND_BOTTOM)
#   layer-diagnostics.ps1 -Command styles -Hwnd <n>                   window/extended styles, parent, rects (JSON)
param(
  [Parameter(Mandatory=$true)][ValidateSet('print','attach-legacy','styles')][string]$Command,
  [long]$Hwnd=0,[string]$Path,[int]$Left=0,[int]$Top=0,[int]$Width=0,[int]$Height=0
)
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
namespace DesktopRiderDiag {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public static class Api {
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string name);
    [DllImport("user32.dll")] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    public delegate bool EnumProc(IntPtr h, IntPtr lp);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr SetParent(IntPtr child, IntPtr parent);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW", SetLastError = true)] public static extern IntPtr SetWindowLongPtr(IntPtr h, int index, IntPtr value);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT rc);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT rc);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetLayeredWindowAttributes(IntPtr h, out uint color, out byte alpha, out uint flags);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int value, int size);
    public static IntPtr Host(out string mode) {
      IntPtr progman = FindWindow("Progman", null); IntPtr result;
      SendMessageTimeout(progman, 0x052C, new IntPtr(0xD), new IntPtr(0x1), 0, 1000, out result);
      SendMessageTimeout(progman, 0x052C, new IntPtr(0xD), IntPtr.Zero, 0, 1000, out result);
      IntPtr workerw = IntPtr.Zero;
      EnumWindows((top, lp) => { if (FindWindowEx(top, IntPtr.Zero, "SHELLDLL_DefView", null) != IntPtr.Zero) workerw = FindWindowEx(IntPtr.Zero, top, "WorkerW", null); return true; }, IntPtr.Zero);
      if (workerw != IntPtr.Zero) { mode = "workerw"; return workerw; }
      mode = "progman"; return progman;
    }
    // The attach algorithm of bridge.ps1 before b4e3df6.
    public static string AttachLegacy(long hwnd, int left, int top, int width, int height) {
      IntPtr h = new IntPtr(hwnd); string mode; IntPtr host = Host(out mode);
      // Drop WS_CHILD again if a previous attach set it, so this really is the old shape.
      long style = GetWindowLongPtr(h, -16).ToInt64();
      if ((style & 0x40000000L) != 0) SetWindowLongPtr(h, -16, new IntPtr((style & ~0x40000000L) | 0x80000000L));
      if (SetParent(h, host) == IntPtr.Zero) throw new Exception("SetParent failed: " + Marshal.GetLastWin32Error());
      int vx = GetSystemMetrics(76), vy = GetSystemMetrics(77);
      SetWindowPos(h, new IntPtr(1), left - vx, top - vy, width, height, 0x0010 | 0x0040);
      return mode;
    }
    public static string Styles(long hwnd) {
      IntPtr h = new IntPtr(hwnd); RECT rc, cr; GetWindowRect(h, out rc); GetClientRect(h, out cr);
      var parent = GetParent(h); var cls = new StringBuilder(256); if (parent != IntPtr.Zero) GetClassName(parent, cls, 256);
      uint color, flags; byte alpha; bool attrs = GetLayeredWindowAttributes(h, out color, out alpha, out flags);
      int cloaked = -1; try { DwmGetWindowAttribute(h, 14, out cloaked, 4); } catch { }
      return "{\"style\":\"0x" + GetWindowLongPtr(h, -16).ToInt64().ToString("x") + "\",\"exStyle\":\"0x" + GetWindowLongPtr(h, -20).ToInt64().ToString("x") +
        "\",\"parentClass\":\"" + cls + "\",\"visible\":" + (IsWindowVisible(h) ? "true" : "false") +
        ",\"rect\":[" + rc.Left + "," + rc.Top + "," + rc.Right + "," + rc.Bottom + "],\"client\":[" + cr.Right + "," + cr.Bottom + "]" +
        ",\"layeredAttributes\":" + (attrs ? "{\"alpha\":" + alpha + ",\"flags\":" + flags + "}" : "null") + ",\"cloaked\":" + cloaked + "}";
    }
  }
}
'@
[DesktopRiderDiag.Api]::SetThreadDpiAwarenessContext([IntPtr]::new(-4)) | Out-Null
switch ($Command) {
  'print' {
    Add-Type -AssemblyName System.Drawing
    $h=[IntPtr]::new($Hwnd); $rc=New-Object DesktopRiderDiag.RECT; [DesktopRiderDiag.Api]::GetWindowRect($h,[ref]$rc) | Out-Null
    $w=[Math]::Max(1,$rc.Right-$rc.Left); $ht=[Math]::Max(1,$rc.Bottom-$rc.Top)
    $bitmap=New-Object System.Drawing.Bitmap($w,$ht,[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics=[System.Drawing.Graphics]::FromImage($bitmap); $hdc=$graphics.GetHdc()
    $ok=[DesktopRiderDiag.Api]::PrintWindow($h,$hdc,2)  # PW_RENDERFULLCONTENT
    $graphics.ReleaseHdc($hdc); $graphics.Dispose(); $bitmap.Save($Path,[System.Drawing.Imaging.ImageFormat]::Png); $bitmap.Dispose()
    ConvertTo-Json -Compress -InputObject ([ordered]@{ ok=[bool]$ok; path=$Path; width=$w; height=$ht })
  }
  'attach-legacy' { $mode=[DesktopRiderDiag.Api]::AttachLegacy($Hwnd,$Left,$Top,$Width,$Height); ConvertTo-Json -Compress -InputObject ([ordered]@{ host=$mode }) }
  'styles' { [DesktopRiderDiag.Api]::Styles($Hwnd) }
}
