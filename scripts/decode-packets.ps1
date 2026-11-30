#!/usr/bin/env pwsh
# EZBG research tools for the serialized pipeline packets (device methods 0x1c8 and
# 0x218). They read a vnv stderr log and decode the "a pipeline made from loose
# parts" lines (first 0x400 bytes of each part are printed). Findings and the
# feasibility verdict: docs\FINDINGS.md, "Serialized pipeline packets".
#   decode-packets.ps1      compute + graphics packets: thread groups, VGPRs, records, input layouts
#   decode-gfx-packets.ps1  graphics register block: which dwords carry state across packets
param([string]$Log = 'D:\ABDM\GTA6\Work\runs\20261130-044054-vn\raw\stderr.log')
$ErrorActionPreference = 'Stop'
$t = [IO.File]::ReadAllText($Log)

function U32([byte[]]$b, [int]$o) { [BitConverter]::ToUInt32($b, $o) }
function U16([byte[]]$b, [int]$o) { [BitConverter]::ToUInt16($b, $o) }
function Hex([string]$h) { $r = [byte[]]::new($h.Length / 2); for ($i = 0; $i -lt $r.Length; $i++) { $r[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; $r }
function Show([byte[]]$b, [int]$from, [int]$to) {
  for ($r = $from; $r -lt [Math]::Min($to, $b.Length); $r += 16) {
    $e = [Math]::Min($r + 15, $b.Length - 1)
    $row = ($b[$r..$e] | ForEach-Object { $_.ToString('x2') }) -join ' '
    $asc = -join ($b[$r..$e] | ForEach-Object { if ($_ -ge 32 -and $_ -lt 127) { [char]$_ } else { '.' } })
    '{0:x4}  {1,-47}  {2}' -f $r, $row, $asc
  }
}

'=== COMPUTE (0x218) ==='
$rx = [regex]'method="DeserializeComputePipelineStateX" calls=(\d+)[^\n]*?parts=\[Some\("0x1c bytes: ([0-9a-f]+)"\), Some\("0x14 bytes: ([0-9a-f]+)"\), Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\)'
$seen = @{}
foreach ($m in $rx.Matches($t)) {
  $calls = [int]$m.Groups[1].Value
  $regs = Hex $m.Groups[2].Value
  $pmd = $m.Groups[3].Value
  $clen = [Convert]::ToInt32($m.Groups[4].Value, 16)
  $code = Hex $m.Groups[5].Value
  $mmlen = [Convert]::ToInt32($m.Groups[6].Value, 16)
  $mm = Hex $m.Groups[7].Value
  $th = @(0..2 | ForEach-Object { U16 $regs (4 + 2 * $_) })
  $tot = $th[0] * $th[1] * $th[2]
  $flags = U32 $regs 0x10
  $wave = if ($flags -band 0x10) { 'w32' } else { 'w64' }
  $r1 = U32 $regs 0x14; $r2 = U32 $regs 0x18
  $key = "$pmd|$($m.Groups[2].Value)|$($m.Groups[3].Value)"
  $seen[$key] = 1
  'calls={0,-5} grp={1,-10} n={2,-5} {3} rsrc1={4:x8} rsrc2={5:x8} code={6,-6} meta={7,-5} pm={8} vgpr={9}' -f $calls, ($th -join 'x'), $tot, $wave, $r1, $r2, $clen, $mmlen, $pmd.Substring(0, 8), ((U32 $regs 0x14) -band 0x3f) + 1
}
"distinct compute packets captured: $($seen.Count)"
''
'--- one compute program metadata (v3), first 0x60 ---'
$m0 = $rx.Matches($t)[1]
$mm = Hex $m0.Groups[7].Value
Show $mm 0 0x60
'version={0} size-0x14?={1} codeDwords={2}' -f (U32 $mm 0), (U32 $mm 4), (U32 $mm 8)
'record tags from +0x38:'
for ($o = 0x38; $o + 32 -le $mm.Length; $o += 32) {
  $tag = U32 $mm $o
  if ($tag -eq 0x43) { '  +{0:x2} 0x43 (hash) end' -f $o; break }
  if ($tag -eq 0x42) { '  +{0:x2} 0x42 view decl  reg={1}' -f $o, (U32 $mm ($o + 28)); continue }
  if ($tag -ne 0x41) { '  +{0:x2} tag {1:x} (unknown)' -f $o, $tag; continue }
  $kind = @('srv', 'sampler', 'cbv', 'uav')[$mm[$o + 4]]
  '  +{0:x2} 0x41 {1,-7} rootType={2} tblOff={3} reg={4} dim={5} dwords={6} userData={7} slot={8}' -f $o, $kind, $mm[$o + 5], (U32 $mm ($o + 8)), (U32 $mm ($o + 12)), (U32 $mm ($o + 16)), $mm[$o + 20], $mm[$o + 21], $mm[$o + 22]
}

''
'=== GRAPHICS (0x1c8) ==='
$gx = [regex]'method="DeserializeGraphicsPipelineStateX" calls=(\d+)[^\n]*?parts=\[Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\), Some\("0x([0-9a-f]+) bytes: ([0-9a-f]+)"\)'
$gseen = @{}
foreach ($m in $gx.Matches($t)) {
  $calls = [int]$m.Groups[1].Value
  $pkt = Hex $m.Groups[3].Value
  $meta = Hex $m.Groups[5].Value
  $gseen[$m.Groups[3].Value] = 1
  # input layout guess: names at records
  $names = [regex]::Matches([Text.Encoding]::ASCII.GetString($meta), '[A-Z][A-Z0-9_]{3,}') | ForEach-Object { $_.Value } | Select-Object -Unique
  'calls={0,-5} packet={1,-4} meta={2,-4} ver={3} inputs={4}' -f $calls, $pkt.Length, $meta.Length, (U32 $pkt 0), ($names -join ',')
}
"distinct graphics packets captured: $($gseen.Count)"
''
'--- one graphics metadata (input layout), full ---'
$g0 = $gx.Matches($t)[0]
$gm = Hex $g0.Groups[5].Value
Show $gm 0 $gm.Length
''
'--- one graphics packet, first 0x80 ---'
$gp = Hex $g0.Groups[3].Value
Show $gp 0 0x80
