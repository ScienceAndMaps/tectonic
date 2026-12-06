<#
.SYNOPSIS
  Writes a readable page per volcano for search engines (and people arriving from them), plus sitemap.xml:

    volcano/<slug>/index.html   ->  https://scienceandmaps.github.io/tectonic/volcano/<slug>/

  Unlike the share pages (v/<slug>, which jump straight to the map), these are plain HTML that Google reads directly:
  name, type, country, elevation, eruption history, the Smithsonian description, the 3D sketch image, webcams, most-
  cited papers and the nearest volcanoes, with buttons to open the live map or the 3D viewer. The map itself is
  unchanged. Pages are only rewritten when their text changes; pages for volcanoes no longer in the data are removed.

  .\scripts\Make-VolcanoPages.ps1                  # all pages and the sitemap
  .\scripts\Make-VolcanoPages.ps1 -Only semeru     # just these pages (for trying a change); no sitemap or removals
#>
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/', [string[]]$Only = @())

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$enc = New-Object Text.UTF8Encoding $false
function Esc([string]$s) { [Net.WebUtility]::HtmlEncode($s) }
$inv = [Globalization.CultureInfo]::InvariantCulture

# ---- data ----
$text = [IO.File]::ReadAllText((Join-Path $root 'data/volcanoes.js'), $enc)
$m = [regex]::Match($text, 'window\.VOLCANOES = (\[.*\]);', 'Singleline')
if (-not $m.Success) { throw 'No volcano list found in data/volcanoes.js' }
if ($PSVersionTable.PSVersion.Major -ge 7) { $volcs = @($m.Groups[1].Value | ConvertFrom-Json) }
else {
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $volcs = @($ser.DeserializeObject($m.Groups[1].Value))
}
if ($volcs.Count -lt 1000) { throw "Only $($volcs.Count) volcanoes in data/volcanoes.js; not writing pages." }
$volcs = @($volcs | Where-Object { $_.slug })

$cams = @{}; $papers = @{}
$camFile = Join-Path $root 'data/webcams.csv'; $paperFile = Join-Path $root 'data/papers.csv'
if (Test-Path $camFile) { Import-Csv $camFile -Encoding UTF8 | Where-Object { -not $_.status } | ForEach-Object { if (-not $cams[$_.volcano_id]) { $cams[$_.volcano_id] = @() }; $cams[$_.volcano_id] += $_ } }
if (Test-Path $paperFile) { Import-Csv $paperFile -Encoding UTF8 | Where-Object { $_.title } | ForEach-Object { if (-not $papers[$_.volcano_id]) { $papers[$_.volcano_id] = @() }; $papers[$_.volcano_id] += $_ } }

# ---- nearest volcanoes (great-circle distance) ----
$n = $volcs.Count; $rad = [Math]::PI / 180
$lat = New-Object double[] $n; $lon = New-Object double[] $n
for ($i = 0; $i -lt $n; $i++) { $lat[$i] = [double]$volcs[$i].lat * $rad; $lon[$i] = [double]$volcs[$i].lon * $rad }
function Get-Nearest([int]$i, [int]$k = 6) {
    $d = New-Object 'System.Collections.Generic.List[object]'
    $si = [Math]::Sin($lat[$i]); $ci = [Math]::Cos($lat[$i])
    for ($j = 0; $j -lt $n; $j++) {
        if ($j -eq $i) { continue }
        # (-1.0 and 1.0 below, not -1 and 1: whole numbers make PowerShell pick the integer Max/Min, rounding to 0 km)
        $c = $si * [Math]::Sin($lat[$j]) + $ci * [Math]::Cos($lat[$j]) * [Math]::Cos($lon[$j] - $lon[$i])
        $d.Add([pscustomobject]@{ j = $j; km = 6371 * [Math]::Acos([Math]::Max(-1.0, [Math]::Min(1.0, $c))) })
    }
    $d | Sort-Object km | Select-Object -First $k
}

# ---- one page ----
function Format-Num($x) { ([double]$x).ToString('#,0', $inv) }
function Get-Kind($v) {
    $k = (("$($v.type)" -replace '\((es|s)\)$', '').Trim()); if (-not $k) { $k = 'Volcano' }
    if ($v.elev -ne $null -and [double]$v.elev -lt 0) { $k = "Underwater $($k.ToLowerInvariant())" }
    $k
}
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

function Get-Page($v, [int]$i) {
    $slug = $v.slug; $country = "$($v.country)"
    # GVP files some names back to front ("Ojos del Salado, Nevados", "Chillan, Nevados de"): read them the right way
    $name = "$($v.name)"; if ($name -match '^(.+?), (.+)$') { $name = "$($Matches[2]) $($Matches[1])" }
    $kind = Get-Kind $v; $kindLow = $kind.ToLowerInvariant()
    # in a sentence, "a shield volcano" / "a complex volcano" (the type alone reads oddly)
    $kindSentence = if ($kindLow -match '(shield|complex)$') { "$kindLow volcano" } else { $kindLow }
    $a = if ($kindLow -match '^[aeiou]') { 'an' } else { 'a' }
    $url = "${Site}volcano/$slug/"
    $hasElev = $v.elev -ne $null -and "$($v.elev)" -ne ''
    $elev = if ($hasElev) { [double]$v.elev } else { $null }
    $elevTxt = if ($hasElev) { if ($elev -lt 0) { "$(Format-Num (-$elev)) m below sea level" } else { "$(Format-Num $elev) m ($(Format-Num ($elev * 3.28084)) ft)" } } else { '' }

    # last eruption, as on the map
    $last = if ($v.lastStart) { "$($v.lastStart)$(if ($v.lastEnd) { " &ndash; $($v.lastEnd)" })" }
            elseif ($v.lastYear) { $y = [int]$v.lastYear; if ($y -lt 0) { "$(Format-Num (-$y)) BCE" } else { "$y" } } else { '' }
    if ($last -and $v.lastVei -ne $null -and "$($v.lastVei)" -ne '') { $last += " &middot; VEI $([int]$v.lastVei)" }
    $lastPlain = if ($v.lastYear) { $y = [int]$v.lastYear; if ($y -lt 0) { "$(Format-Num (-$y)) BCE" } elseif ($y -lt 1000) { "$y CE" } else { "$y" } } else { '' }

    # where it is, in words: "in the Philippines", "on the Chile-Argentina border", "on the ocean floor"
    # (GVP files sea-floor volcanoes far from any country under "Undersea Features")
    $undersea = $country -eq 'Undersea Features'
    $where = if ($undersea) { 'on the ocean floor' }
             elseif ($country -match '^[^-]+-[^-]+$') { "on the $country border" }
             elseif ($country -match '^(United |Philippines|Netherlands|DR Congo|Comoros|Maldives|Bahamas)|Islands$') { "in the $country" }
             else { "in $country" }
    $placeTitle = if ($undersea) { '' } else { ", $country" }
    $place = if ($undersea) { 'Ocean floor' } else { $country }
    $volcWord = if ($name -match '(?i)volcan|caldera|field|complex|seamount|ridge|\bmount\b|\bcones?\b|segment|zone|\bat \d') { '' } else { ' Volcano' }

    # the sentence that leads the page (and its meta description)
    $s1 = "$name is $a $kindSentence $where"
    if ($hasElev -and $elev -ge 0) { $s1 += ", rising to $(Format-Num $elev) m" } elseif ($hasElev) { $s1 += ", $(Format-Num (-$elev)) m below sea level" }
    $s1 += '.'
    $s2 = if ($lastPlain) { " It last erupted in $lastPlain." } else { '' }
    $lead = "$s1$s2 Explore it in 3D, and see it on the live map of eruptions, earthquakes and ash clouds."
    $metaDesc = "$s1$s2 3D terrain sketch, eruption history, webcams and research, on the live volcano and earthquake map."

    $titlePlain = "$name$volcWord$placeTitle - 3D Sketch, Eruptions & Webcams | Global Tectonic Activity"
    $title = (Esc $titlePlain).Replace(' - 3D Sketch', ' &ndash; 3D Sketch')
    $img3d = Join-Path $root "previews/3d/$slug.jpg"
    $imgUrl = if (Test-Path -LiteralPath $img3d) { "${Site}previews/3d/$slug.jpg" } else { "${Site}og_preview.jpg" }
    $mapUrl = "../../?v=$slug"; $url3d = "../../?v=$slug&amp;3d=1"

    $facts = @()
    if ($elevTxt) { $facts += ,@('Elevation', $elevTxt) }
    $facts += ,@('Type', (Esc $kind))
    $facts += ,@('Country', (Esc $country))
    if ($v.region) { $facts += ,@('Region', (Esc $v.region)) }
    if ($last) { $facts += ,@('Last eruption', $last) }
    if ($v.nSince) { $facts += ,@('Since 1960', "$($v.nSince) eruption$(if ([int]$v.nSince -ne 1) { 's' })$(if ($v.maxVeiSince -ne $null -and "$($v.maxVeiSince)" -ne '') { " &middot; max VEI $([int]$v.maxVeiSince)" })") }
    if ($v.nTotal) { $facts += ,@('Holocene', "$($v.nTotal) confirmed eruption$(if ([int]$v.nTotal -ne 1) { 's' })") }
    if ($v.tectonic) { $facts += ,@('Setting', (Esc $v.tectonic)) }
    if ($v.rock) { $facts += ,@('Rock', (Esc $v.rock)) }
    $facts += ,@('Position', [string]::Format($inv, '{0:0.000}, {1:0.000}', [double]$v.lat, [double]$v.lon))
    $factsHtml = ($facts | ForEach-Object { "      <dt>$($_[0])</dt><dd>$($_[1])</dd>" }) -join "`n"

    $descHtml = if ($v.desc) { "    <h2>About $(Esc $name)</h2>`n    <div class=""desc"">" + ((("$($v.desc)" -split '\s{2,}') | Where-Object { $_ } | ForEach-Object { "<p>$(Esc $_.Trim())</p>" }) -join '') + "</div>`n    <p class=""src"">Description: <a href=""https://volcano.si.edu/volcano.cfm?vn=$($v.id)"">Global Volcanism Program, Smithsonian Institution</a></p>" } else { '' }

    $camHtml = ''
    if ($cams[$v.id]) {
        $camHtml = "    <h2>Webcams</h2>`n    <ul class=""plain"">" + (($cams[$v.id] | ForEach-Object { "<li><a href=""$(Esc $_.url)"" rel=""nofollow noopener"">$(Esc $_.label)</a> &middot; $(Esc $_.operator)</li>" }) -join '') + "</ul>"
    }
    $paperHtml = ''
    if ($papers[$v.id]) {
        $paperHtml = "    <h2>Most-cited research</h2>`n    <ul class=""plain"">" + (($papers[$v.id] | Sort-Object { [int]$_.rank } | ForEach-Object {
            "<li><a href=""$(Esc $_.url)"" rel=""noopener"">$(Esc $_.title)</a><br><span class=""src"">$(Esc $_.year)$(if ($_.journal) { " &middot; $(Esc $_.journal)" }) &middot; cited $(Esc $_.cited_by) times</span></li>" }) -join '') + "</ul>"
    }
    $near = Get-Nearest $i
    $nearHtml = "    <h2>Nearby volcanoes</h2>`n    <div class=""near"">" + (($near | ForEach-Object { $w = $volcs[$_.j]; "<a href=""../$($w.slug)/"">$(Esc $w.name) <span>$(Format-Num $_.km) km</span></a>" }) -join '') + "</div>"

    $ld = [ordered]@{
        '@context' = 'https://schema.org'; '@type' = 'Mountain'; name = $name; url = $url; description = "$s1$s2"; image = $imgUrl
        geo = [ordered]@{ '@type' = 'GeoCoordinates'; latitude = [double]$v.lat; longitude = [double]$v.lon }
        containedInPlace = [ordered]@{ '@type' = 'Country'; name = $country }
    }
    if ($hasElev) { $ld.geo.elevation = "$elev m" }
    $crumbs = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'BreadcrumbList'; itemListElement = @(
        [ordered]@{ '@type' = 'ListItem'; position = 1; name = 'Global Tectonic Activity'; item = $Site },
        [ordered]@{ '@type' = 'ListItem'; position = 2; name = $name; item = $url }) }
    # (</ can't appear inside a script block)
    $ldJson = (($ld | ConvertTo-Json -Depth 5 -Compress) -replace '</', '<\/'); $crumbJson = (($crumbs | ConvertTo-Json -Depth 5 -Compress) -replace '</', '<\/')

@"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<!-- generated by scripts/Make-VolcanoPages.ps1 from the site's data; edit the script, not this page -->
<meta name="description" content="$(Esc $metaDesc)">
<link rel="canonical" href="$url">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Global Tectonic Activity">
<meta property="og:title" content="$(Esc $titlePlain)">
<meta property="og:description" content="$(Esc $metaDesc)">
<meta property="og:url" content="$url">
<meta property="og:image" content="$imgUrl">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="../../icons/icon-192.png">
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,600..700&family=Instrument+Sans:wght@400;500;600&display=swap" rel="stylesheet">
<style>
$CSS
</style>
<script type="application/ld+json">$ldJson</script>
<script type="application/ld+json">$crumbJson</script>
<script data-goatcounter="https://tectonic.goatcounter.com/count" async src="https://gc.zgo.at/count.js"></script>
</head>
<body>
<div class="wrap">
  <div class="top"><a class="site" href="../../">Global Tectonic Activity</a><span class="crumbs"><a href="../../">Live map</a> &rsaquo; $(Esc $place) &rsaquo; $(Esc $name)</span></div>
  <h1>$(Esc $name)</h1>
  <div class="meta">$(Esc $kind) &middot; $(Esc $place)</div>
  <p class="lead">$(Esc $lead)</p>
  <div class="go"><a class="main" href="$mapUrl">Open on the live map</a><a href="$url3d">Explore in 3D</a></div>
  <figure><a href="$url3d"><img src="$imgUrl" width="1200" height="630" alt="3D terrain sketch of $(Esc $name), $(Esc $country), with contour lines" loading="eager"></a>
    <figcaption>3D terrain sketch of $(Esc $name), drawn from AWS Terrain Tiles elevation data. Open it in 3D to turn it, change the vertical scale and cut through the crater.</figcaption></figure>
  <main>
    <h2>Key facts</h2>
    <dl>
$factsHtml
    </dl>
$descHtml
$camHtml
$paperHtml
$nearHtml
  </main>
  <footer>
    <p><a href="../../">Global Tectonic Activity</a>: a live map of volcanoes, earthquakes and volcanic ash clouds worldwide, with a 3D terrain sketch of every volcano.
    Sources: <a href="https://volcano.si.edu">Global Volcanism Program, Smithsonian Institution</a> &middot; <a href="https://earthquake.usgs.gov">USGS</a> &middot; <a href="https://registry.opendata.aws/terrain-tiles/">AWS Terrain Tiles</a> &middot; <a href="https://openalex.org">OpenAlex</a>.</p>
  </footer>
</div>
</body>
</html>
"@
}

# ---- write ----
$dir = Join-Path $root 'volcano'; New-Item -ItemType Directory -Force $dir | Out-Null
$written = 0; $keep = @{}
for ($i = 0; $i -lt $volcs.Count; $i++) {
    $v = $volcs[$i]
    if ($Only.Count -and $Only -notcontains $v.slug) { continue }
    $folder = Join-Path $dir $v.slug; $path = Join-Path $folder 'index.html'
    $keep[$v.slug] = $true
    $html = (Get-Page $v $i) -replace "`r`n", "`n"
    if (-not (Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path, $enc) -ne $html) {
        New-Item -ItemType Directory -Force $folder | Out-Null
        [IO.File]::WriteAllText($path, $html, $enc); $written++
    }
}
if ($Only.Count) { Write-Host "Volcano pages: $written of $($keep.Count) written (-Only: no sitemap or removals)"; return }

$removed = 0
Get-ChildItem -LiteralPath $dir -Directory | Where-Object { -not $keep[$_.Name] } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse; $removed++ }

# sitemap: the map, then every volcano page
$urls = @($Site) + @($volcs | ForEach-Object { "${Site}volcano/$($_.slug)/" })
$sm = "<?xml version=""1.0"" encoding=""UTF-8""?>`n<urlset xmlns=""http://www.sitemaps.org/schemas/sitemap/0.9"">`n" +
      (($urls | ForEach-Object { "  <url><loc>$(Esc $_)</loc></url>" }) -join "`n") + "`n</urlset>`n"
$smPath = Join-Path $root 'sitemap.xml'
if (-not (Test-Path $smPath) -or [IO.File]::ReadAllText($smPath, $enc) -ne $sm) { [IO.File]::WriteAllText($smPath, $sm, $enc) }
Write-Host "Volcano pages: $($keep.Count) in volcano/ ($written written, $removed removed); sitemap.xml: $($urls.Count) addresses"
