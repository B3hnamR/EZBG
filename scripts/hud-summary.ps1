#!/usr/bin/env pwsh
# Summaries of EZBG runs' hud.csv (semicolon-separated): fps, draws and GPU load
# over the measured window, so benches can be compared scene for scene.
#   -Runs <id>[,<id>...]  default: the newest 8
# ASCII only.
param([string[]]$Runs = @(), [int]$Newest = 8)
$ErrorActionPreference = 'Stop'
$root = 'D:\ABDM\GTA6\Work\runs'
if (-not $Runs) {
  $Runs = Get-ChildItem $root -Directory | Sort-Object Name -Descending | Where-Object { Test-Path (Join-Path $_.FullName 'hud.csv') } | Select-Object -First $Newest -ExpandProperty Name
}
$rows = foreach ($r in $Runs) {
  $f = Join-Path $root "$r\hud.csv"
  if (-not (Test-Path $f)) { continue }
  $h = @(Import-Csv $f -Delimiter ';' | Where-Object { $_.fps -match '^[\d.]+$' -and [double]$_.fps -gt 0 })
  if ($h.Count -lt 5) { [pscustomobject]@{ run = $r; n = $h.Count; med = $null; p1 = $null; draws = $null; gpu = $null; cpu = $null; ms = $null }; continue }
  $fps = @($h | ForEach-Object { [double]$_.fps } | Sort-Object)
  $draws = @($h | ForEach-Object { [int]$_.draws } | Sort-Object)
  $gpu = @($h | ForEach-Object { [double]$_.gpu_util } | Sort-Object)
  $ms = @($h | ForEach-Object { [double]$_.ms } | Sort-Object)
  $med = $fps[[int]($fps.Count / 2)]
  $p1 = $fps[[int]([Math]::Floor($fps.Count * 0.01))]
  $tag = (Get-Content (Join-Path $root "$r\meta.json") -Raw | ConvertFrom-Json)
  [pscustomobject]@{
    run = $r; src = $tag.source; n = $h.Count
    med = [Math]::Round($med, 1); p1 = $p1; min = $fps[0]
    draws = '{0}-{1}' -f $draws[[int]($draws.Count / 4)], $draws[[int]($draws.Count * 3 / 4)]
    gpu = '{0}-{1}' -f $gpu[[int]($gpu.Count / 4)], $gpu[[int]($gpu.Count * 3 / 4)]
    ms = [Math]::Round($ms[[int]($ms.Count / 2)], 0)
  }
}
$rows | Format-Table run, src, n, med, p1, min, draws, gpu, ms -AutoSize
