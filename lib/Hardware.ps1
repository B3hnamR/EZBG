# Machine gates for this PC (RTX 3080 10 GB, 32 GB RAM). Checks are read-only;
# only `ezbg fix` writes anything (registry, pagefile, Defender, power plan).
# ASCII only.

$script:GameRequired = @(
    'game_scarlett_master.exe',
    'XboxBvhBuilder.dll',
    'Bink2Scarlett.dll',
    'amd_fidelityfx_upscaler_xbox.dll',
    'MicrosoftGame.config',
    'shaders.rpf',
    'data.rpf',
    'levels.rpf'
)

function New-Gate([string]$Id, [string]$Title, [string]$State, [string]$Detail, [string]$FixHint) {
    return [pscustomobject]@{ Id = $Id; Title = $Title; State = $State; Detail = $Detail; Fix = $FixHint }
}

function Test-GameDir([string]$Dir) {
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir)) {
        return New-Gate 'game-dir' 'Game directory' 'bad' "not found: $Dir" 'set paths.game_dir in toolkit.json'
    }
    $missing = @()
    foreach ($f in $script:GameRequired) {
        if (-not (Test-Path -LiteralPath (Join-Path $Dir $f))) { $missing += $f }
    }
    if ($missing.Count) {
        return New-Gate 'game-files' 'Game files' 'bad' ("missing: " + ($missing -join ', ')) 'point paths.game_dir at the complete dump'
    }
    $exe = Get-Item -LiteralPath (Join-Path $Dir 'game_scarlett_master.exe')
    $mb = [math]::Round($exe.Length / 1MB, 1)
    return New-Gate 'game-files' 'Game files' 'ok' ("all present; exe {0} MB, sha256 {1}" -f $mb, (Get-FileHash -LiteralPath $exe.FullName -Algorithm SHA256).Hash.Substring(0, 16)) $null
}

function Test-Gates {
    $t = Get-Toolkit
    $gates = @()

    $gates += Test-GameDir (Get-Path2 'game_dir')

    $gpu = Get-Gpu
    if (-not $gpu) {
        $gates += New-Gate 'gpu' 'GPU' 'warn' 'nvidia-smi unavailable' 'install the NVIDIA driver'
    } else {
        $need = [int]$t.thresholds.vram_free_mib_min
        if ($gpu.FreeMiB -lt $need) {
            $gates += New-Gate 'vram' 'Free VRAM' 'warn' ("{0} MiB free of {1} MiB (need {2})" -f $gpu.FreeMiB, $gpu.TotalMiB, $need) 'close other GPU apps'
        } else {
            $gates += New-Gate 'vram' 'Free VRAM' 'ok' ("{0} MiB free of {1} MiB" -f $gpu.FreeMiB, $gpu.TotalMiB) $null
        }
        $minDriver = ConvertTo-Version $t.thresholds.driver_min
        $haveDriver = ConvertTo-Version $gpu.Driver
        if ($haveDriver -and $minDriver -and $haveDriver -lt $minDriver) {
            $gates += New-Gate 'driver' 'GPU driver' 'warn' ("{0}, older than {1}" -f $gpu.Driver, $t.thresholds.driver_min) 'update the driver'
        } else {
            $gates += New-Gate 'driver' 'GPU driver' 'ok' $gpu.Driver $null
        }
        if ($gpu.TempC -ge 83) {
            $gates += New-Gate 'gpu-temp' 'GPU temperature' 'warn' ("{0} C" -f $gpu.TempC) 'check fans and airflow'
        }
    }

    $commit = Get-CommitGiB
    $needCommit = [double]$t.thresholds.commit_free_gib_min
    if ($commit.Free -lt $needCommit) {
        $gates += New-Gate 'commit' 'Commit headroom' 'bad' ("{0} GiB free of {1} GiB limit (need {2})" -f $commit.Free, $commit.Limit, $needCommit) 'ezbg fix -Pagefile, then close apps'
    } else {
        $gates += New-Gate 'commit' 'Commit headroom' 'ok' ("{0} GiB free of {1} GiB" -f $commit.Free, $commit.Limit) $null
    }

    $pf = Get-CimInstance Win32_PageFileSetting -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'D:*' }
    $pfGiB = if ($pf) { [math]::Round($pf.MaximumSize / 1024, 1) } else { 0 }
    $pfLive = Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'D:*' }
    $bl = Get-BitLockerState 'D:'
    if ($pfGiB -lt [double]$t.thresholds.pagefile_d_gib_min) {
        $gates += New-Gate 'pagefile' 'Pagefile' 'warn' ("{0} GiB max (want {1})" -f $pfGiB, $t.thresholds.pagefile_d_gib_min) 'ezbg fix -Pagefile'
    } elseif (-not $pfLive -and $bl.Encrypted) {
        $gates += New-Gate 'pagefile' 'Pagefile' 'bad' ("D: pagefile set ({0} GiB max) but not active: D: is BitLocker-encrypted ({1}), Windows skips pagefiles on it at boot" -f $pfGiB, $bl.Text) 'admin: manage-bde -off D:, wait for 0% encrypted, reboot'
    } elseif (-not $pfLive) {
        $gates += New-Gate 'pagefile' 'Pagefile' 'warn' ("D: pagefile set ({0} GiB max) but not active yet" -f $pfGiB) 'reboot (a full restart, not shut down with Fast Startup)'
    } else {
        $gates += New-Gate 'pagefile' 'Pagefile' 'ok' ("{0} GiB max" -f $pfGiB) $null
    }

    $fs = Get-FreeSpaceGiB (Split-Path -Qualifier (Get-Path2 'work'))
    if ($fs -lt [double]$t.thresholds.disk_free_gib_min) {
        $gates += New-Gate 'disk' 'Free disk' 'bad' ("{0} GiB free" -f $fs) 'free space on the work drive'
    } else {
        $gates += New-Gate 'disk' 'Free disk' 'ok' ("{0} GiB free" -f $fs) $null
    }

    $gfx = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue
    $reg = { param($o, $n) $x = $o.PSObject.Properties[$n]; if ($x) { $x.Value } else { $null } }
    $tdrLevel = & $reg $gfx 'TdrLevel'
    $tdrDelay = & $reg $gfx 'TdrDelay'
    if ($null -ne $tdrLevel -and $tdrLevel -ne 3) {
        $gates += New-Gate 'tdr-level' 'TDR level' 'warn' ("{0} (freeze or bugcheck instead of recovery)" -f $tdrLevel) 'ezbg fix -Tdr'
    }
    # A TDR delay under the threshold is a stop, not a warning: at the Windows default
    # of 2 s the first long shader compile or first scene transition ends the run with
    # a device-lost, which is exactly what this gate exists to prevent. The fix is one
    # command (ezbg fix -Tdr, admin).
    if ($null -eq $tdrDelay -or $tdrDelay -lt [int]$t.thresholds.tdr_delay_min) {
        $gates += New-Gate 'tdr-delay' 'TDR delay' 'bad' ("{0} s (want {1} s)" -f ($tdrDelay ?? 'default 2'), $t.thresholds.tdr_delay_min) 'ezbg fix -Tdr (needs admin)'
    } else {
        $gates += New-Gate 'tdr-delay' 'TDR delay' 'ok' ("{0} s" -f $tdrDelay) $null
    }

    $def = Get-Service WinDefend -ErrorAction SilentlyContinue
    $defOn = $def -and $def.Status -eq 'Running'
    if ($def -and -not $defOn) {
        $gates += New-Gate 'defender' 'Defender service' 'info' ("{0}/{1}: no scanning, nothing to exclude" -f $def.Status, $def.StartType) 'ezbg fix -Defender, or turn it on in Windows Security'
    }

    $paths = @(
        (Join-Path (Get-Path2 'game_dir') 'game_scarlett_master.exe'),
        (Get-Path2 'cache'),
        (Get-Path2 'src')
    )
    $excluded = @()
    try {
        $prefs = Get-MpPreference -ErrorAction Stop
        $excluded = @($prefs.ExclusionPath)
    } catch { }
    $unsigned = @($paths | Where-Object { $_ -and -not ($excluded | Where-Object { $p = $_; Test-Path -LiteralPath $p; $_ -and (Test-Path -LiteralPath $_) -and ($_ -ieq $p -or $p.StartsWith($_)) }) })
    if (-not $defOn) {
        $gates += New-Gate 'exclusions' 'Defender exclusions' 'info' 'service off' $null
    } elseif ($excluded.Count -eq 0) {
        $gates += New-Gate 'exclusions' 'Defender exclusions' 'warn' 'cannot read or none set' 'ezbg fix -Defender'
    } else {
        $missingEx = @($paths | Where-Object { $p = $_; -not ($excluded | Where-Object { $e = $_; $e -and ($p -ieq $e -or $p.StartsWith($e)) }) })
        if ($missingEx.Count) {
            $gates += New-Gate 'exclusions' 'Defender exclusions' 'warn' ("{0} path(s) not excluded" -f $missingEx.Count) 'ezbg fix -Defender'
        } else {
            $gates += New-Gate 'exclusions' 'Defender exclusions' 'ok' 'game, cache and source are excluded' $null
        }
    }

    $power = (& powercfg /getactivescheme) -join ' '
    if ($power -match 'High performance' -or $power -match 'Ultimate') {
        $gates += New-Gate 'power' 'Power plan' 'ok' 'high performance' $null
    } else {
        $gates += New-Gate 'power' 'Power plan' 'warn' $power 'ezbg fix -Power'
    }

    $longPaths = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name LongPathsEnabled -ErrorAction SilentlyContinue).LongPathsEnabled
    if ($longPaths -ne 1) {
        $gates += New-Gate 'longpaths' 'Long paths' 'warn' 'disabled (cargo dependency builds fail on deep paths)' 'ezbg fix -LongPaths'
    } else {
        $gates += New-Gate 'longpaths' 'Long paths' 'ok' 'enabled' $null
    }

    # rustup's shim by full path: a bare `cargo` on PATH can be the standalone
    # GNU toolchain, which is not what builds run. Asked from the source tree,
    # where rust-toolchain.toml pins the channel. CARGO_HOME first, as lib\Source.ps1.
    $shims = @(@(Join-Path ($env:CARGO_HOME ?? (Join-Path $env:USERPROFILE '.cargo')) 'bin\cargo.exe') | Where-Object { Test-Path -LiteralPath $_ })
    $cargo = if ($shims) { Get-Item $shims[0] } else { Get-Command 'cargo.exe' -ErrorAction SilentlyContinue }
    if (-not $cargo) {
        $gates += New-Gate 'rust' 'Rust toolchain' 'bad' 'cargo not on PATH' 'winget install Rustlang.Rustup -e'
    } else {
        $tree = Get-ChildItem (Get-Path2 'src') -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'rust-toolchain.toml') } | Select-Object -First 1
        $here = Get-Location
        try { if ($tree) { Push-Location $tree.FullName }; $v = (& $cargo.FullName --version) -join ' ' } finally { if ($tree) { Pop-Location } }
        $rustup = Join-Path (Split-Path (Split-Path $cargo.FullName -Parent) -Parent) 'bin\rustup.exe'
        $gnu = if (Test-Path -LiteralPath $rustup) { & $rustup toolchain list 2>$null | Where-Object { $_ -match 'gnu' } } else { $null }
        $hint = if ($gnu) { "the $gnu toolchain is installed too; builds use the msvc one (rust-toolchain.toml)" } else { $null }
        $gates += New-Gate 'rust' 'Rust toolchain' 'ok' $v $hint
    }

    $msvc = Get-ChildItem 'C:\Program Files (x86)\Microsoft Visual Studio\2022' -Directory -ErrorAction SilentlyContinue
    if (-not $msvc) {
        $gates += New-Gate 'msvc' 'MSVC' 'bad' 'no Visual Studio 2022 build tools' 'install Desktop development with C++'
    } else {
        $gates += New-Gate 'msvc' 'MSVC' 'ok' 'present' $null
    }

    # The DXIL validator: EZBG's fetched release (scripts\get-dxc.ps1, 1.8+) first,
    # else the newest Windows SDK (1.7.2308 since May 2024).
    $dxcDir = Join-Path (Get-Path2 'work') 'sdk\dxc'
    $dxc = $null; $dxil = $null; $dxcFrom = 'Windows SDK'
    if (Test-Path -LiteralPath $dxcDir) {
        $v = Get-ChildItem $dxcDir -Directory | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
        if ($v -and (Test-Path -LiteralPath (Join-Path $v.FullName 'dxil.dll'))) {
            $dxc = Get-Item (Join-Path $v.FullName 'dxc.exe'); $dxil = Get-Item (Join-Path $v.FullName 'dxil.dll'); $dxcFrom = "EZBG sdk\dxc\$($v.Name)"
        }
    }
    if (-not $dxil) {
        $dxc = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\dxc.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        $dxil = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\dxil.dll' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    }
    if (-not $dxc -or -not $dxil) {
        $gates += New-Gate 'dxc' 'DXC / DXIL validator' 'warn' 'not found' 'ezbg tools: DXC 1.8 (scripts\get-dxc.ps1) or install a Windows SDK'
    } else {
        $dv = $dxil.VersionInfo.FileVersion
        $major = [int]($dv.Split('.')[1])
        $gates += (New-Gate 'dxc' 'DXC / DXIL validator' $(if ($major -ge 8) { 'ok' } else { 'warn' }) ("validator $dv ($dxcFrom)") $(if ($major -ge 8) { $null } else { 'run scripts\get-dxc.ps1 for 1.8+' }))
    }

    if (Test-Admin) {
        $gates += New-Gate 'admin' 'Elevation' 'ok' 'administrator (driver shader cache lives elsewhere)' $null
    } else {
        $gates += New-Gate 'admin' 'Elevation' 'ok' 'normal user (preferred for the driver shader cache)' $null
    }

    $running = Get-Process -Name 'victory','anyxboxx' -ErrorAction SilentlyContinue
    if ($running) {
        $gates += New-Gate 'running' 'Another runtime' 'warn' (($running | ForEach-Object { "$($_.ProcessName)#$($_.Id)" }) -join ', ') 'one run at a time: close it'
    }

    return $gates
}

function Test-Preflight([switch]$Quiet) {
    $gates = @(Test-Gates)
    if (-not $Quiet) {
        Write-Head 'preflight'
        foreach ($g in $gates) {
            $tag = switch ($g.State) { 'ok' { 'ok  ' } 'warn' { 'warn' } 'info' { 'note' } default { 'FAIL' } }
            $level = switch ($g.State) { 'ok' { 'ok' } 'warn' { 'warn' } 'info' { 'info' } default { 'error' } }
            Write-Log ("{0} {1}: {2}{3}" -f $tag, $g.Title, $g.Detail, $(if ($g.Fix -and $g.State -ne 'ok') { " -> $($g.Fix)" } else { '' })) $level
        }
    }
    $bad = @($gates | Where-Object State -eq 'bad')
    $warn = @($gates | Where-Object State -eq 'warn')
    return [pscustomobject]@{ Gates = $gates; Bad = $bad.Count; Warn = $warn.Count; Ok = ($bad.Count -eq 0) }
}

function Set-PagefileFix {
    if (-not (Test-Admin)) { throw 'pagefile changes need administrator' }
    $t = Get-Toolkit
    $maxMb = [int]([double]$t.thresholds.pagefile_d_gib_min * 2048)
    $cs = Get-CimInstance Win32_ComputerSystem
    if ($cs.AutomaticManagedPagefile) {
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false }
        Write-Log 'automatic pagefile management disabled' 'ok'
    }
    $existing = Get-CimInstance Win32_PageFileSetting -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'D:*' }
    if ($existing) {
        Set-CimInstance -InputObject $existing -Property @{ InitialSize = [int]($maxMb / 2); MaximumSize = $maxMb }
        Write-Log ("D: pagefile set to {0} MB initial / {1} MB max" -f ($maxMb / 2), $maxMb) 'ok'
    } else {
        New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = 'D:\pagefile.sys'; InitialSize = [int]($maxMb / 2); MaximumSize = $maxMb } | Out-Null
        Write-Log ("D: pagefile created, {0} MB initial / {1} MB max" -f ($maxMb / 2), $maxMb) 'ok'
    }
    $bl = Get-BitLockerState 'D:'
    if ($bl.Encrypted) {
        Write-Log ("D: is BitLocker-encrypted ({0}); Windows will not create the pagefile there at boot. Decrypt it first: manage-bde -off D:" -f $bl.Text) 'error'
        return
    }
    $live = Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'D:*' }
    if ($live) { Write-Log 'D: pagefile already active' 'ok'; return }
    $status = Add-PagefileNow 'D:\pagefile.sys' ([int64]($maxMb / 2) * 1MB) ([int64]$maxMb * 1MB)
    if ($status -eq 0) {
        $limit = (Get-CommitGiB).Limit
        Write-Log ("D: pagefile added now, no reboot needed: commit limit {0} GiB (Windows also creates it at every boot from the setting)" -f $limit) 'ok'
    } else {
        Write-Log ("could not add the pagefile while running (NTSTATUS 0x{0:X8}); a reboot (Restart, not Shut down) applies it" -f $status) 'warn'
    }
}

# NtCreatePagingFile: what Windows does at boot, done now (needs administrator).
function Add-PagefileNow([string]$Path, [int64]$MinBytes, [int64]$MaxBytes) {
    if (-not ('EzbgPagefile' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class EzbgPagefile {
    [StructLayout(LayoutKind.Sequential)]
    public struct UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
    [DllImport("ntdll.dll")] static extern int RtlAdjustPrivilege(int privilege, bool enable, bool currentThread, out bool wasEnabled);
    [DllImport("ntdll.dll")] static extern int NtCreatePagingFile(ref UNICODE_STRING name, ref long minSize, ref long maxSize, uint priority);
    public static int Create(string path, long minBytes, long maxBytes) {
        bool was;
        int p = RtlAdjustPrivilege(15, true, false, out was);
        if (p != 0) return p;
        var s = new UNICODE_STRING();
        s.Buffer = Marshal.StringToHGlobalUni(path);
        s.Length = (ushort)(path.Length * 2);
        s.MaximumLength = (ushort)(s.Length + 2);
        try { return NtCreatePagingFile(ref s, ref minBytes, ref maxBytes, 0); }
        finally { Marshal.FreeHGlobal(s.Buffer); }
    }
}
'@
    }
    return [EzbgPagefile]::Create('\??\' + $Path, $MinBytes, $MaxBytes)
}

function Get-BitLockerState([string]$Drive) {
    $names = @{ 1 = 'on'; 2 = 'off'; 8 = 'encrypted, protection off' }
    $v = $null
    try {
        $sh = New-Object -ComObject Shell.Application
        $v = $sh.NameSpace($Drive).Self.ExtendedProperty('System.Volume.BitLockerProtection')
    } catch { }
    if ($null -eq $v) { return [pscustomobject]@{ Value = $null; Encrypted = $false; Text = 'unknown' } }
    $text = if ($names.ContainsKey([int]$v)) { $names[[int]$v] } else { "state $v" }
    return [pscustomobject]@{ Value = [int]$v; Encrypted = ([int]$v -notin 0, 2); Text = $text }
}

function Set-TdrFix {
    if (-not (Test-Admin)) { throw 'TDR changes need administrator' }
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    New-ItemProperty -Path $key -Name 'TdrLevel' -Value 3 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $key -Name 'TdrDelay' -Value 60 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $key -Name 'TdrDdiDelay' -Value 60 -PropertyType DWord -Force | Out-Null
    Write-Log 'TdrLevel=3, TdrDelay=60, TdrDdiDelay=60 (reboot or driver restart to apply)' 'ok'
}

function Set-DefenderFix {
    if (-not (Test-Admin)) { throw 'Defender changes need administrator' }
    $svc = Get-Service WinDefend -ErrorAction SilentlyContinue
    if ($svc -and $svc.StartType -ne 'Automatic') {
        try { Set-Service WinDefend -StartupType Automatic -ErrorAction Stop; Write-Log 'WinDefend startup type -> Automatic' 'ok' }
        catch {
            & sc.exe config WinDefend start= auto | Out-Null
            Write-Log ("WinDefend start type via sc.exe (Set-Service: {0})" -f $_.Exception.Message) 'warn'
        }
    }
    if ($svc -and $svc.Status -ne 'Running') {
        try { Start-Service WinDefend; Write-Log 'WinDefend started' 'ok' }
        catch { Write-Log ("WinDefend did not start: {0}" -f $_.Exception.Message) 'warn' }
    }
    Start-Sleep -Seconds 2
    $now = Get-Service WinDefend -ErrorAction SilentlyContinue
    if (-not $now -or $now.Status -ne 'Running') {
        Write-Log 'Defender still off (tamper protection or a tweaked image): turn it on in Windows Security, then run ezbg fix -Defender again. Runs are unaffected while it is off.' 'warn'
        return
    }
    $paths = @(
        (Join-Path (Get-Path2 'game_dir') 'game_scarlett_master.exe'),
        (Get-Path2 'game_dir'),
        (Get-Path2 'cache'),
        (Get-Path2 'src'),
        (Get-Path2 'cargo_target')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    foreach ($p in $paths) {
        try { Add-MpPreference -ExclusionPath $p -ErrorAction Stop; Write-Log "excluded $p" 'ok' }
        catch { Write-Log ("could not exclude {0}: {1}" -f $p, $_.Exception.Message) 'warn' }
    }
}

function Set-PowerFix {
    $scheme = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    & powercfg /setactive $scheme | Out-Null
    Write-Log 'power plan -> High performance' 'ok'
}

function Set-LongPathsFix {
    if (-not (Test-Admin)) { throw 'long path change needs administrator' }
    New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'LongPathsEnabled' -Value 1 -PropertyType DWord -Force | Out-Null
    Write-Log 'LongPathsEnabled=1' 'ok'
}

function Invoke-Fix([switch]$Pagefile, [switch]$Tdr, [switch]$Defender, [switch]$Power, [switch]$LongPaths, [switch]$All) {
    if ($All) { $Pagefile = $true; $Tdr = $true; $Defender = $true; $Power = $true; $LongPaths = $true }
    if (-not ($Pagefile -or $Tdr -or $Defender -or $Power -or $LongPaths)) {
        Write-Log 'nothing asked; pass -All or a specific fix' 'warn'
        return
    }
    if (($Pagefile -or $Tdr -or $Defender -or $LongPaths) -and -not (Test-Admin)) {
        Write-Log 'elevating...' 'head'
        $args = @('-NoProfile', '-File', (Join-Path $script:ToolRoot 'ezbg.ps1'), 'fix')
        if ($Pagefile) { $args += '-Pagefile' }
        if ($Tdr) { $args += '-Tdr' }
        if ($Defender) { $args += '-Defender' }
        if ($Power) { $args += '-Power' }
        if ($LongPaths) { $args += '-LongPaths' }
        $code = Invoke-Elevated 'pwsh' $args
        Write-Log "elevated fix exited $code" $(if ($code -eq 0) { 'ok' } else { 'warn' })
        return
    }
    if ($Pagefile) { Set-PagefileFix }
    if ($Tdr) { Set-TdrFix }
    if ($Defender) { Set-DefenderFix }
    if ($Power) { Set-PowerFix }
    if ($LongPaths) { Set-LongPathsFix }
}
