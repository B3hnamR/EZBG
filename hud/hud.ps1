#!/usr/bin/env pwsh
# EZBG HUD: a click-through, always-on-top overlay. Reads the game window's
# caption (fps every second), the runtime's frame report (every 5 s: CPU vs
# GPU time, dropped draws, shaders compiling), the card and the commit charge.
# It sits on the game window (top-left by default) and follows it when the
# window moves, resizes or is minimised.
# F8 auto-Enter on/off, F9 corner, F10 hide/show, F11 detail, F12 save a shot.
# Runs in its own process so a HUD fault cannot touch the run. ASCII only.

param(
    [string]$Log = '',
    [int]$GamePid = 0,
    [string]$Profile = 'mf',
    [string]$Source = 'megafork',
    [string]$RunDir = '',
    [switch]$Detailed,
    [switch]$Demo,
    [string]$Snapshot = ''
)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# The HUD must never take time from the game: below-normal priority, so
# Windows runs every game and runtime thread first.
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class HudWin {
    public const int GWL_EXSTYLE = -20;
    public const int WS_EX_LAYERED = 0x80000;
    public const int WS_EX_TRANSPARENT = 0x20;
    public const int WS_EX_TOOLWINDOW = 0x80;
    public const int WS_EX_NOACTIVATE = 0x8000000;
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int idx, int val);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);

    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll", SetLastError = true)] static extern bool BitBlt(IntPtr dst, int x, int y, int width, int height, IntPtr src, int sx, int sy, uint mode);

    public static void CaptureClient(IntPtr dst, int x, int y, int width, int height) {
        IntPtr src = GetDC(IntPtr.Zero);
        if (src == IntPtr.Zero) throw new InvalidOperationException("Screen DC unavailable");
        try {
            // SRCCOPY | CAPTUREBLT includes layered windows such as the HUD.
            if (!BitBlt(dst, 0, 0, width, height, src, x, y, 0x40CC0020))
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        } finally { ReleaseDC(IntPtr.Zero, src); }
    }

    // The game's largest visible top-level window.
    public static IntPtr GameWindow(int pid) {
        IntPtr best = IntPtr.Zero; long area = 0;
        EnumWindows((h, l) => {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != (uint)pid || !IsWindowVisible(h)) return true;
            RECT r; if (!GetClientRect(h, out r)) return true;
            long a = (long)(r.R - r.L) * (r.B - r.T);
            if (a > area) { area = a; best = h; }
            return true;
        }, IntPtr.Zero);
        return best;
    }

    // Client area in screen pixels: x, y, width, height; null when minimised or gone.
    public static int[] ClientOnScreen(IntPtr h) {
        if (h == IntPtr.Zero || !IsWindowVisible(h) || IsIconic(h)) return null;
        RECT r; if (!GetClientRect(h, out r)) return null;
        var pt = new POINT(); if (!ClientToScreen(h, ref pt)) return null;
        return new int[] { pt.X, pt.Y, r.R - r.L, r.B - r.T };
    }

    public static bool IsForeground(IntPtr h) { return h != IntPtr.Zero && GetForegroundWindow() == h; }

    public static string Caption(int pid) {
        string best = null;
        EnumWindows((h, l) => {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p != (uint)pid || !IsWindowVisible(h)) return true;
            var sb = new StringBuilder(512);
            GetWindowText(h, sb, 512);
            var t = sb.ToString();
            if (t.Contains("fps")) { best = t; return false; }
            if (best == null && t.Length > 0) best = t;
            return true;
        }, IntPtr.Zero);
        return best;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct PerfInfo {
        public uint cb; public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable,
        SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize; public uint Handles, Processes, Threads;
    }
    [DllImport("psapi.dll", SetLastError = true)] static extern bool GetPerformanceInfo(out PerfInfo pi, int size);

    // committed GiB, commit limit GiB, physical available GiB
    public static double[] Memory() {
        PerfInfo pi;
        if (!GetPerformanceInfo(out pi, Marshal.SizeOf(typeof(PerfInfo)))) return new double[] { 0, 0, 0 };
        double page = (double)pi.PageSize.ToUInt64();
        double g = 1024.0 * 1024 * 1024;
        return new double[] { pi.CommitTotal.ToUInt64() * page / g, pi.CommitLimit.ToUInt64() * page / g, pi.PhysicalAvailable.ToUInt64() * page / g };
    }
}

// nvidia-smi started once, printing a line a second; the HUD reads the last.
public class GpuFeed {
    Process p;
    public volatile string Last;
    public bool Start(string exe, string fields) {
        try {
            var psi = new ProcessStartInfo(exe, "--query-gpu=" + fields + " --format=csv,noheader,nounits -lms 1000");
            psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.CreateNoWindow = true;
            p = Process.Start(psi);
            var t = new Thread(() => { try { string l; while ((l = p.StandardOutput.ReadLine()) != null) Last = l; } catch { } });
            t.IsBackground = true; t.Start();
            return true;
        } catch { return false; }
    }
    public void Stop() { try { if (p != null && !p.HasExited) p.Kill(); } catch { } }
}
'@

# --- palette, fonts, brushes (made once; the paint handler only uses them) ---
$C = @{
    Bg = [Drawing.Color]::FromArgb(236, 12, 14, 17)
    Edge = [Drawing.Color]::FromArgb(255, 44, 48, 54)
    Track = [Drawing.Color]::FromArgb(255, 34, 37, 42)
    Ink = [Drawing.Color]::FromArgb(255, 240, 239, 236)
    Ink2 = [Drawing.Color]::FromArgb(255, 195, 194, 183)
    Dim = [Drawing.Color]::FromArgb(255, 143, 142, 134)
    Gpu = [Drawing.Color]::FromArgb(255, 57, 135, 229)
    Cpu = [Drawing.Color]::FromArgb(255, 217, 89, 38)
    Good = [Drawing.Color]::FromArgb(255, 12, 163, 12)
    Warn = [Drawing.Color]::FromArgb(255, 250, 178, 25)
    Bad = [Drawing.Color]::FromArgb(255, 208, 59, 59)
    Brand = [Drawing.Color]::FromArgb(255, 56, 225, 176)
    Game = [Drawing.Color]::FromArgb(255, 25, 158, 112)
    Ref = [Drawing.Color]::FromArgb(255, 80, 84, 90)
}
$B = @{}; foreach ($k in $C.Keys) { $B[$k] = [Drawing.SolidBrush]::new($C[$k]) }
$BrushCache = @{}
function Get-Brush($color) {
    $key = $color.ToArgb()
    if (-not $BrushCache.ContainsKey($key)) { $BrushCache[$key] = [Drawing.SolidBrush]::new($color) }
    return $BrushCache[$key]
}
$P = @{
    Edge = [Drawing.Pen]::new($C.Edge, 1)
    Ref = [Drawing.Pen]::new($C.Ref, 1)
    Line = [Drawing.Pen]::new($C.Gpu, 2)
}
$P.Ref.DashStyle = 'Dash'
$P.Line.LineJoin = 'Round'
$face = 'Segoe UI'
$mono = 'Consolas'
$F = @{
    Brand = [Drawing.Font]::new($face, 8, [Drawing.FontStyle]::Bold)
    Small = [Drawing.Font]::new($face, 7.5)
    SmallB = [Drawing.Font]::new($face, 7.5, [Drawing.FontStyle]::Bold)
    Big = [Drawing.Font]::new($face, 26, [Drawing.FontStyle]::Bold)
    Mid = [Drawing.Font]::new($face, 11, [Drawing.FontStyle]::Bold)
    Num = [Drawing.Font]::new($mono, 8)
    NumB = [Drawing.Font]::new($mono, 8, [Drawing.FontStyle]::Bold)
}
$fmtRight = [Drawing.StringFormat]::new(); $fmtRight.Alignment = 'Far'

# --- state ---
$S = [ordered]@{
    Fps = 0.0; Ms = 0.0; Draws = 0; CapAt = [datetime]::MinValue; FgFps = $null
    Cpu = $null; GpuMs = $null; RepMs = 0.0; Copy = $null; Tex = $null; Dropped = $null; Making = $null; RepAt = [datetime]::MinValue
    Vram = 0.0; VramMax = 0.0; Util = 0.0; Temp = 0.0; Power = 0.0; PowerMax = 0.0; Clock = 0.0; Fan = $null; PState = ''
    Commit = 0.0; Limit = 0.0; Avail = 0.0; Rss = 0.0; Private = 0.0; Threads = 0; GameCpu = $null
    Verdict = ''; Warnings = 0; Errors = 0
    Indirect = $null; LeftOut = $null; Missing = $null; Shared = -1
}
$hist = New-Object System.Collections.Generic.List[double]
$session = New-Object System.Collections.Generic.List[double]
# 1 s history for the pipeline graph: draws, missing, compiling
$pipeHist = New-Object 'System.Collections.Generic.List[double[]]'
$started = Get-Date
$logOffset = 0L
$misses = 0
$corner = 0
$wide = [bool]$Detailed
$lastCpu = $null; $lastCpuAt = $null
$cores = [Environment]::ProcessorCount
$csv = if ($RunDir) { Join-Path $RunDir 'hud.csv' } else { $null }
if ($csv) { Set-Content -LiteralPath $csv -Value 't_s;fps;ms;draws;cpu_ms;gpu_ms;vram_mib;gpu_util;gpu_c;power_w;clock_mhz;commit_gib;commit_limit_gib;game_cpu_pct;private_gib;compiling' -Encoding ascii }
$shotDir = if ($RunDir) { Join-Path $RunDir 'shots' } else { [Environment]::GetFolderPath('MyPictures') }
$autoShot = 1
$autoShotNext = (Get-Date).AddSeconds(5)
$benchFile = if ($RunDir -and $env:EZBG_AUTO_ENTER_SCENE -eq '0') { Join-Path $RunDir 'bench.json' } else { $null }
# Two log wordings (both end with "(N being made)"):
#   foxhound:  "... draws/frame, dropped N without a host pipeline (M being made)"
#   vnv 41adb: "... draws/frame, dropped N draws or dispatches (M being made) and K indirect (...)"
$frameRe = '(?<fps>\d+(?:\.\d+)?) fps, (?<ms>\d+(?:\.\d+)?) ms/frame \((?<cpu>\d+(?:\.\d+)?) preparing: copies (?<copy>\d+(?:\.\d+)?) ms [\d.]+ MB, textures (?<tex>\d+(?:\.\d+)?) ms [\d.]+ MB; (?<gpu>\d+(?:\.\d+)?) on the GPU;.*?(?<draws>\d+) draws/frame, dropped (?<dropped>\d+)(?: draws or dispatches| without a host pipeline)? \((?<making>\d+) being made\)(?: and (?<indirect>\d+) indirect)?'

# The game's video memory split: dedicated (on the card) and shared (spilled
# to system RAM over PCIe, slow). Windows' "GPU Process Memory" counters, read
# on a thread of their own every 2 s (a read can take a second).
$pcAsm = [System.Diagnostics.PerformanceCounter].Assembly.Location
Add-Type -ReferencedAssemblies $pcAsm, ([System.ComponentModel.Component].Assembly.Location), 'System.Runtime', 'System.Threading.Thread', 'System.Collections', 'System.Linq' -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
public class GpuMem {
    public volatile int SharedMiB = -1;
    public volatile int DedicatedMiB = -1;
    public void Start(int pid) {
        var t = new Thread(() => {
            string tag = "pid_" + pid + "_";
            var cat = new PerformanceCounterCategory("GPU Process Memory");
            var counters = new List<PerformanceCounter[]>();
            int round = 0;
            while (true) {
                try {
                    if (round++ % 15 == 0) {
                        counters.Clear();
                        foreach (var name in cat.GetInstanceNames()) {
                            if (!name.StartsWith(tag)) continue;
                            counters.Add(new[] {
                                new PerformanceCounter("GPU Process Memory", "Shared Usage", name, true),
                                new PerformanceCounter("GPU Process Memory", "Dedicated Usage", name, true) });
                        }
                    }
                    double s = 0, d = 0;
                    foreach (var c in counters) { s += c[0].NextValue(); d += c[1].NextValue(); }
                    if (counters.Count > 0) { SharedMiB = (int)(s / 1048576); DedicatedMiB = (int)(d / 1048576); }
                } catch { round = 0; }
                Thread.Sleep(2000);
            }
        });
        t.IsBackground = true; t.Start();
    }
}
'@
$gpuMem = [GpuMem]::new()
if (-not $Demo -and $GamePid -gt 0) { try { $gpuMem.Start($GamePid) } catch { } }

$gpuFeed = [GpuFeed]::new()
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
$gpuOn = $false
if ($smi -and -not $Demo) { $gpuOn = $gpuFeed.Start($smi.Source, 'memory.used,memory.total,utilization.gpu,temperature.gpu,power.draw,power.limit,clocks.gr,fan.speed,pstate') }

function Get-Status {
    if ($S.Verdict) { return @($S.Verdict.ToUpperInvariant(), $C.Bad) }
    $sinceCap = ((Get-Date) - $S.CapAt).TotalSeconds
    if ($S.CapAt -eq [datetime]::MinValue) { return @('STARTING', $C.Dim) }
    if ($S.Fps -le 0 -or $sinceCap -gt 6) { return @('LOADING / STALLED', $C.Warn) }
    return @('LIVE', $C.Good)
}

function Get-FpsColor([double]$v) {
    if ($v -ge 30) { return $C.Good }
    if ($v -ge 20) { return $C.Ink }
    if ($v -ge 12) { return $C.Warn }
    return $C.Bad
}

function Get-Low([System.Collections.Generic.List[double]]$list, [double]$q) {
    if ($list.Count -eq 0) { return $null }
    $a = [double[]]$list.ToArray(); [Array]::Sort($a)
    return $a[[math]::Min($a.Count - 1, [int][math]::Floor(($a.Count - 1) * $q))]
}

function Draw-Bar($g, [single]$x, [single]$y, [single]$w, [double]$frac, $color) {
    $frac = [math]::Min(1.0, [math]::Max(0.0, [double]$frac))
    $g.FillRectangle($B.Track, $x, $y, $w, [single]6)
    if ($frac -gt 0) { $g.FillRectangle((Get-Brush $color), $x, $y, [single]([math]::Max(2.0, $w * $frac)), [single]6) }
}

function Get-MeterColor([double]$frac, $base) {
    if ($frac -ge 0.95) { return $C.Bad }
    if ($frac -ge 0.85) { return $C.Warn }
    return $base
}

$form = New-Object Windows.Forms.Form
$form.FormBorderStyle = 'None'
$form.StartPosition = 'Manual'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.BackColor = [Drawing.Color]::FromArgb(1, 1, 1)
$form.TransparencyKey = [Drawing.Color]::FromArgb(1, 1, 1)
$form.AutoScaleMode = 'None'
$form.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic').SetValue($form, $true)

$gameWnd = [IntPtr]::Zero
$lastBounds = ''
$hiddenByGame = $false

$rescanAt = [datetime]::MinValue
$anchorState = ''
$hudLog = if ($RunDir) { Join-Path $RunDir 'hud.log' } else { $null }
function Write-HudLog([string]$msg) {
    if (-not $script:hudLog) { return }
    $t = [int]((Get-Date) - $script:started).TotalSeconds
    try { Add-Content -LiteralPath $script:hudLog -Value ('{0,5}s {1}' -f $t, $msg) -Encoding ascii } catch { }
}
function Set-AnchorState([string]$state) {
    if ($state -ne $script:anchorState) { $script:anchorState = $state; Write-HudLog $state }
}

function Get-Anchor {
    if (-not $Demo -and $GamePid -gt 0) {
        $r = $null
        if ($script:gameWnd -ne [IntPtr]::Zero -and [HudWin]::IsWindow($script:gameWnd)) { $r = [HudWin]::ClientOnScreen($script:gameWnd) }
        # The first window found may be a start-up window that is later hidden or
        # replaced; when the held one is unusable, look again (at most once a second).
        if (-not ($r -and $r[2] -gt 200 -and $r[3] -gt 150) -and (Get-Date) -ge $script:rescanAt) {
            $script:rescanAt = (Get-Date).AddSeconds(1)
            $h = [HudWin]::GameWindow($GamePid)
            if ($h -ne $script:gameWnd) { Write-HudLog ('game window 0x{0:x} -> 0x{1:x}' -f $script:gameWnd.ToInt64(), $h.ToInt64()) }
            $script:gameWnd = $h
            $r = [HudWin]::ClientOnScreen($h)
        }
        if ($r -and $r[2] -gt 200 -and $r[3] -gt 150) {
            Set-AnchorState ('anchored to game {0}x{1} at {2},{3}' -f $r[2], $r[3], $r[0], $r[1])
            return @{ X = $r[0]; Y = $r[1]; W = $r[2]; H = $r[3]; Game = $true }
        }
        if ($script:gameWnd -ne [IntPtr]::Zero) {
            Set-AnchorState $(if ($r) { 'hidden: game window too small {0}x{1}' -f $r[2], $r[3] } else { 'hidden: game window minimised or not visible' })
            return $null
        }
        Set-AnchorState 'no game window yet: using screen corner'
    }
    $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    return @{ X = $wa.Left; Y = $wa.Top; W = $wa.Width; H = $wa.Height; Game = $false }
}

function Set-Layout {
    $w = 396
    # narrow: the LIMIT block takes two lines under the pipeline graph, 20 px more
    $h = if ($wide) { 418 } else { 336 }
    $a = Get-Anchor
    if (-not $a) {
        if ($form.Visible -and $script:Shown) { $form.Visible = $false; $script:hiddenByGame = $true }
        return
    }
    if ($script:hiddenByGame -and $script:Shown) { $form.Visible = $true; $script:hiddenByGame = $false }
    $m = if ($a.Game) { 10 } else { 24 }
    $x = if ($corner -in 1, 3) { $a.X + $a.W - $w - $m } else { $a.X + $m }
    $y = if ($corner -in 2, 3) { $a.Y + $a.H - $h - $m } else { $a.Y + $m }
    $key = "$x,$y,$w,$h"
    if ($key -eq $script:lastBounds) {
        # The game can rise above us (its present or focus changes reorder
        # topmost windows): keep the HUD on top every tick, without moving,
        # sizing or taking focus (NOSIZE | NOMOVE | NOACTIVATE).
        if ($form.Visible -and $form.IsHandleCreated) { [void][HudWin]::SetWindowPos($form.Handle, [IntPtr]::new(-1), 0, 0, 0, 0, 0x13) }
        return
    }
    $script:lastBounds = $key
    $form.Bounds = [Drawing.Rectangle]::new($x, $y, $w, $h)
    if ($form.IsHandleCreated) { [void][HudWin]::SetWindowPos($form.Handle, [IntPtr]::new(-1), $x, $y, $w, $h, 0x10) }
}

function Save-GameHudShot([string]$Name) {
    if (-not $form.Visible -or -not [HudWin]::IsForeground($script:gameWnd)) { return $false }
    $r = [HudWin]::ClientOnScreen($script:gameWnd)
    if (-not $r -or $r[2] -lt 200 -or $r[3] -lt 150) { return $false }
    $screen = $null; $g = $null
    try {
        if (-not (Test-Path -LiteralPath $shotDir)) { New-Item -ItemType Directory -Path $shotDir -Force | Out-Null }
        $screen = [Drawing.Bitmap]::new($r[2], $r[3], [Drawing.Imaging.PixelFormat]::Format32bppRgb)
        $g = [Drawing.Graphics]::FromImage($screen)
        $dc = $g.GetHdc()
        try { [HudWin]::CaptureClient($dc, $r[0], $r[1], $r[2], $r[3]) } finally { $g.ReleaseHdc($dc) }
        if (-not [HudWin]::IsForeground($script:gameWnd)) { return $false }
        $path = Join-Path $shotDir ("game-hud-{0}.png" -f $Name)
        $screen.Save("$path.tmp", [Drawing.Imaging.ImageFormat]::Png)
        [IO.File]::Move("$path.tmp", $path, $true)
        Write-HudLog ("game + HUD shot: {0}" -f $path)
        return $true
    } catch {
        Write-HudLog ("game + HUD shot failed: {0}" -f $_.Exception.Message)
        return $false
    } finally {
        if ($g) { $g.Dispose() }
        if ($screen) { $screen.Dispose() }
    }
}
$Shown = $true
Set-Layout

$form.Add_Shown({
    $h = $form.Handle
    $ex = [HudWin]::GetWindowLong($h, [HudWin]::GWL_EXSTYLE)
    [void][HudWin]::SetWindowLong($h, [HudWin]::GWL_EXSTYLE, $ex -bor [HudWin]::WS_EX_LAYERED -bor [HudWin]::WS_EX_TRANSPARENT -bor [HudWin]::WS_EX_TOOLWINDOW -bor [HudWin]::WS_EX_NOACTIVATE)
    Set-Layout
})

$form.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'ClearTypeGridFit'
    $w = [single]$form.ClientSize.Width
    $h = [single]$form.ClientSize.Height

    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $r = 12; $d = $r * 2
    $path.AddArc(0, 0, $d, $d, 180, 90); $path.AddArc($w - $d - 1, 0, $d, $d, 270, 90)
    $path.AddArc($w - $d - 1, $h - $d - 1, $d, $d, 0, 90); $path.AddArc(0, $h - $d - 1, $d, $d, 90, 90); $path.CloseFigure()
    $g.FillPath($B.Bg, $path); $g.DrawPath($P.Edge, $path); $path.Dispose()

    $pad = [single]14
    # header: brand, status pill, source/profile
    $g.DrawString('EZBG', $F.Brand, $B.Brand, $pad, 10)
    if ($auto.On) { $g.DrawString('AUTO-ENTER  F8 off', $F.SmallB, $B.Warn, $pad + 150, 11) }
    $st = Get-Status
    $g.FillEllipse((Get-Brush $st[1]), 54, 15, 7, 7)
    $g.DrawString($st[0], $F.SmallB, $B.Ink2, 64, 10)

    # hero number: fps from the caption (1 s), ms and session figures
    $fps = $S.Fps
    $g.DrawString(('{0:N0}' -f $fps), $F.Big, (Get-Brush (Get-FpsColor $fps)), ($pad - 4), 24)
    $numW = $g.MeasureString(('{0:N0}' -f $fps), $F.Big).Width
    $g.DrawString('FPS', $F.SmallB, $B.Dim, ($pad + $numW - 8), 50)
    # with frame generation on: the game's own frames as the hero number, the shown rate
    # ("32 on screen") beside it, so the two never blend into one figure
    if ($null -ne $S.FgFps -and $S.FgFps -gt 0) {
        $g.DrawString(('{0:N0} on screen' -f $S.FgFps), $F.SmallB, $B.Ink2, ($pad + $numW + 22), 50)
    }
    $colX = [single]132
    $g.DrawString(('{0:N1} ms' -f $S.Ms), $F.Mid, $B.Ink, $colX, 28)
    $med = Get-Low $session 0.5
    $low = Get-Low $session 0.1
    $low1 = Get-Low $session 0.01
    $fmt0 = { param($v) if ($null -ne $v) { '{0:N0}' -f $v } else { '-' } }
    $g.DrawString(('session  median {0}  10% low {1}  1% low {2}' -f (& $fmt0 $med), (& $fmt0 $low), (& $fmt0 $low1)), $F.Small, $B.Dim, $colX, 50)

    # frame-time history (90 s), 20 and 30 fps guides
    $gx = $pad; $gy = [single]68; $gw = $w - 2 * $pad - 22; $gh = [single]40
    $top = 70.0
    $yOf = { param($ms) [single]($gy + $gh - [math]::Min(1.0, $ms / $top) * $gh) }
    $g.DrawLine($P.Ref, $gx, (& $yOf 33.3), ($gx + $gw), (& $yOf 33.3))
    $g.DrawLine($P.Ref, $gx, (& $yOf 50), ($gx + $gw), (& $yOf 50))
    $g.DrawString('20', $F.Small, $B.Dim, ($gx + $gw + 2), ((& $yOf 50) - 8))
    $g.DrawString('30', $F.Small, $B.Dim, ($gx + $gw + 2), ((& $yOf 33.3) - 3))
    if ($hist.Count -gt 1) {
        $n = 90
        $step = $gw / ($n - 1)
        $pts = New-Object 'System.Collections.Generic.List[Drawing.PointF]'
        $from = [math]::Max(0, $hist.Count - $n)
        for ($i = $from; $i -lt $hist.Count; $i++) {
            $pts.Add([Drawing.PointF]::new([single]($gx + ($i - $from) * $step), (& $yOf $hist[$i])))
        }
        if ($pts.Count -gt 1) { $g.DrawLines($P.Line, $pts.ToArray()) }
    } else {
        $g.DrawString('frame time appears here once the game draws', $F.Small, $B.Dim, $gx, ($gy + 10))
    }

    # bottleneck: CPU preparing vs GPU, from the 5 s report
    $by = [single]116
    if ($null -ne $S.Cpu -and $null -ne $S.GpuMs -and ($S.Draws -lt 100 -or ($S.Cpu + $S.GpuMs) -lt 2)) {
        $g.DrawString('loading: no 3D work yet', $F.SmallB, $B.Dim, $pad, $by)
        $g.DrawString(('GPU {0:N1} ms   CPU {1:N1} ms' -f $S.GpuMs, $S.Cpu), $F.Num, $B.Dim, ($w - $pad), $by, $fmtRight)
        $g.FillRectangle($B.Track, $pad, ($by + 17), ($w - 2 * $pad), [single]7)
    } elseif ($null -ne $S.Cpu -and $null -ne $S.GpuMs) {
        $frame = [math]::Max($S.RepMs, $S.Cpu + $S.GpuMs)
        $game = [math]::Max(0.0, $frame - $S.Cpu - $S.GpuMs)
        # while many pipelines are being built the frame time is the build, not the game
        $compiling = $null -ne $S.Making -and $S.Making -ge 20
        $verdict = if ($compiling) { 'COMPILING: picture incomplete' } elseif ($S.GpuMs -ge 0.25 * $frame) { 'GPU-bound' } elseif ($S.Cpu -ge $game) { 'CPU-bound: runtime prep' } else { 'CPU-bound: game code' }
        $g.DrawString($verdict, $F.SmallB, $(if ($compiling) { $B.Warn } else { $B.Ink }), $pad, $by)
        $g.DrawString(('wait GPU {0:N0}  prep {1:N0}  game {2:N0} ms' -f $S.GpuMs, $S.Cpu, $game), $F.Num, $B.Ink2, ($w - $pad), $by, $fmtRight)
        $bw = $w - 2 * $pad
        $x0 = $pad
        foreach ($seg in @(@($S.GpuMs, $B.Gpu), @($S.Cpu, $B.Cpu), @($game, $B.Game))) {
            $sw = [single]($bw * $seg[0] / [math]::Max(0.1, $frame))
            if ($sw -ge 1) { $g.FillRectangle($seg[1], $x0, ($by + 17), [single]([math]::Max(1.0, $sw - 2)), [single]7) }
            $x0 += $sw
        }
    } else {
        $g.DrawString('bottleneck: waiting for the first frame report (every 5 s)', $F.Small, $B.Dim, $pad, $by)
        $g.FillRectangle($B.Track, $pad, ($by + 17), ($w - 2 * $pad), [single]7)
    }

    # meters: label, bar, value
    $rows = @(
        @{ k = 'VRAM'; f = $(if ($S.VramMax) { $S.Vram / $S.VramMax } else { 0 }); c = $C.Gpu; warn = $true; v = ('{0:N1} / {1:N1} GB' -f ($S.Vram / 1024), ($S.VramMax / 1024)) },
        @{ k = 'IN RAM'; f = $(if ($S.Shared -ge 0) { $S.Shared / 8192.0 } else { 0 }); c = $C.Cpu; warn = $false; v = $(if ($S.Shared -ge 0) { '{0:N1} GB in system RAM' -f ($S.Shared / 1024) } else { 'n/a' }) },
        @{ k = 'GPU'; f = ($S.Util / 100); c = $C.Gpu; warn = $false; v = ('{0:N0}%  {1:N0}C  {2:N0} W' -f $S.Util, $S.Temp, $S.Power) },
        @{ k = 'COMMIT'; f = $(if ($S.Limit) { $S.Commit / $S.Limit } else { 0 }); c = $C.Gpu; warn = $true; v = ('{0:N1} / {1:N1} GB' -f $S.Commit, $S.Limit) }
    )
    $my = [single]150
    foreach ($row in $rows) {
        $g.DrawString($row.k, $F.SmallB, $B.Dim, $pad, $my)
        Draw-Bar $g ($pad + 52) ($my + 5) 150 $row.f $(if ($row.warn) { Get-MeterColor $row.f $row.c } else { $row.c })
        $g.DrawString($row.v, $F.Num, $B.Ink2, ($w - $pad), $my, $fmtRight)
        $my += 17
    }

    # pipelines: what the game asked to draw and what was not drawn, and why
    #   compiling: being built now, appears soon; missing: no pipeline and none
    #   being built (never drawn: a refused shader or a skipped stage);
    #   left out: skipped on purpose (ray-tracing stages, leave-out list)
    $py = $my + 4
    $num = { param($v) if ($null -ne $v) { '{0:N0}' -f $v } else { '-' } }
    $g.DrawString('PIPELINES', $F.SmallB, $B.Dim, $pad, $py)
    $cx = $pad + 70
    foreach ($it in @(@('draws', $S.Draws, $B.Gpu), @('missing', $S.Missing, $(if ($S.Missing -gt 0) { $B.Bad } else { $B.Dim })), @('compiling', $S.Making, $(if ($S.Making -gt 0) { $B.Warn } else { $B.Dim })), @('left out', $S.LeftOut, $B.Dim))) {
        $txt = '{0} {1}' -f $it[0], (& $num $it[1])
        $g.DrawString($txt, $F.Small, $it[2], $cx, $py)
        $cx += $g.MeasureString($txt, $F.Small).Width + 6
    }
    # 90 s graph: draws (blue, own scale), missing (red) and compiling (amber)
    $qx = $pad; $qy = $py + 16; $qw = $w - 2 * $pad; $qh = [single]34
    $g.FillRectangle($B.Track, $qx, $qy, $qw, $qh)
    if ($pipeHist.Count -gt 1) {
        $n = 90; $step = $qw / ($n - 1); $from = [math]::Max(0, $pipeHist.Count - $n)
        $dMax = 1.0; $eMax = 50.0
        for ($i = $from; $i -lt $pipeHist.Count; $i++) { $dMax = [math]::Max($dMax, $pipeHist[$i][0]); $eMax = [math]::Max($eMax, [math]::Max($pipeHist[$i][1], $pipeHist[$i][2])) }
        foreach ($ser in @(@(0, $dMax, $C.Gpu), @(2, $eMax, $C.Warn), @(1, $eMax, $C.Bad))) {
            $pts = New-Object 'System.Collections.Generic.List[Drawing.PointF]'
            for ($i = $from; $i -lt $pipeHist.Count; $i++) {
                $pts.Add([Drawing.PointF]::new([single]($qx + ($i - $from) * $step), [single]($qy + $qh - 2 - ($qh - 4) * [math]::Min(1.0, $pipeHist[$i][$ser[0]] / $ser[1]))))
            }
            $pen = [Drawing.Pen]::new($ser[2], 1.5); $g.DrawLines($pen, $pts.ToArray()); $pen.Dispose()
        }
        $g.DrawString(('max {0:N0}' -f $eMax), $F.Small, $B.Dim, ($qx + $qw - 2), $qy, $fmtRight)
    }

    # what holds the frame rate back, one line: the same rule the runtime's own
    # explainer (F2, panel.rs advice) follows, read from the numbers above. The first
    # cause that applies wins: compiling, then the frame rate cap, then a full GPU,
    # then the CPU; video memory is said beside any of them. Written for this HUD,
    # with the runtime's panel switched off by the launcher (VICTORY_ADVISOR_FIRST=0).
    if (-not $wide -and $null -ne $S.Making -and $null -ne $S.GpuMs -and $S.RepMs -gt 0 -and ((Get-Date) - $S.CapAt).TotalSeconds -le 6) {
        $ms = [double]$S.RepMs; $gpuMs = [double]$S.GpuMs
        $gpuFull = ($gpuMs -ge $ms * 0.85)
        $fgOn = ($null -ne $S.FgFps -and $S.FgFps -gt 0)
        $onCap = ($S.Fps -ge 59.0) -or ([math]::Abs($S.Fps - 30) -le 0.6)
        $making = [int]$S.Making
        # Compiling outranks the rest only when it is enough to matter: a handful of
        # pipelines being remade is the normal state of a CPU-bound frame, and the
        # runtime's own panel treats any count as the limit. 20 is the HUD's existing
        # threshold for the amber "compiling" state.
        if ($making -ge 20) {
            $verdict = '{0:N0} pipelines still compiling' -f $making; $help = 'stutter and missing objects clear by themselves'; $vc = $B.Warn
        } elseif ($onCap) {
            $verdict = 'at the frame rate cap'; $help = 'raise the cap on the Play page'; $vc = $B.Dim
        } elseif ($gpuFull) {
            $verdict = ('GPU full  {0:N0} of {1:N0} ms' -f $gpuMs, $ms)
            $help = if ($fgOn) { 'a lower DLSS mode' } else { 'DLSS Balanced or Performance, or frame generation' }; $vc = $B.Gpu
        } else {
            $idle = [math]::Max(0.0, $ms - $gpuMs)
            $verdict = ('CPU bound  the GPU waits {0:N0} of {1:N0} ms' -f $idle, $ms)
            $help = if ($fgOn) { 'lower graphics will not help' } else { 'frame generation, or close background apps; lower graphics will not help' }; $vc = $B.Cpu
        }
        $g.DrawString('LIMIT', $F.SmallB, $B.Dim, $pad, ($qy + $qh + 5))
        $g.DrawString($verdict, $F.Num, $vc, ($pad + 46), ($qy + $qh + 4))
        $vramFull = ($S.VramMax -gt 0 -and $S.Vram -ge $S.VramMax * 0.97) -or ($S.Shared -ge 2048)
        if ($vramFull) { $g.DrawString('video memory full', $F.Small, $B.Bad, ($pad + 46), ($qy + $qh + 19)); $g.DrawString($help, $F.Small, $B.Dim, ($pad + 150), ($qy + $qh + 19)) }
        else { $g.DrawString($help, $F.Small, $B.Dim, ($pad + 46), ($qy + $qh + 19)) }
    }

    # footer: log health and session time
    $fy = $h - 20
    $up = (Get-Date) - $started
    $g.DrawString(('log  warnings {0:N0}   errors {1:N0}' -f $S.Warnings, $S.Errors), $F.Small, $(if ($S.Errors -gt 0) { $B.Bad } else { $B.Dim }), $pad, $fy)
    $g.DrawString(('{0:hh\:mm\:ss}' -f $up), $F.Num, $B.Dim, ($w - $pad), $fy, $fmtRight)

    if ($wide) {
        $dy = [single]($h - 128)
        $g.DrawLine($P.Edge, $pad, $dy, ($w - $pad), $dy)
        $lines = @(
            ('clock {0:N0} MHz   fan {1}   {2}   power limit {3:N0} W' -f $S.Clock, $(if ($null -ne $S.Fan) { '{0:N0}%' -f $S.Fan } else { 'n/a' }), $S.PState, $S.PowerMax),
            ('game  cpu {0}   private {1:N1} GB   ws {2:N1} GB   threads {3}' -f $(if ($null -ne $S.GameCpu) { '{0:N0}%' -f $S.GameCpu } else { '-' }), $S.Private, $S.Rss, $S.Threads),
            ('frame copies {0} ms   textures {1} ms   RAM free {2:N1} GB' -f $(if ($null -ne $S.Copy) { '{0:N1}' -f $S.Copy } else { '-' }), $(if ($null -ne $S.Tex) { '{0:N1}' -f $S.Tex } else { '-' }), $S.Avail),
            ('log warnings {0}   session samples {1}' -f $S.Warnings, $session.Count),
            'F8 auto-Enter   F9 corner   F10 hide   F11 detail   F12 shot'
        )
        $ly = $dy + 6
        foreach ($l in $lines) { $g.DrawString($l, $F.Num, $(if ($l -like 'F8*') { $B.Dim } else { $B.Ink2 }), $pad, $ly); $ly += 15 }
    }
})

function Read-Caption {
    if ($Demo) {
        $t = ((Get-Date) - $started).TotalSeconds
        $S.Fps = [math]::Round(21 + 3 * [math]::Sin($t / 7) - $(if (($t % 23) -lt 1.2) { 9 } else { 0 }), 0)
        $S.Ms = [math]::Round(1000 / [math]::Max(1.0, $S.Fps), 1); $S.Draws = 3800 + [int](400 * [math]::Sin($t / 5)); $S.CapAt = Get-Date
        return $true
    }
    $cap = [HudWin]::Caption($GamePid)
    if (-not $cap) { return $false }
    $m = [regex]::Match($cap, '(\d+(?:\.\d+)?) fps(?: \(?frame gen (\d+(?:\.\d+)?) fps\)?)? (\d+(?:\.\d+)?) ms/frame (\d+) draws')
    if (-not $m.Success) { return $false }
    # vnv's caption under FSR 3 / DLSS frame generation: "16 fps frame gen 32 fps". The
    # first number is the game's own frames (what the simulation and input run at), the
    # second what the screen shows (the generated ones inserted). The hero number stays
    # the game's; the shown rate is a label, so the two are never blended.
    $S.Fps = [double]$m.Groups[1].Value; $S.Ms = [double]$m.Groups[3].Value; $S.Draws = [int]$m.Groups[4].Value
    $S.FgFps = if ($m.Groups[2].Success) { [double]$m.Groups[2].Value } else { $null }
    $S.CapAt = Get-Date
    return $true
}

function Read-Log {
    if ($Demo) {
        $t = ((Get-Date) - $started).TotalSeconds
        $S.GpuMs = 4 + 2 * [math]::Sin($t / 9); $S.Cpu = 12 + 3 * [math]::Cos($t / 6); $S.RepMs = 45; $S.Copy = 3.1; $S.Tex = 1.4
        $S.Dropped = [math]::Max(0, [int](30 * [math]::Sin($t / 11))); $S.Making = [math]::Max(0, [int](4 * [math]::Sin($t / 11)))
        $S.LeftOut = 939; $S.Missing = [math]::Max(0, [int](12 * [math]::Cos($t / 8))); $S.Warnings = 14
        return
    }
    if (-not $Log -or -not (Test-Path -LiteralPath $Log)) { return }
    try {
        $fs = [IO.File]::Open($Log, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt $script:logOffset) { $script:logOffset = 0 }
            # only the newest 256 KB a tick (a diagnostics log grows by MBs):
            # the latest frame report is what matters; counts may then miss some
            if ($fs.Length - $script:logOffset -gt 256KB) { $script:logOffset = $fs.Length - 256KB }
            [void]$fs.Seek($script:logOffset, 'Begin')
            $sr = New-Object IO.StreamReader($fs)
            $text = $sr.ReadToEnd()
            $script:logOffset = $fs.Position
        } finally { $fs.Dispose() }
    } catch { return }
    if (-not $text) { return }
    $text = $text -replace "\x1b\[[0-9;]*[A-Za-z]", ''
    # plain substring tests first; a regex only on the few lines that need one
    foreach ($line in $text.Split("`n")) {
        if ($line.Contains(' WARN ')) { $S.Warnings++ }
        elseif ($line.Contains(' ERROR ')) { $S.Errors++ }
        if ($line.Contains('ms/frame (')) {
            $m = [regex]::Match($line, $frameRe)
            if ($m.Success) {
                $S.Cpu = [double]$m.Groups['cpu'].Value; $S.GpuMs = [double]$m.Groups['gpu'].Value; $S.RepMs = [double]$m.Groups['ms'].Value
                $S.Copy = [double]$m.Groups['copy'].Value; $S.Tex = [double]$m.Groups['tex'].Value
                $S.Dropped = [double]$m.Groups['dropped'].Value; $S.Making = [double]$m.Groups['making'].Value
                # foxhound adds: "and N indirect (M of all these left out on purpose"
                $m2 = [regex]::Match($line, 'and (?<ind>\d+) indirect \((?<left>\d+) of all these left out on purpose')
                if ($m2.Success) {
                    $S.Indirect = [double]$m2.Groups['ind'].Value; $S.LeftOut = [double]$m2.Groups['left'].Value
                    $S.Missing = [math]::Max(0.0, $S.Dropped + $S.Indirect - $S.LeftOut - $S.Making)
                } else { $S.Missing = [math]::Max(0.0, $S.Dropped - $S.Making) }
                $S.RepAt = Get-Date
            }
        }
        if (-not ($line.Contains('lost') -or $line.Contains('DEVICE') -or $line.Contains('0x8') -or $line.Contains('MEMORY') -or $line.Contains('1455') -or $line.Contains('panicked') -or $line.Contains('0xC0000005'))) { continue }
        if ($line -match 'device was lost|DEVICE_REMOVED|DXGI_ERROR_DEVICE_HUNG') { $S.Verdict = 'device lost' }
        elseif ($line -match '0x8007000E|E_OUTOFMEMORY|error 1455') { $S.Verdict = 'out of memory' }
        elseif ($line -match 'panicked at|0xC0000005') { $S.Verdict = 'crash' }
    }
}

function Read-Machine {
    if ($Demo) {
        $t = ((Get-Date) - $started).TotalSeconds
        $S.Vram = 8400 + 300 * [math]::Sin($t / 13); $S.VramMax = 10240; $S.Util = 96; $S.Temp = 71; $S.Power = 312; $S.PowerMax = 340
        $S.Clock = 1905; $S.Fan = 62; $S.PState = 'P0'; $S.GameCpu = 38; $S.Private = 21.3; $S.Rss = 9.2; $S.Threads = 212
    } elseif ($gpuOn -and $gpuFeed.Last) {
        $p = ($gpuFeed.Last -split ',\s*') -replace '\[N/A\]|N/A', ''
        $num = { param($i) $d = 0.0; if ($i -lt $p.Count -and [double]::TryParse($p[$i], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d } else { $null } }
        $S.Vram = (& $num 0) ?? 0; $S.VramMax = (& $num 1) ?? 0; $S.Util = (& $num 2) ?? 0; $S.Temp = (& $num 3) ?? 0
        $S.Power = (& $num 4) ?? 0; $S.PowerMax = (& $num 5) ?? 0; $S.Clock = (& $num 6) ?? 0; $S.Fan = (& $num 7)
        $S.PState = if ($p.Count -gt 8) { $p[8].Trim() } else { '' }
    }
    $mem = [HudWin]::Memory()
    $S.Commit = $mem[0]; $S.Limit = $mem[1]; $S.Avail = $mem[2]
    if ($Demo) { return $true }
    $proc = Get-Process -Id $GamePid -ErrorAction SilentlyContinue
    if (-not $proc) { return $false }
    $S.Rss = $proc.WorkingSet64 / 1GB; $S.Private = $proc.PrivateMemorySize64 / 1GB; $S.Threads = $proc.Threads.Count
    try {
        $now = Get-Date; $tp = $proc.TotalProcessorTime.TotalSeconds
        if ($null -ne $script:lastCpu) { $S.GameCpu = 100 * ($tp - $script:lastCpu) / ([math]::Max(0.2, ($now - $script:lastCpuAt).TotalSeconds) * $cores) }
        $script:lastCpu = $tp; $script:lastCpuAt = $now
    } catch { }
    return $true
}

$fast = New-Object Windows.Forms.Timer
$fast.Interval = 1000
$fast.Add_Tick({ Read-Log; $form.Invalidate() })

$slow = New-Object Windows.Forms.Timer
$slow.Interval = 1000
$slow.Add_Tick({
    $alive = Read-Machine
    if (-not $alive) {
        $script:misses++
        if ($script:misses -ge 3) { $form.Close() }
        return
    }
    $script:misses = 0
    $S.Shared = $gpuMem.SharedMiB
    if ($Demo) { $S.Shared = 1400 }
    $pipeHist.Add([double[]]@([double]$S.Draws, [double]($S.Missing ?? 0), [double]($S.Making ?? 0)))
    if ($pipeHist.Count -gt 600) { $pipeHist.RemoveAt(0) }
    if (Read-Caption) {
        if ($S.Ms -gt 0) { $hist.Add($S.Ms); if ($hist.Count -gt 600) { $hist.RemoveAt(0) } }
        if ($S.Fps -gt 0.5) { $session.Add($S.Fps); if ($session.Count -gt 7200) { $session.RemoveAt(0) } }
    }
    if ($csv) {
        $t = [int]((Get-Date) - $started).TotalSeconds
        $v = { param($x, $f) if ($null -eq $x) { '' } else { ([double]$x).ToString($f, [Globalization.CultureInfo]::InvariantCulture) } }
        $compiling = if ($Demo -or ((Get-Date) - $S.RepAt).TotalSeconds -lt 8) { $S.Making } else { $null }
        $row = @($t, (& $v $S.Fps '0.#'), (& $v $S.Ms '0.#'), $S.Draws, (& $v $S.Cpu '0.#'), (& $v $S.GpuMs '0.#'), (& $v $S.Vram '0'), (& $v $S.Util '0'), (& $v $S.Temp '0'), (& $v $S.Power '0'), (& $v $S.Clock '0'), (& $v $S.Commit '0.##'), (& $v $S.Limit '0.##'), (& $v $S.GameCpu '0'), (& $v $S.Private '0.##'), (& $v $compiling '0')) -join ';'
        try { Add-Content -LiteralPath $csv -Value $row -Encoding ascii } catch { }
    }
})

# --- auto-Enter: gets past the player screen, menus and cutscenes by itself ---
# On while EZBG_AUTO_ENTER=1 (ezbg play; -NoAutoEnter turns it off). Menus and
# loading (under 100 draws): Enter tapped every 3 s. First 3 minutes of 3D:
# Enter held 2 s every 6 s (the title skips a cutscene on a held A). Ends for
# good at the first movement/camera key the player presses; F8 toggles it.
# Keys go through the runtime's VICTORY_KEYS_FILE when it has one (no focus
# needed), else as a real key press, only while the game window has focus.
$auto = [ordered]@{
    On = (-not $Demo) -and ($env:EZBG_AUTO_ENTER -eq '1'); File = $env:VICTORY_KEYS_FILE
    SceneAt = $null; Next = (Get-Date).AddSeconds(5); Release = $null; Ended = ''
}
$autoKeys = @(0x57, 0x41, 0x53, 0x44, 0x49, 0x4A, 0x4B, 0x4C, 0x25, 0x26, 0x27, 0x28, 0x1B, 0x20)
if ($auto.On) { Write-HudLog ('auto-Enter on ({0})' -f $(if ($auto.File) { 'keys file' } else { 'key press when focused' })) }
function Send-Enter([double]$hold) {
    if ($auto.File) {
        try { Add-Content -LiteralPath $auto.File -Value ('Enter {0}' -f $hold.ToString([Globalization.CultureInfo]::InvariantCulture)) -Encoding ascii } catch { }
        return
    }
    if (-not [HudWin]::IsForeground($script:gameWnd)) { return }
    [HudWin]::keybd_event(0x0D, 0x1C, 0, [UIntPtr]::Zero)
    $auto.Release = (Get-Date).AddSeconds($hold)
}
function Stop-AutoEnter([string]$why) {
    if (-not $auto.On) { return }
    $auto.On = $false; $auto.Ended = $why; Write-HudLog "auto-Enter off: $why"
    if ($auto.Release) { [HudWin]::keybd_event(0x0D, 0x1C, 2, [UIntPtr]::Zero); $auto.Release = $null }
}
$autoTimer = New-Object Windows.Forms.Timer
$autoTimer.Interval = 100
$autoTimer.Add_Tick({
    if ($auto.Release -and (Get-Date) -ge $auto.Release) { [HudWin]::keybd_event(0x0D, 0x1C, 2, [UIntPtr]::Zero); $auto.Release = $null }
    if (-not $auto.On) { return }
    # (keys count only while the game window has focus: typing elsewhere is not playing)
    if ([HudWin]::IsForeground($script:gameWnd)) { foreach ($k in $autoKeys) { if (([HudWin]::GetAsyncKeyState($k) -band 0x8000) -ne 0) { Stop-AutoEnter 'player took control'; return } } }
    $now = Get-Date
    if ($now -lt $auto.Next) { return }
    $inScene = $S.Draws -ge 100 -and ($now - $S.CapAt).TotalSeconds -lt 5
    if ($inScene -and $env:EZBG_AUTO_ENTER_SCENE -eq '0') { Stop-AutoEnter '3D scene reached (measuring: no keys in the world)'; return }
    if ($inScene -and -not $auto.SceneAt) { $auto.SceneAt = $now; Write-HudLog '3D scene: holding Enter to skip cutscenes' }
    if ($auto.SceneAt -and ($now - $auto.SceneAt).TotalSeconds -gt 180) { Stop-AutoEnter '3 minutes of 3D passed'; return }
    if ($inScene) { Send-Enter 2.0; $auto.Next = $now.AddSeconds(6) }
    else { Send-Enter 0.2; $auto.Next = $now.AddSeconds(3) }
})
$autoTimer.Start()

$keys = New-Object Windows.Forms.Timer
$keys.Interval = 80
$down = @{}
$keys.Add_Tick({
    $f8 = ([HudWin]::GetAsyncKeyState(0x77) -band 0x8000) -ne 0
    if ($f8 -and -not $down[0x77] -and -not $Demo) {
        if ($auto.On) { Stop-AutoEnter 'F8' } else { $auto.On = $true; $auto.SceneAt = $null; $auto.Next = Get-Date; Write-HudLog 'auto-Enter on: F8' }
    }
    $down[0x77] = $f8
    foreach ($k in 0x78, 0x79, 0x7A, 0x7B) {
        $state = ([HudWin]::GetAsyncKeyState($k) -band 0x8000) -ne 0
        if ($state -and -not $down[$k]) {
            switch ($k) {
                0x78 { $script:corner = ($script:corner + 1) % 4; $script:lastBounds = ''; Set-Layout }
                0x79 { $script:Shown = -not $script:Shown; $form.Visible = $script:Shown; Write-HudLog $(if ($script:Shown) { 'F10: shown' } else { 'F10: hidden' }) }
                0x7A { $script:wide = -not $script:wide; $script:lastBounds = ''; Set-Layout; $form.Invalidate() }
                0x7B {
                    if (-not $Demo -and $GamePid -gt 0) {
                        # Always: a shot the player asks for is wanted even mid-bench
                        # (one frame's copy, it does not disturb the measurement).
                        if (Save-GameHudShot (Get-Date -Format 'yyyyMMdd-HHmmss-fff')) { Write-HudLog 'F12: shot saved' }
                        else { Write-HudLog 'F12: no shot (game window not in front)' }
                        break
                    }
                    try {
                        if (-not (Test-Path -LiteralPath $shotDir)) { New-Item -ItemType Directory -Path $shotDir -Force | Out-Null }
                        $shot = Join-Path $shotDir ('hud-{0}.png' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
                        $bmp = [Drawing.Bitmap]::new($form.Width, $form.Height)
                        $form.DrawToBitmap($bmp, [Drawing.Rectangle]::new(0, 0, $form.Width, $form.Height))
                        $bmp.Save($shot, [Drawing.Imaging.ImageFormat]::Png)
                        $bmp.Dispose()
                    } catch { }
                }
            }
        }
        $down[$k] = $state
    }
})

if ($RunDir -and -not $Demo) {
    $shots = New-Object Windows.Forms.Timer
    $shots.Interval = 1000
    $shots.Add_Tick({
        $now = Get-Date
        if ($now -lt $script:autoShotNext -or $S.Draws -lt 100 -or ($now - $S.CapAt).TotalSeconds -ge 5) { return }
        if ($benchFile -and -not (Test-Path -LiteralPath $benchFile)) { return }
        if (Save-GameHudShot ('{0:d2}' -f $script:autoShot)) { $script:autoShot++ }
        if ($script:autoShot -gt 3) { $shots.Stop() }
        else { $script:autoShotNext = $now.AddSeconds($(if ($benchFile) { 1 } else { 15 })) }
    })
    $shots.Start()
}

if ($Snapshot) {
    $snap = New-Object Windows.Forms.Timer
    $snap.Interval = 6000
    $snap.Add_Tick({
        $snap.Stop()
        $bmp = [Drawing.Bitmap]::new($form.Width, $form.Height)
        $form.DrawToBitmap($bmp, [Drawing.Rectangle]::new(0, 0, $form.Width, $form.Height))
        $bmp.Save($Snapshot, [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $form.Close()
    })
    $snap.Start()
}
$form.Add_FormClosed({ $gpuFeed.Stop() })
$follow = New-Object Windows.Forms.Timer
$follow.Interval = 200
$follow.Add_Tick({ Set-Layout })
$fast.Start(); $slow.Start(); $keys.Start(); $follow.Start()
[void][Windows.Forms.Application]::Run($form)
$gpuFeed.Stop()
