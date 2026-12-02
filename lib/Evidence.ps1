# Run evidence: a folder per run, sampled machine state, stdout/stderr capture,
# log parsing and a verdict. ASCII only.

# Puts a process in a job object with KILL_ON_JOB_CLOSE and keeps the job's handle
# open for the life of this PowerShell process. When the process dies (any reason:
# killed, its console closed, a tool aborting it) Windows closes the handle and ends
# every process in the job. The handle lives in a static field so no PowerShell
# variable or finalizer is involved; it is released only at process exit.
# Returns $true if the process was put in the job. Processes that are already in a
# job that forbids breaking away (a nested launcher, a terminal's own job) are left
# alone: the call fails and the run goes on as before, with the bench's own Kill().
if (-not ('EzbgJob' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class EzbgJob {
    [StructLayout(LayoutKind.Sequential)] struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }
    // IO_COUNTERS: six ULONGLONGs (winnt.h); with five the struct is 128 bytes and
    // SetInformationJobObject fails with ERROR_BAD_LENGTH (24)
    [StructLayout(LayoutKind.Sequential)] struct IO_COUNTERS { public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount, ReadTransferCount, WriteTransferCount, OtherTransferCount; }
    [StructLayout(LayoutKind.Sequential)] struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION Basic;
        public IO_COUNTERS Io;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr CreateJobObjectW(IntPtr a, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref JOBOBJECT_EXTENDED_LIMIT_INFORMATION info, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool CloseHandle(IntPtr h);
    // AssignProcessToJobObject needs PROCESS_SET_QUOTA (0x0100) and PROCESS_TERMINATE
    // (0x0001) on the handle; with QUERY_INFORMATION instead it is ACCESS_DENIED (5)
    const uint ACCESS = 0x0100 | 0x0001;
    // _JOBOBJECTINFOCLASS: JobObjectExtendedLimitInformation is 9 (checked against the
    // API itself: class 4 with this struct is ERROR_BAD_LENGTH, class 9 succeeds)
    const int JobObjectExtendedLimitInformation = 9;
    const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000;
    static IntPtr kept = IntPtr.Zero;
    public static string Hold(uint pid) {
        IntPtr job = CreateJobObjectW(IntPtr.Zero, null);
        if (job == IntPtr.Zero) return "CreateJobObject failed: " + Marshal.GetLastWin32Error();
        var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
        info.Basic.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, ref info, (uint)Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION)))) {
            int e = Marshal.GetLastWin32Error(); CloseHandle(job); return "SetInformationJobObject failed: " + e;
        }
        IntPtr h = OpenProcess(ACCESS, false, pid);
        if (h == IntPtr.Zero) { int e = Marshal.GetLastWin32Error(); CloseHandle(job); return "OpenProcess failed: " + e; }
        bool ok = AssignProcessToJobObject(job, h);
        int ae = ok ? 0 : Marshal.GetLastWin32Error();
        CloseHandle(h);
        if (!ok) { CloseHandle(job); return "AssignProcessToJobObject failed: " + ae; }
        kept = job;   // never closed on purpose: the kernel closes it when this process ends
        return null;
    }
}
'@
}
function Add-DeadManSwitch([int]$GamePid) {
    # Arming must not depend on logging: the job is made first, and a missing or
    # failing Write-Log can only cost the message, never the switch.
    $err = $null
    try { $err = [EzbgJob]::Hold([uint32]$GamePid) } catch { $err = $_.Exception.Message }
    $armed = [string]::IsNullOrEmpty($err)
    try {
        if ($armed) { Write-Log "dead-man switch armed: the game ends if this process does" 'info' }
        else { Write-Log "dead-man switch not armed ($err); the bench's own close still applies" 'warn' }
    } catch { }
    return $armed
}

function New-RunDir([string]$Profile) {
    $root = Join-Path (Get-Path2 'runs') ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $Profile)
    foreach ($d in 'raw', 'shots') { New-Item -ItemType Directory -Path (Join-Path $root $d) -Force | Out-Null }
    return $root
}

function Remove-Ansi([string]$Text) {
    return ($Text -replace "\x1b\[[0-9;]*[A-Za-z]", '')
}

    # vnv (41adb+): "dropped N draws or dispatches (M being made) and K indirect"
    # foxhound:     "dropped N without a host pipeline (M being made) and K indirect"
    $script:FrameLine = '(?<fps>\d+(?:\.\d+)?) fps, (?<ms>\d+(?:\.\d+)?) ms/frame \((?<cpu>\d+(?:\.\d+)?) preparing: copies (?<copy>\d+(?:\.\d+)?) ms (?<copymb>\d+(?:\.\d+)?) MB, textures (?<tex>\d+(?:\.\d+)?) ms (?<texmb>\d+(?:\.\d+)?) MB; (?<gpu>\d+(?:\.\d+)?) on the GPU; (?<back>\d+(?:\.\d+)?) copying back (?<backmb>\d+(?:\.\d+)?) MB\), (?<draws>\d+) draws/frame, dropped (?<dropped>\d+)(?: draws or dispatches| without a host pipeline)? \((?<making>\d+) being made\) and (?<indirect>\d+) indirect'
$script:FrameLineShort = '(?<fps>\d+(?:\.\d+)?) fps, (?<ms>\d+(?:\.\d+)?) ms/frame.*?(?<draws>\d+) draws'

function ConvertFrom-FrameLine([string]$Line) {
    $l = Remove-Ansi $Line
    $m = [regex]::Match($l, $script:FrameLine)
    $full = $m.Success
    if (-not $full) { $m = [regex]::Match($l, $script:FrameLineShort) }
    if (-not $m.Success) { return $null }
    $num = { param($n) if ($m.Groups[$n].Success) { [double]$m.Groups[$n].Value } else { $null } }
    $ts = $null
    $t = [regex]::Match($l, '^\s*(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z?)')
    if ($t.Success) { try { $ts = [datetime]::Parse($t.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal) } catch { } }
    return [pscustomobject]@{
        At = $ts; Fps = (& $num 'fps'); Ms = (& $num 'ms'); Cpu = (& $num 'cpu'); Gpu = (& $num 'gpu')
        Copy = (& $num 'copy'); Tex = (& $num 'tex'); Back = (& $num 'back'); Draws = (& $num 'draws')
        Dropped = (& $num 'dropped'); Making = (& $num 'making'); Indirect = (& $num 'indirect'); Full = $full
    }
}

function Get-Stat([double[]]$Values) {
    if (-not $Values -or $Values.Count -eq 0) { return $null }
    $sorted = [double[]]($Values | Sort-Object)
    $at = { param($q) $sorted[[math]::Min($sorted.Count - 1, [math]::Max(0, [int][math]::Floor(($sorted.Count - 1) * $q)))] }
    $avg = ($sorted | Measure-Object -Average).Average
    return [pscustomobject]@{
        Count = $sorted.Count; Min = $sorted[0]; P10 = (& $at 0.1); Median = (& $at 0.5)
        P90 = (& $at 0.9); Max = $sorted[-1]; Mean = [math]::Round($avg, 2)
    }
}

function Get-FrameStats([string[]]$Lines) {
    $rows = @()
    foreach ($l in $Lines) {
        if ($l -notmatch 'ms/frame') { continue }
        $r = ConvertFrom-FrameLine $l
        if ($r) { $rows += $r }
    }
    $live = @($rows | Where-Object { $_.Fps -gt 0.5 })
    $scene = @($live | Where-Object { $null -eq $_.Draws -or $_.Draws -ge 100 })
    if ($scene.Count -ge 3) { $live = $scene }
    $pick = { param($name) [double[]]@($live | Where-Object { $null -ne $_.$name } | ForEach-Object { $_.$name }) }
    $fpsLive = [double[]]@($live | ForEach-Object { $_.Fps })
    $cpu = Get-Stat (& $pick 'Cpu')
    $gpu = Get-Stat (& $pick 'Gpu')
    $msS = Get-Stat ([double[]]@($live | ForEach-Object { $_.Ms }))
    $bound = $null
    $gameMs = $null
    if ($cpu -and $gpu -and $msS) {
        $gameMs = [math]::Round([math]::Max(0.0, $msS.Median - $cpu.Median - $gpu.Median), 1)
        $bound = if ($gpu.Median -ge 0.25 * $msS.Median) { 'gpu' } elseif ($cpu.Median -ge 0.4 * $msS.Median) { 'cpu-runtime' } else { 'cpu-game' }
    }
    return [pscustomobject]@{
        Rows = $rows.Count
        Fps = (Get-Stat $fpsLive); Ms = (Get-Stat ([double[]]@($live | ForEach-Object { $_.Ms })))
        Cpu = $cpu; Gpu = $gpu; Copy = (Get-Stat (& $pick 'Copy')); Tex = (Get-Stat (& $pick 'Tex'))
        Draws = (Get-Stat (& $pick 'Draws')); Dropped = (Get-Stat (& $pick 'Dropped')); Making = (Get-Stat (& $pick 'Making'))
        Bound = $bound; GameMs = $gameMs
        Below20Pct = if ($fpsLive.Count) { [math]::Round(100 * @($fpsLive | Where-Object { $_ -lt 20 }).Count / $fpsLive.Count, 1) } else { $null }
        Series = $rows
    }
}

function Get-Verdict([string]$Log, [int]$ExitCode, [bool]$StillRunning, [bool]$BenchClosed = $false, [bool]$Measured = $true) {
    $v = @()
    if ($Log -match 'device was lost|DEVICE_REMOVED|DXGI_ERROR_DEVICE_HUNG|GetDeviceRemovedReason') { $v += 'device-lost' }
    if ($Log -match '0x8007000E|E_OUTOFMEMORY|0x800705AF|error 1455|paging file is too small|memory allocation of \d+ bytes failed|os error 1450') { $v += 'out-of-memory' }
    if ($Log -match "the title's own DLLs are missing|missing dlls") { $v += 'missing-dlls' }
    # A first-chance exception is one the program handles and goes on from: the
    # NVIDIA shader compiler (nvgpucomp64.dll) raises them by the dozen on a normal
    # run. Only an unhandled one, or an access violation that is not marked
    # first-chance, is a crash.
    $crashLines = @(($Log -split "`n") | Where-Object { $_ -match 'panicked at|0xC0000005|access violation|EXCEPTION_ACCESS_VIOLATION' -and $_ -notmatch 'first-chance exception' })
    if ($crashLines.Count -gt 0) { $v += 'crash' }
    if ($Log -match 'DXGI_ERROR_DEVICE_HUNG|did not answer for') { $v += 'hang' }
    if ($Log -match 'resolution: not patched') { $v += 'resolution-patch-refused' }
    # A refused table is a warning the run lives through (it draws without that
    # table once); only many of them mean the ring is running out.
    $slotWarnings = ([regex]::Matches($Log, 'no free dynamic descriptor slots|no free dynamic slot')).Count
    if ($slotWarnings -ge 20) { $v += 'descriptor-exhausted' } elseif ($slotWarnings -gt 0) { $v += "descriptor-slots-short-x$slotWarnings" }
    if ($Log -match 'no block of texture memory') { $v += 'texture-allocation-failed' }
    if ($Log -match "invalid value '.*' for '--console") { $v += 'bad-arguments' }
    $fatal = @($v | Where-Object { $_ -notlike 'descriptor-slots-short*' })
    if ($BenchClosed -and $fatal.Count -eq 0) { $v = @('closed-by-bench') + $v }
    elseif ($fatal.Count -eq 0 -and $v.Count -eq 0 -and -not $StillRunning) {
        if ($ExitCode -eq 0) { $v += 'closed-cleanly' }
        elseif (-not $Measured) { $v += @('ended-before-measurement', ('exit-0x{0:X8}' -f $ExitCode)) }
        else { $v += ('exit-0x{0:X8}' -f $ExitCode) }
    }
    return @($v | Select-Object -Unique)
}

function Start-Sampler([string]$OutFile, [System.Diagnostics.Process]$Process) {
    return Start-ThreadJob -ArgumentList $OutFile, $Process.Id -ScriptBlock {
        param($file, $gamePid)
        $header = 't_s;process_gib;private_gib;committed_gib;commit_limit_gib;threads;cpu_pct;vram_used_mib;gpu_util;gpu_c;power_w;clock_mhz'
        $rows = New-Object System.Collections.Generic.List[string]
        $smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
        $cores = [Environment]::ProcessorCount
        $start = Get-Date
        $lastCpu = $null; $lastAt = $null
        while ($true) {
            $p = Get-Process -Id $gamePid -ErrorAction SilentlyContinue
            if (-not $p) { break }
            $gpu = ';;;;'
            if ($smi) {
                $q = & $smi.Source --query-gpu=memory.used,utilization.gpu,temperature.gpu,power.draw,clocks.gr --format=csv,noheader,nounits 2>$null
                if ($q) { $gpu = ((($q | Select-Object -First 1) -split ',\s*') -replace '\[N/A\]', '') -join ';' }
            }
            $commit = ''; $limit = ''
            try {
                $c = Get-Counter '\Memory\Committed Bytes', '\Memory\Commit Limit' -ErrorAction Stop
                $commit = [math]::Round($c.CounterSamples[0].CookedValue / 1GB, 2)
                $limit = [math]::Round($c.CounterSamples[1].CookedValue / 1GB, 2)
            } catch { }
            $now = Get-Date
            $cpuPct = ''
            try {
                $tp = $p.TotalProcessorTime.TotalSeconds
                if ($null -ne $lastCpu) { $cpuPct = [math]::Round(100 * ($tp - $lastCpu) / (($now - $lastAt).TotalSeconds * $cores), 1) }
                $lastCpu = $tp; $lastAt = $now
            } catch { }
            $t = [int]($now - $start).TotalSeconds
            $rows.Add(('{0};{1};{2};{3};{4};{5};{6};{7}' -f $t, [math]::Round($p.WorkingSet64 / 1GB, 2), [math]::Round($p.PrivateMemorySize64 / 1GB, 2), $commit, $limit, $p.Threads.Count, $cpuPct, $gpu))
            if ($rows.Count % 5 -eq 0) { Set-Content -LiteralPath $file -Value (@($header) + $rows) -Encoding ascii }
            Start-Sleep -Seconds 2
        }
        Set-Content -LiteralPath $file -Value (@($header) + $rows) -Encoding ascii
    }
}

function Read-Samples([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return @() }
    $lines = @(Get-Content -LiteralPath $File)
    if ($lines.Count -lt 2) { return @() }
    $head = $lines[0] -split ';'
    $out = @()
    foreach ($l in $lines | Select-Object -Skip 1) {
        $f = $l -split ';'
        $o = [ordered]@{}
        for ($i = 0; $i -lt $head.Count; $i++) {
            $v = if ($i -lt $f.Count) { $f[$i] } else { '' }
            $d = 0.0
            $o[$head[$i]] = if ([double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d } else { $null }
        }
        $out += [pscustomobject]$o
    }
    return $out
}

function Get-SampleStats([object[]]$Samples) {
    if (-not $Samples -or $Samples.Count -eq 0) { return $null }
    $f = {
        param($n, $field)
        $s = Get-Stat ([double[]]@($Samples | Where-Object { $_.PSObject.Properties[$n] -and $null -ne $_.$n } | ForEach-Object { $_.$n }))
        if ($s) { $s.$field } else { $null }
    }
    return [pscustomobject]@{
        VramPeakMiB = (& $f 'vram_used_mib' 'Max')
        CommitPeakGiB = (& $f 'committed_gib' 'Max')
        CommitLimitGiB = (& $f 'commit_limit_gib' 'Max')
        PrivatePeakGiB = (& $f 'private_gib' 'Max')
        GpuUtilMedian = (& $f 'gpu_util' 'Median')
        CpuPctMedian = (& $f 'cpu_pct' 'Median')
        TempPeakC = (& $f 'gpu_c' 'Max')
        PowerMedianW = (& $f 'power_w' 'Median')
    }
}

function Join-Args([string[]]$Items) {
    return ($Items | ForEach-Object { if ($_ -match '[\s"]') { '"{0}"' -f ($_ -replace '"', '\"') } else { $_ } }) -join ' '
}

# Hands-free measurement (play -Seconds N): waits until the 3D scene is steady
# (10 steady samples of 3,000+ draws at 5+ fps and at most 2 slow pipelines in
# flight), takes the next N seconds, writes bench.json, then allows a few
# seconds for the HUD to take screenshots before closing the game.
# Requiring strictly 0 stalled on runs where 1-2 slow-pipelines.txt shaders
# lingered at compiling=1 indefinitely (e.g. run 20261130-232148-vn).
function Test-BenchCompilerIdle([string]$Value, [int]$MaxCompiling = 2) {
    $n = 0
    if (-not [int]::TryParse($Value, [ref]$n)) { return $false }
    return ($n -ge 0 -and $n -le $MaxCompiling)
}

function Wait-Bench([System.Diagnostics.Process]$Game, [string]$RunDir, [int]$Seconds) {
    $csv = Join-Path $RunDir 'hud.csv'
    $deadline = (Get-Date).AddMinutes(8)
    $from = $null
    $after = -1
    $measureDeadline = $null
    $maxComp = 2
    Write-Log "bench: waiting for a steady 3D scene and a quiet compiler (<= $maxComp), then $Seconds s with no input" 'info'
    while (-not $Game.HasExited) {
        Start-Sleep -Seconds 2
        if ((Get-Date) -gt $deadline -and -not $from) { Write-Log 'bench: no steady scene with a quiet compiler in 8 minutes; closing' 'warn'; break }
        if ($from -and (Get-Date) -gt $measureDeadline) { Write-Log 'bench: HUD samples stopped before measurement finished; closing' 'warn'; break }
        if (-not (Test-Path -LiteralPath $csv)) { continue }
        $rows = @(Import-Csv -LiteralPath $csv -Delimiter ';')
        # The HUD's compiling column can be empty on sources whose log wording
        # this HUD build does not parse; then draws+fps alone decide steadiness.
        $known = @($rows | Where-Object { $_.compiling -ne '' }).Count -gt 20
        if (-not $from) {
            $run = 0
            foreach ($r in $rows) {
                $idle = (-not $known) -or (Test-BenchCompilerIdle $r.compiling $maxComp)
                if ([int]$r.t_s -gt $after -and $idle -and $r.draws -and [int]$r.draws -ge 3000 -and $r.fps -and [double]$r.fps -ge 5) { $run++ } else { $run = 0 }
                if ($run -ge 10) {
                    $from = [int]$r.t_s + 1
                    $measureDeadline = (Get-Date).AddSeconds($Seconds + 15)
                    Write-Log "bench: steady at $from s; measuring $Seconds s" 'ok'
                    break
                }
            }
            continue
        }
        $last = if ($rows.Count) { [int]$rows[-1].t_s } else { 0 }
        $window = @($rows | Where-Object { [int]$_.t_s -ge $from -and [int]$_.t_s -lt $from + $Seconds })
        $invalid = @($window | Where-Object { $known -and -not (Test-BenchCompilerIdle $_.compiling $maxComp) })
        if ($invalid.Count) {
            $after = [int]$invalid[-1].t_s
            $from = $null
            Write-Log 'bench: compiler became busy or its status went stale; restarting warm-up' 'warn'
            continue
        }
        if ($last -ge $from + $Seconds) {
            $w = @($window | Where-Object { $_.fps })
            $f = @($w | ForEach-Object { [double]$_.fps } | Sort-Object)
            $ms = @($w | ForEach-Object { [double]$_.ms } | Sort-Object)
            $compVals = if ($known) { @($window | ForEach-Object { $n = 0; if ([int]::TryParse($_.compiling, [ref]$n)) { $n } }) } else { @() }
            $compMax = if ($compVals.Count) { ($compVals | Measure-Object -Maximum).Maximum } else { $null }
            $pick = { param($a, $q) if ($a.Count) { $a[[math]::Min($a.Count - 1, [int][math]::Floor(($a.Count - 1) * $q))] } else { $null } }
            $res = [ordered]@{
                seconds = $f.Count; from_s = $from
                fps_median = & $pick $f 0.5; fps_p10 = & $pick $f 0.1; fps_p1 = & $pick $f 0.01
                fps_mean = if ($f.Count) { [math]::Round(($f | Measure-Object -Average).Average, 2) } else { $null }
                ms_median = & $pick $ms 0.5
                draws_median = & $pick @($w | ForEach-Object { [int]$_.draws } | Sort-Object) 0.5
                vram_mib_median = & $pick @($w | ForEach-Object { [double]$_.vram_mib } | Sort-Object) 0.5
                compiling_max = $compMax
            }
            Write-Json (Join-Path $RunDir 'bench.json') ([pscustomobject]$res)
            Write-Log ("bench: median {0} fps, 10% low {1}, 1% low {2}, mean {3} ({4} s, {5} draws)" -f $res.fps_median, $res.fps_p10, $res.fps_p1, $res.fps_mean, $res.seconds, $res.draws_median) 'ok'
            $lastShot = Join-Path $RunDir 'shots\game-hud-03.png'
            $shotDeadline = (Get-Date).AddSeconds(7)
            while ($script:HudProcess -and -not $script:HudProcess.HasExited -and -not $Game.HasExited -and
                   (Get-Date) -lt $shotDeadline -and -not (Test-Path -LiteralPath $lastShot)) {
                Start-Sleep -Milliseconds 250
            }
            break
        }
    }
    if (-not $Game.HasExited) { try { $Game.Kill() } catch { } ; $Game.WaitForExit(15000) | Out-Null }
}

function Invoke-Run([string]$Exe, [string]$WorkDir, [string]$Profile, [string]$RunDir, [string[]]$TitleArgs = @(), [bool]$Hud = $true, [string]$Source = '', [string]$Console = 'series-x') {
    $runArgs = @('run', (Join-Path (Get-Path2 'game_dir') 'game_scarlett_master.exe'), '--execute', '--console', $Console)
    if ($TitleArgs) { $runArgs += '--'; $runArgs += $TitleArgs }
    $out = Join-Path $RunDir 'raw\stdout.log'
    $err = Join-Path $RunDir 'raw\stderr.log'
    if (-not $env:VICTORY_LOG) { $env:VICTORY_LOG = 'info' }
    $env:NO_COLOR = '1'

    Write-Log "launch: $Exe $($runArgs -join ' ')" 'head'
    Write-Log "cwd: $WorkDir" 'info'
    $started = Get-Date
    $p = Start-Process -FilePath $Exe -ArgumentList (Join-Args $runArgs) -WorkingDirectory $WorkDir -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -NoNewWindow
    # A hands-free run (-Seconds) must never leave the game behind: if this script is
    # killed (its console closed, a tool aborting it) the loop below never reaches its
    # Kill(). A job object with KILL_ON_JOB_CLOSE ends the game when our process dies,
    # whatever the reason, with no code of ours running. An interactive run keeps the
    # game on purpose (close the game window to end it), so it gets no job.
    if ($script:BenchSeconds -gt 0) { $job = Add-DeadManSwitch $p.Id }
    $sampler = Start-Sampler (Join-Path $RunDir 'samples.csv') $p
    if ($Hud) { Start-EzbgHud -LogPath $err -GamePid $p.Id -RunDir $RunDir -Profile $Profile -Source $Source }
    Write-Log "pid $($p.Id); close the game window to end the run (Ctrl+C here stops waiting, the game keeps going)" 'ok'

    if ($script:BenchSeconds -gt 0) { Wait-Bench $p $RunDir $script:BenchSeconds } else { $p.WaitForExit() }
    $code = $p.ExitCode
    Stop-EzbgHud
    $mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 2)
    Wait-Job $sampler -Timeout 20 | Out-Null
    Remove-Job $sampler -Force -ErrorAction SilentlyContinue

    $dataRoot = Join-Path (Get-Path2 'data') $Source
    Get-ChildItem -LiteralPath $dataRoot -Filter 'crashes.log' -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $started } |
        Select-Object -First 1 |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $RunDir 'crashes.log') -Force }

    $summary = New-RunSummary $RunDir $Profile $Source $Exe $code $mins
    Write-Log ("run ended after {0} min, exit {1}: {2}" -f $mins, $code, ($summary.verdict -join ', ')) $(if ($summary.verdict -contains 'closed-cleanly') { 'ok' } else { 'warn' })
    if ($summary.frames.Fps) { Write-Log ("fps median {0:N1}, low {1:N1} (p10) over {2} reports; {3}-bound" -f $summary.frames.Fps.Median, $summary.frames.Fps.P10, $summary.frames.Fps.Count, $summary.frames.Bound) 'info' }
    return $summary
}

function New-RunSummary([string]$RunDir, [string]$Profile, [string]$Source, [string]$Exe, [int]$Code, [double]$Minutes) {
    $all = @()
    foreach ($f in @('raw\stdout.log', 'raw\stderr.log')) {
        $p = Join-Path $RunDir $f
        if (Test-Path -LiteralPath $p) { $all += @(Get-Content -LiteralPath $p -ErrorAction SilentlyContinue | ForEach-Object { Remove-Ansi $_ }) }
    }
    $crash = Join-Path $RunDir 'crashes.log'
    $logText = ($all -join "`n")
    if (Test-Path -LiteralPath $crash) { $logText += "`n" + (Get-Content -LiteralPath $crash -Raw) }
    $frames = Get-FrameStats $all
    $samples = Get-SampleStats (Read-Samples (Join-Path $RunDir 'samples.csv'))
    $warnLines = @($all | Where-Object { $_ -match '\sWARN\s' })
    $groups = @($warnLines | ForEach-Object { ($_ -replace '^.*?WARN\s+', '' -replace '0x[0-9a-fA-F]+', '#' -replace '\d+(\.\d+)?', 'N').Trim() } |
        Group-Object | Sort-Object Count -Descending | Select-Object -First 12 | ForEach-Object { [pscustomobject]@{ Count = $_.Count; Text = $_.Name } })
    $meta = Join-Path $RunDir 'meta.json'
    $m = if (Test-Path -LiteralPath $meta) { Get-Content -LiteralPath $meta -Raw | ConvertFrom-Json } else { $null }
    if ($samples -and $samples.GpuUtilMedian -ge 90 -and $frames.Bound -and $frames.Bound -ne 'gpu') { $frames.Bound = 'gpu' }
    $benchDone = Test-Path -LiteralPath (Join-Path $RunDir 'bench.json')
    # A hands-free run (the meta carries EZBG_BENCH_SECONDS) that ended without its
    # bench.json never reached a steady scene: closed early, or the deadline. That is
    # not a crash, and the verdict says which of the two it was.
    $benchAsked = [bool]($m -and $m.applied -and $m.applied.PSObject.Properties['EZBG_BENCH_SECONDS'])
    $summary = [pscustomobject]@{
        run = (Split-Path $RunDir -Leaf); source = $Source; profile = $Profile; exe = $Exe; exit_code = $Code; minutes = $Minutes
        verdict = @(Get-Verdict $logText $Code $false $benchDone (-not ($benchAsked -and -not $benchDone)))
        frames = ($frames | Select-Object -Property * -ExcludeProperty Series)
        machine = $samples
        warning_count = $warnLines.Count
        warnings = $groups
        anomalies = @($all | Where-Object { $_ -match 'refused|not patched|panicked' } | Select-Object -Last 15)
        console = if ($m) { $m.console } else { $null }
        ended_at = (Get-Date).ToUniversalTime().ToString('o')
    }
    Write-Json (Join-Path $RunDir 'summary.json') $summary
    $csv = Join-Path $RunDir 'frames.csv'
    $lines = @('t_s;fps;ms;cpu_ms;gpu_ms;copy_ms;texture_ms;draws;dropped;making')
    $first = @($frames.Series | Where-Object { $_.At } | Select-Object -First 1)
    $t0 = if ($first.Count) { $first[0].At } else { $null }
    $i = 0
    foreach ($r in $frames.Series) {
        $t = if ($r.At -and $t0) { [int]($r.At - $t0).TotalSeconds } else { $i * 5 }
        $lines += ('{0};{1};{2};{3};{4};{5};{6};{7};{8};{9}' -f $t, $r.Fps, $r.Ms, $r.Cpu, $r.Gpu, $r.Copy, $r.Tex, $r.Draws, $r.Dropped, $r.Making)
        $i++
    }
    Set-Content -LiteralPath $csv -Value $lines -Encoding ascii
    return $summary
}
