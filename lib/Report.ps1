# Run report: one self-contained HTML page per run (no network, no CDN), and
# the run list. Reads summary.json, frames.csv, samples.csv and meta.json.
# ASCII only.

function Get-RunDirs([int]$Count = 0) {
    $runs = Get-Path2 'runs'
    $dirs = @(Get-ChildItem -LiteralPath $runs -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if ($Count -gt 0) { $dirs = @($dirs | Select-Object -First $Count) }
    return $dirs
}

function Get-RunSummary([string]$RunDir) {
    $sum = Join-Path $RunDir 'summary.json'
    if (-not (Test-Path -LiteralPath $sum)) { return $null }
    return Get-Content -LiteralPath $sum -Raw | ConvertFrom-Json
}

function Get-Prop($Object, [string]$Path) {
    $o = $Object
    foreach ($p in $Path -split '\.') {
        if ($null -eq $o) { return $null }
        $prop = $o.PSObject.Properties[$p]
        if (-not $prop) { return $null }
        $o = $prop.Value
    }
    return $o
}

function Show-Runs([int]$Count = 15) {
    $dirs = @(Get-RunDirs $Count)
    if (-not $dirs.Count) { Write-Log 'no runs yet: ezbg play' 'warn'; return }
    Write-Head 'runs (newest first)'
    Write-Host ('  {0,-22} {1,-8} {2,7} {3,7} {4,7} {5,-9} {6,8} {7,8}  {8}' -f 'run', 'profile', 'median', 'low', 'min', 'bound', 'vram', 'commit', 'verdict') -ForegroundColor DarkGray
    foreach ($d in $dirs) {
        $s = Get-RunSummary $d.FullName
        if (-not $s) { Write-Host ('  {0,-22} (no summary: run still going, or ended before EZBG wrote one)' -f $d.Name) -ForegroundColor DarkGray; continue }
        $fmt = { param($v, $f) if ($null -eq $v) { '-' } else { $f -f $v } }
        $verdict = @($s.verdict) -join ','
        $color = if ($verdict -eq 'closed-cleanly') { 'Green' } elseif ($verdict) { 'Yellow' } else { 'Gray' }
        Write-Host ('  {0,-22} {1,-8} {2,7} {3,7} {4,7} {5,-9} {6,8} {7,8}  ' -f $d.Name.Substring(0, [math]::Min(22, $d.Name.Length)), $s.profile,
            (& $fmt (Get-Prop $s 'frames.Fps.Median') '{0:N1}'), (& $fmt (Get-Prop $s 'frames.Fps.P10') '{0:N1}'), (& $fmt (Get-Prop $s 'frames.Fps.Min') '{0:N1}'),
            ((Get-Prop $s 'frames.Bound') ?? '-'), (& $fmt (Get-Prop $s 'machine.VramPeakMiB') '{0:N0}M'), (& $fmt (Get-Prop $s 'machine.CommitPeakGiB') '{0:N1}G')) -NoNewline
        Write-Host $verdict -ForegroundColor $color
    }
    Write-Host ''
    Write-Log 'open one: ezbg report <run name>   (newest when no name)' 'info'
}

function ConvertTo-JsArray([object[]]$Rows, [string[]]$Columns) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('[')
    $first = $true
    foreach ($r in $Rows) {
        if (-not $first) { [void]$sb.Append(',') }
        $first = $false
        $vals = foreach ($c in $Columns) {
            $p = $r.PSObject.Properties[$c]
            $v = if ($p) { $p.Value } else { $null }
            $d = 0.0
            if ($null -ne $v -and [double]::TryParse("$v", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) } else { 'null' }
        }
        [void]$sb.Append('[' + ($vals -join ',') + ']')
    }
    [void]$sb.Append(']')
    return $sb.ToString()
}

function Read-SemiCsv([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return @() }
    $lines = @(Get-Content -LiteralPath $File)
    if ($lines.Count -lt 2) { return @() }
    return @($lines | ConvertFrom-Csv -Delimiter ';')
}

function ConvertTo-HtmlText([string]$Text) {
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function New-RunReport([string]$RunDir) {
    $s = Get-RunSummary $RunDir
    if (-not $s) { throw "no summary.json in $RunDir" }
    $metaFile = Join-Path $RunDir 'meta.json'
    $meta = if (Test-Path -LiteralPath $metaFile) { Get-Content -LiteralPath $metaFile -Raw | ConvertFrom-Json } else { $null }
    $frames = Read-SemiCsv (Join-Path $RunDir 'frames.csv')
    $samples = Read-SemiCsv (Join-Path $RunDir 'samples.csv')

    $prev = $null
    foreach ($d in Get-RunDirs) {
        if ($d.Name -ge (Split-Path $RunDir -Leaf)) { continue }
        $ps = Get-RunSummary $d.FullName
        if ($ps -and $ps.profile -eq $s.profile -and (Get-Prop $ps 'frames.Fps.Median')) { $prev = $ps; break }
    }

    $num = { param($v, $f) if ($null -eq $v) { '&ndash;' } else { $f -f $v } }
    $fpsMed = Get-Prop $s 'frames.Fps.Median'
    $delta = ''
    if ($prev -and $null -ne $fpsMed) {
        $d = $fpsMed - (Get-Prop $prev 'frames.Fps.Median')
        $sign = if ($d -ge 0) { '+' } else { '' }
        $delta = '<span class="delta {0}">{1}{2:N1} vs {3}</span>' -f $(if ($d -ge 0) { 'up' } else { 'down' }), $sign, $d, (ConvertTo-HtmlText $prev.run)
    }
    $verdicts = @($s.verdict)
    $vClass = if ($verdicts -contains 'closed-cleanly') { 'good' } elseif ($verdicts.Count) { 'bad' } else { 'warn' }
    $vIcon = if ($vClass -eq 'good') { '&#10003;' } else { '&#9888;' }
    $bound = Get-Prop $s 'frames.Bound'
    $boundText = switch ($bound) { 'gpu' { 'GPU-bound' } 'cpu-runtime' { 'CPU: runtime' } 'cpu-game' { 'CPU: game code' } default { '&ndash;' } }
    $boundHint = switch ($bound) {
        'gpu' { 'the card is the limit: lower -Resolution, or a lighter profile' }
        'cpu-runtime' { 'the runtime preparing submissions is the limit: mfq costs more here, mffast less' }
        'cpu-game' { 'the game code itself is the limit: -Resolution will not help much; close background apps' }
        default { 'needs frame reports in the log' }
    }

    $tiles = @(
        @{ k = 'Median fps'; v = (& $num $fpsMed '{0:N1}'); n = $delta },
        @{ k = 'Low fps (p10)'; v = (& $num (Get-Prop $s 'frames.Fps.P10') '{0:N1}'); n = ('min {0}' -f (& $num (Get-Prop $s 'frames.Fps.Min') '{0:N1}')) },
        @{ k = 'Frame time'; v = (& $num (Get-Prop $s 'frames.Ms.Median') '{0:N0} ms'); n = ('p90 {0}' -f (& $num (Get-Prop $s 'frames.Ms.P90') '{0:N0} ms')) },
        @{ k = 'Bottleneck'; v = $boundText; n = $boundHint },
        @{ k = 'Peak VRAM'; v = (& $num (Get-Prop $s 'machine.VramPeakMiB') '{0:N0} MiB'); n = ('GPU util median {0}' -f (& $num (Get-Prop $s 'machine.GpuUtilMedian') '{0:N0}%')) },
        @{ k = 'Peak commit'; v = (& $num (Get-Prop $s 'machine.CommitPeakGiB') '{0:N1} GiB'); n = ('of {0} limit' -f (& $num (Get-Prop $s 'machine.CommitLimitGiB') '{0:N1} GiB')) }
    )
    $tileHtml = ($tiles | ForEach-Object { '<div class="tile"><div class="k">{0}</div><div class="v">{1}</div><div class="n">{2}</div></div>' -f $_.k, $_.v, $_.n }) -join "`n"

    $settings = ''
    if ($meta -and $meta.applied) {
        $rows = foreach ($p in $meta.applied.PSObject.Properties) {
            $val = [string]$p.Value
            if ($val.Length -gt 90) { $val = $val.Substring(0, 87) + '... (' + $val.Length + ' chars)' }
            '<tr><td>{0}</td><td>{1}</td></tr>' -f (ConvertTo-HtmlText $p.Name), (ConvertTo-HtmlText $val)
        }
        $settings = $rows -join "`n"
    }
    $warnRows = (@($s.warnings) | Where-Object { $_ } | ForEach-Object {
        if ($_.PSObject.Properties['Count']) { '<tr><td class="num">{0}</td><td>{1}</td></tr>' -f $_.Count, (ConvertTo-HtmlText $_.Text) }
        else { '<tr><td class="num">1</td><td>{0}</td></tr>' -f (ConvertTo-HtmlText ([string]$_)) }
    }) -join "`n"
    if (-not $warnRows) { $warnRows = '<tr><td colspan="2" class="muted">none</td></tr>' }
    $machineLine = if ($meta -and $meta.machine) { ConvertTo-HtmlText ('{0} | {1} GB | {2} | driver {3}' -f $meta.machine.Cpu, $meta.machine.RamGiB, $meta.machine.Gpu, $meta.machine.Driver) } else { '' }

    $framesJs = ConvertTo-JsArray $frames @('t_s', 'fps', 'ms', 'cpu_ms', 'gpu_ms', 'draws', 'dropped', 'making')
    $samplesJs = ConvertTo-JsArray $samples @('t_s', 'vram_used_mib', 'committed_gib', 'commit_limit_gib', 'gpu_util', 'gpu_c', 'power_w', 'cpu_pct')
    $vramTotal = if ($meta -and $meta.machine -and $meta.machine.VramMiB) { [int]$meta.machine.VramMiB } else { 0 }

    $html = $script:ReportTemplate
    $html = $html.Replace('{{TITLE}}', (ConvertTo-HtmlText ('EZBG run ' + $s.run)))
    $html = $html.Replace('{{RUN}}', (ConvertTo-HtmlText $s.run))
    $html = $html.Replace('{{SUB}}', (ConvertTo-HtmlText ('{0} / {1} / {2} / {3} min / exit {4}' -f $s.source, $s.profile, ($s.console ?? 'console ?'), $s.minutes, $s.exit_code)))
    $html = $html.Replace('{{MACHINE}}', $machineLine)
    $html = $html.Replace('{{VCLASS}}', $vClass).Replace('{{VICON}}', $vIcon).Replace('{{VERDICT}}', (ConvertTo-HtmlText ($verdicts -join ', ')))
    $html = $html.Replace('{{TILES}}', $tileHtml)
    $html = $html.Replace('{{FRAMES}}', $framesJs).Replace('{{SAMPLES}}', $samplesJs).Replace('{{VRAMTOTAL}}', [string]$vramTotal)
    $html = $html.Replace('{{WARNCOUNT}}', [string]($s.warning_count ?? 0)).Replace('{{WARNROWS}}', $warnRows)
    $html = $html.Replace('{{SETTINGS}}', $settings)
    $html = $html.Replace('{{BRAND}}', (ConvertTo-HtmlText ('{0} {1}' -f $script:Ezbg.Name, $script:Ezbg.Version)))
    $out = Join-Path $RunDir 'report.html'
    Set-Content -LiteralPath $out -Value $html -Encoding utf8
    return $out
}

$script:ReportTemplate = @'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{{TITLE}}</title>
<style>
:root {
  color-scheme: dark;
  --bg: #111110; --surface-1: #1a1a19; --surface-2: #232321; --line: #383835;
  --text-primary: #f0efec; --text-secondary: #c3c2b7; --text-muted: #8f8e86;
  --series-1: #3987e5; --series-2: #d95926; --series-3: #199e70; --ref: #6b6a64;
  --good: #0ca30c; --warning: #fab219; --critical: #d03b3b;
}
@media (prefers-color-scheme: light) {
  :root {
    color-scheme: light;
    --bg: #f4f4f2; --surface-1: #fcfcfb; --surface-2: #f0efec; --line: #dcdbd6;
    --text-primary: #0b0b0b; --text-secondary: #52514e; --text-muted: #77766f;
    --series-1: #2a78d6; --series-2: #eb6834; --series-3: #1baf7a; --ref: #a3a29b;
  }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--text-primary); font: 14px/1.45 "Segoe UI", system-ui, sans-serif; }
main { max-width: 1180px; margin: 0 auto; padding: 28px 24px 48px; }
header { display: flex; flex-wrap: wrap; align-items: flex-end; gap: 12px 24px; margin-bottom: 20px; }
header h1 { margin: 0; font-size: 22px; font-weight: 650; letter-spacing: 0; }
header .sub { color: var(--text-secondary); }
header .machine { color: var(--text-muted); font-size: 12px; width: 100%; }
.brand { font-weight: 700; color: var(--text-muted); font-size: 12px; }
.verdict { margin-left: auto; display: inline-flex; gap: 8px; align-items: center; padding: 6px 12px; border-radius: 8px; background: var(--surface-1); border: 1px solid var(--line); font-weight: 600; }
.verdict .dot { font-size: 15px; }
.verdict.good .dot { color: var(--good); } .verdict.bad .dot { color: var(--critical); } .verdict.warn .dot { color: var(--warning); }
.tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin-bottom: 20px; }
.tile { background: var(--surface-1); border: 1px solid var(--line); border-radius: 10px; padding: 14px 16px; min-width: 0; }
.tile .k { color: var(--text-secondary); font-size: 12px; }
.tile .v { font-size: 26px; font-weight: 650; font-variant-numeric: tabular-nums; margin: 2px 0; }
.tile .n { color: var(--text-muted); font-size: 12px; }
.delta.up { color: var(--good); } .delta.down { color: var(--critical); }
.grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(520px, 1fr)); gap: 12px; }
.card { background: var(--surface-1); border: 1px solid var(--line); border-radius: 10px; padding: 14px 16px 10px; min-width: 0; }
.card h2 { margin: 0 0 2px; font-size: 14px; font-weight: 600; }
.card .what { color: var(--text-muted); font-size: 12px; margin-bottom: 6px; }
.legend { display: flex; gap: 14px; font-size: 12px; color: var(--text-secondary); margin-bottom: 4px; }
.legend i { display: inline-block; width: 14px; height: 2px; vertical-align: middle; margin-right: 6px; border-radius: 1px; }
svg { width: 100%; height: 220px; display: block; overflow: visible; }
svg .axis text { fill: var(--text-muted); font-size: 11px; font-variant-numeric: tabular-nums; }
svg .grid line { stroke: var(--line); stroke-width: 1; }
svg .ref line { stroke: var(--ref); stroke-dasharray: 4 4; }
svg .ref text { fill: var(--text-muted); font-size: 11px; }
svg .label { font-size: 11px; fill: var(--text-secondary); }
svg .hair { stroke: var(--text-muted); stroke-width: 1; }
.empty { color: var(--text-muted); padding: 60px 0; text-align: center; }
.tip { position: fixed; pointer-events: none; background: var(--surface-2); border: 1px solid var(--line); border-radius: 8px; padding: 8px 10px; font-size: 12px; color: var(--text-primary); box-shadow: 0 4px 14px rgba(0,0,0,.25); display: none; z-index: 5; font-variant-numeric: tabular-nums; }
.tip .row { display: flex; gap: 10px; justify-content: space-between; } .tip .row span:first-child { color: var(--text-secondary); }
.tip i { display: inline-block; width: 8px; height: 8px; border-radius: 50%; margin-right: 6px; }
section { margin-top: 20px; }
section h2 { font-size: 15px; margin: 0 0 8px; }
table { width: 100%; border-collapse: collapse; background: var(--surface-1); border: 1px solid var(--line); border-radius: 10px; overflow: hidden; font-size: 13px; }
td, th { padding: 7px 12px; border-bottom: 1px solid var(--line); text-align: left; vertical-align: top; word-break: break-word; }
th { color: var(--text-secondary); font-weight: 600; background: var(--surface-2); }
td.num { text-align: right; font-variant-numeric: tabular-nums; width: 70px; }
tr:last-child td { border-bottom: 0; }
td:first-child { font-family: Consolas, monospace; color: var(--text-secondary); }
.muted { color: var(--text-muted); }
details summary { cursor: pointer; color: var(--text-secondary); margin: 6px 0; }
footer { margin-top: 28px; color: var(--text-muted); font-size: 12px; }
</style>
</head>
<body>
<main>
<header>
  <div>
    <div class="brand">{{BRAND}}</div>
    <h1>Run {{RUN}}</h1>
    <div class="sub">{{SUB}}</div>
  </div>
  <div class="verdict {{VCLASS}}"><span class="dot">{{VICON}}</span>{{VERDICT}}</div>
  <div class="machine">{{MACHINE}}</div>
</header>

<div class="tiles">
{{TILES}}
</div>

<div class="grid">
  <div class="card">
    <h2>Frames per second</h2>
    <div class="what">One point per runtime frame report (every 5 s). Dashed lines: 20 and 30 fps.</div>
    <div id="c-fps"></div>
  </div>
  <div class="card">
    <h2>Where a frame's time goes</h2>
    <div class="what">Frame time, the runtime's time preparing submissions, and its time waiting for the GPU. What is left is the game's own code. Loading screens are left out.</div>
    <div class="legend"><span><i style="background:var(--series-1)"></i>frame ms</span><span><i style="background:var(--series-2)"></i>runtime prep ms</span><span><i style="background:var(--series-3)"></i>waiting for GPU ms</span></div>
    <div id="c-split"></div>
  </div>
  <div class="card">
    <h2>VRAM used (MiB)</h2>
    <div class="what">Sampled every 2 s. Dashed line: the card's total.</div>
    <div id="c-vram"></div>
  </div>
  <div class="card">
    <h2>Committed memory (GiB)</h2>
    <div class="what">The whole PC's commit charge. Dashed line: the commit limit (RAM + pagefile).</div>
    <div id="c-commit"></div>
  </div>
  <div class="card">
    <h2>Dropped draws and shaders compiling</h2>
    <div class="what">Dropped = draws skipped because their shader was still compiling. Spikes are the first-visit hitches; a warm cache flattens them.</div>
    <div class="legend"><span><i style="background:var(--series-1)"></i>dropped / frame</span><span><i style="background:var(--series-2)"></i>pipelines being made</span></div>
    <div id="c-draws"></div>
  </div>
  <div class="card">
    <h2>GPU load and temperature</h2>
    <div class="what">Utilisation % and core temperature in C, on the same 0-100 scale.</div>
    <div class="legend"><span><i style="background:var(--series-1)"></i>GPU util %</span><span><i style="background:var(--series-2)"></i>temp C</span></div>
    <div id="c-gpu"></div>
  </div>
</div>

<section>
  <h2>Warnings ({{WARNCOUNT}} lines, grouped)</h2>
  <table><tr><th class="num">count</th><th>message (numbers folded)</th></tr>
  {{WARNROWS}}
  </table>
</section>

<section>
  <details><summary>Settings this run used</summary>
  <table><tr><th>switch</th><th>value</th></tr>
  {{SETTINGS}}
  </table>
  </details>
</section>

<footer>Generated from summary.json, frames.csv and samples.csv in this run folder. Works offline.</footer>
</main>
<div class="tip" id="tip"></div>
<script>
const FRAMES = {{FRAMES}};
const SAMPLES = {{SAMPLES}};
const VRAM_TOTAL = {{VRAMTOTAL}};
const tip = document.getElementById('tip');
const css = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
function fmtT(s) { const m = Math.floor(s / 60), r = Math.round(s % 60); return m + ':' + String(r).padStart(2, '0'); }
function nice(max) { if (max <= 0) return 1; const p = Math.pow(10, Math.floor(Math.log10(max))); const f = max / p; return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * p; }
function chart(id, rows, series, opt) {
  const host = document.getElementById(id);
  const pts = rows.filter(r => series.some(s => r[s.i] !== null));
  if (pts.length < 2) { host.innerHTML = '<div class="empty">No data for this chart in this run.</div>'; return; }
  const W = 560, H = 220, L = 44, R = 14, T = 10, B = 24;
  const xs = pts.map(r => r[0]);
  const x0 = Math.min(...xs), x1 = Math.max(...xs);
  let ymax = opt.ymax || 0;
  pts.forEach(r => series.forEach(s => { if (r[s.i] !== null) ymax = Math.max(ymax, r[s.i]); }));
  (opt.refs || []).forEach(v => ymax = Math.max(ymax, v.v));
  if (opt.ymax && ymax <= opt.ymax) { ymax = opt.ymax; } else { const step = nice(ymax * 1.05 / 4); ymax = step * 4; }
  const X = v => L + (W - L - R) * (x1 === x0 ? 0 : (v - x0) / (x1 - x0));
  const Y = v => T + (H - T - B) * (1 - v / ymax);
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', `0 0 ${W} ${H}`);
  let g = '<g class="grid">';
  for (let k = 0; k <= 4; k++) { const v = ymax * k / 4; g += `<line x1="${L}" x2="${W - R}" y1="${Y(v)}" y2="${Y(v)}"/>`; }
  g += '</g><g class="axis">';
  for (let k = 0; k <= 4; k++) { const v = ymax * k / 4; g += `<text x="${L - 6}" y="${Y(v) + 4}" text-anchor="end">${opt.fmt ? opt.fmt(v) : Math.round(v)}</text>`; }
  for (let k = 0; k <= 4; k++) { const v = x0 + (x1 - x0) * k / 4; g += `<text x="${X(v)}" y="${H - 6}" text-anchor="middle">${fmtT(v)}</text>`; }
  g += '</g><g class="ref">';
  (opt.refs || []).forEach(rf => { g += `<line x1="${L}" x2="${W - R}" y1="${Y(rf.v)}" y2="${Y(rf.v)}"/><text x="${L + 6}" y="${Y(rf.v) - 4}" text-anchor="start">${rf.t}</text>`; });
  g += '</g>';
  series.forEach(s => {
    let d = '', pen = false;
    pts.forEach(r => { const v = r[s.i]; if (v === null) { pen = false; return; } d += (pen ? 'L' : 'M') + X(r[0]).toFixed(1) + ' ' + Y(v).toFixed(1); pen = true; });
    g += `<path d="${d}" fill="none" stroke="${css(s.c)}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>`;
  });
  if (series.length > 1) {
    const last = pts[pts.length - 1];
    const labs = series.filter(s => last[s.i] !== null).map(s => ({ n: s.n, y: Math.min(H - B - 4, Y(last[s.i]) - 6) })).sort((a, b) => b.y - a.y);
    for (let k = 1; k < labs.length; k++) if (labs[k - 1].y - labs[k].y < 12) labs[k].y = labs[k - 1].y - 12;
    labs.forEach(l => { g += `<text class="label" x="${X(last[0]) - 4}" y="${l.y}" text-anchor="end">${l.n}</text>`; });
  }
  g += `<line class="hair" id="${id}-h" x1="0" x2="0" y1="${T}" y2="${H - B}" style="display:none"/>`;
  series.forEach((s, k) => { g += `<circle id="${id}-d${k}" r="4" fill="${css(s.c)}" stroke="${css('--surface-1')}" stroke-width="2" style="display:none"/>`; });
  g += `<rect x="${L}" y="${T}" width="${W - L - R}" height="${H - T - B}" fill="transparent"/>`;
  svg.innerHTML = g;
  host.appendChild(svg);
  const hair = svg.querySelector('#' + id + '-h');
  svg.addEventListener('mousemove', e => {
    const box = svg.getBoundingClientRect();
    const vx = (e.clientX - box.left) / box.width * W;
    let best = pts[0];
    pts.forEach(r => { if (Math.abs(X(r[0]) - vx) < Math.abs(X(best[0]) - vx)) best = r; });
    hair.setAttribute('x1', X(best[0])); hair.setAttribute('x2', X(best[0])); hair.style.display = '';
    let html = `<div class="row"><span>time</span><b>${fmtT(best[0])}</b></div>`;
    series.forEach((s, k) => {
      const dot = svg.querySelector('#' + id + '-d' + k);
      if (best[s.i] === null) { dot.style.display = 'none'; return; }
      dot.setAttribute('cx', X(best[0])); dot.setAttribute('cy', Y(best[s.i])); dot.style.display = '';
      html += `<div class="row"><span><i style="background:${css(s.c)}"></i>${s.n}</span><b>${(opt.tfmt || (v => v.toFixed(1)))(best[s.i])}</b></div>`;
    });
    (opt.extra || []).forEach(x => { if (best[x.i] !== null && best[x.i] !== undefined) html += `<div class="row"><span>${x.n}</span><b>${best[x.i]}</b></div>`; });
    tip.innerHTML = html; tip.style.display = 'block';
    tip.style.left = Math.min(window.innerWidth - 190, e.clientX + 14) + 'px'; tip.style.top = (e.clientY + 14) + 'px';
  });
  svg.addEventListener('mouseleave', () => { tip.style.display = 'none'; hair.style.display = 'none'; series.forEach((s, k) => svg.querySelector('#' + id + '-d' + k).style.display = 'none'); });
}
chart('c-fps', FRAMES, [{ i: 1, n: 'fps', c: '--series-1' }], { refs: [{ v: 20, t: '20 fps' }, { v: 30, t: '30 fps' }], extra: [{ i: 2, n: 'ms/frame' }, { i: 5, n: 'draws' }] });
chart('c-split', FRAMES.filter(r => r[1] > 0.5 && r[5] >= 100), [{ i: 2, n: 'frame', c: '--series-1' }, { i: 3, n: 'prep', c: '--series-2' }, { i: 4, n: 'GPU wait', c: '--series-3' }], { tfmt: v => v.toFixed(1) + ' ms' });
chart('c-vram', SAMPLES, [{ i: 1, n: 'VRAM MiB', c: '--series-1' }], { refs: VRAM_TOTAL ? [{ v: VRAM_TOTAL, t: 'card total' }] : [], tfmt: v => Math.round(v) + ' MiB' });
const limit = SAMPLES.reduce((m, r) => Math.max(m, r[3] || 0), 0);
chart('c-commit', SAMPLES, [{ i: 2, n: 'committed', c: '--series-1' }], { refs: limit ? [{ v: limit, t: 'commit limit' }] : [], fmt: v => v.toFixed(0), tfmt: v => v.toFixed(1) + ' GiB' });
chart('c-draws', FRAMES, [{ i: 6, n: 'dropped', c: '--series-1' }, { i: 7, n: 'compiling', c: '--series-2' }], { tfmt: v => Math.round(v).toString(), extra: [{ i: 5, n: 'draws / frame' }] });
chart('c-gpu', SAMPLES, [{ i: 4, n: 'util %', c: '--series-1' }, { i: 5, n: 'temp C', c: '--series-2' }], { ymax: 100, tfmt: v => Math.round(v).toString(), extra: [{ i: 6, n: 'power W' }, { i: 7, n: 'game CPU %' }] });
</script>
</body>
</html>
'@
