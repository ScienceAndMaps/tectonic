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
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/', [string[]]$Only = @(), [string[]]$Country = @())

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
    $undersea = $country -eq 'Undersea Features'
    $where = Get-WherePhrase $v
    $placeTitle = if ($undersea) { '' } else { ", $($country -replace ' - .*$', '')" }
    $place = Get-Place $v
    # the breadcrumb's country (or countries), each linking to its country page
    $placeLinks = (@(Get-Countries $v) | ForEach-Object { "<a href=""../../country/$(Get-CountrySlug $_)/"">$(Esc $(if ($_ -eq $UNDERSEA) { 'Ocean floor' } else { $_ }))</a>" }) -join ' / '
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
    $c1 = @(Get-Countries $v)[0]
    $crumbs = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'BreadcrumbList'; itemListElement = @(
        [ordered]@{ '@type' = 'ListItem'; position = 1; name = 'Global Tectonic Activity'; item = $Site },
        [ordered]@{ '@type' = 'ListItem'; position = 2; name = (Get-HubTitle $c1); item = "${Site}country/$(Get-CountrySlug $c1)/" },
        [ordered]@{ '@type' = 'ListItem'; position = 3; name = $name; item = $url }) }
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
  <div class="top"><a class="site" href="../../">Global Tectonic Activity</a><span class="crumbs"><a href="../../">Live map</a> &rsaquo; $placeLinks &rsaquo; $(Esc $name)</span></div>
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
    <p>More: <a href="../../erupting/">Volcanoes erupting this week</a> &middot; <a href="../../country/">Volcanoes by country</a> &middot; <a href="../../open-data/">Open data</a></p>
    <p><a href="../../">Global Tectonic Activity</a>: a live map of volcanoes, earthquakes and volcanic ash clouds worldwide, with a 3D terrain sketch of every volcano.
    Sources: <a href="https://volcano.si.edu">Global Volcanism Program, Smithsonian Institution</a> &middot; <a href="https://earthquake.usgs.gov">USGS</a> &middot; <a href="https://registry.opendata.aws/terrain-tiles/">AWS Terrain Tiles</a> &middot; <a href="https://openalex.org">OpenAlex</a>.</p>
  </footer>
</div>
</body>
</html>
"@
}

# ---- country pages (country/<slug>/) and the list of countries (country/) ----
$CSS_COUNTRY = @'
table.vt { width: 100%; border-collapse: collapse; font-size: 14px; }
table.vt th { text-align: left; font-weight: 600; font-size: 11.5px; text-transform: uppercase; letter-spacing: .08em; color: var(--faint); padding: 0 10px 6px 0; border-bottom: 1px solid var(--rule); }
table.vt td { padding: 6px 10px 6px 0; border-bottom: 1px solid var(--rule); vertical-align: top; }
table.vt td.n { white-space: nowrap; font-variant-numeric: tabular-nums; }
table.vt a { font-weight: 600; text-decoration: none; } table.vt a:hover { text-decoration: underline; }
ul.cols { columns: 3 210px; column-gap: 26px; list-style: none; padding: 0; margin: 0; } ul.cols li { margin: 0 0 6px; break-inside: avoid; }
ul.cols span { color: var(--faint); font-size: 13px; }
@media (max-width: 600px) { table.vt .ty { display: none; } }
'@
function Get-RecentKey($v) { $y = Get-LastYear $v; if ($y -eq $null) { -99999 } else { $y } }
function Get-LatestDate($v) { @("$($v.lastEnd)", "$($v.lastStart)") | Where-Object { $_ } | Sort-Object -Descending | Select-Object -First 1 }

function Get-CountryPage([string]$c, $list) {
    $cslug = Get-CountrySlug $c; $url = "${Site}country/$cslug/"; $up = '../../'
    $hub = Get-HubTitle $c; $undersea = $c -eq $UNDERSEA
    $phrase = Get-CountryPhrase $c; $phraseCap = $phrase.Substring(0, 1).ToUpperInvariant() + $phrase.Substring(1)
    $list = @($list | Sort-Object @{ e = { Get-RecentKey $_ }; Descending = $true }, @{ e = { Get-LatestDate $_ }; Descending = $true }, @{ e = { Get-DisplayName $_ } })
    $n = $list.Count; $nRecent = @($list | Where-Object { $_.nSince -and [int]$_.nSince -gt 0 }).Count
    $latest = $list[0]; $latestYear = Get-LastYear $latest
    $high = $list | Where-Object { $_.elev -ne $null -and "$($_.elev)" -ne '' } | Sort-Object { [double]$_.elev } -Descending | Select-Object -First 1
    $vWord = if ($n -eq 1) { 'volcano' } else { 'volcanoes' }

    # the opening sentences (and the description)
    $s1 = if ($undersea) { "$n $vWord on the ocean floor, away from any country's waters, $(if ($n -eq 1) { 'has' } else { 'have' }) been active in the last 12,000 years (the Holocene)" }
          else { "$phraseCap has $n $vWord active in the last 12,000 years (the Holocene)" }
    $s1 += if ($nRecent -eq 0) { $(if ($n -eq 1) { ', which has not erupted since 1960.' } else { ', none of which has erupted since 1960.' }) }
           elseif ($n -eq 1) { ', which has erupted since 1960.' } else { ", $nRecent of which $(if ($nRecent -eq 1) { 'has' } else { 'have' }) erupted since 1960." }
    $s2 = ''
    if ($n -gt 1 -and $high -and [double]$high.elev -gt 0) { $s2 += " The highest is $(Get-DisplayName $high) at $(Format-Num $high.elev) m" }
    if ($latestYear -ne $null) { $s2 += "$(if ($s2) { ', and the' } else { ' The' }) most recent eruption was at $(Get-DisplayName $latest) in $(Format-Year $latestYear)" }
    if ($s2) { $s2 += '.' }
    $lead = "$s1$s2 Each has a page with its eruption history and a 3D terrain sketch, and all are on the live map of eruptions, earthquakes and ash clouds."
    $metaDesc = "$s1$s2 Eruption history, 3D sketches and a live map of eruptions, earthquakes and ash clouds."

    $titlePlain = "$hub - Map, Eruptions & 3D Sketches | Global Tectonic Activity"
    $title = (Esc $titlePlain).Replace(' - Map,', ' &ndash; Map,')
    $imgV = $list | Where-Object { Test-Path -LiteralPath (Join-Path $root "previews/3d/$($_.slug).jpg") } | Select-Object -First 1
    $img = if ($imgV) { "${Site}previews/3d/$($imgV.slug).jpg" } else { "${Site}og_preview.jpg" }

    $rows = ($list | ForEach-Object {
        $e = if ($_.elev -ne $null -and "$($_.elev)" -ne '') { $x = [double]$_.elev; if ($x -lt 0) { "$(Format-Num (-$x)) m below sea level" } else { "$(Format-Num $x) m" } } else { '' }
        $where = if (@(Get-Countries $_).Count -gt 1) { "<br><span class=""src"">$(Esc $_.country)</span>" } else { '' }
        "      <tr><td><a href=""${up}volcano/$($_.slug)/"">$(Esc (Get-DisplayName $_))</a>$where</td><td class=""ty"">$(Esc (Get-Kind $_))</td><td class=""n"">$e</td><td class=""n"">$(Format-Year (Get-LastYear $_))</td></tr>"
    }) -join "`n"

    $ld = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'ItemList'; name = $hub; url = $url; numberOfItems = $n
        itemListElement = @(for ($k = 0; $k -lt $n; $k++) { [ordered]@{ '@type' = 'ListItem'; position = $k + 1; name = (Get-DisplayName $list[$k]); url = "${Site}volcano/$($list[$k].slug)/" } }) }
    $crumbs = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'BreadcrumbList'; itemListElement = @(
        [ordered]@{ '@type' = 'ListItem'; position = 1; name = 'Global Tectonic Activity'; item = $Site },
        [ordered]@{ '@type' = 'ListItem'; position = 2; name = 'Volcanoes by country'; item = "${Site}country/" },
        [ordered]@{ '@type' = 'ListItem'; position = 3; name = $hub; item = $url }) }

    (Get-PageHead $title $titlePlain $metaDesc $url $img $up @((ConvertTo-Ld $ld), (ConvertTo-Ld $crumbs)) $CSS_COUNTRY) + @"
<body>
<div class="wrap">
  <div class="top"><a class="site" href="$up">Global Tectonic Activity</a><span class="crumbs"><a href="$up">Live map</a> &rsaquo; <a href="../">Countries</a> &rsaquo; $(Esc $(if ($undersea) { 'Ocean floor' } else { $c }))</span></div>
  <h1>$(Esc $hub)</h1>
  <div class="meta">$n $vWord &middot; $nRecent erupted since 1960</div>
  <p class="lead">$(Esc $lead)</p>
  <div class="go"><a class="main" href="${up}?v=$($latest.slug)">Open the live map</a><a href="${up}erupting/">Erupting this week</a></div>
$(if ($imgV) { "  <figure><a href=""${up}volcano/$($imgV.slug)/""><img src=""$img"" width=""1200"" height=""630"" alt=""3D terrain sketch of $(Esc (Get-DisplayName $imgV))"" loading=""eager""></a>
    <figcaption>3D terrain sketch of $(Esc (Get-DisplayName $imgV)), the most recently active volcano here.</figcaption></figure>" })
  <main>
    <h2>All $n $vWord, most recently active first</h2>
    <table class="vt">
      <thead><tr><th>Volcano</th><th class="ty">Type</th><th>Elevation</th><th>Last eruption</th></tr></thead>
      <tbody>
$rows
      </tbody>
    </table>
  </main>
$(Get-Footer $up)
</div>
</body>
</html>
"@
}

function Get-CountryIndex($groups) {
    $url = "${Site}country/"; $up = '../'
    $titlePlain = 'Volcanoes by Country - Volcano Maps & Eruptions | Global Tectonic Activity'
    $title = (Esc $titlePlain).Replace(' - Volcano', ' &ndash; Volcano')
    $desc = "The world's $(Format-Num $volcs.Count) Holocene volcanoes by country, from the United States, Japan and Indonesia to Iceland: eruption history, 3D sketches and a live map."
    $items = ($groups | Sort-Object { if ($_.Name -eq $UNDERSEA) { 'zzz' } else { $_.Name } } | ForEach-Object {
        "<li><a href=""$(Get-CountrySlug $_.Name)/"">$(Esc $_.Name)</a> <span>$($_.Count)</span></li>" }) -join ''
    $crumbs = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'BreadcrumbList'; itemListElement = @(
        [ordered]@{ '@type' = 'ListItem'; position = 1; name = 'Global Tectonic Activity'; item = $Site },
        [ordered]@{ '@type' = 'ListItem'; position = 2; name = 'Volcanoes by country'; item = $url }) }
    (Get-PageHead $title $titlePlain $desc $url "${Site}og_preview.jpg" $up @((ConvertTo-Ld $crumbs)) $CSS_COUNTRY) + @"
<body>
<div class="wrap">
  <div class="top"><a class="site" href="$up">Global Tectonic Activity</a><span class="crumbs"><a href="$up">Live map</a> &rsaquo; Countries</span></div>
  <h1>Volcanoes by country</h1>
  <div class="meta">$(Format-Num $volcs.Count) volcanoes &middot; $(@($groups | Where-Object { $_.Name -ne $UNDERSEA }).Count) countries and the ocean floor</div>
  <p class="lead">$(Esc $desc)</p>
  <div class="go"><a class="main" href="$up">Open the live map</a><a href="${up}erupting/">Erupting this week</a></div>
  <main>
    <ul class="cols">$items</ul>
  </main>
$(Get-Footer $up)
</div>
</body>
</html>
"@
}

# ---- write ----
$partial = $Only.Count -or $Country.Count
$dir = Join-Path $root 'volcano'; New-Item -ItemType Directory -Force $dir | Out-Null
$written = 0; $keep = @{}
for ($i = 0; $i -lt $volcs.Count; $i++) {
    $v = $volcs[$i]
    if ($partial -and $Only -notcontains $v.slug) { continue }
    $keep[$v.slug] = $true
    if (Write-IfChanged (Join-Path (Join-Path $dir $v.slug) 'index.html') (Get-Page $v $i)) { $written++ }
}

# countries: every country a volcano is listed under
$byCountry = @{}
foreach ($v in $volcs) { foreach ($c in @(Get-Countries $v)) { if (-not $byCountry.ContainsKey($c)) { $byCountry[$c] = [Collections.ArrayList]::new() }; [void]$byCountry[$c].Add($v) } }
$groups = @($byCountry.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Name = $_.Key; Count = $_.Value.Count; List = $_.Value } })
$cdir = Join-Path $root 'country'; $cWritten = 0; $cKeep = @{}
foreach ($g in $groups) {
    $cs = Get-CountrySlug $g.Name
    if ($partial -and $Country -notcontains $cs) { continue }
    $cKeep[$cs] = $true
    if (Write-IfChanged (Join-Path (Join-Path $cdir $cs) 'index.html') (Get-CountryPage $g.Name $g.List)) { $cWritten++ }
}
if ($partial) { Write-Host "Partial run: $written volcano page(s), $cWritten country page(s) written (no index, sitemap or removals)"; return }
if (Write-IfChanged (Join-Path $cdir 'index.html') (Get-CountryIndex $groups)) { $cWritten++ }

$removed = 0
Get-ChildItem -LiteralPath $dir -Directory | Where-Object { -not $keep[$_.Name] } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse; $removed++ }
Get-ChildItem -LiteralPath $cdir -Directory | Where-Object { -not $cKeep[$_.Name] } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse; $removed++ }

# sitemap: the map, the erupting-this-week page (Make-EruptingPage.ps1), open data (Make-OpenData.ps1), the countries, then every volcano page
$urls = @($Site, "${Site}erupting/", "${Site}open-data/", "${Site}country/") + @($groups | ForEach-Object { "${Site}country/$(Get-CountrySlug $_.Name)/" }) + @($volcs | ForEach-Object { "${Site}volcano/$($_.slug)/" })
$sm = "<?xml version=""1.0"" encoding=""UTF-8""?>`n<urlset xmlns=""http://www.sitemaps.org/schemas/sitemap/0.9"">`n" +
      (($urls | ForEach-Object { "  <url><loc>$(Esc $_)</loc></url>" }) -join "`n") + "`n</urlset>`n"
$smPath = Join-Path $root 'sitemap.xml'
if (-not (Test-Path $smPath) -or [IO.File]::ReadAllText($smPath, $enc) -ne $sm) { [IO.File]::WriteAllText($smPath, $sm, $enc) }
Write-Host "Volcano pages: $($keep.Count) in volcano/ ($written written); country pages: $($cKeep.Count) ($cWritten written); $removed removed; sitemap.xml: $($urls.Count) addresses"
