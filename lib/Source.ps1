# Source registry: clone at a reviewed pin, verify, patch, build, install.
# Every command re-verifies the checked-out commit so a stale or moved tree
# cannot be mistaken for the reviewed code. ASCII only.

function Get-SourceConfig([string]$Name) {
    $t = Get-Toolkit
    $s = $t.sources.$Name
    if (-not $s) { throw "unknown source '$Name'; known: $($t.sources.PSObject.Properties.Name -join ', ')" }
    return $s
}

function Get-SourceDir([string]$Name) {
    return Join-Path (Get-Path2 'src') $Name
}

function Get-PinFile([string]$Name) {
    # One place for a source's pin receipt, tracked by git: state\pins\<name>.json.
    # `ezbg status` reads it and says when the pin was last verified against the tree.
    return Join-Path (Join-Path (Join-Path $script:ToolRoot 'state') 'pins') ("{0}.json" -f $Name)
}

function Get-Pin([string]$Name) {
    $s = Get-SourceConfig $Name
    return [pscustomobject]@{ Url = $s.url; Pin = $s.pin }
}

function Test-RepoPresent([string]$Name) {
    $dir = Get-SourceDir $Name
    return (Test-Path -LiteralPath (Join-Path $dir '.git'))
}

function Invoke-Sync([string]$Name, [switch]$Latest, [switch]$Clean) {
    $cfg = Get-SourceConfig $Name
    $dir = Get-SourceDir $Name
    Initialize-Dirs | Out-Null

    if (-not (Test-RepoPresent $Name)) {
        if (Test-Path -LiteralPath $dir) {
            Write-Log "removing incomplete tree $dir" 'warn'
            Remove-Item -LiteralPath $dir -Recurse -Force
        }
        Write-Log "cloning $($cfg.url) -> $dir" 'head'
        $code = Invoke-Tool 'git' @('clone', '--no-single-branch', $cfg.url, $dir)
        if ($code -ne 0) { throw "clone failed for $Name ($code)" }
    } else {
        $remote = (Get-Git $dir @('remote', 'get-url', 'origin')).Text
        if ($remote -and $remote -ne $cfg.url) {
            Write-Log "remote mismatch: $remote (expected $($cfg.url)); rewriting" 'warn'
            $null = Get-Git $dir @('remote', 'set-url', 'origin', $cfg.url)
        }
    }

    Write-Log 'fetching' 'head'
    # One fetch, with its exit code kept: the same fetch ran twice per repo.
    $fetch = Get-Git $dir @('fetch', '--all', '--prune', '--tags', '--force')
    if ($fetch.Code -ne 0) { Write-Log 'fetch failed; continuing with what is on disk' 'warn' }

    $pin = $cfg.pin
    if ($Latest) {
        $branch = $cfg.branch
        $resolved = (Get-Git $dir @('rev-parse', "origin/$branch")).Text
        if (-not $resolved) { throw "cannot resolve origin/$branch for $Name" }
        $pin = $resolved
        $t = Get-Toolkit
        $t.sources.$Name.pin = $pin
        $json = $t | ConvertTo-Json -Depth 8
        Set-Content -LiteralPath (Join-Path $script:ToolRoot 'toolkit.json') -Value $json -Encoding utf8
        Write-Log "pin moved to latest origin/$($cfg.branch): $pin" 'ok'
    }

    $exists = (Get-Git $dir @('cat-file', '-e', "$pin^{commit}")).Code -eq 0
    if (-not $exists) { throw "pin $pin not in $Name; run: ezbg sync $Name -Latest" }

    Write-Log "checking out $pin" 'head'
    $null = Get-Git $dir @('reset', '--hard')
    # Files our patches added last time are untracked and survive a reset;
    # left there, the patch that creates them would refuse to apply.
    $null = Get-Git $dir @('clean', '-fdq')
    $code = (Get-Git $dir @('checkout', '--detach', '--force', $pin)).Code
    if ($code -ne 0) { throw "checkout of $pin failed" }
    if ($Clean) {
        $null = Get-Git $dir @('clean', '-fdx')
        Write-Log 'tree cleaned (-Clean)' 'warn'
    }

    $head = (Get-Git $dir @('rev-parse', 'HEAD')).Text
    if ($head -ne $pin) { throw "HEAD $head does not equal pin $pin" }
    $when = (Get-Git $dir @('log', '-1', '--format=%cI %s')).Text
    Write-Log "$Name at $head : $when" 'ok'

    Write-Json (Get-PinFile $Name) ([pscustomobject]@{
        source = $Name; url = $cfg.url; pin = $pin; head = $head; verified_at = (Get-Date).ToUniversalTime().ToString('o')
    })
    return $head
}

function Assert-Pin([string]$Name) {
    $cfg = Get-SourceConfig $Name
    $dir = Get-SourceDir $Name
    if (-not (Test-RepoPresent $Name)) { throw "$Name is not synced; run: ezbg sync $Name" }
    $head = (Get-Git $dir @('rev-parse', 'HEAD')).Text
    if ($head -ne $cfg.pin) {
        throw "$Name is at $head but the reviewed pin is $($cfg.pin); run: ezbg sync $Name (or -Latest to move the pin)"
    }
    # A moved HEAD is refused above. A dirty tree (uncommitted local changes) is warned
    # about and the build goes on: EZBG's own patches are applied to this tree by
    # `build`, so dirty is its normal state between a build and the next sync. The
    # warning names the files so an unknown change is seen.
    $dirty = (Get-Git $dir @('status', '--porcelain')).Text
    if ($dirty) {
        $lines = @(($dirty -split "`n") | Where-Object { $_.Trim() })
        $shown = ($lines | Select-Object -First 3) -join '; '
        if ($lines.Count -gt 3) { $shown += "; and $($lines.Count - 3) more" }
        Write-Log ('{0} has local changes ({1}): {2}' -f $Name, $lines.Count, $shown) 'warn'
    }
    return $head
}

function Get-PatchDir([string]$Name) {
    return Join-Path (Join-Path $script:ToolRoot 'patches') $Name
}

function Invoke-Patch([string]$Name) {
    $dir = Get-SourceDir $Name
    $pdir = Get-PatchDir $Name
    if (-not (Test-Path -LiteralPath $pdir)) { Write-Log "no patches for $Name" 'info'; return 0 }
    $patches = @(Get-ChildItem -LiteralPath $pdir -Filter '*.patch' | Sort-Object Name)
    if (-not $patches.Count) { Write-Log "no patch files for $Name" 'info'; return 0 }
    $applied = 0
    foreach ($p in $patches) {
        $check = (Get-Git $dir @('apply', '--check', '--3way', $p.FullName)).Code
        if ($check -eq 0) {
            $code = (Get-Git $dir @('apply', '--3way', $p.FullName)).Code
            if ($code -ne 0) { throw "patch failed: $($p.Name)" }
            Write-Log "applied $($p.Name)" 'ok'
            $applied++
        } else {
            $rev = (Get-Git $dir @('apply', '--reverse', '--check', '--3way', $p.FullName)).Code
            if ($rev -eq 0) { Write-Log "already applied: $($p.Name)" 'info' }
            else { throw "patch does not apply cleanly: $($p.Name); refresh it" }
        }
    }
    return $applied
}

function Get-CargoTarget([string]$Name) {
    return Join-Path (Get-Path2 'cargo_target') $Name
}

function Invoke-Build([string]$Name, [ValidateSet('release', 'diag')][string]$Profile = 'release') {
    Assert-Pin $Name | Out-Null
    $null = Invoke-Patch $Name
    $dir = Get-SourceDir $Name
    $cfg = Get-SourceConfig $Name
    $target = Get-CargoTarget $Name
    $env:CARGO_TARGET_DIR = $target
    $env:CARGO_TERM_COLOR = 'never'
    # A standalone GNU Rust earlier on PATH would ignore rust-toolchain.toml and
    # need dlltool. The rustup shims honour the repo's pinned toolchain.
    $shims = Join-Path ($env:CARGO_HOME ?? (Join-Path $env:USERPROFILE '.cargo')) 'bin'
    if (-not (Test-Path -LiteralPath (Join-Path $shims 'cargo.exe'))) {
        $shims = Join-Path $env:USERPROFILE '.cargo\bin'
    }
    $toolPath = if (Test-Path -LiteralPath (Join-Path $shims 'cargo.exe')) { "$shims;$env:PATH" } else { $env:PATH }
    if ($toolPath -ne $env:PATH) { Write-Log "using rustup shims from $shims" 'info' }

    $cargoArgs = @('build', '--locked')
    if ($Profile -eq 'release') { $cargoArgs += '--release' } else { $cargoArgs += @('--profile', 'diag', '--features', 'diagnostics') }
    if ($cfg.package) { $cargoArgs += @('-p', $cfg.package) }
    $channel = $null

    # Make sure the toolchain the repo pins is complete before cargo triggers
    # an on-demand install mid-build (two rustup processes collided before).
    $toolchainFile = Join-Path $dir 'rust-toolchain.toml'
    if (Test-Path -LiteralPath $toolchainFile) {
        $channel = ((Select-String -Path $toolchainFile -Pattern '^\s*channel\s*=\s*"([^"]+)"').Matches | Select-Object -First 1).Groups[1].Value
        if ($channel) {
            $rustup = Join-Path $shims 'rustup.exe'
            if (Test-Path -LiteralPath $rustup) {
                Write-Log "ensuring toolchain $channel" 'info'
                $toolchainArgs = @('toolchain', 'install', $channel, '--profile', 'minimal', '--target', 'x86_64-pc-windows-msvc', '--target', 'x86_64-unknown-linux-gnu', '--no-self-update')
                # Twice: a second pass finishes what a first left half extracted
                # and is a no-op when it did not (a cargo-triggered install
                # inside the build collided with it and broke the toolchain).
                $null = Invoke-Tool $rustup $toolchainArgs
                $null = Invoke-Tool $rustup $toolchainArgs
            }
        }
    }

    Write-Head "build $Name ($Profile)"
    Write-Log ("cargo " + ($cargoArgs -join ' ')) 'head'
    Write-Log "CARGO_TARGET_DIR=$target" 'info'
    $started = Get-Date
    $buildEnv = @{ PATH = $toolPath }
    if ($channel) { $buildEnv['RUSTUP_TOOLCHAIN'] = $channel }
    # Compiler optimization of the runtime itself (toolkit.json build.optimize).
    # The runtime is CPU-bound in its own list translation, so whole-program
    # optimization pays: 'lto' = fat LTO + one codegen unit (portable),
    # 'native' = that + code for this machine's CPU only (do not share that
    # exe), 'off' = the source's own settings. Applies to diag too (it
    # inherits release).
    $opt = (Get-Toolkit).PSObject.Properties['build'] ? [string](Get-Toolkit).build.optimize : 'off'
    if ($opt -in 'lto', 'native') {
        $buildEnv['CARGO_PROFILE_RELEASE_LTO'] = 'fat'
        $buildEnv['CARGO_PROFILE_RELEASE_CODEGEN_UNITS'] = '1'
        if ($opt -eq 'native') { $buildEnv['RUSTFLAGS'] = '-C target-cpu=native' }
        Write-Log "build.optimize=${opt}: fat LTO, 1 codegen unit$(if ($opt -eq 'native') { ', target-cpu=native' }) (slower build, faster runtime)" 'info'
    }
    # By full path: a bare name is resolved on the caller's PATH, where another
    # Rust (a standalone GNU one) can sit in front of the shims and ignore the
    # repo's pinned toolchain.
    $cargo = Join-Path $shims 'cargo.exe'
    $code = Invoke-Tool $cargo $cargoArgs -WorkDir $dir -Environment $buildEnv
    $mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
    if ($code -ne 0) { throw "build failed ($code) after $mins min; see $script:LogFile" }
    Write-Log "build ok in $mins min" 'ok'

    $exe = Get-ExePath $Name $Profile
    if (-not (Test-Path -LiteralPath $exe)) { throw "build produced no $exe" }
    $hash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
    $builds = Join-Path (Join-Path $script:ToolRoot 'state') 'builds'
    if (-not (Test-Path -LiteralPath $builds)) { New-Item -ItemType Directory -Path $builds -Force | Out-Null }
    $stamp = (Get-Git $dir @('rev-parse', '--short', 'HEAD')).Text
    $copy = Join-Path $builds ("{0}-{1}-{2}.exe" -f $Name, $stamp, $Profile)
    Copy-Item -LiteralPath $exe -Destination $copy -Force
    Write-Json (Join-Path $builds ("{0}-{1}-{2}.json" -f $Name, $stamp, $Profile)) ([pscustomobject]@{
        source = $Name; head = (Get-Git $dir @('rev-parse', 'HEAD')).Text; profile = $Profile; sha256 = $hash
        built_at = (Get-Date).ToUniversalTime().ToString('o'); exe = $copy
    })
    Write-Log "installed $copy ($($hash.Substring(0,16)))" 'ok'
    return [pscustomobject]@{ Exe = $copy; Sha256 = $hash }
}

function Get-ExePath([string]$Name, [string]$Profile = 'release') {
    $cfg = Get-SourceConfig $Name
    $rel = if ($Profile -eq 'diag' -and $cfg.diag_exe) { $cfg.diag_exe } elseif ($cfg.exe) { $cfg.exe } else { throw "source $Name has no exe path" }
    # CARGO_TARGET_DIR is the target dir itself, so the leading `target/` is
    # not repeated.
    $rel = $rel -replace '^target/', '' -replace '/', '\'
    return Join-Path (Get-CargoTarget $Name) $rel
}

function Get-KnownBuild([string]$Name, [string]$Profile = 'release') {
    $builds = Join-Path (Join-Path $script:ToolRoot 'state') 'builds'
    if (-not (Test-Path -LiteralPath $builds)) { return $null }
    $pin = (Get-SourceConfig $Name).pin
    $all = @(Get-ChildItem -LiteralPath $builds -Filter "$Name-*-$Profile.exe" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    $found = $null
    foreach ($b in $all) {
        $meta = [IO.Path]::ChangeExtension($b.FullName, '.json')
        if (-not (Test-Path -LiteralPath $meta)) { continue }
        $m = Get-Content -LiteralPath $meta -Raw | ConvertFrom-Json
        $o = [pscustomobject]@{ Exe = $b.FullName; Sha256 = $m.sha256; Head = $m.head; BuiltAt = $m.built_at; AtPin = ($m.head -eq $pin) }
        if ($o.AtPin) { return $o }
        if (-not $found) { $found = $o }
    }
    return $found
}

# The exe a run, prepare or warm uses: the installed build of the pin if there
# is one, else the cargo output. Sources that need diagnostics always get diag.
function Resolve-RunExe([string]$Name, [switch]$Diag) {
    $cfg = Get-SourceConfig $Name
    $useDiag = $Diag -or ($cfg.PSObject.Properties['requires_diag'] -and $cfg.requires_diag)
    $prof = if ($useDiag) { 'diag' } else { 'release' }
    $known = Get-KnownBuild $Name $prof
    if ($known) {
        if (-not $known.AtPin) { Write-Log ("installed {0} build is of {1}, not the pin {2}; run: ezbg build {0}" -f $Name, $known.Head.Substring(0, 7), $cfg.pin.Substring(0, 7)) 'warn' }
        return [pscustomobject]@{ Exe = $known.Exe; Profile = $prof; Head = $known.Head }
    }
    $exe = Get-ExePath $Name $prof
    if (-not (Test-Path -LiteralPath $exe)) { throw "no $prof build for $Name; run: ezbg build $Name" }
    return [pscustomobject]@{ Exe = $exe; Profile = $prof; Head = $null }
}

function Invoke-SyncAll([switch]$Latest, [switch]$Clean) {
    $t = Get-Toolkit
    foreach ($name in $t.sources.PSObject.Properties.Name) {
        try { Invoke-Sync $name -Latest:$Latest -Clean:$Clean }
        catch { Write-Log "$name : $($_.Exception.Message)" 'error' }
    }
}
