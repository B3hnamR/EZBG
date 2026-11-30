#!/usr/bin/env pwsh
# EZBG: fetch the vendor files DLSS and FSR 3 frame generation need, from the
# vendors' own GitHub releases, into <work>\sdk. Nothing of theirs is in this
# repository. Each file is checked: NVIDIA's zip by the SHA-256 GitHub publishes for it, AMD's
# DLLs by the SHA-256 of the copies tested; the runtime also loads them only
# with the vendor's valid signature. ASCII only.
#   -What streamline   NVIDIA Streamline SDK v2.14.16 (DLSS), about 276 MB
#   -What fidelityfx   AMD FidelityFX SDK v2.4.0 frame generation DLLs, about 30 MB
#   -What all          both (default)
param([ValidateSet('all', 'streamline', 'fidelityfx')][string]$What = 'all')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'lib\Common.ps1')
$sdk = Join-Path (Get-Path2 'work') 'sdk'
New-Item -ItemType Directory -Force $sdk | Out-Null

function Get-Url([string]$Url, [string]$To) {
    $part = "$To.part"
    & curl.exe --location --fail --silent --show-error --output $part $Url
    if ($LASTEXITCODE -ne 0) { Remove-Item $part -ErrorAction SilentlyContinue; throw "could not get $Url" }
    Move-Item $part $To -Force
}

if ($What -in 'all', 'streamline') {
    $tag = 'v2.14.16'; $name = "streamline-sdk-$tag.zip"; $size = 276016170
    $sha = '32041E51DB0CAB709A271B72A352281B690C2ABBD669A827809401A5DD23956B'   # GitHub's published digest
    $dest = Join-Path $sdk 'streamline'
    if (Test-Path -LiteralPath (Join-Path $dest 'bin\x64\sl.interposer.dll')) {
        Write-Host "NVIDIA Streamline ${tag}: already in $dest"
    } else {
        $dl = Join-Path $sdk 'dl'; New-Item -ItemType Directory -Force $dl | Out-Null
        $zip = Join-Path $dl $name
        if (-not (Test-Path -LiteralPath $zip) -or (Get-Item $zip).Length -ne $size) {
            Write-Host "NVIDIA Streamline $tag from github.com/NVIDIA-RTX/Streamline (about 276 MB)..."
            Get-Url "https://github.com/NVIDIA-RTX/Streamline/releases/download/$tag/$name" $zip
        }
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $sha) { throw "$name does not match NVIDIA's published SHA-256; not used" }
        # Only bin\x64 (the DLLs) and the licence are kept.
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            foreach ($e in $z.Entries) {
                # The release DLLs and their licence texts (not bin/x64/development).
                $rel = $e.FullName
                if (-not (($rel -like 'bin/x64/*.dll' -or $rel -like 'bin/x64/*.txt') -and $rel -notlike 'bin/x64/*/*')) { continue }
                if (-not $e.Name) { continue }
                $out = Join-Path $dest ($rel -replace '/', '\')
                New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
            }
        } finally { $z.Dispose() }
        Write-Host "  kept: $(@(Get-ChildItem (Join-Path $dest 'bin\x64') -Filter *.dll).Count) DLLs in $dest\bin\x64"
    }
}

if ($What -in 'all', 'fidelityfx') {
    $tag = 'v2.4.0'
    $base = "https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/$tag/Kits/FidelityFX"
    $dest = Join-Path $sdk 'fidelityfx'; New-Item -ItemType Directory -Force $dest | Out-Null
    $files = [ordered]@{
        'amd_fidelityfx_loader_dx12.dll'          = 'E2191D3C0828BE45EB8AFFD4E3EC0378F2293ADC345B772A7170EDCF3B021ECB'
        'amd_fidelityfx_framegeneration_dx12.dll' = 'E6843252F58B0341A0D80F6A20BC0D840643EE95BC48C22CAC08745344577BB6'
    }
    Write-Host "AMD FidelityFX SDK $tag frame generation from github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK (about 30 MB)..."
    foreach ($n in $files.Keys) {
        $to = Join-Path $dest $n
        if ((Test-Path $to) -and (Get-FileHash $to -Algorithm SHA256).Hash -eq $files[$n]) { Write-Host "  $n already there"; continue }
        Get-Url "$base/signedbin/$n" "$to.new"
        if ((Get-FileHash "$to.new" -Algorithm SHA256).Hash -ne $files[$n]) { Remove-Item "$to.new" -Force; throw "$n is not the tested file; not kept" }
        Move-Item "$to.new" $to -Force
        Write-Host "  $n  $('{0:N1} MB' -f ((Get-Item $to).Length / 1MB))"
    }
    try { Get-Url "$base/docs/license.md" (Join-Path $dest 'amd-fidelityfx-license.md') } catch { Write-Host "  (licence text not fetched)" }
}
Write-Host 'Done.'
