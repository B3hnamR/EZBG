#!/usr/bin/env pwsh
# Reads single files out of the GDKX zips without extracting everything.
#   -Docs <relative path in MarkdownDocsOnly>   -> prints it
#   -Cab   <name fragment>                      -> lists cabs whose name matches
#   -Find   <regex>                             -> lists entries across the docs zip matching
# ASCII only.
param([string]$Root = 'D:\ABDM\GTA6\storage-to-rl7aSKt07', [string[]]$Docs = @(), [string]$Find = '', [string]$Cab = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipPath = Join-Path $Root '2026.10-GDKX-MarkdownDocsOnly.ZIP'
$z = [IO.Compression.ZipFile]::OpenRead($zipPath)
try {
  if ($Find) { $z.Entries | Where-Object { $_.FullName -match $Find } | ForEach-Object { '{0,-110} {1,8}' -f $_.FullName, $_.Length } }
  foreach ($d in $Docs) {
    $e = $z.Entries | Where-Object { $_.FullName -eq $d } | Select-Object -First 1
    if (-not $e) { "not found: $d"; continue }
    $sr = [IO.StreamReader]::new($e.Open()); try { "===== $d"; $sr.ReadToEnd() } finally { $sr.Dispose() }
  }
} finally { $z.Dispose() }
if ($Cab) {
  $zipPath = Join-Path $Root '2026.10-GDKX-10.0.26100.9661.ZIP'
  $z = [IO.Compression.ZipFile]::OpenRead($zipPath)
  try { $z.Entries | Where-Object { $_.FullName -match $Cab } | ForEach-Object { '{0,-60} {1,10}' -f $_.FullName, $_.Length } } finally { $z.Dispose() }
}
