#!/usr/bin/env pwsh
# Drives the EZBG launcher's pure functions (Get-RunSwitches, Get-MenuPairs,
# Test-DlssFrameGen) headless for every combination of choices, and checks
# each against what victory play (apps/victory/src/play.rs) would set.
# Exit code 1 if any check fails. ASCII only.
param([string]$Launcher = (Join-Path (Split-Path $PSScriptRoot -Parent) 'launcher\ezbg-launcher.ps1'))
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'lib\Common.ps1')
. (Join-Path $root 'lib\Branding.ps1')

# The launcher's function definitions live above its XAML; evaluate just those.
# Its top sets $Root from $PSScriptRoot and dot-sources lib\Common/Profiles itself.
$launcherText = [IO.File]::ReadAllText($Launcher)
$cut = $launcherText.IndexOf('[xml]$xaml = @''')
if ($cut -lt 0) { throw 'launcher: XAML marker not found' }
$funcs = $launcherText.Substring(0, $cut)
$funcs = [regex]::Replace($funcs, '(?s)^<#.*?#>\s*', '')
$funcs = [regex]::Replace($funcs, '(?s)param\(.*?\)\s*', '', 1)
$funcs = [regex]::Replace($funcs, '(?m)^Add-Type -AssemblyName PresentationFramework.*$\n?', '')
# $PSScriptRoot is empty under Invoke-Expression and cannot be assigned: give the
# launcher's own line the real folder.
$__launcherDir = Split-Path $Launcher -Parent
$funcs = [regex]::Replace($funcs, 'Split-Path \$PSScriptRoot -Parent', "Split-Path '$__launcherDir' -Parent")
Invoke-Expression $funcs

$script:fail = 0; $script:pass = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { $script:pass++ } else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red }
}
function New-State {
    param($upscaler = 'game', $fgx = '0', $fgType = 'auto', $console = 's', $fps = '60')
    return [pscustomobject]@{ upscaler = $upscaler; fgx = $fgx; fgType = $fgType; console = $console; sRes = '720'; xRes = '1440'; fps = $fps
        dlssModel = ''; bvh = $false; ambient = '0.8'; shadowLift = '0'; mfgUnlocker = '0'; mouse = $true; tearing = $true; dscache = $true; portconst = $false; extra = '' }
}

'=== Test-DlssFrameGen (by card name)'
foreach ($case in @(@('NVIDIA GeForce RTX 3080', $false), @('NVIDIA GeForce RTX 3090 Ti', $false), @('NVIDIA GeForce RTX 2080 Super', $false),
        @('NVIDIA GeForce RTX 4060', $true), @('NVIDIA GeForce RTX 4070 Ti SUPER', $true), @('NVIDIA GeForce RTX 5070', $true), @('NVIDIA GeForce RTX 5090', $true),
        @('NVIDIA GeForce RTX 3060 Laptop GPU', $false), @('NVIDIA GeForce RTX 4060 Laptop GPU', $true), @('AMD Radeon RX 7900 XTX', $false), @('Intel Arc A770', $false), @('', $false))) {
    $saved = (Get-Command Get-GpuName -ErrorAction SilentlyContinue)
    function global:Get-GpuName { param() $case[0] }
    Check ((Test-DlssFrameGen) -eq $case[1]) ("Test-DlssFrameGen '{0}' -> {1}" -f $case[0], $case[1])
    if ($saved) { function global:Get-GpuName { param() try { (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA|AMD|Radeon|Intel Arc' } | Select-Object -First 1).Name } catch { '' } } }
}

'=== Get-RunSwitches: frame generation by multiplier and type (on both kinds of card)'
$hasSd = [bool](Get-StreamlineDir); $hasFfx = [bool](Get-FidelityFxDir)
"  (this PC: Streamline {0}, FidelityFX {1})" -f $(if ($hasSd) { 'present' } else { 'MISSING' }), $(if ($hasFfx) { 'present' } else { 'MISSING' })
$realGpuName = [string](Get-GpuName)
foreach ($card in @(@($realGpuName, 'this PC'), @('NVIDIA GeForce RTX 5070', 'RTX 5070 (has DLSS FG)'))) {
    function global:Get-GpuName { param() $card[0] }
    $dlssFgHere = Test-DlssFrameGen
    "  --- as {0}: DLSS frame generation {1}" -f $card[1], $dlssFgHere
    foreach ($t in 'auto', 'dlss', 'fsr', 'fsr4') {
        foreach ($x in '0', '2', '3', '4', '6') {
            $s = New-State -upscaler quality -fgx $x -fgType $t
            $r = Get-RunSwitches $s
            $tag = "[{0} type={1} x={2}]" -f $card[1], $t, $x
            if ($x -eq '0') {
                Check (-not $r.Contains('VICTORY_FRAMEGEN') -and -not $r.Contains('VICTORY_FSR_FRAMEGEN') -and -not $r.Contains('VICTORY_FRAMEGEN_X')) "$tag off: no frame generation asked"
                Check (-not $r.Contains('VICTORY_FRAMEGEN_ROOM_RESERVE')) "$tag off: no room reserved"
                continue
            }
            # which generator is asked (play.rs 466-496): DLSS's for auto/dlss/fsr4, FSR 3's for auto/fsr
            $wantDlss = $t -in 'auto', 'dlss', 'fsr4'
            $wantFsr = $t -in 'auto', 'fsr'
            Check (($r.Contains('VICTORY_FRAMEGEN')) -eq $wantDlss) "$tag VICTORY_FRAMEGEN asked = $wantDlss"
            Check (($r.Contains('VICTORY_FSR_FRAMEGEN')) -eq $wantFsr) "$tag VICTORY_FSR_FRAMEGEN asked = $wantFsr"
            Check ($r['VICTORY_FRAMEGEN_X'] -eq $x) "$tag multiplier VICTORY_FRAMEGEN_X = $x (got '$($r['VICTORY_FRAMEGEN_X'])')"
            # the reserve only for a DLSS generator that can actually run (resource.rs room_line_for)
            $wantReserve = $dlssFgHere -and ($t -eq 'dlss' -or $t -eq 'auto')
            Check (($r.Contains('VICTORY_FRAMEGEN_ROOM_RESERVE')) -eq $wantReserve) "$tag room reserve = $wantReserve (got $($r.Contains('VICTORY_FRAMEGEN_ROOM_RESERVE')))"
            if ($wantReserve) {
                $wantPct = if ([int]$x -gt 2) { '74' } else { '80' }
                Check ($r['VICTORY_TEXTURE_ROOM_PERCENT'] -eq $wantPct) "$tag reserve leaves $wantPct % to textures (got '$($r['VICTORY_TEXTURE_ROOM_PERCENT'])')"
            }
        }
    }
}
function global:Get-GpuName { param() $realGpuName }

'=== Get-RunSwitches: upscaler'
foreach ($u in 'game', 'off', 'dlaa', 'quality', 'balanced', 'performance', 'ultraperformance') {
    $r = Get-RunSwitches (New-State -upscaler $u)
    if ($u -eq 'game') { Check (-not $r.Contains('VICTORY_DLSS')) "upscaler game: DLSS not asked" }
    else {
        Check ($r['VICTORY_DLSS'] -eq '1' -and $r['VICTORY_DLSS_MODE'] -eq $u) "upscaler ${u}: DLSS=1 mode=$u"
        Check (($r.Contains('VICTORY_STREAMLINE_DIR')) -eq $hasSd) "upscaler ${u}: STREAMLINE_DIR only if present"
    }
}

'=== Get-MenuPairs <-> state fold (what the F1 file gets)'
foreach ($x in '0', '2', '3', '4', '5', '6') {
    $m = Get-MenuPairs (New-State -fgx $x)
    Check ($m.VICTORY_MENU_FRAMEGEN -eq $x) "menu VICTORY_MENU_FRAMEGEN = $x"
}
foreach ($t in 'auto', 'dlss', 'fsr', 'fsr4') { Check ((Get-MenuPairs (New-State -fgType $t)).VICTORY_MENU_FG_TYPE -eq $t) "menu FG type $t" }
foreach ($fps in '0', '30', '60', '120') {
    $want = if ($fps -eq '0') { '1000' } else { $fps }
    Check ((Get-MenuPairs (New-State -fps $fps)).VICTORY_MENU_FPS -eq $want) "menu fps $fps -> $want"
}
foreach ($c in 's', 'x') {
    $m = Get-MenuPairs (New-State -console $c)
    Check ($m.VICTORY_MENU_CONSOLE -eq $(if ($c -eq 'x') { 'series-x' } else { 'series-s' })) "menu console $c"
}

'=== extra switches line (KEY=value per line), later wins, junk ignored'
$s = New-State; $s.extra = "VICTORY_FOO=1`r`n  VICTORY_BAR = two  `nnot a line`r`nVICTORY_FOO=3"
$r = Get-RunSwitches $s
Check ($r['VICTORY_FOO'] -eq '3' -and $r['VICTORY_BAR'] -eq 'two') 'extra: parsed, last wins, trimmed'
Check (-not $r.Contains('not')) 'extra: junk ignored'

# ---- the state fold: the same expressions the launcher's Show-Settings (fgx from
# framegen) and Read-UiSettings (framegen from fgx) run, lifted verbatim by line from
# the whole file (they live after the XAML, in the window's code).
$foldTo = ''; $foldFrom = ''
$lines = $launcherText -split "`n"
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^\s*\$S\.fgx = if \(\[string\]\$S\.fgx') {
        # the fold is two lines: the if, and its else on the next line
        $foldTo = (($lines[$i..($i + 1)] | ForEach-Object { $_.Trim() }) -join ' ')
    }
    if ($lines[$i] -match '^\s*\$S\.framegen = switch ') { $foldFrom = $lines[$i].Trim() }
}
if (-not $foldTo -or -not $foldFrom) {
    throw ('launcher: the fgx/framegen fold lines were not found (file read: {0} chars)' -f $launcherText.Length)
}
'=== state fold fgx <-> framegen (saved file <-> pages)'
# from a saved file: whatever framegen held, the multiplier comes out right
foreach ($case in @(@('off', '0'), @('fsr3', '2'), @('2', '2'), @('3', '3'), @('4', '4'), @('5', '5'), @('6', '6'), @('', '0'))) {
    $S = [pscustomobject]@{ framegen = $case[0]; fgx = '' }
    Invoke-Expression $foldTo
    Check ($S.fgx -eq $case[1]) "saved (old file) framegen '$($case[0])' -> fgx '$($case[1])' (got '$($S.fgx)')"
}
# a file that has both takes fgx when fgx holds a multiplier (1-6), even if framegen
# disagrees (hand-edited or partial write); fgx '0' means "nothing said", and framegen is read
foreach ($case in @(@('off', '3', '3'), @('fsr3', '4', '4'), @('3', '0', '3'), @('fsr3', '2', '2'), @('off', '0', '0'), @('off', '2', '2'))) {
    $S = [pscustomobject]@{ framegen = $case[0]; fgx = $case[1] }
    Invoke-Expression $foldTo
    Check ($S.fgx -eq $case[2]) "both saved framegen '$($case[0])' + fgx '$($case[1])' -> fgx '$($case[2])' (got '$($S.fgx)')"
}
# from the page: every multiplier survives being folded away and back
foreach ($x in '0', '2', '3', '4', '5', '6') {
    $S = [pscustomobject]@{ framegen = 'off'; fgx = $x }
    Invoke-Expression $foldFrom
    $saved = $S.framegen
    $S.fgx = 'x'
    Invoke-Expression $foldTo
    Check ($S.fgx -eq $x) "page x=$x -> saved '$saved' -> back to fgx '$($S.fgx)'"
    Check (($saved -eq 'off') -eq ($x -eq '0')) "page x=${x}: saved is 'off' only when off (got '$saved')"
}
# what the notes test: on for any multiplier
foreach ($x in '0', '2', '3', '6') {
    $S = [pscustomobject]@{ framegen = 'off'; fgx = $x }
    Invoke-Expression $foldFrom
    $fgOn = [string]$S.fgx -ne '0'
    Check ($fgOn -eq ($x -ne '0')) "notes: x=$x counts as frame generation on = $($x -ne '0')"
    Check ((($S.framegen -eq 'fsr3') -eq ($x -eq '2'))) "notes: the old test (framegen -eq fsr3) would have been WRONG for x=$x (true only at 2)"
}

'=== presets: one that turns frame generation off also clears the multiplier (audit L1)'
# The whole Use-Preset body, lifted from the launcher and run as a function with a
# script-scope $S, the way the window runs it. (Lifting only the `if` line would lose
# the clone it makes: the line rebinds the function's own parameter.)
$fnStart = -1
$lines = $launcherText -split "`n"
for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*function Use-Preset\(') { $fnStart = $i; break } }
if ($fnStart -lt 0) { throw 'launcher: Use-Preset was not found' }
$fnLines = @(); for ($i = $fnStart; $i -lt $lines.Count; $i++) { $fnLines += $lines[$i].Trim(); if ($lines[$i] -match '^\s*}\s*$' -and $i -gt $fnStart) { break } }
function Read-UiSettings { }
function Show-Settings { }
function Update-Notes { }
Invoke-Expression (($fnLines) -join "`n")
foreach ($case in @(@{ p = @{ framegen = 'off' }; want = '0' }, @{ p = @{ framegen = 'off'; fgx = '4' }; want = '4' }, @{ p = @{ framegen = 'fsr3' }; want = '9' }, @{ p = @{ console = 'x' }; want = '9' })) {
    $script:S = [ordered]@{ fgx = '9' }
    $P = [hashtable]@{}; foreach ($k in $case.p.Keys) { $P[$k] = $case.p[$k] }
    Use-Preset $P
    Check ($script:S['fgx'] -eq $case.want) ("preset {0}: fgx -> '{1}' (got '$($script:S['fgx'])')" -f (($case.p.Keys | Sort-Object | ForEach-Object { "$_=$($case.p[$_])" }) -join ','), $case.want)
}
Remove-Item Function:Read-UiSettings, Function:Show-Settings, Function:Update-Notes, Function:Use-Preset -ErrorAction SilentlyContinue

'=== end to end: launcher choices -> -Set -> ezbg profile vn -> the game environment'
# (Set-ProfileEnvironment is lib\Profiles.ps1's, the exact path ezbg.ps1 play takes. It
# reads the branding for the window caption; the launcher's functions were evaluated in a
# child scope, so set it here in this script's own scope.)
. (Join-Path $root 'lib\Branding.ps1')
$realGpuName2 = [string](Get-GpuName)
function global:Get-GpuName { param() 'NVIDIA GeForce RTX 3080' }
function global:Get-StreamlineDir { param() 'X:\streamline' }
function global:Get-FidelityFxDir { param() 'X:\fidelityfx' }
$scenarios = @(
    @{ name = 'DLSS Quality + FSR 3 2x (Auto on a 3080)'; upscaler = 'quality'; fgx = '2'; fgType = 'auto'
       want = @{ VICTORY_DLSS = '1'; VICTORY_DLSS_MODE = 'quality'; VICTORY_FSR_FRAMEGEN = '1'; VICTORY_FRAMEGEN_X = '2' }; not = @('VICTORY_FRAMEGEN_ROOM_RESERVE', 'VICTORY_TEXTURE_ROOM_PERCENT') }
    @{ name = 'game upscaler, no frame generation'; upscaler = 'game'; fgx = '0'; fgType = 'auto'
       want = @{}; not = @('VICTORY_DLSS', 'VICTORY_FRAMEGEN', 'VICTORY_FSR_FRAMEGEN', 'VICTORY_FRAMEGEN_X', 'VICTORY_FRAMEGEN_ROOM_RESERVE') }
    @{ name = 'DLSS Quality + FSR 3 3x'; upscaler = 'quality'; fgx = '3'; fgType = 'fsr'
       want = @{ VICTORY_DLSS = '1'; VICTORY_FSR_FRAMEGEN = '1'; VICTORY_FRAMEGEN_X = '3' }; not = @('VICTORY_FRAMEGEN', 'VICTORY_FRAMEGEN_ROOM_RESERVE') }
)
foreach ($sc in $scenarios) {
    $set = Get-RunSwitches (New-State -upscaler $sc.upscaler -fgx $sc.fgx -fgType $sc.fgType)
    $env2 = Set-ProfileEnvironment 'vn' $set 'D:\ABDM\GTA6' 'cache' 'data' 'test'
    foreach ($k in $sc.want.Keys) { Check ($env2[$k] -eq $sc.want[$k]) "$($sc.name): $k = $($sc.want[$k]) (got '$($env2[$k])')" }
    foreach ($k in $sc.not) { Check (-not $env2.Contains($k)) "$($sc.name): $k not set (got '$($env2[$k])')" }
    # the profile's own scaled values are still there under the launcher's switches
    $vram = [int]((Get-Gpu).TotalMiB)
    Check ($env2['VICTORY_CARD_BUFFERS_MB'] -eq [string]([math]::Min(3072, [math]::Round($vram / 3 / 128) * 128))) "$($sc.name): CARD_BUFFERS_MB scaled to the card"
    Check (-not $env2.Contains('VICTORY_TEXTURE_ROOM_PERCENT') -and -not $env2.Contains('VICTORY_PIPELINE_WORKERS')) "$($sc.name): texture room and workers left to vnv's rules"
    Check ($env2['VICTORY_ADVISOR_FIRST'] -eq '0' -and $env2['VICTORY_ADVISOR'] -eq '0') "$($sc.name): F2 advisor panel suppressed"
    foreach ($rev in 'VICTORY_COMPILE_MEMORY', 'VICTORY_UNIFIED_BACK', 'VICTORY_WC_NO_BACK_PC', 'VICTORY_WC_PIECES', 'VICTORY_WC_NO_BACK_MIN_BYTES') {
        Check (-not $env2.Contains($rev)) "$($sc.name): reverted .01 switch $rev omitted"
    }
}
Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue | Remove-Item
function global:Get-GpuName { param() $realGpuName2 }

'=== Speed, Lighting, Picture, Mouse, and useMenu switches'
$sw = New-State
$sw | Add-Member -NotePropertyName earlyDepth -NotePropertyValue $false
$sw | Add-Member -NotePropertyName noBack -NotePropertyValue $false
$sw | Add-Member -NotePropertyName softViews -NotePropertyValue $false
$sw | Add-Member -NotePropertyName texNoWait -NotePropertyValue $false
$sw | Add-Member -NotePropertyName thin -NotePropertyValue $false
$sw | Add-Member -NotePropertyName fog -NotePropertyValue '2'
$sw.mouse = $false; $sw.dlssModel = 'k'; $sw.bvh = $true; $sw.ambient = '0.5'; $sw.shadowLift = '0.03'
$rs = Get-RunSwitches $sw
Check ($rs['VICTORY_EARLY_DEPTH'] -eq '0' -and $rs['VICTORY_WC_NO_BACK'] -eq '0' -and $rs['VICTORY_SOFT_VIEWS'] -eq '0' -and $rs['VICTORY_TEXTURE_NO_WAIT'] -eq '0' -and $rs['VICTORY_THIN'] -eq '0') 'speed switches pass =0 when unticked'
Check ($rs['VICTORY_MOUSE'] -eq '0' -and $rs['VICTORY_MOUSE_CAPTURE'] -eq '0' -and $rs['VICTORY_MOUSE_WARP'] -eq '0') 'mouse off disables both foxhound and vnv camera switches'
Check ($rs['VICTORY_DLSS_PRESET'] -eq 'k' -and $rs['VICTORY_BVH_BUILDER'] -eq '1' -and $rs['VICTORY_AMBIENT'] -eq '0.5' -and $rs['VICTORY_SHADOW_LIFT'] -eq '0.03' -and $rs['VICTORY_AMBIENT_AIR'] -eq '2') 'picture and lighting switches forwarded to run env'
$mp = Get-MenuPairs $sw
Check ($mp['VICTORY_AMBIENT_AIR'] -eq '2') 'Get-MenuPairs includes VICTORY_AMBIENT_AIR'

$base = New-State
$base | Add-Member -NotePropertyName useMenu -NotePropertyValue $true
$menuMock = [ordered]@{ VICTORY_MENU_CONSOLE = 'series-x'; VICTORY_MENU_DLSS = 'balanced'; VICTORY_MENU_FRAMEGEN = '3'; VICTORY_MENU_FG_TYPE = 'dlss'; VICTORY_MENU_FPS = '120'; VICTORY_AMBIENT_AIR = '1'; VICTORY_CONTROLS = 'gamepad'; VICTORY_MNK = '1' }
$eff = Get-EffectiveState $base $menuMock
Check ($eff['console'] -eq 'x' -and $eff['upscaler'] -eq 'balanced' -and $eff['fgx'] -eq '3' -and $eff['fgType'] -eq 'dlss' -and $eff['fps'] -eq '120' -and $eff['fog'] -eq '1' -and $eff['controls'] -eq 'gamepad' -and $eff['mnk'] -eq $true) 'useMenu=true applies victory-settings.txt values'

'=== Controls and PC keyboard button prompts (VICTORY_CONTROLS, VICTORY_MNK)'
$sk = New-State; $sk | Add-Member -NotePropertyName controls -NotePropertyValue 'keyboard'; $sk | Add-Member -NotePropertyName mnk -NotePropertyValue $true
$rk = Get-RunSwitches $sk
Check ($rk['VICTORY_CONTROLS'] -eq 'keyboard' -and $rk['VICTORY_MNK'] -eq '1') 'controls=keyboard + mnk=true pass VICTORY_CONTROLS=keyboard and VICTORY_MNK=1'
$mk = Get-MenuPairs $sk
Check ($mk['VICTORY_CONTROLS'] -eq 'keyboard' -and $mk['VICTORY_MNK'] -eq '1') 'Get-MenuPairs syncs VICTORY_CONTROLS and VICTORY_MNK'
$sa = New-State; $sa | Add-Member -NotePropertyName controls -NotePropertyValue ''
$ra = Get-RunSwitches $sa
$ea = Set-ProfileEnvironment 'vn' $ra 'D:\ABDM\GTA6' 'cache' 'data' 'test'
Check (-not $ea.Contains('VICTORY_CONTROLS') -and -not (Test-Path Env:VICTORY_CONTROLS)) 'controls=Auto unsets VICTORY_CONTROLS from vn profile'
$ev = Set-ProfileEnvironment 'vn' @{} 'D:\ABDM\GTA6' 'cache' 'data' 'test'
Check ($ev['VICTORY_CONTROLS'] -eq 'keyboard') 'vn profile defaults to VICTORY_CONTROLS=keyboard (PC key prompts)'
Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue | Remove-Item

'=== HUD caption regex (with and without frame gen parens)'
$hudText = [IO.File]::ReadAllText((Join-Path $root 'hud\hud.ps1'))
$capLine = ($hudText -split "`n" | Where-Object { $_ -match '\[regex\]::Match\(\$cap,' } | Select-Object -First 1)
if (-not $capLine) { throw 'hud.ps1 caption regex not found' }
$capRx = [regex]::Match($capLine, "'([^']+)'").Groups[1].Value
foreach ($sample in @(
    'EZBG | 17 fps 58.8 ms/frame 4376 draws/frame',
    'EZBG | 16 fps (frame gen 32 fps) 62.5 ms/frame 5800 draws/frame',
    'EZBG | 16 fps frame gen 32 fps 62.5 ms/frame 5800 draws/frame'
)) {
    $cm = [regex]::Match($sample, $capRx)
    Check ($cm.Success -and $cm.Groups[1].Value -eq '16' -or ($sample -like '*17 fps*' -and $cm.Success -and $cm.Groups[1].Value -eq '17')) "caption matches: $sample"
    if ($sample -like '*frame gen*') { Check ($cm.Groups[2].Value -eq '32') "caption fg fps parsed: $sample" }
}

'=== Wait-Bench compiler tolerance (lib\Evidence.ps1) and bindings.ini source lookup'
. (Join-Path $root 'lib\Evidence.ps1')
. (Join-Path $root 'lib\Source.ps1')
foreach ($case in @(@('0', $true), @('1', $true), @('2', $true), @('3', $false), @('20', $false), @('-1', $false), @('', $false), @('bad', $false))) {
    Check ((Test-BenchCompilerIdle $case[0] 2) -eq $case[1]) ("Test-BenchCompilerIdle '{0}' (max 2) -> {1}" -f $case[0], $case[1])
}
$vnvDir = Get-SourceDir 'vnv'
Check ($vnvDir -like '*\src\vnv') "Get-SourceDir vnv points to src\vnv (got '$vnvDir')"
$ezbgText = [IO.File]::ReadAllText((Join-Path $root 'ezbg.ps1'))
Check ($ezbgText.Contains("if (`$Name -in 'foxhound', 'vnv', 'megafork')")) 'Invoke-Prepare loads profile env for vnv/megafork/foxhound so shader cache keys match play'
Check ($ezbgText.Contains("if (`$Name -notin 'foxhound', 'vnv')")) 'Invoke-Prepare does not override VICTORY_VIEW_LIMIT for vnv (matches probed RTX 3080 limit)'
Check ($ezbgText.Contains("VICTORY_WARM_SHARED = '1'")) 'ezbg warm enables VICTORY_WARM_SHARED=1 for vnv library persistence'
$vnProf = Get-ProfileSwitches 'vn'
foreach ($kv in @(@('VICTORY_TAKE_BLOCKS','1'), @('VICTORY_WC_SUBRANGE_NO_BACK','1'), @('VICTORY_FILL_TITLE','1'), @('VICTORY_PLACED_TITLE','1'), @('VICTORY_AMBIENT_ALPHA','4'), @('VICTORY_D3D12_DRED','faults'))) {
    Check ($vnProf[$kv[0]] -eq $kv[1]) ("vn profile sets {0}={1}" -f $kv[0], $kv[1])
}

''
"{0} checks passed, {1} failed" -f $script:pass, $script:fail
if ($script:fail) { exit 1 }
