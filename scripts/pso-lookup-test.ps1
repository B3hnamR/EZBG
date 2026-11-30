#!/usr/bin/env pwsh
# The decisive test of the 0x1c8 lookup route: a packet stage's 0x43 "hash" carries
# the relocated halves of its prologue literals; a container's native code (vnv
# `shader-info --disasm`) carries the same prologue UNlinked. If the literals agree
# per shader, a packet stage can be traced back to its container.
# ASCII only.
param(
  [string]$Csv = 'D:\ABDM\GTA6\Work\pso-lookup\packet-hashes.csv',
  [string]$Disasm = 'D:\ABDM\GTA6\Work\pso-lookup\container-disasm.txt'
)
$ErrorActionPreference = 'Stop'
$rows = Import-Csv -LiteralPath $Csv
function Hex([string]$h) { $r = [byte[]]::new($h.Length / 2); for ($i = 0; $i -lt $r.Length; $i++) { $r[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; $r }

# --- index the disassembly: for every container, the stage and its first two instruction words.
# container line:  <path>@<off> <name> #<16 hex>: ..., native <Ps|Vs|Cs> <n> B
# instruction lines follow:  "    000000: D58083E7 03FFBFB9 10866E4D   v_nop"
$index = [System.Collections.Generic.List[object]]::new()
$name = ''; $hash = ''; $stages = @()
foreach ($line in [IO.File]::ReadLines($Disasm)) {
  if ($line -match '#([0-9a-f]{16}): ') {
    $name = $line; $hash = $Matches[1]
    $stages = [regex]::Matches($line, 'native (Ps|Vs|Cs|Ms) (\d+) B') | ForEach-Object { $_.Groups[1].Value }
    continue
  }
  if ($line -match '^\s+([0-9a-f]{6}): ([0-9A-F]{8}) ([0-9A-F]{8})') {
    $off = [Convert]::ToInt32($Matches[1], 16)
    if ($off -ne 0 -or $stages.Count -eq 0) { continue }
    # a second instruction (offset 0x0c) of the same stage is the other v_nop pair
    $index.Add([pscustomobject]@{ hash = $hash; stage = $stages[0]; w0 = $Matches[2]; w1 = $Matches[3]; name = ($name -replace '^[^#]*#', '') })
    $stages = @()
  }
}
"containers indexed (first instruction): $($index.Count)"
'sample:'; $index | Select-Object -First 3 | Format-Table hash, stage, w0, w1 -AutoSize

# --- for each packet stage, is there a container whose first literal's LOW 16 bits equal the hash's first 2 bytes?
# packet: hash bytes 0..1 == code bytes 0..1 == the low half of the prologue's first literal.
$byLow = @{}
foreach ($c in $index) { $k = $c.w0.Substring(4).ToLower(); if (-not $byLow.ContainsKey($k)) { $byLow[$k] = [System.Collections.Generic.List[object]]::new() }; $byLow[$k].Add($c) }
$hit = 0; $miss = 0; $amb = 0; $stageOk = 0
$report = [System.Collections.Generic.List[object]]::new()
foreach ($r in $rows) {
  $h = Hex $r.hash
  $low = ('{0:x2}{1:x2}' -f $h[0], $h[1])
  $cands = if ($byLow.ContainsKey($low)) { $byLow[$low] } else { $null }
  if (-not $cands) { $miss++; $report.Add([pscustomobject]@{ slot = $r.slot; stage = $r.stage; low = $low; result = 'MISS'; name = '' }); continue }
  $hit++
  if ($cands.Count -gt 1) { $amb++ }
  $want = if ($r.stage -eq 'C') { 'Cs' } else { $r.stage }
  $same = @($cands | Where-Object { $_.stage -eq $want })
  if ($same.Count) { $stageOk++ }
  $report.Add([pscustomobject]@{ slot = $r.slot; stage = $r.stage; low = $low; result = "HIT x$($cands.Count)"; name = $cands[0].name })
}
''
"packet stages: $($rows.Count)   literal-low hits: $hit   misses: $miss   ambiguous hits: $amb   stage agrees: $stageOk"
$report | Group-Object result | ForEach-Object { '{0,6}  {1}' -f $_.Count, $_.Name }
''
$report | Where-Object { $_.result -ne 'MISS' } | Select-Object -First 12 | Format-Table slot, stage, low, result, name -AutoSize -Wrap
$report | Export-Csv -LiteralPath (Join-Path (Split-Path $Csv) 'lookup-report.csv') -NoTypeInformation -Encoding ascii
