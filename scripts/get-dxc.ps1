#!/usr/bin/env pwsh
# EZBG: fetch Microsoft's DirectX Shader Compiler release (dxc.exe, dxcompiler.dll,
# dxil.dll) into <work>\sdk\dxc. The Windows SDK ships 1.7.2308 (May 2024); the
# translator validates its DXIL with dxil.dll, and 1.8+ validates everything 1.7 does
# plus the newer shader models. Nothing is run from the zip; the DLLs must carry a
# valid Microsoft signature or they are not kept. ASCII only.
#   -Version 1.8.2405 (default, the GDK's pair) | 1.9.2609 (newest public release)
param([ValidateSet('1.8.2405', '1.9.2609')][string]$Version = '1.8.2405')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'lib\Common.ps1')
$sdk = Join-Path (Get-Path2 'work') 'sdk'
$dest = Join-Path $sdk "dxc\$Version"
if (Test-Path -LiteralPath (Join-Path $dest 'bin\x64\dxil.dll')) {
    Write-Host "DXC $Version already in $dest"
} else {
    $releases = @{
        '1.8.2405' = @{ zip = 'dxc_2024_05_24.zip';   tag = 'v1.8.2405' }
        '1.9.2609' = @{ zip = 'dxc_2026_09_29.zip';   tag = 'v1.9.2609' }
    }
    $r = $releases[$Version]
    $url = "https://github.com/microsoft/DirectXShaderCompiler/releases/download/$($r.tag)/$($r.zip)"
    $dl = Join-Path $sdk 'dl'; New-Item -ItemType Directory -Force $dl | Out-Null
    $zip = Join-Path $dl $r.zip
    if (-not (Test-Path -LiteralPath $zip)) {
        Write-Host "DXC $Version from github.com/microsoft/DirectXShaderCompiler (about 25 MB)..."
        $part = "$zip.part"
        & curl.exe --location --fail --silent --show-error --output $part $url
        if ($LASTEXITCODE -ne 0) { Remove-Item $part -ErrorAction SilentlyContinue; throw "could not get $url" }
        Move-Item $part $zip -Force
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path $dl "dxc-$Version"
    if (Test-Path -LiteralPath $tmp) { Remove-Item $tmp -Recurse -Force }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
    # bin\x64 holds the three files and their licence; keep only those.
    $bin = Join-Path $tmp 'bin\x64'
    New-Item -ItemType Directory -Force $dest | Out-Null
    foreach ($n in 'dxc.exe', 'dxcompiler.dll', 'dxil.dll') {
        $from = Join-Path $bin $n
        if (-not (Test-Path -LiteralPath $from)) { Remove-Item $tmp -Recurse -Force; throw "$n is not in the release zip" }
        $sig = Get-AuthenticodeSignature -LiteralPath $from
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
            Remove-Item $tmp -Recurse -Force; throw "$n is not validly signed by Microsoft ($($sig.Status)); not kept"
        }
    }
    Move-Item (Join-Path $bin '*') $dest -Force
    $lic = Join-Path $tmp 'LICENSE'
    if (Test-Path -LiteralPath $lic) { Copy-Item $lic (Join-Path $dest 'dxc-LICENSE.txt') -Force }
    Remove-Item $tmp -Recurse -Force
    Write-Host "  kept: dxc.exe, dxcompiler.dll, dxil.dll in $dest"
}
foreach ($n in 'dxcompiler.dll', 'dxil.dll') {
    $v = (Get-Item (Join-Path $dest $n)).VersionInfo
    Write-Host ("  {0,-16} {1}" -f $n, $v.FileVersion)
}
Write-Host "Set VICTORY_DXIL to $(Join-Path $dest 'dxil.dll') for the runtime to validate with it."
Write-Host 'Done.'
