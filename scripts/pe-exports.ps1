#!/usr/bin/env pwsh
# Lists a PE's exports (name, ordinal, RVA) without loading it. ASCII only.
param([Parameter(Mandatory)][string]$Path, [string]$Match = '', [int]$Top = 80)
$b = [IO.File]::ReadAllBytes($Path)
function U16([int]$o) { [BitConverter]::ToUInt16($b, $o) }
function U32([int]$o) { [BitConverter]::ToUInt32($b, $o) }
$pe = [int](U32 0x3c)
$machine = U16 ($pe + 4); $nsec = U16 ($pe + 6); $optSize = U16 ($pe + 20)
$opt = $pe + 24; $magic = U16 $opt
$is64 = $magic -eq 0x20b
$dd = $opt + $(if ($is64) { 112 } else { 96 })
$expRva = U32 ($dd); $expSize = U32 ($dd + 4)
$sec = $opt + $optSize
function RvaToOff([uint32]$rva) {
  for ($i = 0; $i -lt $nsec; $i++) {
    $s = $sec + 40 * $i
    $va = [uint32](U32 ($s + 12)); $vs = [uint32](U32 ($s + 8)); $raw = [uint32](U32 ($s + 20)); $rawSize = [uint32](U32 ($s + 16))
    $sz = [Math]::Max($vs, $rawSize)
    if ($rva -ge $va -and $rva -lt ($va + $sz)) { return [int]($rva - $va + $raw) }
  }
  return -1
}
function Str([uint32]$rva) { $o = RvaToOff $rva; if ($o -lt 0) { return '' }; $e = $o; while ($e -lt $b.Length -and $b[$e] -ne 0) { $e++ }; [Text.Encoding]::ASCII.GetString($b, $o, $e - $o) }
"{0}  machine={1:x4}  exports rva={2:x} size={3:x}" -f (Split-Path $Path -Leaf), $machine, $expRva, $expSize
if ($expRva -eq 0) { '  (no export table)'; exit }
$eo = RvaToOff $expRva
$nNames = [int](U32 ($eo + 24)); $namesRva = U32 ($eo + 32)
$namesOff = RvaToOff $namesRva
$all = [System.Collections.Generic.List[string]]::new()
for ($i = 0; $i -lt $nNames; $i++) { $all.Add((Str ([uint32](U32 ($namesOff + 4 * $i))))) }
"  named exports: $($all.Count)"
$shown = if ($Match) { $all | Where-Object { $_ -match $Match } } else { $all }
"  shown: $(@($shown).Count)"
$shown | Select-Object -First $Top | ForEach-Object { '    ' + $_ }
