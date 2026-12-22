# Shared by the scripts that write the plain HTML pages for search engines (Make-VolcanoPages.ps1, Make-EruptingPage.ps1):
# reading the volcano list, names and wording, and the pages' style. Dot-source it: . (Join-Path $PSScriptRoot 'PageCommon.ps1')

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$enc = New-Object Text.UTF8Encoding $false
$inv = [Globalization.CultureInfo]::InvariantCulture
function Esc([string]$s) { [Net.WebUtility]::HtmlEncode($s) }
function Format-Num($x) { ([double]$x).ToString('#,0', $inv) }

# window.X = <json>; from a data/*.js file (PowerShell 7 on GitHub; Windows PowerShell 5.1 locally)
function Read-DataJs([string]$file, [string]$var) {
    $text = [IO.File]::ReadAllText((Join-Path $root $file), $enc)
    $m = [regex]::Match($text, "window\.$var = ([\[{].*[\]}]);", 'Singleline')
    if (-not $m.Success) { throw "No window.$var found in $file" }
    # (a list comes out one item at a time: collect it with @(...))
    if ($PSVersionTable.PSVersion.Major -ge 7) { return $m.Groups[1].Value | ConvertFrom-Json }
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $ser.DeserializeObject($m.Groups[1].Value)
}
# the name/value pairs of a JSON object, whichever reader made it
function Get-Entries($o) {
    if ($o -is [Collections.IDictionary]) { foreach ($k in $o.Keys) { [pscustomobject]@{ Name = $k; Value = $o[$k] } } }
    elseif ($o) { $o.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } } }
}

# GVP files some names back to front ("Ojos del Salado, Nevados", "Chillan, Nevados de"): read them the right way
function Get-DisplayName($v) { $name = "$($v.name)"; if ($name -match '^(.+?), (.+)$') { $name = "$($Matches[2]) $($Matches[1])" }; $name }
# the everyday name, where it differs from GVP's ("Fujisan" -> "Mount Fuji", "Aira" -> "Sakurajima (Aira)"), and other
# names people use: data/common_names.csv (slug, name, also - split by ;), kept by hand
$COMMON = @{}
$commonFile = Join-Path $root 'data/common_names.csv'
if (Test-Path -LiteralPath $commonFile) { Import-Csv $commonFile -Encoding UTF8 | ForEach-Object { $COMMON["$($_.slug)"] = $_ } }
function Get-CommonName($v) { $c = $COMMON["$($v.slug)"]; if ($c -and $c.name) { "$($c.name)" } else { Get-DisplayName $v } }
# the names not already in the everyday name, GVP's own included (one at a time: collect with @(...))
function Get-OtherNames($v) {
    $c = $COMMON["$($v.slug)"]; if (-not $c) { return }
    $n = "$($c.name)"
    @(Get-DisplayName $v) + @("$($c.also)" -split ';') | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and $n.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -lt 0 } | Select-Object -Unique
}
function Join-Words($w) { $w = @($w); if ($w.Count -le 1) { "$($w -join '')" } else { ($w[0..($w.Count - 2)] -join ', ') + ' and ' + $w[-1] } }

# ---- dates, and what is current ----
$TODAY = (Get-Date).ToUniversalTime().Date
# "2026-12-21" from a time in a data file (PowerShell 7 reads those as dates, Windows PowerShell 5.1 as text)
function Get-IsoDay($x) { if ($x -is [datetime]) { $x.ToString('yyyy-MM-dd', $inv) } elseif ("$x" -match '^\d{4}-\d\d-\d\d') { $Matches[0] } else { '' } }
function Format-Day([string]$iso) { [datetime]::ParseExact($iso, 'yyyy-MM-dd', $inv).ToString('d MMMM yyyy', $inv) }
# is the weekly report the current one? It covers Thursday to Wednesday and comes out on the Thursday, so its last day is
# about 8 days old when the next is due; past 12, the Smithsonian's feed has stopped (as in December 2026)
function Test-WeekFresh([string]$week) {
    $m = [regex]::Match($week, '(\d{1,2} \w+ \d{4})\s*$'); $d = [datetime]::MinValue
    if (-not $m.Success -or -not [datetime]::TryParseExact($m.Groups[1].Value, 'd MMMM yyyy', $inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $true }
    ($TODAY - $d).TotalDays -le 12
}
# the volcanoes named in aviation ash warnings lately (Get-AshSeen.ps1): number -> last day
$ASHDAY = @{}
$ashSeenFile = Join-Path $root 'data/ash_seen.csv'
if (Test-Path -LiteralPath $ashSeenFile) { Import-Csv $ashSeenFile -Encoding UTF8 | ForEach-Object { $ASHDAY["$($_.volcano_id)"] = "$($_.last_seen)" } }
# that day, if in the last three days; else ''
function Get-RecentAsh($v) { $d = $ASHDAY["$($v.id)"]; if ($d -and $d -ge $TODAY.AddDays(-3).ToString('yyyy-MM-dd', $inv)) { $d } else { '' } }

function Get-Kind($v) {
    $k = (("$($v.type)" -replace '\((es|s)\)$', '').Trim()); if (-not $k) { $k = 'Volcano' }
    if ($v.elev -ne $null -and [double]$v.elev -lt 0) { $k = "Underwater $($k.ToLowerInvariant())" }
    $k
}
# GVP files sea-floor volcanoes far from any country under "Undersea Features"
function Get-Place($v) { if ("$($v.country)" -eq 'Undersea Features') { 'Ocean floor' } else { "$($v.country)" } }

# ---- countries (the country pages, country/<slug>/) ----
# GVP's country field: "Japan", "Chile-Argentina" (on a border), "Japan - administered by Russia",
# "France - claimed by Vanuatu", "Undersea Features". A volcano is listed on the page of every country named.
$UNDERSEA = 'Undersea volcanoes'
function Get-Countries($v) {
    $c = "$($v.country)"
    if ($c -eq 'Undersea Features') { return $UNDERSEA }
    $out = @()
    if ($c -match '^(.+?) - (?:administered|claimed) by (.+)$') { $out = @($Matches[1], $Matches[2]) }
    else { $out = @($c -split '-' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    $out   # (one at a time: collect with @(...))
}
function Get-CountrySlug([string]$c) {
    $s = $c.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    (($s.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-'))
}
# "Japan", "the Philippines", "the United States"
function Get-CountryPhrase([string]$c) { if ($c -match '^(United |Union |Philippines|Netherlands|DR Congo|Comoros|Maldives|Bahamas)|Islands$') { "the $c" } else { $c } }
# a country page's heading: "Volcanoes of Japan", "Undersea volcanoes"
function Get-HubTitle([string]$c) { if ($c -eq $UNDERSEA) { $UNDERSEA } else { "Volcanoes of $(Get-CountryPhrase $c)" } }
# where a volcano is, in a sentence: "in Japan", "on the Chile-Argentina border", "in Japan (administered by Russia)"
function Get-WherePhrase($v) {
    $c = "$($v.country)"
    if ($c -eq 'Undersea Features') { return 'on the ocean floor' }
    if ($c -match '^(.+?) - ((?:administered|claimed) by .+)$') { return "in $(Get-CountryPhrase $Matches[1]) ($($Matches[2]))" }
    if ($c -match '-') { return "on the $c border" }
    "in $(Get-CountryPhrase $c)"
}
# the year (for sorting) and words of a volcano's last eruption
function Get-LastYear($v) { if ($v.lastYear -ne $null -and "$($v.lastYear)" -ne '') { [int]$v.lastYear } else { $null } }
function Format-Year($y) { if ($y -eq $null) { '' } elseif ($y -lt 0) { "$(Format-Num (-$y)) BCE" } elseif ($y -lt 1000) { "$y CE" } else { "$y" } }

$PAGE_HEAD_LINKS = @'
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,600..700&family=Instrument+Sans:wght@400;500;600&display=swap" rel="stylesheet">
'@
$CSS = @'
:root { --paper: #f3eee2; --ink: #16140f; --ink-2: #2e2a24; --faint: #5c554b; --rule: rgba(22,20,15,.16); --red: #b23a29; }
* { box-sizing: border-box; }
html { background: var(--paper); color: var(--ink); font: 15px/1.55 "Instrument Sans", system-ui, -apple-system, "Segoe UI", sans-serif; -webkit-font-smoothing: antialiased; }
body { margin: 0; }
a { color: var(--ink); }
.wrap { max-width: 860px; margin: 0 auto; padding: 18px 22px 40px; }
.top { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; flex-wrap: wrap; font-size: 13px; color: var(--faint); }
.top a.site { font: 650 17px "Bricolage Grotesque", "Instrument Sans", sans-serif; color: var(--ink); text-decoration: none; letter-spacing: -.3px; }
.crumbs a { color: var(--faint); }
h1 { font: 650 44px/1.02 "Bricolage Grotesque", "Instrument Sans", sans-serif; letter-spacing: -1.2px; margin: 26px 0 6px; }
.meta { text-transform: uppercase; letter-spacing: .09em; font-size: 12.5px; font-weight: 500; color: var(--ink-2); }
.lead { font-size: 17px; margin: 14px 0 18px; color: var(--ink-2); max-width: 680px; }
.go { display: flex; gap: 10px; flex-wrap: wrap; margin: 0 0 22px; }
.go a { display: inline-block; padding: 8px 16px; border-radius: 18px; text-decoration: none; font-weight: 600; font-size: 14px; border: 1px solid #b98a5c; background: #f7e4ce; }
.go a.main { background: var(--red); border-color: var(--red); color: #fff; }
.go a:hover { filter: brightness(.95); }
figure { margin: 0 0 24px; }
figure img { display: block; width: 100%; height: auto; border-radius: 6px; border: 1px solid var(--rule); }
figcaption { font-size: 12.5px; color: var(--faint); margin-top: 6px; }
h2 { font: 600 12px "Instrument Sans", sans-serif; text-transform: uppercase; letter-spacing: .1em; color: var(--faint); margin: 30px 0 10px; }
dl { display: grid; grid-template-columns: max-content 1fr; gap: 4px 22px; margin: 0; }
dt { color: var(--faint); } dd { margin: 0; font-weight: 500; }
.desc { max-width: 720px; }
.src { font-size: 12.5px; color: var(--faint); }
ul.plain { list-style: none; padding: 0; margin: 0; } ul.plain li { margin: 0 0 8px; }
.near { display: flex; flex-wrap: wrap; gap: 6px; } .near a { padding: 4px 10px; border: 1px solid #d6cbb6; border-radius: 6px; text-decoration: none; font-size: 13.5px; background: rgba(255,255,255,.35); }
.near a span { color: var(--faint); font-size: 12px; }
footer { margin-top: 40px; padding-top: 14px; border-top: 1px solid var(--rule); font-size: 12.5px; color: var(--faint); }
footer a { color: var(--faint); }
@media (max-width: 600px) { .wrap { padding: 14px 16px 32px; } h1 { font-size: 34px; margin-top: 20px; } .lead { font-size: 15.5px; } dl { gap: 3px 14px; } }
'@

# ---- shared page parts (head, footer), JSON-LD, writing only what changed ----
# ($Site comes from the calling script)
function Get-PageHead([string]$title, [string]$titlePlain, [string]$desc, [string]$url, [string]$img, [string]$up, [string[]]$ld, [string]$extraCss) {
@"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<!-- generated from the site's data by the scripts in scripts/ (Make-*.ps1); edit those, not this page -->
<meta name="description" content="$(Esc $desc)">
<link rel="canonical" href="$url">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Global Tectonic Activity">
<meta property="og:title" content="$(Esc $titlePlain)">
<meta property="og:description" content="$(Esc $desc)">
<meta property="og:url" content="$url">
<meta property="og:image" content="$img">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="${up}icons/icon-192.png">
$PAGE_HEAD_LINKS
<style>
$CSS
$extraCss
</style>
$(($ld | ForEach-Object { "<script type=""application/ld+json"">$_</script>" }) -join "`n")
<script data-goatcounter="https://tectonic.goatcounter.com/count" async src="https://gc.zgo.at/count.js"></script>
</head>
"@
}
function Get-Footer([string]$up) {
@"
  <footer>
    <p>More: <a href="${up}erupting/">Volcanoes erupting this week</a> &middot; <a href="${up}country/">Volcanoes by country</a> &middot; <a href="${up}open-data/">Open data</a></p>
    <p><a href="$up">Global Tectonic Activity</a>: a live map of volcanoes, earthquakes and volcanic ash clouds worldwide, with a 3D terrain sketch of every volcano.
    Sources: <a href="https://volcano.si.edu">Global Volcanism Program, Smithsonian Institution</a> &middot; <a href="https://earthquake.usgs.gov">USGS</a> &middot; <a href="https://registry.opendata.aws/terrain-tiles/">AWS Terrain Tiles</a>.</p>
  </footer>
"@
}
function ConvertTo-Ld($o) { (($o | ConvertTo-Json -Depth 6 -Compress) -replace '</', '<\/') }
# sitemap.xml's dates: when each page last changed (<lastmod>), as address -> yyyy-mm-dd
function Get-SitemapDates {
    $d = @{}; $p = Join-Path $root 'sitemap.xml'
    if (Test-Path -LiteralPath $p) { foreach ($m in [regex]::Matches([IO.File]::ReadAllText($p, $enc), '<loc>([^<]+)</loc><lastmod>([^<]+)</lastmod>')) { $d[$m.Groups[1].Value] = $m.Groups[2].Value } }
    $d
}
# marks these pages (already in the sitemap) as changed today
function Set-SitemapDates([string[]]$urls) {
    $p = Join-Path $root 'sitemap.xml'; if (-not $urls -or -not (Test-Path -LiteralPath $p)) { return }
    $set = @{}; foreach ($u in $urls) { $set[$u] = $true }
    $day = $TODAY.ToString('yyyy-MM-dd', $inv)
    $lines = ([IO.File]::ReadAllText($p, $enc) -replace "`r`n", "`n") -split "`n" | ForEach-Object {
        if ($_ -match '<loc>([^<]+)</loc>' -and $set.ContainsKey($Matches[1])) { "  <url><loc>$($Matches[1])</loc><lastmod>$day</lastmod></url>" } else { $_ } }
    [void](Write-IfChanged $p ($lines -join "`n"))
}
function Write-IfChanged([string]$path, [string]$html) {
    $html = $html -replace "`r`n", "`n"
    if ((Test-Path -LiteralPath $path) -and [IO.File]::ReadAllText($path, $enc) -eq $html) { return $false }
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [IO.File]::WriteAllText($path, $html, $enc); $true
}

