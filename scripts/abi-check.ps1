#!/usr/bin/env pwsh
# Cross-checks vnv's hand-derived vtable offsets against Microsoft's d3d12_xs.h
# (the ABI ground truth in the GDKX). The header declares C function tables as
# `struct X_Function_Table { Xbase_Function_Table <member>; <methods...> }`.
# A table's slots: IUnknown (3), then every base's methods, then its own.
#   -Interface device|list|queue|all (default all)
# ASCII only.
param(
  [string]$Header = 'D:\ABDM\GTA6\Work\sdk\gdkx-2026.10\include\d3d12_xs.h',
  [string]$Src = 'D:\ABDM\GTA6\Work\src\vnv\crates\victory-gpu\src',
  [ValidateSet('device', 'list', 'queue', 'all')][string]$Interface = 'all'
)
$ErrorActionPreference = 'Stop'
$t = [IO.File]::ReadAllText($Header)
$tables = [ordered]@{}
foreach ($m in [regex]::Matches($t, '(?s)struct\s+(\w+_Function_Table)\s*\{(.*?)\n\};')) {
  $name = $m.Groups[1].Value; $body = $m.Groups[2].Value
  $base = [regex]::Match($body, '^\s*(\w+_Function_Table)\s+\w+\s*;').Groups[1].Value
  $own = @([regex]::Matches($body, '\(\s*D3DAPI\s*\*\s*(\w+)\s*\)') | ForEach-Object { $_.Groups[1].Value })
  $tables[$name] = [pscustomobject]@{ base = $base; own = $own }
}
"function tables in header: $($tables.Count)"

function Get-Slots([string]$name) {
  # The chain of tables, root first. GraphicsUnknown_Function_Table is the root and
  # carries IUnknown's 3 itself. The header names one base it never defines
  # (D3D12GraphicsCommandList1 -> the table is D3D12GraphicsCommandList).
  $chain = @(); $n = $name
  while ($n) {
    if (-not $tables.Contains($n) -and $tables.Contains(($n -replace '\d+_', '_'))) { $n = $n -replace '\d+_', '_' }
    if (-not $tables.Contains($n)) { throw "unknown table $n" }
    $chain = @($tables[$n]) + $chain
    $n = $tables[$n].base
  }
  $methods = @(); foreach ($c in $chain) { $methods += $c.own }
  $slots = @{}; for ($i = 0; $i -lt $methods.Count; $i++) { $slots[$methods[$i]] = $i }
  return $slots
}

$deepest = { param($pattern) @($tables.Keys | Where-Object { $_ -match $pattern } | Sort-Object { [int]($_ -replace '[^\d]', '' -replace '^$', '0') })[-1] }
$wanted = [ordered]@{
  device = @{ file = 'device.rs'; table = 'D3D12Device10_Function_Table' }
  list   = @{ file = 'list.rs';   table = (& $deepest '^D3D12GraphicsCommandList\d*_Function_Table$') }
  queue  = @{ file = 'queue.rs';  table = (& $deepest '^D3D12CommandQueue\d*_Function_Table$') }
}
foreach ($k in $wanted.Keys) {
  if ($Interface -ne 'all' -and $Interface -ne $k) { continue }
  $w = $wanted[$k]
  if (-not $w.table -or -not $tables.Contains($w.table)) { "=== $k : no header table"; continue }
  $hdr = Get-Slots $w.table
  $d = [IO.File]::ReadAllText((Join-Path $Src $w.file))
  $vnv = @([regex]::Matches($d, '\(\s*(0x[0-9a-f]+)\s*,\s*[\w:]+\s+as\s+\*const\s+\(\)\s*,\s*"(\w+)"\s*\)') | ForEach-Object { [pscustomobject]@{ off = [Convert]::ToInt32($_.Groups[1].Value, 16); name = $_.Groups[2].Value } } | Sort-Object off -Unique)
  $ok = 0; $bad = @(); $missing = @()
  foreach ($v in $vnv) {
    if ($v.name -in 'QueryInterface', 'AddRef', 'Release') { continue }
    if (-not $hdr.ContainsKey($v.name)) { $missing += $v; continue }
    if ($hdr[$v.name] * 8 -eq $v.off) { $ok++ } else { $bad += [pscustomobject]@{ name = $v.name; vnv = ('0x{0:x}' -f $v.off); header = ('0x{0:x}' -f ($hdr[$v.name] * 8)) } }
  }
  "=== $k  ($($w.table), $($hdr.Count) slots)  vnv: $($vnv.Count)  agree: $ok  disagree: $($bad.Count)  not in table: $($missing.Count)"
  foreach ($b in $bad) { '    DISAGREE {0,-44} vnv {1}  header {2}' -f $b.name, $b.vnv, $b.header }
  if ($missing.Count) { '    not in table: ' + (($missing | ForEach-Object { '0x{0:x} {1}' -f $_.off, $_.name }) -join ', ') }
}
