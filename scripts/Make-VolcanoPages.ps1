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
. (Join-Path $PSScriptRoot 'PageCommon.ps1')   # $root, Esc, Format-Num, Get-Kind, the volcano list reader, $CSS

# ---- data ----
$volcs = @(Read-DataJs 'data/volcanoes.js' 'VOLCANOES')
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
function Get-Page($v, [int]$i) {
    $slug = $v.slug; $country = "$($v.country)"
    $name = Get-DisplayName $v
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
$PAGE_HEAD_LINKS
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

# sitemap: the map, the erupting-this-week page (Make-EruptingPage.ps1), then every volcano page
$urls = @($Site, "${Site}erupting/") + @($volcs | ForEach-Object { "${Site}volcano/$($_.slug)/" })
$sm = "<?xml version=""1.0"" encoding=""UTF-8""?>`n<urlset xmlns=""http://www.sitemaps.org/schemas/sitemap/0.9"">`n" +
      (($urls | ForEach-Object { "  <url><loc>$(Esc $_)</loc></url>" }) -join "`n") + "`n</urlset>`n"
$smPath = Join-Path $root 'sitemap.xml'
if (-not (Test-Path $smPath) -or [IO.File]::ReadAllText($smPath, $enc) -ne $sm) { [IO.File]::WriteAllText($smPath, $sm, $enc) }
Write-Host "Volcano pages: $($keep.Count) in volcano/ ($written written, $removed removed); sitemap.xml: $($urls.Count) addresses"
