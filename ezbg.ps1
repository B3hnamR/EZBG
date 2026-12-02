#!/usr/bin/env pwsh
# EZBG Runtime Console - one machine, one commit, one honest frame budget.
# Entry point. ASCII only.

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('about', 'menu', 'status', 'doctor', 'fix', 'sync', 'build', 'prepare', 'warm', 'play', 'report', 'last', 'runs', 'hud', 'bench', 'clean', 'clean-shaders', 'get-dxc', 'help')]
    [string]$Command = 'help',

    [Parameter(Position = 1)]
    [string]$Source,

    [string]$Profile = '',
    [ValidateSet('x', 's', '')][string]$Console = '',
    [ValidateSet('', '2160', '1440', '1080', '720', '540', '480')][string]$Resolution = '',
    [string]$Output,
    [double]$Scale = 0,
    [double]$Fps = 0,
    [string]$Adapter,
    [string]$Run,
    [switch]$RayTracing,
    [switch]$Diag,
    [switch]$Latest,
    [switch]$Clean,
    [switch]$Force,
    [switch]$Dry,
    [switch]$NoHud,
    [switch]$NoOpen,
    [switch]$NoWarm,
    [switch]$NoLeaveOut,
    [switch]$NoAutoEnter,
    [switch]$KeepSave,
    [switch]$Preload,
    [int]$Seconds = 0,
    [switch]$Detailed,
    [switch]$All,
    [switch]$Pagefile,
    [switch]$Tdr,
    [switch]$Defender,
    [switch]$Power,
    [switch]$LongPaths,
    [int]$Jobs = 0,
    [int]$Count = 15,
    [hashtable]$Set = @{}
)

$root = $PSScriptRoot
. (Join-Path $root 'lib\Branding.ps1')
. (Join-Path $root 'lib\Common.ps1')
. (Join-Path $root 'lib\Hardware.ps1')
. (Join-Path $root 'lib\Source.ps1')
. (Join-Path $root 'lib\Profiles.ps1')
. (Join-Path $root 'lib\Evidence.ps1')
. (Join-Path $root 'lib\Report.ps1')
. (Join-Path $root 'lib\Hud.ps1')
. (Join-Path $root 'lib\Ui.ps1')

Initialize-Dirs
Start-Log $Command
Import-Module ThreadJob -ErrorAction SilentlyContinue

function Show-Help {
    Write-Brand
    @'
EZBG builds and runs one reviewed runtime for the Xbox Series dump on THIS PC.
It clones at a pinned commit, verifies the checkout, applies EZBG's own tuning,
and keeps evidence of every run (log, samples, HUD recording, HTML report).

  ezbg status                 machine, pins, builds, cache, gate summary
  ezbg doctor                 every gate with the exact fix, changes nothing
  ezbg fix -All               pagefile, TDR delay, Defender, power plan, long paths
  ezbg sync [name] [-Latest]  clone/refresh at the pin and verify (-Latest moves the pin)
  ezbg build [name] [-Diag]   build and install (megafork always builds diag)
  ezbg prepare [name]         translate every shader into the cache (once, long)
  ezbg warm [name]            build the pipelines earlier runs actually used
  ezbg play [name] [-Profile p] [-Resolution 720] [-Console s|x] [-Set @{K='V'}]
  ezbg play [name] -Preload   translate and warm for the chosen profile, then stop
  ezbg clean-shaders [name]   delete the translated shaders of one source
  ezbg get-dxc [1.9.2609]  Microsoft's DXC (DXIL validator) into <work>\sdk\dxc; default 1.8.2405
  ezbg runs [-Count 15]       every run in one table: fps, low, bottleneck, peaks
  ezbg report [-Run name]     HTML report of the newest run (or the one named)
  ezbg hud [-Detailed]        preview the in-game HUD with made-up numbers
  ezbg bench a,b              two sources, same profile, one after the other
  ezbg clean [-All]           list caches; -All also removes sources and target dirs
                              (builds, pin receipts and runs are kept)

Sources (toolkit.json): vnv (VIctory-NVIDIA, default), foxhound, megafork, cool_fox,
                        belobug, p1nkman, anyxboxx, vice_tay, vitria, klbf.
Profiles: vn (default on vnv), fh (default on foxhound), fhsafe, mf (on megafork), mffast,
          mfq, mfrt, safe, balanced, max, rt, diag, handheld.
The launcher writes %LOCALAPPDATA%\victory\victory-settings.txt, the same file
the game's F1 menu saves: console, DLSS, frame generation and lighting there
and in the game are one choice. -Resolution is the height the megafork renders
at before the title's upscaler (Series S outputs 1080p); -Output and -Fps are
cool_fox-family switches.
Run it from a normal shell, not an elevated one: the driver keeps its shader
cache for the user that started the process.
'@ | Write-Host
    Write-Host ("  {0}" -f $script:Ezbg.License) -ForegroundColor DarkGray
    Write-Host ''
}

function Get-SourceOrDefault {
    if ($Source -and $Source -notmatch ',') { return $Source }
    return (Get-Toolkit).default_source
}

function Get-CfgValue($Cfg, [string]$Name) {
    $p = $Cfg.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function Get-DefaultProfile([string]$Name) {
    if ($Profile) { return $Profile }
    if ($Name -eq 'megafork') { return 'mf' }
    if ($Name -eq 'foxhound') { return 'fh' }
    if ($Name -eq 'vnv') { return 'vn' }
    return 'balanced'
}

function Show-Status {
    Write-Brand
    $m = Get-MachineProfile
    $commit = Get-CommitGiB
    $gpu = Get-Gpu
    Write-Head 'machine'
    Write-Log ("{0} | {1}C/{2}T | {3} GB RAM" -f $m.Cpu, $m.Cores, $m.Threads, $m.RamGiB) 'info'
    Write-Log ("{0} | driver {1} | {2} MiB VRAM" -f $m.Gpu, $m.Driver, $m.VramMiB) 'info'
    Write-Gauge 'commit' $commit.Used $commit.Limit ' GiB' $(if ($commit.Free -lt [double](Get-Toolkit).thresholds.commit_free_gib_min) { 'warn' } else { 'good' })
    if ($gpu) { Write-Gauge 'vram' $gpu.UsedMiB $gpu.TotalMiB ' MiB' 'accent' }
    Write-Log ("disk {0} GiB free on the work drive" -f (Get-FreeSpaceGiB (Split-Path -Qualifier (Get-Path2 'work')))) 'info'

    Write-Head 'sources'
    $t = Get-Toolkit
    $pinsDir = Join-Path (Join-Path $root 'state') 'pins'
    foreach ($name in $t.sources.PSObject.Properties.Name) {
        $cfg = $t.sources.$name
        $dir = Get-SourceDir $name
        $state = if (Test-RepoPresent $name) {
            $head = (Get-Git $dir @('rev-parse', 'HEAD')).Text
            if ($head -eq $cfg.pin) { "at pin $((Get-Git $dir @('rev-parse', '--short', 'HEAD')).Text)" } else { "MISMATCH at $($head.Substring(0, [math]::Min(7, $head.Length))) vs pin $($cfg.pin.Substring(0, 7))" }
        } else { 'not synced' }
        # The pin receipt (state\pins\<name>.json, written when sync verified the tree
        # against origin): when that was, and whether it is still about this pin. Only
        # for a tree that is there: an unsynced source has no tree to have verified.
        $receipt = Get-PinFile $name
        if (Test-RepoPresent $name) {
            if (Test-Path -LiteralPath $receipt) {
                try { $r = Get-Content -LiteralPath $receipt -Raw | ConvertFrom-Json } catch { $r = $null }
                if ($r -and $r.pin -eq $cfg.pin -and $r.head -eq $head) { $state += '  verified {0:yyyy-MM-dd HH:mm}' -f ([datetime]$r.verified_at).ToLocalTime() }
                elseif ($r) { $state += "  receipt is for pin $(([string]$r.pin).Substring(0, 7)): run ezbg sync $name" }
                else { $state += "  receipt unreadable: run ezbg sync $name" }
            } else { $state += "  no receipt: run ezbg sync $name" }
        }
        $line = '{0,-10} {1,-70} {2}' -f $name, $state, $cfg.role
        Write-Log $line $(if ($state -like 'MISMATCH*' -or $state -like '*receipt is for*' -or $state -like '*unreadable*') { 'warn' } else { 'info' })
    }

    Write-Head 'builds'
    $builds = Join-Path (Join-Path $root 'state') 'builds'
    $any = $false
    if (Test-Path -LiteralPath $builds) {
        Get-ChildItem -LiteralPath $builds -Filter '*.json' | Sort-Object LastWriteTime -Descending | Select-Object -First 8 | ForEach-Object {
            $b = Get-Content $_.FullName -Raw | ConvertFrom-Json
            $pin = (Get-SourceConfig $b.source).pin
            Write-Log ("{0,-10} {1,-7} {2} {3}{4}" -f $b.source, $b.profile, $b.head.Substring(0, 7), $b.sha256.Substring(0, 12), $(if ($b.head -eq $pin) { '  (pin)' } else { '  (older than the pin)' })) 'info'
            $any = $true
        }
    }
    if (-not $any) { Write-Log 'none' 'info' }

    Write-Head 'cache'
    $cache = Get-Path2 'cache'
    if (Test-Path -LiteralPath $cache) {
        $size = (Get-ChildItem -LiteralPath $cache -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Sum Length).Sum
        Write-Log ("{0} in {1}" -f (Format-Bytes ($size ?? 0)), $cache) 'info'
    }

    $last = @(Get-RunDirs 1)
    if ($last.Count) {
        $s = Get-RunSummary $last[0].FullName
        Write-Head 'last run'
        if ($s) { Write-Log ("{0}: {1} fps median, {2} | ezbg runs" -f $s.run, $(if (Get-Prop $s 'frames.Fps.Median') { '{0:N1}' -f (Get-Prop $s 'frames.Fps.Median') } else { '-' }), (@($s.verdict) -join ', ')) 'info' }
        else { Write-Log ("{0}: no summary" -f $last[0].Name) 'info' }
    }

    $pf = Test-Preflight -Quiet
    Write-Head 'gates'
    Write-Log ("{0} fail, {1} warn, {2} checks" -f $pf.Bad, $pf.Warn, $pf.Gates.Count) $(if ($pf.Bad) { 'error' } elseif ($pf.Warn) { 'warn' } else { 'ok' })
    if ($pf.Bad -or $pf.Warn) { Write-Log 'run: ezbg doctor' 'info' }
}

function Show-Menu {
    Write-Brand
    $n = Get-SourceOrDefault
    $p = Get-DefaultProfile $n
    $choice = Read-Choice 'What now?' @('doctor (read-only check)', 'fix everything fixable (needs admin)', "sync + build $n", "prepare shaders for $n", "play $n ($p)", 'runs (results table)', 'report (newest run, HTML)', 'hud preview', 'status', 'quit') 0
    switch -Wildcard ($choice) {
        'doctor*' { Show-Doctor }
        'fix*' { Invoke-Fix -All }
        'sync*' { Invoke-Sync $n | Out-Null; $cfg = Get-SourceConfig $n; $null = Invoke-Build $n $(if (Get-CfgValue $cfg 'requires_diag') { 'diag' } else { 'release' }) }
        'prepare*' { Invoke-Prepare $n }
        'play*' { Invoke-Play $n $p }
        'runs*' { Show-Runs $Count }
        'report*' { Open-Report }
        'hud*' { $null = Start-EzbgHudDemo $p $n }
        'status*' { Show-Status }
        default { }
    }
}

function Show-Doctor {
    Write-Brand
    $pf = Test-Preflight
    Write-Head 'result'
    if ($pf.Bad) { Write-Log "not ready: $($pf.Bad) failing gate(s)" 'error' }
    elseif ($pf.Warn) { Write-Log "runnable with $($pf.Warn) warning(s)" 'warn' }
    else { Write-Log 'all gates pass' 'ok' }
    Write-Log 'apply every safe fix with: ezbg fix -All' 'info'
}

function Invoke-Prepare([string]$Name) {
    $x = Resolve-RunExe $Name -Diag:$Diag
    $g = Get-Path2 'game_dir'
    $env:VICTORY_CACHE_DIR = Join-Path (Get-Path2 'cache') $Name
    $env:VICTORY_DATA_DIR = Join-Path (Get-Path2 'data') $Name
    $env:VICTORY_GAME_DIR = $g
    $env:NO_COLOR = '1'
    $jobsN = if ($Jobs -gt 0) { $Jobs } else { [math]::Max(2, [int]([Environment]::ProcessorCount * 0.75)) }
    $paths = @((Join-Path $g 'shaders.rpf'), (Join-Path $g 'game_scarlett_master.exe'), (Join-Path $g 'XboxBvhBuilder.dll'), (Join-Path $g 'amd_fidelityfx_upscaler_xbox.dll'))
    $prof = Get-DefaultProfile $Name
    if ($Name -in 'foxhound', 'vnv', 'megafork') {
        # shader_cache.rs keys translations on active profile switches (e.g.
        # VICTORY_EARLY_DEPTH=1 on vn/fh, VICTORY_BVH_MISS/NAN_SCRUB on mf).
        # Translating without the run's profile produced cache misses in play.
        $null = Set-ProfileEnvironment $prof $Set $g $env:VICTORY_CACHE_DIR $env:VICTORY_DATA_DIR 'prepare'
    }
    if ($Name -notin 'foxhound', 'vnv') {
        # vnv and foxhound probe the real GPU view limit in precompile()/play();
        # pinning 999999 mismatched the RTX 3080's 1000000 and missed the cache.
        $env:VICTORY_VIEW_LIMIT = '999999'
    }
    $env:VICTORY_HOST_WAVE = '32'
    # The DXIL validator EZBG fetched (scripts\get-dxc.ps1), for the pipeline pass.
    $dxcDir = Join-Path (Get-Path2 'work') 'sdk\dxc'
    if (Test-Path -LiteralPath $dxcDir) {
        $v = Get-ChildItem $dxcDir -Directory | Where-Object { $_.Name -match '^\d+\.\d+(\.\d+){0,2}$' } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
        if ($v) { $env:VICTORY_DXIL = Join-Path $v.FullName 'dxil.dll' }
    }
    Write-Head "translate every shader into the cache ($jobsN jobs, $($x.Profile) build)"
    $code = Invoke-Tool $x.Exe (@('shaders') + $paths + @('--jobs', "$jobsN")) $g
    if ($code -ne 0) { Write-Log "shader translation ended with $code; it resumes from what is there" 'warn' } else { Write-Log 'shaders translated' 'ok' }
    if ($All) {
        Write-Head 'make a host pipeline for every shader (very long; only fills the driver cache)'
        $code = Invoke-Tool $x.Exe (@('translate', '--pipelines', '--jobs', "$jobsN") + $paths) $g
        if ($code -ne 0) { Write-Log "pipeline pass ended with $code" 'warn' } else { Write-Log 'pipelines made' 'ok' }
    } else {
        Write-Log 'pipelines are built on first use and remembered by the driver; after a run, ezbg warm builds the ones it used' 'info'
    }
}

function Invoke-Play([string]$Name, [string]$Prof) {
    $cfg = Get-SourceConfig $Name
    $x = Resolve-RunExe $Name -Diag:($Diag -or $Prof -eq 'diag')
    $mega = $Name -eq 'megafork'
    $warmable = $Name -in 'megafork', 'foxhound', 'vnv'

    $con = if ($Console) { $Console } elseif ($Prof -like 'mf*' -or $Prof -like 'fh*' -or $Prof -eq 'vn' -or $Prof -eq 'handheld') { 's' } else { 'x' }
    $consoleName = if ($con -eq 's') { 'series-s' } else { 'series-x' }
    $outHeight = if ($con -eq 's') { 1080 } else { 2160 }

    $overrides = @{}
    $skip = Get-CfgValue $cfg 'skip_list'
    if ($skip -and $Prof -like 'mf*' -and $Prof -ne 'mfrt' -and -not $RayTracing -and -not $Set.ContainsKey('VICTORY_SKIP_PIPELINES')) {
        $listFile = Join-Path (Get-SourceDir $Name) $skip
        if (Test-Path -LiteralPath $listFile) {
            $overrides['VICTORY_SKIP_PIPELINES'] = (Get-Content -LiteralPath $listFile -Raw).Trim()
            if ($x.Profile -ne 'diag') { Write-Log 'the ray-tracing skip list is a diagnostics switch; this release build ignores it' 'warn' }
        } else { Write-Log "skip list $listFile missing: rays will white out rooms; ezbg sync $Name" 'warn' }
    }
    $leave = @(Get-CfgValue $cfg 'leave_out')
    if ($leave.Count -and $leave[0] -and $Prof -like 'mf*' -and -not $NoLeaveOut -and -not $Set.ContainsKey('VICTORY_SKIP_PIPELINES')) {
        $list = @()
        if ($overrides.ContainsKey('VICTORY_SKIP_PIPELINES') -and $overrides['VICTORY_SKIP_PIPELINES'] -ne 'none') { $list += $overrides['VICTORY_SKIP_PIPELINES'] }
        $list += $leave
        $overrides['VICTORY_SKIP_PIPELINES'] = $list -join ','
        Write-Log ("left out (foxhound): {0} - decal heap defrag (5-12 ms GPU a frame) and heat haze (smeared blocks); -NoLeaveOut keeps them" -f ($leave -join ', ')) 'info'
    }
    if ($Resolution) {
        if ([int]$Resolution -gt $outHeight) { throw "series-$con outputs ${outHeight}p; -Resolution $Resolution is above it" }
        $overrides['VICTORY_RENDER_SCALE'] = ([int]$Resolution / $outHeight).ToString('0.####', [Globalization.CultureInfo]::InvariantCulture)
    }
    if ($Scale -gt 0) { $overrides['VICTORY_RENDER_SCALE'] = $Scale.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) }
    if ($Output) {
        if ($mega) { Write-Log "-Output does nothing on the megafork (series-$con always outputs ${outHeight}p); use -Resolution" 'warn' }
        else { $overrides['VICTORY_OUTPUT'] = $Output; $overrides['VICTORY_WINDOW_MAX'] = $Output }
    }
    if ($Fps -gt 0) {
        if ($Fps -gt 240) { throw '-Fps above 240 is not useful; 0 is not allowed here (use -Set @{VICTORY_FRAME_INTERVAL_MS=''0''} for no limit)' }
        $overrides['VICTORY_FRAME_INTERVAL_MS'] = (1000 / $Fps).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        $fpsPatch = Join-Path $root 'patches\megafork\0003-frame-rate-unlock.patch'
        if ($mega -and (Test-Path -LiteralPath $fpsPatch) -and (Get-Item -LiteralPath $x.Exe).LastWriteTime -lt (Get-Item -LiteralPath $fpsPatch).LastWriteTime) {
            Write-Log '-Fps needs the frame-rate patch (0003) in the build, and this build is older: run ezbg build megafork' 'warn'
        }
    }
    if ($Adapter) { $overrides['VICTORY_ADAPTER'] = $Adapter }
    if ($RayTracing) { $overrides['VICTORY_SKIP_PIPELINES'] = 'none'; if (-not $mega) { $overrides['VICTORY_BVH_BUILDER'] = '1' } }
    foreach ($k in $Set.Keys) { $overrides[$k] = $Set[$k] }

    $runDir = New-RunDir $Prof
    $runId = Split-Path $runDir -Leaf
    $cache = Join-Path (Get-Path2 'cache') $Name
    $data = Join-Path (Get-Path2 'data') $Name
    $work = Get-SourceDir $Name
    $applied = Set-ProfileEnvironment $Prof $overrides (Get-Path2 'game_dir') $cache $data $runId
    $applied['EZBG_CONSOLE'] = $consoleName
    if ($applied['VICTORY_MNK'] -eq '1' -and -not $applied.Contains('VICTORY_MNK_BINDINGS')) {
        $mnkHome = if ($env:VICTORY_HOME) { $env:VICTORY_HOME } else { Join-Path $env:LOCALAPPDATA 'victory' }
        $bindings = Join-Path $mnkHome 'bindings.ini'
        $srcBindings = Join-Path $work 'bindings.ini'
        if (-not (Test-Path -LiteralPath $bindings) -and (Test-Path -LiteralPath $srcBindings) -and -not $Dry) {
            New-Item -ItemType Directory -Force -Path $mnkHome | Out-Null
            try { [System.IO.File]::Copy($srcBindings, $bindings, $false) } catch { }
        }
        if (Test-Path -LiteralPath $bindings) {
            $env:VICTORY_MNK_BINDINGS = $bindings
            $applied['VICTORY_MNK_BINDINGS'] = $bindings
        }
    }
    # hands-free measurement (-Seconds): auto-Enter stops at the 3D scene so no
    # key is held in the world; Invoke-Run measures and closes the game
    $script:BenchSeconds = $Seconds
    if ($Seconds -gt 0) { $env:EZBG_AUTO_ENTER_SCENE = '0'; $applied['EZBG_BENCH_SECONDS'] = [string]$Seconds } else { Remove-Item Env:EZBG_AUTO_ENTER_SCENE -ErrorAction SilentlyContinue }

    # auto-Enter (hud.ps1): through the player screen, menus and cutscenes.
    # The runtime reads keys appended to VICTORY_KEYS_FILE (foxhound); on a
    # runtime without it the HUD presses Enter only while the game has focus.
    if (-not $NoAutoEnter -and -not $NoHud) {
        $keysFile = Join-Path $runDir 'keys.txt'
        Set-Content -LiteralPath $keysFile -Value '' -Encoding ascii
        $env:VICTORY_KEYS_FILE = $keysFile; $env:EZBG_AUTO_ENTER = '1'
        $applied['VICTORY_KEYS_FILE'] = $keysFile; $applied['EZBG_AUTO_ENTER'] = '1'
    } else {
        Remove-Item Env:VICTORY_KEYS_FILE, Env:EZBG_AUTO_ENTER -ErrorAction SilentlyContinue
    }

    # start save (toolkit paths.save_seed): every run starts from the same
    # save, so A/B runs are in the same place. The game autosaves over it, so
    # it is put back before each run; what was there is moved to saves-<time>.
      $seed = (Get-Toolkit).paths.save_seed
      # The title keeps its saves under the player's profile id (paths.profile_id in
      # toolkit.json; the id of this machine's player is the fallback).
      $profileId = '7952987A'
      $pidSetting = (Get-Toolkit).paths.PSObject.Properties['profile_id']
      if ($null -ne $pidSetting -and $pidSetting.Value) { $profileId = [string]$pidSetting.Value }
      if ($seed -and -not $KeepSave -and -not $Dry -and (Test-Path -LiteralPath $seed)) {
          foreach ($user in @(Get-ChildItem -LiteralPath $seed -Directory)) {
              $saves = Join-Path $data "$profileId\saves"
              $dest = Join-Path $saves $user.Name
              if (Test-Path -LiteralPath $dest) {
                  if (@(Get-ChildItem -LiteralPath $dest -Recurse -File).Count) {
                      $bak = Join-Path $data ('{0}\saves-{1}' -f $profileId, (Get-Date -Format 'yyyyMMdd-HHmmss'))
                    New-Item -ItemType Directory -Force -Path $bak | Out-Null
                    Move-Item -LiteralPath $dest -Destination $bak
                } else { Remove-Item -LiteralPath $dest -Recurse -Force }
            }
            New-Item -ItemType Directory -Force -Path $saves | Out-Null
            Copy-Item -LiteralPath $user.FullName -Destination $saves -Recurse
        }
        Write-Log "start save restored from $seed (-KeepSave keeps the game's own)" 'ok'
    }

    Write-Head 'run'
    $scaleNow = [double]::Parse(($applied['VICTORY_RENDER_SCALE'] ?? '1'), [Globalization.CultureInfo]::InvariantCulture)
    # foxhound has no render scale: Series S draws 720p inside, Series X 1440p
    $inside = if ($Name -eq 'foxhound' -and -not $applied['VICTORY_RENDER_SCALE']) { if ($con -eq 's') { 720 } else { 1440 } } else { [int]($outHeight * $scaleNow) }
    Write-Log ("{0} / {1} | {2}, renders at {3}p, outputs {4}p | {5} build {6}" -f $Name, $Prof, $consoleName, $inside, $outHeight, $x.Profile, $(if ($x.Head) { $x.Head.Substring(0, 7) } else { '?' })) 'head'
    Write-Log $runDir 'info'
    foreach ($k in $applied.Keys) {
        $v = [string]$applied[$k]
        if ($v.Length -gt 100) { $v = $v.Substring(0, 60) + "... ($($v.Length) chars)" }
        Write-Log ("{0}={1}" -f $k, $v) 'info'
    }
    if ($Dry) { Write-Log 'dry run, not launching' 'ok'; Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue; return }

    $pf = Test-Preflight
    if (-not $pf.Ok -and -not $Force) {
        Write-Log 'failing gates; fix them or pass -Force' 'error'
        Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    $book = Join-Path $cache 'pipelines\known-pipelines.bin'
    if ($warmable -and -not $NoWarm -and (Test-Path -LiteralPath $book)) {
        Write-Head 'warm: build the pipelines earlier runs used, before the game needs them'
        # the tools cannot ask the card as a run does: NVIDIA runs 32-lane waves
        if ($Name -eq 'foxhound') { $env:VICTORY_HOST_WAVE = '32' }
        if ($Name -eq 'vnv') { $env:VICTORY_WARM_SHARED = '1' }
        $code = Invoke-Tool $x.Exe @('warm', '--used') $work
        if ($Name -eq 'foxhound') { Remove-Item Env:VICTORY_HOST_WAVE -ErrorAction SilentlyContinue }
        if ($Name -eq 'vnv') { Remove-Item Env:VICTORY_WARM_SHARED -ErrorAction SilentlyContinue }
        Write-Log $(if ($code -eq 0) { 'warm done (already-built pipelines are skipped)' } else { "warm ended with $code; the game builds what is left as it needs them" }) $(if ($code -eq 0) { 'ok' } else { 'warn' })
    } elseif ($warmable -and -not $NoWarm) {
        Write-Log 'warm skipped: no pipeline book yet (this run writes it; the next run warms from it)' 'info'
    }
    if ($Preload) {
        # shaders + pipelines only, no game: the launcher's Preload button
        Write-Head 'preload: translate every shader, then stop (no game started)'
        if (-not (Test-Path -LiteralPath (Join-Path $cache 'shaders'))) { Invoke-Prepare $Name }
        Write-Log 'preload done; the next play skips translation' 'ok'
        Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    $m = Get-MachineProfile
    Write-Json (Join-Path $runDir 'meta.json') ([pscustomobject]@{
        brand = $script:Ezbg.Name; version = $script:Ezbg.Version; source = $Name; profile = $Prof
        console = $consoleName; exe = $x.Exe; head = $x.Head; applied = $applied; machine = $m
        gpu_before = (Get-Gpu); commit_before = (Get-CommitGiB); taken_at = (Get-Date).ToUniversalTime().ToString('o')
        log_file = $script:LogFile
    })

    $summary = Invoke-Run $x.Exe $work $Prof $runDir @() (-not $NoHud) $Name $consoleName
    $gpuAfter = Get-Gpu
    if ($gpuAfter) { Write-Json (Join-Path $runDir 'gpu-after.json') $gpuAfter }
    try {
        $html = New-RunReport $runDir
        Write-Log ("report: {0}" -f $html) 'ok'
        if (-not $NoOpen) { Invoke-Item -LiteralPath $html }
    } catch { Write-Log ("report not written: {0}" -f $_.Exception.Message) 'warn' }
}

function Open-Report {
    $dir = if ($Run) { Join-Path (Get-Path2 'runs') $Run } else { $d = @(Get-RunDirs 1); if ($d.Count) { $d[0].FullName } else { $null } }
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { Write-Log 'no such run; see: ezbg runs' 'warn'; return }
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'summary.json'))) {
        $meta = Join-Path $dir 'meta.json'
        if (-not (Test-Path -LiteralPath $meta)) { Write-Log "no summary or meta in $dir" 'warn'; return }
        $m = Get-Content -LiteralPath $meta -Raw | ConvertFrom-Json
        Write-Log 'no summary yet (EZBG was closed before the game); rebuilding it from the logs' 'info'
        $mins = 0.0
        foreach ($csvName in 'hud.csv', 'samples.csv') {
            $csvPath = Join-Path $dir $csvName
            if (Test-Path -LiteralPath $csvPath) {
                $lastRow = @(Import-Csv -LiteralPath $csvPath -Delimiter ';' -ErrorAction SilentlyContinue | Select-Object -Last 1)
                $tVal = 0.0
                if ($lastRow.Count -and $lastRow[0].PSObject.Properties['t_s'] -and [double]::TryParse([string]$lastRow[0].t_s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$tVal)) {
                    $mins = [math]::Round($tVal / 60.0, 2); break
                }
            }
        }
        $null = New-RunSummary $dir $m.profile $m.source $m.exe -1 $mins
    }
    $html = New-RunReport $dir
    $s = Get-RunSummary $dir
    Write-Head ("run {0}" -f $s.run)
    $fpsMed = Get-Prop $s 'frames.Fps.Median'
    Write-Log ("{0} / {1} | {2} min | {3}" -f $s.source, $s.profile, $s.minutes, (@($s.verdict) -join ', ')) $(if (@($s.verdict) -contains 'closed-cleanly') { 'ok' } else { 'warn' })
    if ($fpsMed) {
        Write-Log ("fps median {0:N1}, low {1:N1}, min {2:N1} | {3}-bound | {4}% of reports under 20 fps" -f $fpsMed, (Get-Prop $s 'frames.Fps.P10'), (Get-Prop $s 'frames.Fps.Min'), (Get-Prop $s 'frames.Bound'), (Get-Prop $s 'frames.Below20Pct')) 'info'
    } else { Write-Log 'no frame reports in the log (the game never reached a drawn frame, or VICTORY_LOG hid them)' 'warn' }
    Write-Log ("report: {0}" -f $html) 'ok'
    if (-not $NoOpen) { Invoke-Item -LiteralPath $html }
}

function Invoke-CleanTool([switch]$Everything) {
    $cache = Get-Path2 'cache'
    foreach ($d in Get-ChildItem -LiteralPath $cache -Directory -ErrorAction SilentlyContinue) {
        $size = (Get-ChildItem -LiteralPath $d.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Sum Length).Sum
        Write-Log ("{0,-40} {1}" -f $d.Name, (Format-Bytes ($size ?? 0))) 'info'
    }
    if ($Everything) {
        $targets = @($cache, (Get-Path2 'cargo_target'), (Get-Path2 'src'))
        Write-Log ("this deletes: {0} and EZBG state (builds, the pin receipts and runs are kept)" -f ($targets -join ', ')) 'warn'
        if (-not (Confirm-Do 'Delete them?')) { Write-Log 'nothing deleted' 'info'; return }
        foreach ($t in $targets) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
        # state\builds (the built exes and their receipts) and state\pins (the reviewed
        # pin receipts, tracked by git) stay: losing either is not what "clean" means.
        foreach ($f in Get-ChildItem (Join-Path $root 'state') -ErrorAction SilentlyContinue) {
            if ($f.Name -in 'builds', 'pins') { continue }
            if ($f.FullName -eq $script:LogFile) { continue }
            Remove-Item $f.FullName -Force -Recurse -ErrorAction SilentlyContinue
        }
        Write-Log 'sources, caches, target dirs and state removed' 'warn'
    } else {
        Write-Log 'run "ezbg clean -All" to remove sources, caches and target dirs' 'info'
    }
}

switch ($Command) {
    'about' { Write-Brand; Write-Host ("  {0}" -f $script:Ezbg.Machine) -ForegroundColor DarkGray; Write-Host ("  {0}" -f $script:Ezbg.License) -ForegroundColor DarkGray; Write-Host '' }
    'help' { Show-Help }
    'menu' { Show-Menu }
    'status' { Show-Status }
    'doctor' { Show-Doctor }
    'fix' { Invoke-Fix -Pagefile:$Pagefile -Tdr:$Tdr -Defender:$Defender -Power:$Power -LongPaths:$LongPaths -All:$All }
    'sync' {
        $names = if ($Source) { @($Source -split ',') } else { (Get-Toolkit).sources.PSObject.Properties.Name }
        foreach ($n in $names) { try { Invoke-Sync $n -Latest:$Latest -Clean:$Clean | Out-Null } catch { Write-Log "$n : $($_.Exception.Message)" 'error' } }
    }
    'build' {
        $n = Get-SourceOrDefault
        Invoke-Sync $n | Out-Null
        $prof = if ($Diag -or $Profile -eq 'diag' -or (Get-CfgValue (Get-SourceConfig $n) 'requires_diag')) { 'diag' } else { 'release' }
        $b = Invoke-Build $n $prof
        Write-Log ("build: {0} {1}" -f $b.Exe, $b.Sha256.Substring(0, 16)) 'ok'
    }
    'prepare' { Invoke-Prepare (Get-SourceOrDefault) }
    'get-dxc' { & (Join-Path $PSScriptRoot 'scripts\get-dxc.ps1') -Version:$(if ($Source) { $Source } else { '1.8.2405' }) }
    'warm' {
        $n = Get-SourceOrDefault
        $x = Resolve-RunExe $n -Diag:$Diag
        $cache = Join-Path (Get-Path2 'cache') $n
        $data = Join-Path (Get-Path2 'data') $n
        $g = Get-Path2 'game_dir'
        $prof = Get-DefaultProfile $n
        $null = Set-ProfileEnvironment $prof $Set $g $cache $data 'warm'
        if ($n -eq 'vnv') { $env:VICTORY_WARM_SHARED = '1' }
        Write-Head 'warm the pipelines earlier runs used'
        $null = Invoke-Tool $x.Exe @('warm', '--used') (Get-SourceDir $n)
    }
    'play' { $n = Get-SourceOrDefault; Invoke-Play $n (Get-DefaultProfile $n) }
    'clean-shaders' {
        $n = Get-SourceOrDefault
        $dir = Join-Path (Get-Path2 'cache') $n
        Write-Head "delete the translated shaders and pipelines of $n"
        foreach ($sub in 'shaders', 'pipelines', 'images') {
            $t = Join-Path $dir $sub
            if (Test-Path -LiteralPath $t) {
                $size = (Get-ChildItem -LiteralPath $t -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue
                Write-Log ("deleted {0} ({1})" -f $sub, (Format-Bytes ($size ?? 0))) 'ok'
            }
        }
        Write-Log 'the next start translates everything again; prepare does it ahead' 'info'
    }
    'report' { Open-Report }
    'last' { Open-Report }
    'runs' { Show-Runs $Count }
    'hud' { $n = Get-SourceOrDefault; $null = Start-EzbgHudDemo (Get-DefaultProfile $n) $n -Detailed:$Detailed }
    'bench' {
        if (-not $Source -or $Source -notmatch ',') { Write-Log 'bench needs two sources: ezbg bench a,b' 'warn'; break }
        $pair = $Source -split ','
        $prof = if ($Profile) { $Profile } elseif ($pair -contains 'megafork') { 'mf' } else { 'balanced' }
        foreach ($n in $pair) { Invoke-Play $n $prof }
        Show-Runs 2
    }
    'clean' { Invoke-CleanTool -Everything:($All -or $Clean) }
}
