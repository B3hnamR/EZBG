# Console UX for EZBG: banners, chips, gauges, ASCII sparklines, confirmations.
# ASCII only.

$script:UiPalette = @{
    Accent = 'Cyan'; Good = 'Green'; Warn = 'Yellow'; Bad = 'Red'; Muted = 'DarkGray'; Text = 'Gray'; Hot = 'Magenta'
}

function Write-Chip([string]$Text, [ValidateSet('accent', 'good', 'warn', 'bad', 'muted')][string]$Kind = 'muted') {
    $color = switch ($Kind) { 'accent' { $script:UiPalette.Accent } 'good' { $script:UiPalette.Good } 'warn' { $script:UiPalette.Warn } 'bad' { $script:UiPalette.Bad } default { $script:UiPalette.Muted } }
    Write-Host ("[{0}]" -f $Text.ToUpperInvariant()) -ForegroundColor $color -NoNewline
    Write-Host ' ' -NoNewline
}

function Write-Kv([string]$Key, [string]$Value, [string]$Note = '') {
    Write-Host ("  {0,-22}" -f $Key) -ForegroundColor $script:UiPalette.Muted -NoNewline
    Write-Host $Value -ForegroundColor $script:UiPalette.Text -NoNewline
    if ($Note) { Write-Host ("  {0}" -f $Note) -ForegroundColor $script:UiPalette.Muted -NoNewline }
    Write-Host ''
}

function Write-Rule([string]$Title = '') {
    $width = 68
    if ($Title) {
        Write-Host ('-- ' + $Title + ' ') -ForegroundColor $script:UiPalette.Accent -NoNewline
        Write-Host ('-' * [math]::Max(0, $width - $Title.Length - 4)) -ForegroundColor $script:UiPalette.Muted
    } else {
        Write-Host ('-' * $width) -ForegroundColor $script:UiPalette.Muted
    }
}

function Write-Gauge([string]$Label, [double]$Value, [double]$Max, [string]$Unit = '', [ValidateSet('good', 'warn', 'bad', 'accent')][string]$Kind = 'accent') {
    $frac = if ($Max -le 0) { 0 } else { [math]::Min(1.0, [math]::Max(0.0, $Value / $Max)) }
    $width = 28
    $fill = [int][math]::Round($frac * $width)
    $color = switch ($Kind) { 'good' { $script:UiPalette.Good } 'warn' { $script:UiPalette.Warn } 'bad' { $script:UiPalette.Bad } default { $script:UiPalette.Accent } }
    Write-Host ("  {0,-12} " -f $Label) -ForegroundColor $script:UiPalette.Muted -NoNewline
    Write-Host ('#' * $fill) -ForegroundColor $color -NoNewline
    Write-Host ('.' * ($width - $fill)) -ForegroundColor 'DarkGray' -NoNewline
    Write-Host (" {0:N0}{1}/{2:N0}{1}" -f $Value, $Unit, $Max) -ForegroundColor $script:UiPalette.Text
}

function Get-Sparkline([double[]]$Values, [int]$Width = 40) {
    $glyphs = [char[]]' .:-=+*#%@'
    if (-not $Values -or $Values.Count -eq 0) { return (' ' * $Width) }
    $slice = @($Values | Select-Object -Last $Width)
    $min = ($slice | Measure-Object -Minimum).Minimum
    $max = ($slice | Measure-Object -Maximum).Maximum
    $span = [math]::Max(1e-9, $max - $min)
    $sb = New-Object System.Text.StringBuilder
    foreach ($v in $slice) {
        $idx = [int][math]::Round((($v - $min) / $span) * ($glyphs.Count - 1))
        [void]$sb.Append($glyphs[$idx])
    }
    $pad = $Width - $slice.Count
    return ((' ' * $pad) + $sb.ToString())
}

function Read-Choice([string]$Question, [string[]]$Options, [int]$Default = 0) {
    Write-Host ''
    Write-Host ("  {0}" -f $Question) -ForegroundColor $script:UiPalette.Text
    for ($i = 0; $i -lt $Options.Count; $i++) {
        $mark = if ($i -eq $Default) { '>' } else { ' ' }
        Write-Host ("  {0} {1}. {2}" -f $mark, ($i + 1), $Options[$i]) -ForegroundColor $(if ($i -eq $Default) { $script:UiPalette.Accent } else { $script:UiPalette.Muted })
    }
    Write-Host ("  Enter for {0}: " -f ($Default + 1)) -ForegroundColor $script:UiPalette.Muted -NoNewline
    $raw = Read-Host
    if (-not $raw) { return $Options[$Default] }
    $n = 0
    if ([int]::TryParse($raw, [ref]$n) -and $n -ge 1 -and $n -le $Options.Count) { return $Options[$n - 1] }
    return $Options[$Default]
}

function Confirm-Do([string]$Question) {
    Write-Host ("  {0} [y/N] " -f $Question) -ForegroundColor $script:UiPalette.Text -NoNewline
    $a = Read-Host
    return ($a -match '^(y|yes)$')
}
