#!/usr/bin/env pwsh
# Pulls the 0x43 shader hashes out of every stage metadata a vnv stderr log printed
# whole (the "a pipeline made from loose parts" lines), so they can be looked up
# against the DXBC HASH parts of the title's containers.
# ASCII only. Writes <out>\packet-hashes.txt (slot stage hash per line).
param(
  [string[]]$Logs = @('D:\ABDM\GTA6\Work\runs\20261130-044054-vn\raw\stderr.log', 'D:\ABDM\GTA6\Work\runs\20261130-052928-vn\raw\stderr.log'),
  [string]$Out = 'D:\ABDM\GTA6\Work\pso-lookup'
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null
function Hex([string]$h) { $r = [byte[]]::new($h.Length / 2); for ($i = 0; $i -lt $r.Length; $i++) { $r[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; $r }
function Bytes([byte[]]$b) { ($b | ForEach-Object { $_.ToString('x2') }) -join '' }

$found = [System.Collections.Generic.List[object]]::new()
foreach ($log in $Logs) {
  if (-not (Test-Path -LiteralPath $log)) { continue }
  $t = [IO.File]::ReadAllText($log)
  foreach ($line in [regex]::Matches($t, 'method="(Deserialize\w+PipelineStateX)" calls=(\d+)[^\n]*?parts=\[([^\n]*?)\] metadata=')) {
    $method = $line.Groups[1].Value; $calls = [int]$line.Groups[2].Value
    $graphics = $method -eq 'DeserializeGraphicsPipelineStateX'
    # parts: (None|Some)("0x<len> bytes: <hex>"), in description order
    $parts = [regex]::Matches($line.Groups[3].Value, '(None|Some)\("0x([0-9a-f]+) bytes: ([0-9a-f]*)"\)')
    $names = if ($graphics) { 'PS', 'VS', 'GS', 'ES', 'HS', 'LS', 'FS' } else { 'CS' }
    # graphics: [packet, metadata, PS.code, PS.meta, VS.code, VS.meta, ...]; compute: [packet, metadata, CS.code, CS.meta]
    $first = 2
    for ($s = 0; $s -lt $names.Length; $s++) {
      $mi = $first + 2 * $s + 1
      if ($mi -ge $parts.Count -or $parts[$mi].Groups[1].Value -ne 'Some') { continue }
      $len = [Convert]::ToInt32($parts[$mi].Groups[2].Value, 16); $hex = $parts[$mi].Groups[3].Value
      if ($hex.Length / 2 -lt $len) { continue }   # cut by the 0x400 log limit: not whole
      $meta = Hex $hex
      $last = $meta.Length - 32
      if ($last -lt 0 -or [BitConverter]::ToUInt32($meta, $last) -ne 0x43) { continue }
      $codeHex = $parts[$mi - 1].Groups[3].Value
      $code16 = if ($codeHex.Length -ge 32) { $codeHex.Substring(0, 32) } else { '' }
      $found.Add([pscustomobject]@{ slot = if ($graphics) { '0x1c8' } else { '0x218' }; stage = $names[$s]; hash = (Bytes $meta[($last + 4)..($last + 19)]); code0 = $code16; code = [Convert]::ToInt32($parts[$mi - 1].Groups[2].Value, 16); meta = $len; calls = $calls })
    }
  }
}
$file = Join-Path $Out 'packet-hashes.txt'
$found | ForEach-Object { '{0} {1} {2}' -f $_.slot, $_.stage, $_.hash } | Set-Content -LiteralPath $file -Encoding ascii
$found | Export-Csv -LiteralPath (Join-Path $Out 'packet-hashes.csv') -NoTypeInformation -Encoding ascii
"stage hashes read from whole packet metadata: $($found.Count)"
$found | Format-Table slot, stage, hash, code0, code, meta, calls -AutoSize
"wrote $file"
