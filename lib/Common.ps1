# Shared helpers: toolkit loading, logging, external commands, small utilities.
# Dot-sourced by ezbg.ps1. ASCII only.

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$script:ToolRoot = Split-Path -Parent $PSScriptRoot
$script:LogFile = $null
$script:Toolkit = $null

function Get-Toolkit {
    if ($null -eq $script:Toolkit) {
        $file = Join-Path $script:ToolRoot 'toolkit.json'
        if (-not (Test-Path -LiteralPath $file)) { throw "toolkit.json missing at $file" }
        $script:Toolkit = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    }
    return $script:Toolkit
}

function Get-Path2([string]$Name) {
    $t = Get-Toolkit
    $value = $t.paths.$Name
    if (-not $value) { throw "toolkit.json paths.$Name is not set" }
    return $value
}

function Initialize-Dirs {
    foreach ($n in 'work', 'src', 'cache', 'data', 'runs', 'cargo_target') {
        $p = Get-Path2 $n
        if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
    }
    $state = Join-Path $script:ToolRoot 'state'
    if (-not (Test-Path -LiteralPath $state)) { New-Item -ItemType Directory -Path $state -Force | Out-Null }
}

function Start-Log([string]$Name) {
    $state = Join-Path $script:ToolRoot 'state'
    if (-not (Test-Path -LiteralPath $state)) { New-Item -ItemType Directory -Path $state -Force | Out-Null }
    $script:LogFile = Join-Path $state ("{0}-{1}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Name)
}

function Write-Log([string]$Text, [string]$Level = 'info') {
    $line = "{0} {1,-5} {2}" -f (Get-Date -Format 'HH:mm:ss'), $Level.ToUpperInvariant(), $Text
    switch ($Level) {
        'error' { Write-Host $line -ForegroundColor Red }
        'warn' { Write-Host $line -ForegroundColor Yellow }
        'ok' { Write-Host $line -ForegroundColor Green }
        'head' { Write-Host $line -ForegroundColor Cyan }
        default { Write-Host $line }
    }
    if ($script:LogFile) { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding utf8 }
}

function Write-Head([string]$Text) {
    Write-Log $Text 'head'
    Write-Log ('-' * $Text.Length) 'head'
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Elevated([string]$File, [string[]]$Arguments) {
    $argLine = ($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"{0}"' -f ($_ -replace '"', '\"') } else { $_ } }) -join ' '
    $proc = Start-Process -FilePath $File -ArgumentList $argLine -Verb RunAs -PassThru -Wait
    return $proc.ExitCode
}

# Runs an external program, streams output through the log, returns exit code.
function Invoke-Tool([string]$File, [string[]]$Arguments, [string]$WorkDir = $null, [hashtable]$Environment = @{}) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = ($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"{0}"' -f ($_ -replace '"', '\"') } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    if ($WorkDir) { $psi.WorkingDirectory = $WorkDir }
    foreach ($k in $Environment.Keys) { $psi.Environment[$k] = [string]$Environment[$k] }

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $null = $p.Start()
    $readers = @{ out = $p.StandardOutput; err = $p.StandardError }
    $pending = @{ out = $p.StandardOutput.ReadLineAsync(); err = $p.StandardError.ReadLineAsync() }
    while ($pending.Count -gt 0) {
        $keys = @($pending.Keys)
        $i = [Threading.Tasks.Task]::WaitAny([Threading.Tasks.Task[]]@($keys | ForEach-Object { $pending[$_] }))
        $k = $keys[$i]
        $line = $pending[$k].Result
        if ($null -eq $line) { $pending.Remove($k); continue }
        if ($line) { Write-Log $line 'raw' }
        $pending[$k] = $readers[$k].ReadLineAsync()
    }
    $p.WaitForExit()
    return $p.ExitCode
}

function Get-Captured([string]$File, [string[]]$Arguments, [string]$WorkDir = $null) {
    $out = & $File @Arguments 2>&1
    $code = $LASTEXITCODE
    return [pscustomobject]@{ Code = $code; Text = ($out | Out-String).Trim() }
}

function Get-Git([string]$Repo, [string[]]$Arguments) {
    return Get-Captured 'git' (@('-C', $Repo) + $Arguments)
}

function Format-Bytes([double]$Bytes) {
    if ($Bytes -ge 1GB) { return '{0:N1} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N0} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N0} KB' -f ($Bytes / 1KB) }
    return '{0:N0} B' -f $Bytes
}

function Get-FreeSpaceGiB([string]$Drive) {
    try {
        $d = New-Object System.IO.DriveInfo($Drive)
        return [math]::Round($d.AvailableFreeSpace / 1GB, 1)
    } catch { return -1 }
}

function Get-CommitGiB {
    $free = 0.0
    $limit = 0.0
    $c = Get-Counter '\Memory\Committed Bytes', '\Memory\Commit Limit' -ErrorAction SilentlyContinue
    if ($c) {
        foreach ($s in $c.CounterSamples) {
            if ($s.Path -like '*Commit Limit*') { $limit = $s.CookedValue / 1GB }
            elseif ($s.Path -like '*Committed Bytes*') { $free = $s.CookedValue / 1GB }
        }
    }
    return [pscustomobject]@{ Free = [math]::Round($limit - $free, 1); Limit = [math]::Round($limit, 1); Used = [math]::Round($free, 1) }
}

function Get-Gpu {
    $smi = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
    if (-not $smi) { return $null }
    $q = & $smi.Source --query-gpu=name,driver_version,memory.total,memory.used,memory.free,temperature.gpu,utilization.gpu --format=csv,noheader,nounits 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $q) { return $null }
    $p = ($q | Select-Object -First 1) -split ',\s*'
    if ($p.Count -lt 7) { return $null }
    return [pscustomobject]@{
        Name = $p[0]; Driver = $p[1]
        TotalMiB = [int]$p[2]; UsedMiB = [int]$p[3]; FreeMiB = [int]$p[4]
        TempC = [int]$p[5]; Util = [int]$p[6]
    }
}

function ConvertTo-Version([string]$Text) {
    try { return [version]($Text -replace '[^0-9\.]', '') } catch { return $null }
}

function Write-Json([string]$Path, $Object) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $Object | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Path -Encoding utf8
}

function Get-MachineProfile {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $cs = Get-CimInstance Win32_ComputerSystem
    $gpu = Get-Gpu
    return [pscustomobject]@{
        Cpu = $cpu.Name.Trim(); Cores = $cpu.NumberOfCores; Threads = $cpu.NumberOfLogicalProcessors
        RamGiB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        Gpu = if ($gpu) { $gpu.Name } else { (Get-CimInstance Win32_VideoController | Select-Object -First 1).Name }
        Driver = if ($gpu) { $gpu.Driver } else { $null }
        VramMiB = if ($gpu) { $gpu.TotalMiB } else { $null }
        Os = (Get-CimInstance Win32_OperatingSystem).Caption
        Build = (Get-CimInstance Win32_OperatingSystem).BuildNumber
    }
}
