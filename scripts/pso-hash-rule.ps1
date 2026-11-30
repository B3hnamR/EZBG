#!/usr/bin/env pwsh
# Solves the rule that turns the first 16 bytes of a GFX10 program into the "shader hash"
# of a serialized packet's 0x43 record. Observed: most of each dword is kept, the top byte
# of instruction words is replaced. ASCII only.
param([string]$Csv = 'D:\ABDM\GTA6\Work\pso-lookup\packet-hashes.csv')
$ErrorActionPreference = 'Stop'
$rows = Import-Csv -LiteralPath $Csv
function Hex([string]$h) { $r = [byte[]]::new($h.Length / 2); for ($i = 0; $i -lt $r.Length; $i++) { $r[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; $r }

'=== byte-level: for each of the 16 byte positions, code byte vs hash byte across all rows ==='
$bytes = 16
$eqAt = @(0) * $bytes; $hiNibbleEq = @(0) * $bytes
foreach ($r in $rows) {
  $c = Hex $r.code0; $h = Hex $r.hash
  for ($i = 0; $i -lt $bytes; $i++) {
    if ($c[$i] -eq $h[$i]) { $eqAt[$i]++ }
    if (($c[$i] -band 0xf0) -eq ($h[$i] -band 0xf0)) { $hiNibbleEq[$i]++ }
  }
}
for ($i = 0; $i -lt $bytes; $i++) {
  'byte {0,2}: equal {1,3}/{2}  high-nibble-equal {3,3}' -f $i, $eqAt[$i], $rows.Count, $hiNibbleEq[$i]
}
''
'=== bytes that differ: code -> hash, and what the replaced byte depends on ==='
# byte 3 and byte 7 (top bytes of dwords 0 and 1) and byte 15 differ everywhere
$diffAt = @(0..15 | Where-Object { $eqAt[$_] -lt $rows.Count })
"differing positions: $($diffAt -join ', ')"
foreach ($i in $diffAt) {
  $pairs = foreach ($r in $rows) { $c = Hex $r.code0; $h = Hex $r.hash; [pscustomobject]@{ cb = $c[$i]; hb = $h[$i]; c0 = $c[0]; c1 = $c[1]; c2 = $c[2] } }
  $distinctH = ($pairs | ForEach-Object { $_.hb } | Select-Object -Unique).Count
  'byte {0,2}: code byte values {1}  hash byte distinct {2}' -f $i, ((($pairs | ForEach-Object { '{0:x2}' -f $_.cb }) | Select-Object -Unique) -join ' '), $distinctH
}
''
'=== dword view (little endian) ==='
foreach ($r in $rows | Select-Object -First 5) {
  $c = Hex $r.code0; $h = Hex $r.hash
  $cw = 0..3 | ForEach-Object { '{0:x8}' -f [BitConverter]::ToUInt32($c, 4 * $_) }
  $hw = 0..3 | ForEach-Object { '{0:x8}' -f [BitConverter]::ToUInt32($h, 4 * $_) }
  '{0,-3} code {1}  hash {2}' -f $r.stage, ($cw -join ' '), ($hw -join ' ')
}
