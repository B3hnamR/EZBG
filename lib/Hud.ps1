# Starts and stops the EZBG HUD overlay (hud/hud.ps1) for a run.
# ASCII only.

$script:HudProcess = $null

function Get-HudArgs([hashtable]$Named, [switch]$Demo) {
    $hud = Join-Path (Join-Path $script:ToolRoot 'hud') 'hud.ps1'
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $hud)
    foreach ($k in $Named.Keys) { if ($null -ne $Named[$k] -and "$($Named[$k])" -ne '') { $list += "-$k"; $list += [string]$Named[$k] } }
    if ($Demo) { $list += '-Demo' }
    return ($list | ForEach-Object { if ($_ -match '[\s"]') { '"{0}"' -f ($_ -replace '"', '\"') } else { $_ } }) -join ' '
}

function Start-EzbgHud([string]$LogPath, [int]$GamePid, [string]$RunDir, [string]$Profile, [string]$Source) {
    if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $script:ToolRoot 'hud') 'hud.ps1'))) { Write-Log 'HUD script missing' 'warn'; return }
    $pwsh = (Get-Process -Id $PID).Path
    $argLine = Get-HudArgs @{ Log = $LogPath; GamePid = $GamePid; RunDir = $RunDir; Profile = $Profile; Source = $Source }
    $script:HudProcess = Start-Process -FilePath $pwsh -ArgumentList $argLine -PassThru -WindowStyle Hidden
    Write-Log ("HUD pid {0}: F9 corner, F10 hide, F11 detail, F12 shot" -f $script:HudProcess.Id) 'ok'
}

function Start-EzbgHudDemo([string]$Profile = 'mf', [string]$Source = 'megafork', [switch]$Detailed) {
    $pwsh = (Get-Process -Id $PID).Path
    $named = @{ Profile = $Profile; Source = $Source }
    $argLine = Get-HudArgs $named -Demo
    if ($Detailed) { $argLine += ' -Detailed' }
    $p = Start-Process -FilePath $pwsh -ArgumentList $argLine -PassThru -WindowStyle Hidden
    Write-Log ("HUD preview pid {0} with made-up numbers: F9 corner, F10 hide, F11 detail, F12 shot. Close it with: Stop-Process -Id {0}" -f $p.Id) 'ok'
    return $p
}

function Stop-EzbgHud {
    if ($script:HudProcess -and -not $script:HudProcess.HasExited) {
        Start-Sleep -Milliseconds 400
        try { $script:HudProcess.Kill() } catch { }
        Write-Log 'HUD closed' 'info'
    }
    $script:HudProcess = $null
}
