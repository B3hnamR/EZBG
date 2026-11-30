#!/usr/bin/env pwsh
# EZBG research tools for the serialized pipeline packets (device methods 0x1c8 and
# 0x218). They read a vnv stderr log and decode the "a pipeline made from loose
# parts" lines (first 0x400 bytes of each part are printed). Findings and the
# feasibility verdict: docs\FINDINGS.md, "Serialized pipeline packets".
#   decode-packets.ps1      compute + graphics packets: thread groups, VGPRs, records, input layouts
#   decode-gfx-packets.ps1  graphics register block: which dwords carry state across packets# Decodes D3D12XBOX_DESERIALIZE_GRAPHICS_PIPELINE_STATE descriptions from a vnv
# stderr log (the "a pipeline made from loose parts" lines: first 0x400 bytes of
# each part are printed, so a packet up to 0x400 and every input layout are whole).
# Purpose: work out the register block's layout by comparing many packets.
# ASCII only. Output: one block per description, then a field map.
param([string]$Log = 'D:\ABDM\GTA6\Work\runs\20261130-044054-vn\raw\stderr.log')

$ErrorActionPreference = 'Stop'
$t = [IO.File]::ReadAllText($Log)
function Hex([string]$h) { $r = [byte[]]::new($h.Length / 2); for ($i = 0; $i -lt $r.Length; $i++) { $r[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; $r }
function U32([byte[]]$b, [int]$o) { if ($o + 4 -gt $b.Length) { return $null }; [BitConverter]::ToUInt32($b, $o) }
function F32([byte[]]$b, [int]$o) { if ($o + 4 -gt $b.Length) { return $null }; [BitConverter]::ToSingle($b, $o) }

$gx = [regex]'method="DeserializeGraphicsPipelineStateX" calls=(\d+)[^\n]*?parts=\[Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), (None|Some)\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), (None|Some)\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), (None|Some)\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), (None|Some)\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\)'
$rows = @()
foreach ($m in $gx.Matches($t)) {
  $pkt = Hex $m.Groups[3].Value
  $lay = Hex $m.Groups[5].Value
  # input layout: u32 count at +0x14 (after 0x1000 flags?), records of 0x24 from +0x24
  $names = @()
  for ($o = 0x24; $o -lt $lay.Length - 4; $o += 4) {
    if ($lay[$o] -ge 65 -and $lay[$o] -le 90 -and $lay[$o + 1] -ge 65 -and $lay[$o + 1] -le 90) {
      $e = $o; while ($e -lt $lay.Length -and $lay[$e] -ne 0) { $e++ }
      $s = [Text.Encoding]::ASCII.GetString($lay, $o, $e - $o)
      $fo = $e + 1; while ($fo -lt $lay.Length -and $lay[$fo] -eq 0) { $fo++ }
      $names += [pscustomobject]@{ name = $s; fmt = $lay[$fo]; off = U32 $lay ($fo + 1) }
      $o = $fo + 4
    }
  }
  $rows += [pscustomobject]@{ calls = [int]$m.Groups[1].Value; len = $pkt.Length; pkt = $pkt; hash = $m.Groups[5].Value.Substring(0, 8); inputs = ($names | ForEach-Object { "$($_.name):$($_.fmt)@0x$('{0:x}' -f $_.off)" }) -join ' ' }
}
"graphics descriptions captured: $($rows.Count)"
# Field map: for each 4-byte offset, the distinct values across packets, and whether constant.
$max = ($rows | Measure-Object len -Maximum).Maximum
$consts = @(); $varying = @()
for ($o = 0; $o -lt $max; $o += 4) {
  $vals = $rows | ForEach-Object { U32 $_.pkt $o } | Where-Object { $null -ne $_ } | Select-Object -Unique
  $n = $vals.Count
  if ($n -eq 0) { continue }
  $line = '+{0:x3}  {1,3} distinct' -f $o, $n
  if ($n -le 3) { $consts += ($line + '  = ' + (($vals | ForEach-Object { '{0:x8}' -f $_ }) -join ' | ')) } else { $varying += ($line + '  e.g. ' + ((($vals | Select-Object -First 4) | ForEach-Object { '{0:x8}' -f $_ }) -join ' ')) }
}
'--- constant or near-constant fields (structure):'; $consts
'--- varying fields (state):'; $varying
''
'--- per packet: inputs and the varying fields:'
$vOffs = $varying | ForEach-Object { [Convert]::ToInt32(($_ -split '\s+')[0].Substring(1), 16) }
foreach ($r in $rows) {
  $v = ($vOffs | ForEach-Object { '{0:x3}={1:x8}' -f $_, (U32 $r.pkt $_) }) -join ' '
  'calls={0,-5} len={1:x4} {2,-40} {3}' -f $r.calls, $r.len, $r.inputs, $v
}
