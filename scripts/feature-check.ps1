#!/usr/bin/env pwsh
# Is a feature in a source tree? Searches for the switches and phrases that
# identify it, so two forks can be compared by substance, not by commit.
#   -Tree <source root>   -Json <a list of [label, regex] pairs>
# ASCII only.
param([string]$Tree = 'D:\ABDM\GTA6\Work\src\vnv')
$ErrorActionPreference = 'Stop'
$items = @(
  @('foxhound 03ab739 host float forms (VICTORY_HOST_FLOAT)', 'VICTORY_HOST_FLOAT|host_float'),
  @('foxhound 03cd747 card compare batched (VICTORY_CARD_BATCH)', 'VICTORY_CARD_BATCH'),
  @('foxhound 6c427ed join of card pieces (bitset)', 'bitset.*join|join.*bitset'),
  @('foxhound 4ec928a GPU particle emitters from models', 'particle.{0,40}emitter|emitter.{0,40}particle'),
  @('foxhound dd8c48a refresh guards the view memory in one go', 'guard.{0,60}view memory|view memory.{0,60}guard'),
  @('foxhound e659ba8 refresh helper count worked out once', 'helper count|helper_count'),
  @('foxhound c671995 FSR 3 with SDK 2.3.0 DLLs', '2\.3\.0'),
  @('foxhound water: every tile lit, no dark blocks', 'water.{0,60}tile|tile.{0,60}water'),
  @('foxhound terrain page table reaches the card', 'terrain.{0,40}page|page.{0,40}table.{0,40}terrain'),
  @('vnv 1a4c66c SEND_BAR', 'VICTORY_SEND_BAR'),
  @('vnv #3838 copy-back classes (UNIFIED_BACK)', 'VICTORY_UNIFIED_BACK'),
  @('vnv #3706 hardware ray tracing (DXR)', 'VICTORY_HW_RT'),
  @('vnv #3850 MAP_ONCE', 'VICTORY_MAP_ONCE'),
  @('vnv #3804 residency priority', 'VICTORY_RESIDENCY_PRIORITY'),
  @('vnv #3715 occlusion queries', 'VICTORY_QUERIES'),
  @('vnv #3762 fused refresh sifting', 'sift.{0,40}fus|fus.{0,40}sift'),
  @('vnv #3896 light atlas as local waves', 'light.atlas'),
  @('vnv #3874 shadow rays occluded, not lit', 'white dot|grid of white|occluded, not lit'),
  @('vnv mimalloc global allocator', 'mimalloc::MiMalloc'),
  @('vnv #2313 windows mapped on card (WINDOWS_BAR_MB)', 'VICTORY_WINDOWS_BAR_MB')
)
$files = Get-ChildItem $Tree -Recurse -Filter *.rs -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\target\\' }
"tree: $Tree  ($($files.Count) .rs files)"
$yes = 0
foreach ($it in $items) {
  $hits = @($files | Select-String -Pattern $it[1] -List)
  if ($hits.Count) { $yes++ }
  $where = if ($hits.Count) { ($hits | Select-Object -First 2 | ForEach-Object { $_.Filename }) -join ', ' } else { '' }
  '{0,-58} {1}  {2}' -f $it[0], $(if ($hits.Count) { 'YES' } else { 'no ' }), $where
}
""
"$yes of $($items.Count) found"
