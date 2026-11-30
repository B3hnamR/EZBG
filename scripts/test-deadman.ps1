#!/usr/bin/env pwsh
# Proves the bench's dead-man switch (lib\Evidence.ps1 Add-DeadManSwitch) without the
# game: a launcher pwsh puts a stand-in child in the job, then is KILLED from outside
# (as an aborted tool would). The child must end by itself. A second child, in no job,
# must survive the same kill (the control). Exit 1 if either expectation fails.
# ASCII only.
param([int]$WaitSeconds = 20)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'lib\Common.ps1')
$root = Split-Path $PSScriptRoot -Parent

# the stand-in game: sleeps, prints its pid, waits
$child = Join-Path $env:TEMP 'kilo\deadmin-child.ps1'
@'
param([string]$tag)
"child $tag pid $PID"
Start-Sleep -Seconds 600
'@ | Set-Content -LiteralPath $child -Encoding ascii

# the launcher: starts a child, arms the switch on it, then idles (its "bench loop")
$launcher = Join-Path $env:TEMP 'kilo\deadmin-launcher.ps1'
@'
param([string]$lib, [string]$child)
. $lib
$c = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile', '-File', $child, '-tag', 'armed') -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\kilo\deadmin-armed.out"
$ok = Add-DeadManSwitch $c.Id
# say why, when it did not arm: Hold()'s error text, straight from the type
$why = if ($ok) { '' } else { [EzbgJob]::Hold([uint32]$c.Id) }
"armed=$ok child=$($c.Id) why=$why"
Start-Sleep -Seconds 600
'@ | Set-Content -LiteralPath $launcher -Encoding ascii
# (the launcher loads only Evidence.ps1, no Common.ps1: Write-Log does not exist there,
# which is how the switch must still arm, by report only being lost)

# control: the same, no job
$launcher2 = Join-Path $env:TEMP 'kilo\deadmin-launcher2.ps1'
@'
param([string]$lib, [string]$child)
$c = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile', '-File', $child, '-tag', 'control') -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\kilo\deadmin-control.out"
"child=$($c.Id)"
Start-Sleep -Seconds 600
'@ | Set-Content -LiteralPath $launcher2 -Encoding ascii

# paths with spaces (the project folder has one) must be quoted as one argument each
$q = { param($t) '"' + $t + '"' }
$p1 = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile', '-File', (& $q $launcher), '-lib', (& $q (Join-Path $root 'lib\Evidence.ps1')), '-child', (& $q $child)) -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\kilo\deadmin-l1.out" -RedirectStandardError "$env:TEMP\kilo\deadmin-l1.err"
$p2 = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoProfile', '-File', (& $q $launcher2), '-lib', (& $q (Join-Path $root 'lib\Evidence.ps1')), '-child', (& $q $child)) -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\kilo\deadmin-l2.out"
Start-Sleep -Seconds 6
# the launchers' files may not be flushed yet (or never written: an empty stderr):
# read them tolerantly, as a string, retry once
function Read-Text([string]$f) { if (Test-Path -LiteralPath $f) { return [string](Get-Content -LiteralPath $f -Raw) } else { return '' } }
$l1 = Read-Text "$env:TEMP\kilo\deadmin-l1.out"; $l2 = Read-Text "$env:TEMP\kilo\deadmin-l2.out"
if ($l1 -notmatch 'child=' -or $l2 -notmatch 'child=') { Start-Sleep -Seconds 4; $l1 = Read-Text "$env:TEMP\kilo\deadmin-l1.out"; $l2 = Read-Text "$env:TEMP\kilo\deadmin-l2.out" }
$err1 = ''
try { $err1 = [IO.File]::ReadAllText("$env:TEMP\kilo\deadmin-l1.err") } catch { $err1 = '' }
$err1 = [string]$err1
"launcher 1 said: $($l1.Trim() -replace "`r?`n", ' | ')"
if ($err1.Trim()) { "launcher 1 stderr: $($err1.Trim())" }
"launcher 2 said: $($l2.Trim() -replace "`r?`n", ' | ')"
$armed = [int]([regex]::Match($l1, 'child=(\d+)').Groups[1].Value)
$ctrl  = [int]([regex]::Match($l2, 'child=(\d+)').Groups[1].Value)
if (-not $armed -or -not $ctrl) { Stop-Process -Id $p1.Id, $p2.Id -Force -ErrorAction SilentlyContinue; throw 'children were not started' }
$armedOk = [bool](Get-Process -Id $armed -ErrorAction SilentlyContinue); $ctrlOk = [bool](Get-Process -Id $ctrl -ErrorAction SilentlyContinue)
"before kill: armed child alive=$armedOk  control child alive=$ctrlOk"
if ($l1 -notmatch 'armed=True') { Stop-Process -Id $p1.Id, $p2.Id, $armed, $ctrl -Force -ErrorAction SilentlyContinue; throw "the switch did not arm: $l1" }

# kill both launchers from outside, as an aborted tool tears its process tree down
Stop-Process -Id $p1.Id -Force; Stop-Process -Id $p2.Id -Force
$deadline = (Get-Date).AddSeconds($WaitSeconds); $armedDead = $false
while ((Get-Date) -lt $deadline) {
    if (-not (Get-Process -Id $armed -ErrorAction SilentlyContinue)) { $armedDead = $true; break }
    Start-Sleep -Milliseconds 500
}
Start-Sleep -Seconds 2
$ctrlAlive = [bool](Get-Process -Id $ctrl -ErrorAction SilentlyContinue)
"after kill:  armed child ended by itself = $armedDead (in $([int]((Get-Date) - ($deadline.AddSeconds(-$WaitSeconds))).TotalSeconds) s)   control child still alive = $ctrlAlive"
Stop-Process -Id $ctrl -Force -ErrorAction SilentlyContinue
$fail = 0
if (-not $armedDead) { 'FAIL: the child in the job outlived its launcher'; $fail++ } else { 'ok: the child in the job ended when its launcher was killed' }
if (-not $ctrlAlive) { 'FAIL: the control child (no job) should have survived'; $fail++ } else { 'ok: the control child (no job) survived, as before' }
Remove-Item $child, $launcher, $launcher2 -Force -ErrorAction SilentlyContinue
if ($fail) { exit 1 }
