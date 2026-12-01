#!/usr/bin/env pwsh
# EZBG launcher (WPF). A window over ezbg.ps1: every button runs the same ezbg
# command a terminal would, in a console window of its own, so nothing here
# changes how a run is made. Choices are kept in state\launcher.json.
# Palette: Vice City at dusk (night purple, neon pink, sunset orange, ocean teal).
# ASCII only. Run with pwsh -STA (EZBG.cmd does).

param([switch]$Probe, [string]$Shot, [string]$Page = 'navPlay')   # -Probe: print state; -Shot <png>: render a page and exit (tests)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

$Root = Split-Path $PSScriptRoot -Parent
$Ezbg = Join-Path $Root 'ezbg.ps1'
$StateDir = Join-Path $Root 'state'
$Saved = Join-Path $StateDir 'launcher.json'
. (Join-Path $Root 'lib\Common.ps1')
. (Join-Path $Root 'lib\Profiles.ps1')

# ---- settings ---------------------------------------------------------------
# 'useMenu' off: the launcher writes victory-settings.txt anyway (it is the
# game's own store), but only its own keys; on, the F1 file also decides
# console/DLSS/FG for the run (one source of truth, like the upstream GUI).
$Defaults = [ordered]@{
    profile = 'vn'; console = 's'; resolution = ''; scale = ''; fps = '60'
    upscaler = 'game'; framegen = 'off'; hud = $true; mouse = $true; mnk = $false; controls = 'keyboard'; tearing = $true
    dscache = $true; portconst = $false; bench = 30; extra = ''
    earlyDepth = $true; noBack = $true; softViews = $true; texNoWait = $true; thin = $true
    dlssModel = ''; fgType = 'auto'; fgx = '0'; sRes = '720'; xRes = '1440'
    bvh = $false; ambient = '0.8'; shadowLift = '0'; useMenu = $false; mfgUnlocker = '0'
    picCon = 's'; picDlss = 'off'; picFps = '60'; amb = '0.8'; slift = '0'; fog = '1.5'
}
function Read-Settings {
    $s = [ordered]@{}; foreach ($k in $Defaults.Keys) { $s[$k] = $Defaults[$k] }
    if (Test-Path -LiteralPath $Saved) {
        try {
            $j = Get-Content -LiteralPath $Saved -Raw | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = $p.Value } }
        } catch { }
    }
    return $s
}
function Save-Settings($s) {
    if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    ([pscustomobject]$s) | ConvertTo-Json | Set-Content -LiteralPath $Saved -Encoding ascii
}

# ---- vendor files -------------------------------------------------------------
function Get-StreamlineDir {
    # Where scripts\get-upscalers.ps1 puts it. (A second folder, a path on its first
    # author's machine, used to be looked at after this one.)
    foreach ($d in @((Join-Path (Get-Path2 'work') 'sdk\streamline\bin\x64'))) {
        if ($d -and (Test-Path -LiteralPath (Join-Path $d 'sl.interposer.dll'))) { return $d }
    }
    return $null
}
function Get-FidelityFxDir {
    $d = Join-Path (Get-Path2 'work') 'sdk\fidelityfx'
    if (Test-Path -LiteralPath (Join-Path $d 'amd_fidelityfx_framegeneration_dx12.dll')) { return $d }
    return $null
}

# ---- the F1 menu's settings file ------------------------------------------------
# The game's F1 menu saves %LOCALAPPDATA%\victory\victory-settings.txt (or
# VICTORY_HOME); 'victory play' applies it over its own options at every start.
# The launcher writes the same file, so what you pick here and what you change
# in the game's F1 menu are one source of truth. Lines are NAME=value; the last
# one wins; an empty value unsets the switch (that is how the F1 menu saves OFF).
function Get-MenuFile {
    return (Join-Path $env:LOCALAPPDATA 'victory\victory-settings.txt')
}
function Read-MenuSettings {
    $m = [ordered]@{}
    if (Test-Path -LiteralPath (Get-MenuFile)) {
        foreach ($line in (Get-Content -LiteralPath (Get-MenuFile) -ErrorAction SilentlyContinue)) {
            if ($line -match '^\s*(VICTORY_[A-Z0-9_]+)\s*=(.*)$') { $m[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $m
}
function Save-MenuSettings([hashtable]$Menu) {
    # Only the keys we manage are rewritten; anything else the F1 menu saved
    # (pad keys, bindings) is kept as it is.
    $keep = [ordered]@{}
    foreach ($kv in (Read-MenuSettings).GetEnumerator()) { $keep[$kv.Key] = $kv.Value }
    foreach ($k in $Menu.Keys) { $keep[$k] = [string]$Menu[$k] }
    $text = "# Saved by the EZBG launcher; the F1 menu and victory play read the same file.`r`n"
    foreach ($k in $keep.Keys) { $text += "{0}={1}`r`n" -f $k, $keep[$k] }
    $dir = Split-Path (Get-MenuFile) -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Set-Content -LiteralPath (Get-MenuFile) -Value $text -Encoding ascii
}
function Reset-MenuSettings {
    if (Test-Path -LiteralPath (Get-MenuFile)) { Remove-Item -LiteralPath (Get-MenuFile) -Force }
}

# ---- what a choice turns into -------------------------------------------------
function Get-StateValue($s, [string]$name, $default) {
    if ($s -is [System.Collections.IDictionary]) {
        if ($s.Contains($name)) { return $s[$name] }
        return $default
    }
    $p = $s.PSObject.Properties[$name]
    if ($null -ne $p) { return $p.Value }
    return $default
}
function Get-EffectiveState($s, [hashtable]$Menu = $null) {
    $eff = [ordered]@{}
    if ($s -is [System.Collections.IDictionary]) { foreach ($k in $s.Keys) { $eff[$k] = $s[$k] } }
    else { foreach ($p in $s.PSObject.Properties) { $eff[$p.Name] = $p.Value } }
    if (-not (Get-StateValue $eff 'useMenu' $false)) { return $eff }
    if ($null -eq $Menu) { $Menu = Read-MenuSettings }
    if (-not $Menu.Count) { return $eff }
    if ($Menu.Contains('VICTORY_MENU_CONSOLE')) {
        if ($Menu['VICTORY_MENU_CONSOLE'] -eq 'series-x') { $eff['console'] = 'x' }
        elseif ($Menu['VICTORY_MENU_CONSOLE'] -eq 'series-s') { $eff['console'] = 's' }
    }
    if ($Menu.Contains('VICTORY_MENU_DLSS') -and $Menu['VICTORY_MENU_DLSS'] -in 'off', 'dlaa', 'quality', 'balanced', 'performance', 'ultraperformance') {
        $eff['upscaler'] = if ($Menu['VICTORY_MENU_DLSS'] -eq 'off') { 'game' } else { [string]$Menu['VICTORY_MENU_DLSS'] }
    }
    if ($Menu.Contains('VICTORY_MENU_FRAMEGEN')) {
        $fg = [string]$Menu['VICTORY_MENU_FRAMEGEN']
        if ($fg -eq '1') { $eff['fgx'] = '2' }
        elseif ($fg -match '^[02-6]$') { $eff['fgx'] = $fg }
    }
    if ($Menu.Contains('VICTORY_MENU_FG_TYPE') -and $Menu['VICTORY_MENU_FG_TYPE'] -in 'auto', 'dlss', 'fsr', 'fsr4') {
        $eff['fgType'] = [string]$Menu['VICTORY_MENU_FG_TYPE']
    }
    if ($Menu.Contains('VICTORY_MENU_FPS') -and $Menu['VICTORY_MENU_FPS'] -match '^\d+$') {
        $eff['fps'] = if ($Menu['VICTORY_MENU_FPS'] -eq '1000') { '0' } else { [string]$Menu['VICTORY_MENU_FPS'] }
    }
    if ($Menu.Contains('VICTORY_DLSS_PRESET')) { $eff['dlssModel'] = [string]$Menu['VICTORY_DLSS_PRESET'] }
    if ($Menu.Contains('VICTORY_BVH_BUILDER')) { $eff['bvh'] = ($Menu['VICTORY_BVH_BUILDER'] -eq '1') }
    if ($Menu.Contains('VICTORY_AMBIENT')) { $eff['ambient'] = [string]$Menu['VICTORY_AMBIENT'] }
    if ($Menu.Contains('VICTORY_SHADOW_LIFT')) { $eff['shadowLift'] = [string]$Menu['VICTORY_SHADOW_LIFT'] }
    if ($Menu.Contains('VICTORY_AMBIENT_AIR')) { $eff['fog'] = [string]$Menu['VICTORY_AMBIENT_AIR'] }
    if ($Menu.Contains('VICTORY_MFG_UNLOCKER')) { $eff['mfgUnlocker'] = if ($Menu['VICTORY_MFG_UNLOCKER'] -eq '1') { '1' } else { '0' } }
    if ($Menu.Contains('VICTORY_CONTROLS') -and $Menu['VICTORY_CONTROLS'] -in '', 'keyboard', 'gamepad', 'dualsense') {
        $eff['controls'] = [string]$Menu['VICTORY_CONTROLS']
    }
    if ($Menu.Contains('VICTORY_MNK')) { $eff['mnk'] = ($Menu['VICTORY_MNK'] -eq '1') }
    $handled = 'VICTORY_DLSS_PRESET', 'VICTORY_BVH_BUILDER', 'VICTORY_AMBIENT', 'VICTORY_SHADOW_LIFT', 'VICTORY_AMBIENT_AIR', 'VICTORY_MFG_UNLOCKER', 'VICTORY_CONTROLS', 'VICTORY_MNK'
    $menuLines = @()
    foreach ($k in $Menu.Keys) {
        if ($k -like 'VICTORY_MENU_*' -or $k -in $handled) { continue }
        if ([string]$Menu[$k] -ne '') { $menuLines += "$k=$($Menu[$k])" }
    }
    if ($menuLines.Count) {
        $prevExtra = [string](Get-StateValue $eff 'extra' '')
        $eff['extra'] = ($menuLines -join "`n") + $(if ($prevExtra) { "`n$prevExtra" } else { '' })
    }
    return $eff
}
function Get-RunSwitches($s) {
    $set = [ordered]@{}
    if ($s.upscaler -ne 'game') {
        $set.VICTORY_DLSS = '1'; $set.VICTORY_DLSS_MODE = $s.upscaler
        $dir = Get-StreamlineDir; if ($dir) { $set.VICTORY_STREAMLINE_DIR = $dir }
    }
    $dlssModel = [string](Get-StateValue $s 'dlssModel' '')
    if ($dlssModel) { $set.VICTORY_DLSS_PRESET = $dlssModel }
    # Frame generation, by the multiplier (fgx) and the type (fgType), as victory play
    # sets it (apps/victory/src/play.rs): DLSS's is asked of Streamline when the type
    # is auto or dlss (an RTX 40 or newer answers; on older cards vnv says so and the
    # frame runs without it), FSR 3's when the type is fsr. The multiplier goes with
    # both, so 3x to 6x are not lost on the way.
    $times = [string]$s.fgx
    $dlssFg = Test-DlssFrameGen
    if ($times -ne '0') {
        if ($s.fgType -in 'auto', 'dlss', 'fsr4') { $set.VICTORY_FRAMEGEN = '1'; $set.VICTORY_FRAMEGEN_X = $times }
        if ($s.fgType -in 'auto', 'fsr') { $set.VICTORY_FSR_FRAMEGEN = '1'; $set.VICTORY_FRAMEGEN_X = $times }
        $ffx = Get-FidelityFxDir; if ($ffx) { $set.VICTORY_FIDELITYFX_DIR = $ffx }
        # Room for the frame generator (victory play leaves it a fifth of the card, or
        # 26 % above 2x), only for DLSS frame generation on a card that has it: vnv caps
        # the texture line only while a reserved generator is NOT available
        # (resource.rs room_line_for), and on a card without DLSS frame generation
        # that cap cost a third of the draws (run 20261130-152844).
        if ($dlssFg -and ($s.fgType -eq 'dlss' -or $s.fgType -eq 'auto')) {
            $set.VICTORY_TEXTURE_ROOM_PERCENT = if ([int]$times -gt 2) { '74' } else { '80' }
            $set.VICTORY_FRAMEGEN_ROOM_RESERVE = '1'
        }
    }
    if ([bool](Get-StateValue $s 'bvh' $false)) { $set.VICTORY_BVH_BUILDER = '1' }
    $ambientVal = [string](Get-StateValue $s 'ambient' '0.8')
    if ($ambientVal -ne '0.8') { $set.VICTORY_AMBIENT = $(if ($ambientVal) { $ambientVal } else { '0' }) }
    $slVal = [string](Get-StateValue $s 'shadowLift' '0')
    if ($slVal -and $slVal -ne '0') { $set.VICTORY_SHADOW_LIFT = $slVal }
    $fogVal = [string](Get-StateValue $s 'fog' '1.5')
    if ($fogVal -ne '1.5') { $set.VICTORY_AMBIENT_AIR = $(if ($fogVal) { $fogVal } else { '0' }) }
    if (-not $s.mouse) {
        $set.VICTORY_MOUSE = '0'
        $set.VICTORY_MOUSE_CAPTURE = '0'
        $set.VICTORY_MOUSE_WARP = '0'
    }
    $ctlVal = [string](Get-StateValue $s 'controls' 'keyboard')
    $set.VICTORY_CONTROLS = $ctlVal
    if ([bool](Get-StateValue $s 'mnk' $false)) { $set.VICTORY_MNK = '1' }
    if (-not $s.tearing) { $set.VICTORY_TEARING = '0' }
    if (-not $s.dscache) { $set.VICTORY_DSTORAGE_CACHE_MB = '0' }
    if ($s.portconst) { $set.VICTORY_PORT_CONSTANTS = '1' }
    if (-not [bool](Get-StateValue $s 'earlyDepth' $true)) { $set.VICTORY_EARLY_DEPTH = '0' }
    if (-not [bool](Get-StateValue $s 'noBack' $true)) { $set.VICTORY_WC_NO_BACK = '0' }
    if (-not [bool](Get-StateValue $s 'softViews' $true)) { $set.VICTORY_SOFT_VIEWS = '0' }
    if (-not [bool](Get-StateValue $s 'texNoWait' $true)) { $set.VICTORY_TEXTURE_NO_WAIT = '0' }
    if (-not [bool](Get-StateValue $s 'thin' $true)) { $set.VICTORY_THIN = '0' }
    foreach ($line in ([string]$s.extra -split "`r?`n")) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $set[$Matches[1]] = $Matches[2] }
    }
    return $set
}
# The F1 menu's own keys (victory-settings.txt). These are what 'victory play'
# reads at every start and what the in-game F1 menu edits and re-saves; the
# launcher keeps them current so all three agree. An empty value means OFF for
# UNSET_ON rows, exactly as the F1 menu writes it.
function Get-MenuPairs($s) {
    $m = @{}
    $m.VICTORY_MENU_CONSOLE = $(if ($s.console -eq 'x') { 'series-x' } else { 'series-s' })
    if ($s.console -eq 'x') { $m.VICTORY_MENU_RES = [string]$s.xRes; $m.VICTORY_MENU_S_RES = '720' }
    else { $m.VICTORY_MENU_S_RES = [string]$s.sRes; $m.VICTORY_MENU_RES = '1440' }
    $m.VICTORY_MENU_DLSS = switch ($s.upscaler) { 'game' { 'off' } default { [string]$s.upscaler } }
    $m.VICTORY_DLSS_PRESET = [string]$s.dlssModel
    $m.VICTORY_MENU_FRAMEGEN = switch ([string]$s.fgx) { '0' { '0' } default { [string]$s.fgx } }
    $m.VICTORY_MENU_FG_TYPE = [string]$s.fgType
    $m.VICTORY_MENU_FPS = switch ([string]$s.fps) { '0' { '1000' } default { [string]$s.fps } }
    $m.VICTORY_BVH_BUILDER = $(if ($s.bvh) { '1' } else { '' })
    $m.VICTORY_AMBIENT = [string]$s.ambient
    $m.VICTORY_SHADOW_LIFT = [string]$s.shadowLift
    $m.VICTORY_AMBIENT_AIR = [string](Get-StateValue $s 'fog' '1.5')
    $m.VICTORY_CONTROLS = [string](Get-StateValue $s 'controls' 'keyboard')
    $m.VICTORY_MNK = $(if ([bool](Get-StateValue $s 'mnk' $false)) { '1' } else { '' })
    if ([string]$s.mfgUnlocker -eq '1') { $m.VICTORY_MFG_UNLOCKER = '1' } else { $m.VICTORY_MFG_UNLOCKER = '' }
    return $m
}
# The source a profile belongs to (each profile is tuned for one runtime).
function Get-ProfileSource([string]$Profile) {
    switch -Regex ($Profile) {
        '^vn' { 'vnv' } '^fh' { 'foxhound' } '^mf' { 'megafork' } default { (Get-Toolkit).default_source }
    }
}
function Get-EzbgArgs($s, [string]$Verb, [int]$Seconds = 0) {
    $a = @($Verb, (Get-ProfileSource $s.profile))
    if ($s.profile) { $a += @('-Profile', $s.profile) }
    if ($s.console) { $a += @('-Console', $s.console) }
    if ($s.resolution) { $a += @('-Resolution', $s.resolution) }
    if ($s.scale) { $a += @('-Scale', $s.scale) }
    if ($s.fps) { $a += @('-Fps', $s.fps) }
    if (-not $s.hud) { $a += '-NoHud' }
    if ($Seconds -gt 0) { $a += @('-Seconds', "$Seconds") }
    return $a
}
function Start-Console([string]$Command) {
    $cmd = $Command + "; Write-Host ''; Read-Host 'Done. Enter closes this window'"
    Start-Process pwsh -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $cmd) -WorkingDirectory $Root | Out-Null
}
function Start-Ezbg([string[]]$EzbgArgs, $Set = @{}) {
    $q = { param($t) "'" + ($t -replace "'", "''") + "'" }
    $parts = @('&', (& $q $Ezbg)) + ($EzbgArgs | ForEach-Object { if ($_ -match '^-') { $_ } else { & $q $_ } })
    if ($Set.Count) {
        $pairs = ($Set.GetEnumerator() | ForEach-Object { "$($_.Key) = $(& $q ([string]$_.Value))" }) -join '; '
        $parts += "-Set @{ $pairs }"
    }
    Start-Console ($parts -join ' ')
}
function Get-HeavyApps {
    $names = 'brave', 'chrome', 'msedge', 'firefox', 'opera', 'discord', 'obs64', 'steamwebhelper'
    @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $names -contains $_.ProcessName } |
        Select-Object -ExpandProperty ProcessName -Unique)
}
function Get-GpuName {
    try { (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA|AMD|Radeon|Intel Arc' } | Select-Object -First 1).Name } catch { '' }
}
# Whether the card has DLSS frame generation: NVIDIA's RTX 40 and 50 series (the 20
# and 30 series have DLSS upscaling but not its frame generator, and vnv says so at
# the start: "NOT ON THIS CARD (RTX 40 AND UP)"). Read from the card's name.
function Test-DlssFrameGen {
    $n = [string](Get-GpuName)
    if ($n -notmatch 'NVIDIA') { return $false }
    if ($n -notmatch 'RTX\s*(\d{3,4})') { return $false }
    $generation = [int]$Matches[1]
    return ($generation -ge 4000) -or ($generation -ge 400 -and $generation -lt 1000)
}

# ---- the window ---------------------------------------------------------------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="EZBG | B3hnam's Edition" Width="1040" Height="780" MinWidth="900" MinHeight="640"
        WindowStartupLocation="CenterScreen" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="CanResizeWithGrip" FontFamily="Segoe UI" FontSize="13.5">
  <Window.Resources>
    <SolidColorBrush x:Key="Night" Color="#0E0716"/>
    <SolidColorBrush x:Key="Card" Color="#1A1026"/>
    <SolidColorBrush x:Key="CardHi" Color="#241634"/>
    <SolidColorBrush x:Key="Line" Color="#3A2552"/>
    <SolidColorBrush x:Key="Ink" Color="#F6EEFF"/>
    <SolidColorBrush x:Key="Mute" Color="#A795C4"/>
    <SolidColorBrush x:Key="Pink" Color="#FF3E9A"/>
    <SolidColorBrush x:Key="Orange" Color="#FF8F3F"/>
    <SolidColorBrush x:Key="Teal" Color="#2BE0D6"/>
    <SolidColorBrush x:Key="Warn" Color="#FFC857"/>
    <LinearGradientBrush x:Key="Sunset" StartPoint="0,0" EndPoint="1,0">
      <GradientStop Color="#FF3E9A" Offset="0"/>
      <GradientStop Color="#FF6A5E" Offset="0.5"/>
      <GradientStop Color="#FF9F3F" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="Sky" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#2A0F45" Offset="0"/>
      <GradientStop Color="#140A22" Offset="0.55"/>
      <GradientStop Color="#0E0716" Offset="1"/>
    </LinearGradientBrush>

    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Mute}"/>
      <Setter Property="FontSize" Value="11.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,0,0,8"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="FontSize" Value="22"/>
      <Setter Property="FontWeight" Value="Bold"/>
    </Style>

    <Style x:Key="CardBox" TargetType="Border">
      <Setter Property="Background" Value="{StaticResource Card}"/>
      <Setter Property="BorderBrush" Value="{StaticResource Line}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="14"/>
      <Setter Property="Padding" Value="18"/>
      <Setter Property="Margin" Value="0,0,0,14"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{StaticResource Mute}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="GroupName" Value="nav"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Height="58" Margin="8,3" CornerRadius="12" Background="Transparent">
              <Grid>
                <Border x:Name="bar" Width="4" HorizontalAlignment="Left" Margin="0,14" CornerRadius="2" Background="{StaticResource Sunset}" Visibility="Hidden"/>
                <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                  <TextBlock x:Name="ico" Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="18" HorizontalAlignment="Center" Foreground="{TemplateBinding Foreground}"/>
                  <TextBlock Text="{TemplateBinding Content}" FontSize="10.5" Margin="0,5,0,0" HorizontalAlignment="Center" Foreground="{TemplateBinding Foreground}"/>
                </StackPanel>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#1F1430"/>
                <Setter Property="Foreground" Value="{StaticResource Ink}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="#2A1840"/>
                <Setter TargetName="bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="{StaticResource Ink}"/>
                <Setter TargetName="ico" Property="Foreground" Value="{StaticResource Pink}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Pill" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{StaticResource Mute}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" CornerRadius="18" Padding="16,8" Background="{StaticResource CardHi}" BorderBrush="{StaticResource Line}" BorderThickness="1">
              <TextBlock x:Name="t" Text="{TemplateBinding Content}" Foreground="{TemplateBinding Foreground}" FontWeight="SemiBold"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Pink}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="{StaticResource Sunset}"/>
                <Setter TargetName="b" Property="BorderThickness" Value="0"/>
                <Setter TargetName="t" Property="Foreground" Value="#1A0820"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Tile" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="GroupName" Value="preset"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" CornerRadius="14" Padding="16,14" Margin="0,0,12,0" Background="{StaticResource CardHi}" BorderBrush="{StaticResource Line}" BorderThickness="1.5">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#7A3F8F"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Sunset}"/>
                <Setter TargetName="b" Property="Background" Value="#2E1A44"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
              <Border x:Name="track" Width="42" Height="24" CornerRadius="12" Background="#3A2552" VerticalAlignment="Center">
                <Ellipse x:Name="knob" Width="18" Height="18" Fill="#CDBEE6" HorizontalAlignment="Left" Margin="3,0"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="track" Property="Background" Value="{StaticResource Sunset}"/>
                <Setter TargetName="knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="knob" Property="Fill" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="10" Padding="16,9" Background="{StaticResource CardHi}" BorderBrush="{StaticResource Line}" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextBlock.FontWeight="SemiBold" TextBlock.Foreground="{StaticResource Ink}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Pink}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Hero" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="16" Background="{StaticResource Sunset}">
              <Border.Effect><DropShadowEffect Color="#FF3E9A" BlurRadius="28" ShadowDepth="0" Opacity="0.55"/></Border.Effect>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.9"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Cap" TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Mute}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Width="46" Height="34" CornerRadius="8" Background="Transparent">
              <TextBlock Text="{TemplateBinding Content}" FontFamily="Segoe MDL2 Assets" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#2A1840"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <ControlTemplate x:Key="ComboToggle" TargetType="ToggleButton">
      <Border x:Name="b" CornerRadius="10" Background="{StaticResource CardHi}" BorderBrush="{StaticResource Line}" BorderThickness="1">
        <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{StaticResource Mute}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Pink}"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Height" Value="38"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Template="{StaticResource ComboToggle}" Focusable="False" ClickMode="Press"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
              <ContentPresenter IsHitTestVisible="False" Margin="14,0,34,0" VerticalAlignment="Center"
                                Content="{TemplateBinding SelectionBoxItem}" TextBlock.Foreground="{StaticResource Ink}"/>
              <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
                <Border Background="#1E122D" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="10" Margin="0,4,0,0"
                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}" MaxHeight="320">
                  <ScrollViewer><ItemsPresenter Margin="4"/></ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="b" CornerRadius="7" Padding="10,7" Background="Transparent"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="b" Property="Background" Value="#3A2050"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#4A2460"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border CornerRadius="4" Background="#4A2E66" Margin="1,2"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ListView">
      <Setter Property="Background" Value="{StaticResource Card}"/>
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FontFamily" Value="Cascadia Mono, Consolas"/>
      <Setter Property="FontSize" Value="12.5"/>
    </Style>
    <Style TargetType="GridViewColumnHeader">
      <Setter Property="Foreground" Value="{StaticResource Mute}"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="GridViewColumnHeader">
            <Border Padding="8,8" BorderBrush="{StaticResource Line}" BorderThickness="0,0,0,1"><ContentPresenter/></Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ListViewItem">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListViewItem">
            <Border x:Name="b" CornerRadius="8" Padding="0,6" Background="Transparent">
              <GridViewRowPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#241634"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#3A1F52"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Border CornerRadius="18" Background="{StaticResource Sky}" BorderBrush="#3A2552" BorderThickness="1">
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="96"/><ColumnDefinition/></Grid.ColumnDefinitions>

      <Border Background="#0B0612" CornerRadius="18,0,0,18">
        <DockPanel>
          <TextBlock DockPanel.Dock="Top" Text="EZBG" FontSize="18" FontWeight="Black" HorizontalAlignment="Center" Margin="0,22,0,22" Foreground="{StaticResource Sunset}"/>
          <StackPanel>
            <RadioButton x:Name="navPlay" Style="{StaticResource Nav}" Content="Play" Tag="&#xE768;" IsChecked="True"/>
            <RadioButton x:Name="navPicture" Style="{StaticResource Nav}" Content="Picture" Tag="&#xE7B3;"/>
            <RadioButton x:Name="navFramegen" Style="{StaticResource Nav}" Content="Frame gen" Tag="&#xE786;"/>
            <RadioButton x:Name="navLight" Style="{StaticResource Nav}" Content="Lighting" Tag="&#xE793;"/>
            <RadioButton x:Name="navPerf" Style="{StaticResource Nav}" Content="Speed" Tag="&#xE9D5;"/>
            <RadioButton x:Name="navBench" Style="{StaticResource Nav}" Content="Bench" Tag="&#xEC4A;"/>
            <RadioButton x:Name="navRuns" Style="{StaticResource Nav}" Content="Runs" Tag="&#xE81C;"/>
            <RadioButton x:Name="navSaves" Style="{StaticResource Nav}" Content="Saves" Tag="&#xE74E;"/>
            <RadioButton x:Name="navTools" Style="{StaticResource Nav}" Content="Tools" Tag="&#xE90F;"/>
            <RadioButton x:Name="navAdv" Style="{StaticResource Nav}" Content="Advanced" Tag="&#xE713;"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <Grid Grid.Column="1">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

        <Grid x:Name="titleBar" Background="Transparent" Margin="26,16,10,0">
          <StackPanel>
            <TextBlock FontSize="12" Foreground="{StaticResource Mute}">
              <Run Text="EZBG" FontWeight="Bold" Foreground="{StaticResource Pink}"/><Run Text="  |  B3hnam's Edition"/>
            </TextBlock>
            <TextBlock x:Name="pageTitle" Text="Ready when you are" Style="{StaticResource H1}" Margin="0,4,0,0"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
            <Button x:Name="btnMin" Style="{StaticResource Cap}" Content="&#xE921;"/>
            <Button x:Name="btnClose" Style="{StaticResource Cap}" Content="&#xE8BB;"/>
          </StackPanel>
          <WrapPanel x:Name="chips" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,40,16,0"/>
        </Grid>

        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="26,16,18,0">
          <Grid>
            <StackPanel x:Name="pagePlay">
              <TextBlock Text="PRESET" Style="{StaticResource Label}"/>
              <StackPanel Orientation="Horizontal" Margin="0,0,0,18">
                <RadioButton x:Name="presetS" Style="{StaticResource Tile}">
                  <StackPanel Width="190"><TextBlock Text="Console S" FontWeight="Bold" FontSize="15" Foreground="{StaticResource Ink}"/>
                    <TextBlock Text="Smoothest. 720p inside, 1080p out, 60 cap." TextWrapping="Wrap" Foreground="{StaticResource Mute}" FontSize="12" Margin="0,4,0,0"/></StackPanel>
                </RadioButton>
                <RadioButton x:Name="presetX" Style="{StaticResource Tile}">
                  <StackPanel Width="190"><TextBlock Text="Console X" FontWeight="Bold" FontSize="15" Foreground="{StaticResource Ink}"/>
                    <TextBlock Text="Closest to the console picture. Heavier, 30 cap." TextWrapping="Wrap" Foreground="{StaticResource Mute}" FontSize="12" Margin="0,4,0,0"/></StackPanel>
                </RadioButton>
                <RadioButton x:Name="presetSharp" Style="{StaticResource Tile}">
                  <StackPanel Width="190"><TextBlock Text="Sharp" FontWeight="Bold" FontSize="15" Foreground="{StaticResource Ink}"/>
                    <TextBlock Text="Console S with NVIDIA DLAA: the crispest image." TextWrapping="Wrap" Foreground="{StaticResource Mute}" FontSize="12" Margin="0,4,0,0"/></StackPanel>
                </RadioButton>
              </StackPanel>

              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                <Border Style="{StaticResource CardBox}">
                  <StackPanel>
                    <TextBlock Text="CONSOLE" Style="{StaticResource Label}"/>
                    <WrapPanel>
                      <RadioButton x:Name="conS" Style="{StaticResource Pill}" GroupName="con" Content="Series S"/>
                      <RadioButton x:Name="conX" Style="{StaticResource Pill}" GroupName="con" Content="Series X"/>
                    </WrapPanel>
                    <TextBlock Text="FPS CAP" Style="{StaticResource Label}" Margin="0,10,0,8"/>
                    <WrapPanel>
                      <RadioButton x:Name="fps30" Style="{StaticResource Pill}" GroupName="fps" Content="30"/>
                      <RadioButton x:Name="fps60" Style="{StaticResource Pill}" GroupName="fps" Content="60"/>
                      <RadioButton x:Name="fps120" Style="{StaticResource Pill}" GroupName="fps" Content="120"/>
                      <RadioButton x:Name="fps0" Style="{StaticResource Pill}" GroupName="fps" Content="Off"/>
                    </WrapPanel>
                    <TextBlock Text="OUTPUT" Style="{StaticResource Label}" Margin="0,10,0,8"/>
                    <ComboBox x:Name="cbRes"/>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" Style="{StaticResource CardBox}">
                  <StackPanel>
                    <TextBlock Text="UPSCALER" Style="{StaticResource Label}"/>
                    <WrapPanel>
                      <RadioButton x:Name="upGame" Style="{StaticResource Pill}" GroupName="up" Content="Game FSR"/>
                      <RadioButton x:Name="upDlaa" Style="{StaticResource Pill}" GroupName="up" Content="DLAA"/>
                      <RadioButton x:Name="upQ" Style="{StaticResource Pill}" GroupName="up" Content="DLSS Q"/>
                      <RadioButton x:Name="upB" Style="{StaticResource Pill}" GroupName="up" Content="DLSS B"/>
                      <RadioButton x:Name="upP" Style="{StaticResource Pill}" GroupName="up" Content="DLSS P"/>
                    </WrapPanel>
                    <TextBlock x:Name="noteUp" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,0,0,10"/>
                    <TextBlock Text="FRAME GENERATION" Style="{StaticResource Label}"/>
                    <WrapPanel>
                      <RadioButton x:Name="fgOff" Style="{StaticResource Pill}" GroupName="fg" Content="Off"/>
                      <RadioButton x:Name="fgFsr" Style="{StaticResource Pill}" GroupName="fg" Content="AMD FSR 3  x2"/>
                    </WrapPanel>
                    <TextBlock x:Name="noteFg" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap"/>
                  </StackPanel>
                </Border>
              </Grid>

              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="PROFILE" Style="{StaticResource Label}"/>
                  <ComboBox x:Name="cbProfile"/>
                  <TextBlock Text="CONTROLS &amp; PROMPTS" Style="{StaticResource Label}" Margin="0,14,0,8"/>
                  <WrapPanel>
                    <RadioButton x:Name="ctlKey" Style="{StaticResource Pill}" GroupName="controls" Content="Keyboard (PC keys)"/>
                    <RadioButton x:Name="ctlAuto" Style="{StaticResource Pill}" GroupName="controls" Content="Auto"/>
                    <RadioButton x:Name="ctlPad" Style="{StaticResource Pill}" GroupName="controls" Content="Gamepad"/>
                    <RadioButton x:Name="ctlDs" Style="{StaticResource Pill}" GroupName="controls" Content="DualSense"/>
                  </WrapPanel>
                  <WrapPanel Margin="0,8,0,0">
                    <CheckBox x:Name="swHud" Style="{StaticResource Switch}" Margin="0,0,28,0"><TextBlock Text="HUD over the game" Foreground="{StaticResource Ink}"/></CheckBox>
                    <CheckBox x:Name="swMouse" Style="{StaticResource Switch}" Margin="0,0,28,0"><TextBlock Text="Mouse moves the camera" Foreground="{StaticResource Ink}"/></CheckBox>
                    <CheckBox x:Name="swMnk" Style="{StaticResource Switch}"><TextBlock Text="Custom bindings (bindings.ini)" Foreground="{StaticResource Ink}"/></CheckBox>
                  </WrapPanel>
                </StackPanel>
              </Border>
            </StackPanel>

            <StackPanel x:Name="pageBench" Visibility="Collapsed">
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="Hands-free benchmark" FontSize="16" FontWeight="Bold" Foreground="{StaticResource Ink}"/>
                  <TextBlock TextWrapping="Wrap" Foreground="{StaticResource Mute}" Margin="0,6,0,16"
                             Text="Loads your last save, waits for a steady scene with nothing compiling, measures with no input, then closes the game. Uses the Play settings."/>
                  <TextBlock Text="MEASURE FOR" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="b20" Style="{StaticResource Pill}" GroupName="bench" Content="20 s"/>
                    <RadioButton x:Name="b30" Style="{StaticResource Pill}" GroupName="bench" Content="30 s"/>
                    <RadioButton x:Name="b60" Style="{StaticResource Pill}" GroupName="bench" Content="60 s"/>
                    <RadioButton x:Name="b180" Style="{StaticResource Pill}" GroupName="bench" Content="3 min"/>
                    <RadioButton x:Name="b600" Style="{StaticResource Pill}" GroupName="bench" Content="10 min"/>
                  </WrapPanel>
                  <Button x:Name="btnBench" Style="{StaticResource Hero}" Height="52" Width="260" HorizontalAlignment="Left" Margin="0,14,0,0">
                    <TextBlock Text="RUN BENCH" FontSize="16" FontWeight="Black" Foreground="#1A0820"/>
                  </Button>
                </StackPanel>
              </Border>
            </StackPanel>

            <StackPanel x:Name="pagePicture" Visibility="Collapsed">
              <TextBlock TextWrapping="Wrap" Foreground="{StaticResource Mute}" Margin="0,0,0,12"
                         Text="The same options as the F1 menu, in the same file: what you change here shows in F1, and the other way round. They apply the next time the game starts."/>
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="CONSOLE" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="picS" Style="{StaticResource Pill}" GroupName="picCon" Content="Series S (lighter)"/>
                    <RadioButton x:Name="picX" Style="{StaticResource Pill}" GroupName="picCon" Content="Series X"/>
                  </WrapPanel>
                  <TextBlock x:Name="notePicCon" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,6,0,10"/>
                  <TextBlock Text="INTERNAL RESOLUTION (SERIES S)" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="sr720" Style="{StaticResource Pill}" GroupName="sRes" Content="1280x720 (the game)"/>
                    <RadioButton x:Name="sr626" Style="{StaticResource Pill}" GroupName="sRes" Content="1113x626"/>
                    <RadioButton x:Name="sr540" Style="{StaticResource Pill}" GroupName="sRes" Content="960x540"/>
                    <RadioButton x:Name="sr360" Style="{StaticResource Pill}" GroupName="sRes" Content="640x360 (fastest)"/>
                  </WrapPanel>
                  <TextBlock Text="SERIES X PICTURE" Style="{StaticResource Label}" Margin="0,10,0,8"/>
                  <WrapPanel>
                    <RadioButton x:Name="xr1440" Style="{StaticResource Pill}" GroupName="xRes" Content="2560x1440"/>
                    <RadioButton x:Name="xr1080" Style="{StaticResource Pill}" GroupName="xRes" Content="1080p to 1440p"/>
                    <RadioButton x:Name="xr4k" Style="{StaticResource Pill}" GroupName="xRes" Content="3840x2160"/>
                  </WrapPanel>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="DLSS" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="pdOff" Style="{StaticResource Pill}" GroupName="picDlss" Content="Off"/>
                    <RadioButton x:Name="pdQ" Style="{StaticResource Pill}" GroupName="picDlss" Content="Quality"/>
                    <RadioButton x:Name="pdB" Style="{StaticResource Pill}" GroupName="picDlss" Content="Balanced"/>
                    <RadioButton x:Name="pdP" Style="{StaticResource Pill}" GroupName="picDlss" Content="Performance"/>
                    <RadioButton x:Name="pdUP" Style="{StaticResource Pill}" GroupName="picDlss" Content="Ultra perf"/>
                    <RadioButton x:Name="pdDLAA" Style="{StaticResource Pill}" GroupName="picDlss" Content="DLAA (native)"/>
                  </WrapPanel>
                  <TextBlock Text="DLSS MODEL" Style="{StaticResource Label}" Margin="0,10,0,8"/>
                  <WrapPanel>
                    <RadioButton x:Name="pmDef" Style="{StaticResource Pill}" GroupName="dlssModel" Content="Default"/>
                    <RadioButton x:Name="pmAuto" Style="{StaticResource Pill}" GroupName="dlssModel" Content="Auto (by mode)"/>
                    <RadioButton x:Name="pmK" Style="{StaticResource Pill}" GroupName="dlssModel" Content="K (newest)"/>
                    <RadioButton x:Name="pmJ" Style="{StaticResource Pill}" GroupName="dlssModel" Content="J"/>
                    <RadioButton x:Name="pmM" Style="{StaticResource Pill}" GroupName="dlssModel" Content="M"/>
                    <RadioButton x:Name="pmL" Style="{StaticResource Pill}" GroupName="dlssModel" Content="L"/>
                  </WrapPanel>
                  <TextBlock x:Name="noteDlss" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,6,0,10"/>
                  <TextBlock Text="FPS LIMIT" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="plNone" Style="{StaticResource Pill}" GroupName="picFps" Content="No limit"/>
                    <RadioButton x:Name="pl120" Style="{StaticResource Pill}" GroupName="picFps" Content="120"/>
                    <RadioButton x:Name="pl60" Style="{StaticResource Pill}" GroupName="picFps" Content="60"/>
                    <RadioButton x:Name="pl30" Style="{StaticResource Pill}" GroupName="picFps" Content="30 (the game)"/>
                  </WrapPanel>
                </StackPanel>
              </Border>
            </StackPanel>

            <StackPanel x:Name="pageFramegen" Visibility="Collapsed">
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="FRAME GENERATION" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="fgxOff" Style="{StaticResource Pill}" GroupName="fgx" Content="Off"/>
                    <RadioButton x:Name="fgx2" Style="{StaticResource Pill}" GroupName="fgx" Content="2x"/>
                    <RadioButton x:Name="fgx3" Style="{StaticResource Pill}" GroupName="fgx" Content="3x"/>
                    <RadioButton x:Name="fgx4" Style="{StaticResource Pill}" GroupName="fgx" Content="4x"/>
                    <RadioButton x:Name="fgx5" Style="{StaticResource Pill}" GroupName="fgx" Content="5x"/>
                    <RadioButton x:Name="fgx6" Style="{StaticResource Pill}" GroupName="fgx" Content="6x (most)"/>
                  </WrapPanel>
                  <TextBlock x:Name="noteFgx" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,6,0,10"/>
                  <TextBlock Text="GENERATION TYPE" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="ftAuto" Style="{StaticResource Pill}" GroupName="fgType" Content="Auto"/>
                    <RadioButton x:Name="ftDlss" Style="{StaticResource Pill}" GroupName="fgType" Content="DLSS (RTX 40+)"/>
                    <RadioButton x:Name="ftFsr" Style="{StaticResource Pill}" GroupName="fgType" Content="FSR 3 (older cards)"/>
                    <RadioButton x:Name="ftFsr4" Style="{StaticResource Pill}" GroupName="fgType" Content="FSR 4 (mod)"/>
                  </WrapPanel>
                  <CheckBox x:Name="swMfg" Style="{StaticResource Switch}" Margin="0,12,0,0">
                    <TextBlock Text="MFG Unlocker (mod, RTX 20/30): DLSS frame generation on cards NVIDIA does not allow. A third-party DLL is fetched from its author's GitHub." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/>
                  </CheckBox>
                  <TextBlock x:Name="noteMfg" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="12,4,0,0"/>
                </StackPanel>
              </Border>
            </StackPanel>

            <StackPanel x:Name="pageLight" Visibility="Collapsed">
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="RAY TRACING" Style="{StaticResource Label}"/>
                  <CheckBox x:Name="swBvh" Style="{StaticResource Switch}">
                    <TextBlock Text="The game's own ray tracing (light, shadows, reflections). Best looking, slower, more card memory. Off: a light estimate stands in." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/>
                  </CheckBox>
                  <TextBlock Text="LIGHT ESTIMATE" Style="{StaticResource Label}" Margin="0,12,0,8"/>
                  <WrapPanel>
                    <RadioButton x:Name="amOff" Style="{StaticResource Pill}" GroupName="amb" Content="Off (darker)"/>
                    <RadioButton x:Name="am05" Style="{StaticResource Pill}" GroupName="amb" Content="0.5"/>
                    <RadioButton x:Name="am08" Style="{StaticResource Pill}" GroupName="amb" Content="0.8"/>
                    <RadioButton x:Name="am1" Style="{StaticResource Pill}" GroupName="amb" Content="1"/>
                  </WrapPanel>
                  <TextBlock x:Name="noteAmb" FontSize="12" Foreground="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,6,0,10"/>
                  <TextBlock Text="GRAY SHADOW LIFT" Style="{StaticResource Label}"/>
                  <WrapPanel>
                    <RadioButton x:Name="slOff" Style="{StaticResource Pill}" GroupName="slift" Content="0% (off)"/>
                    <RadioButton x:Name="sl10" Style="{StaticResource Pill}" GroupName="slift" Content="10%"/>
                    <RadioButton x:Name="sl20" Style="{StaticResource Pill}" GroupName="slift" Content="20%"/>
                    <RadioButton x:Name="sl30" Style="{StaticResource Pill}" GroupName="slift" Content="30%"/>
                  </WrapPanel>
                  <TextBlock Text="FOG CAP" Style="{StaticResource Label}" Margin="0,10,0,8"/>
                  <WrapPanel>
                    <RadioButton x:Name="fogNone" Style="{StaticResource Pill}" GroupName="fog" Content="As the game makes it"/>
                    <RadioButton x:Name="fog1" Style="{StaticResource Pill}" GroupName="fog" Content="1"/>
                    <RadioButton x:Name="fog15" Style="{StaticResource Pill}" GroupName="fog" Content="1.5"/>
                    <RadioButton x:Name="fog2" Style="{StaticResource Pill}" GroupName="fog" Content="2"/>
                  </WrapPanel>
                </StackPanel>
              </Border>
            </StackPanel>

            <StackPanel x:Name="pagePerf" Visibility="Collapsed">
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="SPEED SWITCHES (VIctory-NVIDIA)" Style="{StaticResource Label}"/>
                  <CheckBox x:Name="swEarlyDepth" Style="{StaticResource Switch}"><TextBlock Text="Early depth test: pixels hidden behind others are dropped first. Faster." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <CheckBox x:Name="swNoBack" Style="{StaticResource Switch}"><TextBlock Text="Skip big copy-backs: what shaders write into big buffers stays on the card. Faster." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <CheckBox x:Name="swSoftViews" Style="{StaticResource Switch}"><TextBlock Text="Soft views: memory mapped twice is kept as copies; the game froze at cuts without it." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <CheckBox x:Name="swTexNoWait" Style="{StaticResource Switch}"><TextBlock Text="Texture no wait: a texture still loading shows what is there instead of stalling." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <CheckBox x:Name="swThin" Style="{StaticResource Switch}"><TextBlock Text="Thin lists: the game's drawing calls are recorded on our threads. Usually faster; frame generation needs it." Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <TextBlock Text="These come from the profile you pick on the Play page; a switch you untick here is passed as off for the run." Foreground="{StaticResource Mute}" FontSize="12" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="SHADER PRELOAD" Style="{StaticResource Label}"/>
                  <TextBlock TextWrapping="Wrap" Foreground="{StaticResource Mute}" Margin="0,0,0,10"
                             Text="Translate every shader and build the pipelines the last runs used, before the game starts. The first hours of play stop stuttering."/>
                  <StackPanel Orientation="Horizontal">
                    <Button x:Name="btnPreload" Style="{StaticResource Ghost}" Content="Preload shaders" Margin="0,0,10,0"/>
                    <Button x:Name="btnClearShaders" Style="{StaticResource Ghost}" Content="Clear shader cache"/>
                  </StackPanel>
                </StackPanel>
              </Border>
            </StackPanel>

            <DockPanel x:Name="pageRuns" Visibility="Collapsed">
              <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,10,0,0">
                <Button x:Name="btnReport" Style="{StaticResource Ghost}" Content="Open report" Margin="0,0,10,0"/>
                <Button x:Name="btnRefresh" Style="{StaticResource Ghost}" Content="Refresh"/>
              </StackPanel>
              <Border Style="{StaticResource CardBox}" Padding="8" MinHeight="380">
                <ListView x:Name="lvRuns">
                  <ListView.View>
                    <GridView>
                      <GridViewColumn Header="Run" Width="170" DisplayMemberBinding="{Binding Run}"/>
                      <GridViewColumn Header="Profile" Width="70" DisplayMemberBinding="{Binding Profile}"/>
                      <GridViewColumn Header="Median" Width="70" DisplayMemberBinding="{Binding Median}"/>
                      <GridViewColumn Header="Low" Width="60" DisplayMemberBinding="{Binding Low}"/>
                      <GridViewColumn Header="Min" Width="60" DisplayMemberBinding="{Binding Minutes}"/>
                      <GridViewColumn Header="Verdict" Width="300" DisplayMemberBinding="{Binding Verdict}"/>
                    </GridView>
                  </ListView.View>
                </ListView>
              </Border>
            </DockPanel>

            <DockPanel x:Name="pageSaves" Visibility="Collapsed">
              <TextBlock DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="{StaticResource Mute}" Margin="0,0,0,12"
                         Text="Each run keeps a copy of the save folder from before it. Restore puts one back; the folder in use is copied aside first, so nothing is lost."/>
              <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,10,0,0">
                <Button x:Name="btnBackup" Style="{StaticResource Ghost}" Content="Back up now" Margin="0,0,10,0"/>
                <Button x:Name="btnRestore" Style="{StaticResource Ghost}" Content="Restore selected"/>
              </StackPanel>
              <Border Style="{StaticResource CardBox}" Padding="8" MinHeight="340">
                <ListView x:Name="lvSaves">
                  <ListView.View>
                    <GridView>
                      <GridViewColumn Header="Copy" Width="320" DisplayMemberBinding="{Binding Name}"/>
                      <GridViewColumn Header="Taken" Width="170" DisplayMemberBinding="{Binding Taken}"/>
                      <GridViewColumn Header="Files" Width="80" DisplayMemberBinding="{Binding Files}"/>
                    </GridView>
                  </ListView.View>
                </ListView>
              </Border>
            </DockPanel>

            <UniformGrid x:Name="pageTools" Columns="2" Visibility="Collapsed" VerticalAlignment="Top"/>

            <StackPanel x:Name="pageAdv" Visibility="Collapsed">
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <CheckBox x:Name="swTear" Style="{StaticResource Switch}"><TextBlock Text="Show frames as soon as they are ready (tearing present; off with frame generation)" Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                  <CheckBox x:Name="swDs" Style="{StaticResource Switch}"><TextBlock Text="Keep decoded game data in memory (DirectStorage cache)" Foreground="{StaticResource Ink}"/></CheckBox>
                  <CheckBox x:Name="swPort" Style="{StaticResource Switch}"><TextBlock Text="Constants used in place (VICTORY_PORT_CONSTANTS, experimental)" Foreground="{StaticResource Ink}"/></CheckBox>
                  <CheckBox x:Name="swUseMenu" Style="{StaticResource Switch}"><TextBlock Text="Let the F1 settings file decide console, DLSS and frame generation for runs (one source of truth with the game's F1 menu)" Foreground="{StaticResource Ink}" TextWrapping="Wrap"/></CheckBox>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="EXTRA SWITCHES  -  one NAME=value per line" Style="{StaticResource Label}"/>
                  <TextBox x:Name="txtExtra" AcceptsReturn="True" Height="170" VerticalScrollBarVisibility="Auto"
                           Background="#120A1C" Foreground="{StaticResource Ink}" BorderBrush="{StaticResource Line}" CaretBrush="{StaticResource Pink}"
                           FontFamily="Cascadia Mono, Consolas" Padding="10"/>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource CardBox}">
                <StackPanel>
                  <TextBlock Text="THE F1 SETTINGS FILE" Style="{StaticResource Label}"/>
                  <TextBlock x:Name="menuFileLine" Foreground="{StaticResource Mute}" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" TextWrapping="Wrap" Margin="0,0,0,10"/>
                  <StackPanel Orientation="Horizontal">
                    <Button x:Name="btnMenuOpen" Style="{StaticResource Ghost}" Content="Open file" Margin="0,0,10,0"/>
                    <Button x:Name="btnRestoreDefaults" Style="{StaticResource Ghost}" Content="Restore defaults"/>
                  </StackPanel>
                </StackPanel>
              </Border>
            </StackPanel>
          </Grid>
        </ScrollViewer>

        <Grid Grid.Row="2" Margin="26,10,26,22">
          <Grid.ColumnDefinitions><ColumnDefinition Width="300"/><ColumnDefinition/></Grid.ColumnDefinitions>
          <Button x:Name="btnPlay" Style="{StaticResource Hero}" Height="62">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE768;" FontFamily="Segoe MDL2 Assets" FontSize="18" Foreground="#1A0820" VerticalAlignment="Center" Margin="0,0,12,0"/>
              <TextBlock Text="PLAY" FontSize="22" FontWeight="Black" Foreground="#1A0820"/>
            </StackPanel>
          </Button>
          <StackPanel Grid.Column="1" Margin="20,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="warnApps" Foreground="{StaticResource Warn}" FontSize="12" TextWrapping="Wrap"/>
            <TextBlock x:Name="cmdLine" Foreground="{StaticResource Mute}" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" TextWrapping="Wrap" Margin="0,4,0,0"/>
          </StackPanel>
        </Grid>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($xaml))
$ui = @{}
foreach ($n in $xaml.SelectNodes('//*')) {
    $name = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($name) { $ui[$name] = $win.FindName($name) }
}
function Get-Brush([string]$Key) { $win.Resources[$Key] }

$S = Read-Settings

# ---- chips --------------------------------------------------------------------
function New-Chip([string]$Text, [string]$Key) {
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(12)
    $b.Padding = [Windows.Thickness]::new(10, 4, 10, 4); $b.Margin = [Windows.Thickness]::new(8, 0, 0, 0)
    $b.Background = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(0x24, 0x16, 0x34))
    $b.BorderBrush = Get-Brush $Key; $b.BorderThickness = [Windows.Thickness]::new(1)
    $t = [Windows.Controls.TextBlock]::new(); $t.Text = $Text; $t.FontSize = 11.5; $t.Foreground = Get-Brush $Key
    $b.Child = $t; return $b
}
function Update-Chips {
    $ui.chips.Children.Clear()
    $gpu = Get-GpuName
    if ($gpu) { [void]$ui.chips.Children.Add((New-Chip ($gpu -replace 'NVIDIA GeForce ', '') 'Teal')) }
    [void]$ui.chips.Children.Add($(if (Get-StreamlineDir) { New-Chip 'DLSS ready' 'Teal' } else { New-Chip 'DLSS files missing' 'Warn' }))
    [void]$ui.chips.Children.Add($(if (Get-FidelityFxDir) { New-Chip 'FSR 3 ready' 'Teal' } else { New-Chip 'FSR 3 files missing' 'Warn' }))
}

# ---- pages ----------------------------------------------------------------------
$pages = [ordered]@{
    navPlay = @('pagePlay', 'Ready when you are'); navPicture = @('pagePicture', 'Picture')
    navFramegen = @('pageFramegen', 'Frame generation'); navLight = @('pageLight', 'Lighting and effects')
    navPerf = @('pagePerf', 'Speed and shaders'); navBench = @('pageBench', 'Benchmark')
    navRuns = @('pageRuns', 'Your runs'); navSaves = @('pageSaves', 'Saves')
    navTools = @('pageTools', 'Tools'); navAdv = @('pageAdv', 'Advanced')
}
foreach ($nav in $pages.Keys) {
    $ui[$nav].Add_Checked({
        param($sender)
        foreach ($k in $pages.Keys) { $ui[$pages[$k][0]].Visibility = 'Collapsed' }
        $p = $pages[$sender.Name]; $ui[$p[0]].Visibility = 'Visible'; $ui.pageTitle.Text = $p[1]
        $ui.btnPlay.Visibility = $(if ($sender.Name -eq 'navPlay') { 'Visible' } else { 'Hidden' })
        $ui.cmdLine.Visibility = $ui.btnPlay.Visibility
        if ($sender.Name -eq 'navRuns') { Update-Runs } elseif ($sender.Name -eq 'navSaves') { Update-Saves }
    })
}

# ---- combo boxes ----------------------------------------------------------------
$resolutions = [ordered]@{ '' = "The profile's own"; '1080' = '1080p'; '1440' = '1440p'; '2160' = '2160p (4K)'; '720' = '720p' }
$profiles = [ordered]@{}; foreach ($kv in (Get-ProfileList).GetEnumerator()) { $profiles[$kv.Key] = "$($kv.Key)   $($kv.Value)" }
function Set-Combo($cb, [System.Collections.IDictionary]$Items, [string]$Value) {
    $cb.Tag = @($Items.Keys); $cb.Items.Clear()
    foreach ($k in $Items.Keys) { [void]$cb.Items.Add([string]$Items[$k]) }
    $cb.SelectedIndex = [math]::Max(0, [array]::IndexOf(@($Items.Keys), $Value))
}
function Get-ComboKey($cb) { @($cb.Tag)[$cb.SelectedIndex] }

# ---- radio groups <-> settings ----------------------------------------------------
$groups = @{
    console = @{ s = 'conS'; x = 'conX' }
    fps = @{ '30' = 'fps30'; '60' = 'fps60'; '120' = 'fps120'; '0' = 'fps0' }
    upscaler = @{ game = 'upGame'; dlaa = 'upDlaa'; quality = 'upQ'; balanced = 'upB'; performance = 'upP' }
    framegen = @{ off = 'fgOff'; fsr3 = 'fgFsr' }
    bench = @{ '20' = 'b20'; '30' = 'b30'; '60' = 'b60'; '180' = 'b180'; '600' = 'b600' }
    picCon = @{ s = 'picS'; x = 'picX' }
    sRes = @{ '720' = 'sr720'; '626' = 'sr626'; '540' = 'sr540'; '360' = 'sr360' }
    xRes = @{ '1440' = 'xr1440'; '1080to1440' = 'xr1080'; '4k' = 'xr4k' }
    picDlss = @{ off = 'pdOff'; quality = 'pdQ'; balanced = 'pdB'; performance = 'pdP'; ultraperformance = 'pdUP'; dlaa = 'pdDLAA' }
    dlssModel = @{ '' = 'pmDef'; auto = 'pmAuto'; k = 'pmK'; j = 'pmJ'; m = 'pmM'; l = 'pmL' }
    picFps = @{ '1000' = 'plNone'; '120' = 'pl120'; '60' = 'pl60'; '30' = 'pl30' }
    fgx = @{ '0' = 'fgxOff'; '2' = 'fgx2'; '3' = 'fgx3'; '4' = 'fgx4'; '5' = 'fgx5'; '6' = 'fgx6' }
    fgType = @{ auto = 'ftAuto'; dlss = 'ftDlss'; fsr = 'ftFsr'; fsr4 = 'ftFsr4' }
    amb = @{ '0.8' = 'am08'; '1' = 'am1'; '0.5' = 'am05'; '' = 'amOff' }
    slift = @{ '0' = 'slOff'; '0.03' = 'sl10'; '0.06' = 'sl20'; '0.09' = 'sl30' }
    fog = @{ '1.5' = 'fog15'; '1' = 'fog1'; '2' = 'fog2'; '' = 'fogNone' }
    controls = @{ keyboard = 'ctlKey'; '' = 'ctlAuto'; gamepad = 'ctlPad'; dualsense = 'ctlDs' }
}
$script:Loading = $false
function Show-Settings {
    $script:Loading = $true
    # the pages are views of the same few choices; set every view from $S
    $S.picCon = [string]$S.console
    $S.picDlss = switch ($S.upscaler) { 'game' { 'off' } default { [string]$S.upscaler } }
    $S.picFps = switch ([string]$S.fps) { '0' { '1000' } default { [string]$S.fps } }
    # fgx (the multiplier) is the truth; framegen is its old name and is kept for the
    # radio row (off | fsr3 = 2x). A saved file that has both takes fgx; one that has
    # only framegen (older launcher) is read from it. Anything but off or 2x keeps its
    # multiplier, so 3x-6x survive the fold both ways.
    $S.fgx = if ([string]$S.fgx -match '^[1-9]$') { [string]$S.fgx }
        else { switch ([string]$S.framegen) { 'fsr3' { '2' } 'off' { '0' } '' { '0' } default { [string]$S.framegen } } }
    $S.amb = [string]$S.ambient; $S.slift = [string]$S.shadowLift
    foreach ($g in $groups.Keys) {
        $name = $groups[$g][[string]$S[$g]]; if (-not $name) { $name = @($groups[$g].Values)[0] }
        $ui[$name].IsChecked = $true
    }
    $ui.swHud.IsChecked = [bool]$S.hud; $ui.swMouse.IsChecked = [bool]$S.mouse; $ui.swMnk.IsChecked = [bool]$S.mnk
    $ui.swTear.IsChecked = [bool]$S.tearing; $ui.swDs.IsChecked = [bool]$S.dscache; $ui.swPort.IsChecked = [bool]$S.portconst
    $ui.swEarlyDepth.IsChecked = [bool]$S.earlyDepth; $ui.swNoBack.IsChecked = [bool]$S.noBack
    $ui.swSoftViews.IsChecked = [bool]$S.softViews; $ui.swTexNoWait.IsChecked = [bool]$S.texNoWait; $ui.swThin.IsChecked = [bool]$S.thin
    $ui.swUseMenu.IsChecked = [bool]$S.useMenu; $ui.swBvh.IsChecked = [bool]$S.bvh
    $ui.swMfg.IsChecked = ([string]$S.mfgUnlocker -eq '1')
    $ui.txtExtra.Text = [string]$S.extra
    Set-Combo $ui.cbProfile $profiles $S.profile
    Set-Combo $ui.cbRes $resolutions $S.resolution
    $script:Loading = $false
}
function Read-UiSettings {
    foreach ($g in $groups.Keys) {
        foreach ($kv in $groups[$g].GetEnumerator()) { if ($ui[$kv.Value].IsChecked) { $S[$g] = $kv.Key } }
    }
    $S.bench = [int]$S.bench
    $S.profile = Get-ComboKey $ui.cbProfile; $S.resolution = Get-ComboKey $ui.cbRes
    $S.hud = [bool]$ui.swHud.IsChecked; $S.mouse = [bool]$ui.swMouse.IsChecked; $S.mnk = [bool]$ui.swMnk.IsChecked
    $S.tearing = [bool]$ui.swTear.IsChecked; $S.dscache = [bool]$ui.swDs.IsChecked; $S.portconst = [bool]$ui.swPort.IsChecked
    $S.earlyDepth = [bool]$ui.swEarlyDepth.IsChecked; $S.noBack = [bool]$ui.swNoBack.IsChecked
    $S.softViews = [bool]$ui.swSoftViews.IsChecked; $S.texNoWait = [bool]$ui.swTexNoWait.IsChecked; $S.thin = [bool]$ui.swThin.IsChecked
    $S.useMenu = [bool]$ui.swUseMenu.IsChecked; $S.bvh = [bool]$ui.swBvh.IsChecked
    if ($ui.swMfg.IsChecked) { $S.mfgUnlocker = '1' } else { $S.mfgUnlocker = '0' }
    # every page shows the same choices: fold them back onto the primary keys
    $S.console = [string]$S.picCon
    $S.upscaler = switch ($S.picDlss) { 'off' { 'game' } default { [string]$S.picDlss } }
    $S.fps = switch ([string]$S.picFps) { '1000' { '0' } default { [string]$S.picFps } }
    $S.framegen = switch ([string]$S.fgx) { '0' { 'off' } '2' { 'fsr3' } default { [string]$S.fgx } }
    $S.ambient = [string]$S.amb; $S.shadowLift = [string]$S.slift
    $S.extra = $ui.txtExtra.Text
}
function Update-Notes([switch]$SaveMenu) {
    if ($script:Loading) { return }
    Read-UiSettings
    # keep the game's own settings file in step with UI edits, never from -Probe/-Shot
    # or the background refresh timer (which would overwrite changes made in-game via F1)
    if ($SaveMenu -and -not $Test) { try { Save-MenuSettings (Get-MenuPairs $S) } catch { } }
    $ui.menuFileLine.Text = Get-MenuFile
    $dlss = [bool](Get-StreamlineDir); $ffx = [bool](Get-FidelityFxDir)
    foreach ($n in 'upDlaa', 'upQ', 'upB', 'upP') { $ui[$n].IsEnabled = $dlss }
    $ui.noteUp.Text = if ($dlss) { 'DLSS and DLAA give a sharper picture. The CPU sets the frame rate here, so expect clarity, not speed.' } else { 'NVIDIA files are needed for DLSS (Tools > DLSS + FSR files).' }
    $fgOn = [string]$S.fgx -ne '0'
    # FSR 3 never runs without DLSS upscaling (play.rs 481-489: with the title's own
    # FidelityFX the title stopped a few seconds in), and needs AMD's files.
    $needsDlss = $fgOn -and $S.upscaler -eq 'game'
    $ui.noteFg.Text = if ($needsDlss) { "Frame generation needs a DLSS upscaler: with the game's own FSR the game stops a few seconds in." }
        elseif ($fgOn -and -not $ffx) { 'AMD files are needed (Tools > DLSS + FSR files).' }
        else { 'Doubles the frames shown. Smoother, with a little more input delay.' }
    $ui.noteFg.Foreground = Get-Brush $(if ($needsDlss) { 'Pink' } elseif ($fgOn -and -not $ffx) { 'Warn' } else { 'Mute' })
    $ui.btnPlay.IsEnabled = -not $needsDlss
    $ui.btnBench.IsEnabled = -not $needsDlss
    # Picture page
    $sDlss = [bool](Get-StreamlineDir)
    foreach ($n in 'pdQ', 'pdB', 'pdP', 'pdUP', 'pdDLAA') { $ui[$n].IsEnabled = $sDlss }
    $ui.notePicCon.Text = if ($S.picCon -eq 's') { 'Series S: the game picks the smaller console settings, much lighter. For a 10 GB card this is the steady choice.' } else { 'Series X: full lighting and detail, heavier. On a 10 GB card at 1440p it can run out of memory.' }
    $ui.noteDlss.Text = if (-not $sDlss) { 'NVIDIA files are needed for DLSS and DLAA (Tools page).' }
        elseif ($S.picDlss -eq 'dlaa') { 'DLAA draws at full resolution: the crispest, the heaviest.' }
        else { 'Quality is sharper, Performance is faster. Each Series S size is a DLSS mode.' }
    # Frame generation page
    $times = [string]$S.fgx
    $fgOn = $times -ne '0'
    # What 'auto' comes to on this card: the layer asks DLSS's generator first and the
    # card answers (RTX 40 and newer), else FSR 3 runs. The notes follow the one that will.
    $hasDlssFg = Test-DlssFrameGen
    $effType = if ($S.fgType -eq 'auto') { if ($hasDlssFg) { 'dlss' } else { 'fsr' } } else { [string]$S.fgType }
    $dlssFg = $effType -in 'dlss', 'fsr4'
    $ui.noteFgx.Text = if (-not $fgOn) { 'Off. Frame generation shows more frames than the game renders; 2x is twice.' }
        elseif ($dlssFg -and -not $sDlss) { 'DLSS frame generation needs the NVIDIA files (Tools page) and DLSS upscaling on.' }
        elseif ($effType -eq 'fsr' -and -not $ffx) { 'AMD files are needed for FSR 3 frame generation (Tools page).' }
        elseif ($effType -eq 'fsr' -and [int]$times -gt 2) { 'FSR 3 runs 2x here. More needs an RTX 50 card (DLSS), or the MFG Unlocker mod below.' }
        elseif ($effType -eq 'dlss' -and [int]$times -ge 3) { 'More than 2x needs an RTX 50 card, or the MFG Unlocker mod below.' }
        elseif ($S.fgType -eq 'auto' -and -not $hasDlssFg) { "Auto on this card is FSR 3: shows $times x the frames. Motion is smoother; your input still answers at the real rate." }
        else { "Shows $times x the frames. Motion is smoother; your input still answers at the real rate." }
    $ui.noteFgx.Foreground = Get-Brush $(if (($dlssFg -and -not $sDlss -and $fgOn) -or ($effType -eq 'fsr' -and -not $ffx -and $fgOn)) { 'Warn' } else { 'Mute' })
    $ui.noteMfg.Text = switch ($S.mfgUnlocker) { '1' { 'On: the mod is fetched at the next start (about 1 MB) and DLSS frame generation is unlocked. F1 turns it off again.' } default { 'Off. Not needed on an RTX 40 or 50.' } }
    # Lighting page
    $ui.noteAmb.Text = if ($S.amb -eq '') { 'No light estimate: rooms and shadows are darker, a little faster.' } else { 'Light for places the game lights with its ray tracing, made without it. Higher is brighter in shade.' }
    $heavy = @(Get-HeavyApps)
    # EZBG_SHOT_CLEAN=1 with -Shot: the status line as it reads with nothing heavy
    # running (the README's picture is taken on a working machine).
    if ($env:EZBG_SHOT_CLEAN -eq '1') { $heavy = @() }
    $ui.warnApps.Text = if ($heavy.Count) { "Running now: $($heavy -join ', '). Close them for more CPU and video memory." } else { '' }
    $eff = Get-EffectiveState $S
    $ui.cmdLine.Text = 'ezbg ' + ((Get-EzbgArgs $eff 'play') -join ' ')
    $ui.presetS.IsChecked = ($S.console -eq 's' -and $S.upscaler -eq 'game' -and $S.framegen -eq 'off' -and $times -eq '0')
    $ui.presetX.IsChecked = ($S.console -eq 'x' -and $S.upscaler -eq 'game' -and $times -eq '0')
    $ui.presetSharp.IsChecked = ($S.console -eq 's' -and $S.upscaler -eq 'dlaa' -and $times -eq '0')
}

if ($S.useMenu -and (Test-Path -LiteralPath (Get-MenuFile))) {
    $effInit = Get-EffectiveState $S
    foreach ($k in $effInit.Keys) { $S[$k] = $effInit[$k] }
}
Show-Settings
foreach ($g in $groups.Values) { foreach ($n in $g.Values) { $ui[$n].Add_Checked({ Update-Notes -SaveMenu }) } }
$ui.cbProfile.Add_SelectionChanged({ Update-Notes -SaveMenu }); $ui.cbRes.Add_SelectionChanged({ Update-Notes -SaveMenu })
foreach ($n in 'swHud', 'swMouse', 'swMnk', 'swTear', 'swDs', 'swPort', 'swEarlyDepth', 'swNoBack', 'swSoftViews', 'swTexNoWait', 'swThin', 'swUseMenu', 'swBvh', 'swMfg') { $ui[$n].Add_Click({ Update-Notes -SaveMenu }) }

    # A preset that turns frame generation off writes framegen = 'off'. The multiplier
    # (fgx) is what the run reads, and on load fgx wins whenever it holds 1-9: so a
    # preset that wants it off clears the multiplier too, or 2x set earlier stays on.
    function Use-Preset([hashtable]$P) {
        Read-UiSettings
        if ($P.Contains('framegen') -and $P['framegen'] -eq 'off' -and -not $P.Contains('fgx')) { $P = $P.Clone(); $P['fgx'] = '0' }
        foreach ($k in $P.Keys) { $S[$k] = $P[$k] }
        Show-Settings; Update-Notes -SaveMenu
    }
$ui.presetS.Add_Click({ Use-Preset @{ console = 's'; fps = '60'; upscaler = 'game'; framegen = 'off' } })
$ui.presetX.Add_Click({ Use-Preset @{ console = 'x'; fps = '30'; upscaler = 'game'; framegen = 'off' } })
$ui.presetSharp.Add_Click({ Use-Preset @{ console = 's'; fps = '60'; upscaler = $(if (Get-StreamlineDir) { 'dlaa' } else { 'game' }); framegen = 'off' } })

# ---- actions --------------------------------------------------------------------
function Confirm-Heavy {
    $heavy = @(Get-HeavyApps)
    if (-not $heavy.Count) { return $true }
    $r = [Windows.MessageBox]::Show("These are running: $($heavy -join ', ').`n`nThey take CPU time and video memory from the game. Close them first for the best frame rate.`n`nStart anyway?", 'EZBG', 'YesNo', 'Warning')
    return [string]$r -eq 'Yes'
}
$ui.btnPlay.Add_Click({
    Read-UiSettings; Save-Settings $S
    $eff = Get-EffectiveState $S
    if (Confirm-Heavy) { Start-Ezbg (Get-EzbgArgs $eff 'play') (Get-RunSwitches $eff) }
})
$ui.btnBench.Add_Click({
    Read-UiSettings; Save-Settings $S
    $eff = Get-EffectiveState $S
    if (Confirm-Heavy) { Start-Ezbg (Get-EzbgArgs $eff 'play' $S.bench) (Get-RunSwitches $eff) }
})

function Update-Runs {
    $ui.lvRuns.Items.Clear()
    $dir = Get-Path2 'runs'
    if (-not (Test-Path -LiteralPath $dir)) { return }
    foreach ($d in (Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name -Descending | Select-Object -First 50)) {
        $sum = Join-Path $d.FullName 'summary.json'
        if (-not (Test-Path -LiteralPath $sum)) { continue }
        try { $j = Get-Content -LiteralPath $sum -Raw | ConvertFrom-Json } catch { continue }
        # A run that ended before it measured anything (a crash at start, a run closed
        # early) has a summary with no numbers, or no frames block at all: read it as
        # "none" instead of throwing. Under Set-StrictMode a missing property is an
        # error, so each level is looked up by name.
        $median = $null; $low = $null
        # (a block can be present and null: the value is tested, not only the property)
        $framesProp = $j.PSObject.Properties['frames']
        $frames = if ($null -ne $framesProp) { $framesProp.Value } else { $null }
        if ($frames) {
            $fpsProp = $frames.PSObject.Properties['Fps']
            if ($null -ne $fpsProp -and $fpsProp.Value) {
                $m = $fpsProp.Value.PSObject.Properties['Median']; if ($null -ne $m) { $median = $m.Value }
                $p = $fpsProp.Value.PSObject.Properties['P10']; if ($null -ne $p) { $low = $p.Value }
            }
        }
        [void]$ui.lvRuns.Items.Add([pscustomobject]@{
            Run = $d.Name; Profile = $j.profile; Median = $(if ($null -ne $median) { $median } else { '-' }); Low = $(if ($null -ne $low) { $low } else { '-' })
            Minutes = $j.minutes; Verdict = (@($j.verdict) -join ', '); Path = $d.FullName })
    }
}
$ui.btnRefresh.Add_Click({ Update-Runs })
$ui.btnReport.Add_Click({
    $it = $ui.lvRuns.SelectedItem
    if ($it) { $r = Join-Path $it.Path 'report.html'; if (Test-Path -LiteralPath $r) { Start-Process $r } }
})

function Get-SaveRoot {
    $title = Get-ChildItem -LiteralPath (Join-Path (Get-Path2 'data') (Get-ProfileSource $S.profile)) -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
    return $title.FullName
}
function Update-Saves {
    $ui.lvSaves.Items.Clear()
    $root = Get-SaveRoot; if (-not $root) { return }
    foreach ($d in (Get-ChildItem -LiteralPath $root -Directory | Where-Object Name -like 'saves*' | Sort-Object LastWriteTime -Descending)) {
        [void]$ui.lvSaves.Items.Add([pscustomobject]@{
            Name = $(if ($d.Name -eq 'saves') { 'saves  (in use)' } else { $d.Name })
            Taken = $d.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
            Files = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -ErrorAction SilentlyContinue).Count
            Path = $d.FullName })
    }
}
$ui.btnBackup.Add_Click({
    $root = Get-SaveRoot; if (-not $root) { return }
    $from = Join-Path $root 'saves'
    if (Test-Path -LiteralPath $from) { Copy-Item -LiteralPath $from -Destination (Join-Path $root ('saves-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))) -Recurse }
    Update-Saves
})
$ui.btnRestore.Add_Click({
    $it = $ui.lvSaves.SelectedItem; if (-not $it) { return }
    $root = Get-SaveRoot; $live = Join-Path $root 'saves'
    if ($it.Path -eq $live) { return }
    if (Get-Process -Name 'victory' -ErrorAction SilentlyContinue) { [void][Windows.MessageBox]::Show('Close the game first.', 'EZBG'); return }
    $r = [Windows.MessageBox]::Show("Put back $(Split-Path $it.Path -Leaf)?`n`nThe save folder in use is copied aside first, so nothing is lost.", 'EZBG', 'YesNo', 'Question')
    if ([string]$r -ne 'Yes') { return }
    if (Test-Path -LiteralPath $live) { Rename-Item -LiteralPath $live -NewName ('saves-before-restore-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
    Copy-Item -LiteralPath $it.Path -Destination $live -Recurse
    Update-Saves
})

$tools = @(
    @('Doctor', 'Checks game files, memory, page file, drivers and tools.', 'Run', { Start-Ezbg @('doctor') }),
    @('Page file', 'Turns the D: page file on right now (asks for admin).', 'Fix', { Start-Ezbg @('fix', '-Pagefile') }),
    @('Prepare shaders', 'Translates every shader ahead, so the first run does not stall.', 'Prepare', { Start-Ezbg @('prepare') }),
    @('Build', 'Builds the runtime with every EZBG patch.', 'Build', { Start-Ezbg @('build') }),
    @('Warm pipelines', 'Builds the pipelines the last runs used (what the game would otherwise make in its first minutes).', 'Warm', { Start-Ezbg @('warm') }),
    @('Status', 'Sources, builds and the last run at a glance.', 'Show', { Start-Ezbg @('status') }),
    @('DLSS + FSR files', 'NVIDIA Streamline (276 MB) and AMD FidelityFX (30 MB), from their GitHub, hashes checked.', 'Get', {
        $r = [Windows.MessageBox]::Show("Download from the vendors' GitHub:`n`n- NVIDIA Streamline SDK v2.14.16 (about 276 MB), for DLSS`n- AMD FidelityFX SDK v2.4.0 frame generation (about 30 MB), for FSR 3`n`nContinue?", 'EZBG', 'YesNo', 'Question')
        if ([string]$r -eq 'Yes') { Start-Console "& '$(Join-Path $Root 'scripts\get-upscalers.ps1')'" }
    }),
    @('MFG Unlocker (mod)', 'A third-party mod that unlocks DLSS frame generation on RTX 20/30. Downloaded from its author, hash checked. NVIDIA does not support it.', 'Get', {
        $r = [Windows.MessageBox]::Show("Fetch MFG Unlocker (someone else's MIT mod, github.com/dashdogy/MFG-Unlocker)?`n`nIt is not NVIDIA's and is not tested with EZBG. NVIDIA's own frame generation on RTX 40/50 does not need it.`n`nAMD's FSR 3 (2x) works without it on older cards.", 'EZBG', 'YesNo', 'Warning')
        if ([string]$r -eq 'Yes') { Start-Console "& '$(Join-Path (Get-Path2 'src') 'vnv\scripts\get-mfg-unlocker.ps1')' -To (Join-Path $env:LOCALAPPDATA 'victory\mfg-unlocker')" }
    }),
    @('DXC 1.8 (validator)', "Microsoft's DirectX Shader Compiler 1.8.2405, the pair the GDK ships. Checks translated shaders; 25 MB, Microsoft-signed.", 'Get', {
        $r = [Windows.MessageBox]::Show("Download Microsoft's DXC 1.8.2405 from github.com/microsoft/DirectXShaderCompiler (about 25 MB)?`n`nThe files are checked for Microsoft's signature. Nothing is installed; they go into the EZBG sdk folder.", 'EZBG', 'YesNo', 'Question')
        if ([string]$r -eq 'Yes') { Start-Console "& '$(Join-Path $Root 'scripts\get-dxc.ps1')'" }
    })
)
foreach ($t in $tools) {
    $card = [Windows.Controls.Border]::new(); $card.Style = $win.Resources['CardBox']; $card.Margin = [Windows.Thickness]::new(0, 0, 12, 12)
    $sp = [Windows.Controls.StackPanel]::new()
    $h = [Windows.Controls.TextBlock]::new(); $h.Text = $t[0]; $h.FontSize = 15; $h.FontWeight = 'Bold'; $h.Foreground = Get-Brush 'Ink'
    $d = [Windows.Controls.TextBlock]::new(); $d.Text = $t[1]; $d.TextWrapping = 'Wrap'; $d.Foreground = Get-Brush 'Mute'; $d.Margin = [Windows.Thickness]::new(0, 6, 0, 12); $d.MinHeight = 36
    $b = [Windows.Controls.Button]::new(); $b.Style = $win.Resources['Ghost']; $b.Content = $t[2]; $b.HorizontalAlignment = 'Left'
    $b.Add_Click($t[3])
    [void]$sp.Children.Add($h); [void]$sp.Children.Add($d); [void]$sp.Children.Add($b)
    $card.Child = $sp; [void]$ui.pageTools.Children.Add($card)
}

# ---- window chrome ----------------------------------------------------------------
$ui.titleBar.Add_MouseLeftButtonDown({ $win.DragMove() })
$ui.btnClose.Add_Click({ $win.Close() })
$ui.btnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.btnMenuOpen.Add_Click({ if (Test-Path -LiteralPath (Get-MenuFile)) { Invoke-Item -LiteralPath (Get-MenuFile) } else { Start-Console "notepad '$(Get-MenuFile)'" } })
$ui.btnRestoreDefaults.Add_Click({
    $r = [Windows.MessageBox]::Show("Put every setting back to the launcher's defaults?`n`nThe F1 settings file is deleted too: the game's own F1 choices are reset. Your game saves are kept.", 'EZBG', 'YesNo', 'Question')
    if ([string]$r -ne 'Yes') { return }
    Reset-MenuSettings
    # Back to defaults, in the table every handler already holds. (An assignment
    # here would make a copy local to this handler; the others would keep the old one.)
    $defaults = Read-Settings
    foreach ($k in @($S.Keys)) { [void]$S.Remove($k) }
    foreach ($k in $defaults.Keys) { $S[$k] = $defaults[$k] }
    Save-Settings $S
    Show-Settings; Update-Notes
})
$ui.btnPreload.Add_Click({ Read-UiSettings; Save-Settings $S; Start-Ezbg @('play', (Get-ProfileSource $S.profile), '-Profile', $S.profile, '-Preload') })
$ui.btnClearShaders.Add_Click({
    $r = [Windows.MessageBox]::Show("Delete every translated shader and made pipeline?`n`nThe next start translates them again (a few minutes). Do this when the picture breaks in a way that survives a restart.", 'EZBG', 'YesNo', 'Warning')
    if ([string]$r -eq 'Yes') { Start-Ezbg @('clean-shaders', (Get-ProfileSource $S.profile)) }
})
# -Probe and -Shot render and leave: they must not save the launcher's choices or the
# game's F1 settings file, or a test with a changed state would leave them changed.
$Test = [bool]($Probe -or $Shot)
$win.Add_Closing({ if (-not $Test) { Read-UiSettings; Save-Settings $S } })
$timer = [Windows.Threading.DispatcherTimer]::new(); $timer.Interval = [TimeSpan]::FromSeconds(5)
$timer.Add_Tick({ Update-Notes }); $timer.Start()
Update-Chips; Update-Notes

if ($Probe) {
    "pages: " + (($pages.Keys | ForEach-Object { $pages[$_][1] }) -join ', ')
    "play: ezbg " + ((Get-EzbgArgs $S 'play') -join ' ')
    "switches: " + (((Get-RunSwitches $S).GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')
    "chips: " + (($ui.chips.Children | ForEach-Object { $_.Child.Text }) -join ' | ')
    "tools: $($ui.pageTools.Children.Count)"
    $timer.Stop(); return
}
if ($Shot) {
    $ui[$Page].IsChecked = $true
    $win.Add_ContentRendered({
        $win.Dispatcher.BeginInvoke([Action]{
            $bmp = [Windows.Media.Imaging.RenderTargetBitmap]::new([int]$win.ActualWidth, [int]$win.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($win)
            $enc = [Windows.Media.Imaging.PngBitmapEncoder]::new(); $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $fs = [IO.File]::Create($Shot); $enc.Save($fs); $fs.Close()
            $win.Close()
        }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) | Out-Null
    })
    $win.Left = -3000
}
[void]$win.ShowDialog()
