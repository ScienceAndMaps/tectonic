<#
.SYNOPSIS
  Writes erupting/index.html -> https://scienceandmaps.github.io/tectonic/erupting/

  A plain page, for search engines and the people they send, listing the volcanoes in this week's Smithsonian / USGS
  Weekly Volcanic Activity Report (data/activity.js, from Get-Activity.ps1): each with its report, 3D sketch and links
  to the live map, the 3D view and its Focus Page (volcano/<slug>/). Run by the ash job after the report is read; the
  page is only rewritten when the report, or the list of volcanoes with ash warnings, changes (about once a day).

  .\scripts\Make-EruptingPage.ps1
#>
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/')

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'PageCommon.ps1')   # $root, Esc, Read-DataJs, Get-Entries, names, $CSS

$volcs = @(Read-DataJs 'data/volcanoes.js' 'VOLCANOES')
if ($volcs.Count -lt 1000) { throw "Only $($volcs.Count) volcanoes in data/volcanoes.js; not writing the page." }
$byId = @{}; foreach ($v in $volcs) { if ($v.slug) { $byId["$($v.id)"] = $v } }

# api/ash.geojson: the current ash advisories (data/ash.js, kept by the ash job) as a plain GeoJSON file, for open data
$ashJs = Join-Path $root 'data/ash.js'
if (Test-Path -LiteralPath $ashJs) {
    $am = [regex]::Match([IO.File]::ReadAllText($ashJs, $enc), 'window\.ASH = (\{.*\});', 'Singleline')
    if ($am.Success -and (Write-IfChanged (Join-Path $root 'api/ash.geojson') ($am.Groups[1].Value + "`n"))) { Write-Host 'api/ash.geojson: written' }
}

$act = Read-DataJs 'data/activity.js' 'ACTIVITY'
$week = "$($act.week)"; $reportUrl = if ($act.url) { "$($act.url)" } else { 'https://volcano.si.edu/reports_weekly.cfm' }

# this week's volcanoes: new eruptions first, then by name
$list = @(Get-Entries $act.volcanoes | ForEach-Object {
    $v = $byId["$($_.Name)"]
    if ($v) { [pscustomobject]@{ v = $v; a = $_.Value; name = (Get-CommonName $v); gvpName = (Get-DisplayName $v); isNew = ("$($_.Value.status)" -eq 'new') } }
} | Sort-Object @{ e = { -not $_.isNew } }, gvpName)
if (-not $list.Count) { Write-Host 'Erupting page: no volcanoes in this week''s report; page left as it is.'; return }

$nNew = @($list | Where-Object isNew).Count
$newNames = @($list | Where-Object isNew | ForEach-Object name)
function Join-Names($names) { if ($names.Count -le 1) { "$($names -join '')" } else { ($names[0..($names.Count - 2)] -join ', ') + ' and ' + $names[-1] } }
$countTxt = "$($list.Count) volcano$(if ($list.Count -ne 1) { 'es' })"
$newTxt = if ($nNew) { ", with new activity at $(Join-Names $newNames)" } else { '' }
$weekTxt = if ($week) { " in the week of $week" } else { ' this week' }
# the weekly report can be late (the Smithsonian's feed stopped for weeks in December 2026): then say so. The volcanoes
# named in ash warnings in the last three days (Get-AshSeen.ps1) are listed either way
$fresh = Test-WeekFresh $week
$lateHtml = if ($fresh) { '' } else { "`n  <p class=""lead"">This is the latest report we have: the Smithsonian's data feed hasn't given us a newer one yet. Their <a href=""$(Esc $reportUrl)"" rel=""noopener"">own page</a> may have one.</p>" }
$ashList = @($volcs | Where-Object { $_.slug -and (Get-RecentAsh $_) } | Sort-Object { Get-DisplayName $_ })
$ashHtml = if ($ashList.Count) { "`n  <h2 id=""ash"">Volcanic ash reported in the last few days</h2>`n  <p>Named in warnings to aircraft, with the last day each was reported:</p>`n  <div class=""jump"">" +
    (($ashList | ForEach-Object { "<a href=""../volcano/$($_.slug)/"">$(Esc (Get-CommonName $_)) &middot; $((Format-Day (Get-RecentAsh $_)) -replace ' \d{4}$', '')</a>" }) -join '') + "</div>`n  <h2>In the weekly report</h2>" } else { '' }
$lead = "$countTxt were reported erupting$weekTxt$newTxt. Each one below has its report, a 3D terrain sketch and links to the live map of eruptions, earthquakes and ash clouds."
$metaDesc = "$countTxt erupting$weekTxt$newTxt. Weekly eruption reports, 3D volcano sketches and a live map of eruptions, earthquakes and ash clouds."

$url = "${Site}erupting/"
$titlePlain = 'Volcanoes Erupting Now - This Week''s Eruptions | Global Tectonic Activity'
$title = (Esc $titlePlain).Replace(' - This', ' &ndash; This')

$EXTRA_CSS = @'
.jump { display: flex; flex-wrap: wrap; gap: 6px; margin: 0 0 8px; }
.jump a { padding: 3px 10px; border: 1px solid #d6cbb6; border-radius: 6px; text-decoration: none; font-size: 13.5px; background: rgba(255,255,255,.35); }
.jump a.new { border-color: var(--red); }
article { display: grid; grid-template-columns: 1fr 210px; gap: 6px 22px; padding: 22px 0; border-top: 1px solid var(--rule); scroll-margin-top: 12px; }
article .txt { min-width: 0; }
article h3 { font: 650 26px/1.1 "Bricolage Grotesque", "Instrument Sans", sans-serif; letter-spacing: -.5px; margin: 0 0 4px; }
article h3 a { text-decoration: none; }
article h3 a:hover { text-decoration: underline; }
article .meta { margin-bottom: 8px; }
.tag { display: inline-block; vertical-align: 1px; margin-left: 6px; padding: 1px 8px; border-radius: 10px; font-size: 11px; letter-spacing: .04em; background: #f7e4ce; border: 1px solid #b98a5c; }
.tag.new { background: var(--red); border-color: var(--red); color: #fff; }
article p { margin: 0 0 8px; max-width: 640px; }
article .links { font-size: 13.5px; display: flex; flex-wrap: wrap; gap: 4px 14px; margin-top: 6px; }
article .links a.main { font-weight: 600; color: var(--red); }
article img { display: block; width: 100%; height: auto; border-radius: 6px; border: 1px solid var(--rule); }
@media (max-width: 720px) { article { grid-template-columns: 1fr; } article .pic { order: -1; max-width: 420px; } }
@media (max-width: 600px) { article h3 { font-size: 23px; } }
'@

$items = foreach ($e in $list) {
    $v = $e.v; $slug = $v.slug; $a = $e.a
    $img = if (Test-Path -LiteralPath (Join-Path $root "previews/3d/$slug.jpg")) { "${Site}previews/3d/$slug.jpg" } else { $null }
    $tag = if ($e.isNew) { '<span class="tag new">New eruption</span>' } else { '<span class="tag">Continuing</span>' }
    # the report lists its sources joined by bare commas ("Antara News,Antara News,PVMBG"); commas inside a name have a space
    $src = @(); if ($a.source) { $src += "Source: $(Esc ((@("$($a.source)" -split ',(?! )' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)) -join '; '))" }
    $src += "<a href=""$(Esc $(if ($a.link) { $a.link } else { $reportUrl }))"" rel=""noopener"">Smithsonian / USGS weekly report</a>"
    $pic = if ($img) { "<a class=""pic"" href=""../?v=$slug&amp;3d=1""><img src=""$img"" width=""1200"" height=""630"" alt=""3D terrain sketch of $(Esc $e.name)"" loading=""lazy""></a>" } else { '<span class="pic"></span>' }
@"
  <article id="$slug">
    <div class="txt">
      <h3><a href="../volcano/$slug/">$(Esc $e.name)</a></h3>
      <div class="meta">$(Esc (Get-Kind $v)) &middot; $(Esc (Get-Place $v))$tag</div>
      <p>$(Esc $a.summary)</p>
      <p class="src">$($src -join ' &middot; ')</p>
      <div class="links"><a class="main" href="../?v=$slug">On the live map</a><a href="../?v=$slug&amp;3d=1">Explore in 3D</a><a href="../volcano/$slug/">$(Esc $e.name) &ndash; Focus Page</a></div>
    </div>
    $pic
  </article>
"@
}
$jump = ($list | ForEach-Object { "<a href=""#$($_.v.slug)""$(if ($_.isNew) { ' class="new"' })>$(Esc $_.name)</a>" }) -join ''

$ld = [ordered]@{
    '@context' = 'https://schema.org'; '@type' = 'ItemList'; name = "Volcanoes erupting$weekTxt"; url = $url; numberOfItems = $list.Count
    itemListElement = @(for ($k = 0; $k -lt $list.Count; $k++) { [ordered]@{ '@type' = 'ListItem'; position = $k + 1; name = $list[$k].name; url = "${Site}volcano/$($list[$k].v.slug)/" } })
}
$crumbs = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'BreadcrumbList'; itemListElement = @(
    [ordered]@{ '@type' = 'ListItem'; position = 1; name = 'Global Tectonic Activity'; item = $Site },
    [ordered]@{ '@type' = 'ListItem'; position = 2; name = 'Erupting this week'; item = $url }) }
$ldJson = (($ld | ConvertTo-Json -Depth 6 -Compress) -replace '</', '<\/'); $crumbJson = (($crumbs | ConvertTo-Json -Depth 5 -Compress) -replace '</', '<\/')
$ogImg = if ($list[0].v.slug -and (Test-Path -LiteralPath (Join-Path $root "previews/3d/$($list[0].v.slug).jpg"))) { "${Site}previews/3d/$($list[0].v.slug).jpg" } else { "${Site}og_preview.jpg" }

$html = @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<!-- generated by scripts/Make-EruptingPage.ps1 from data/activity.js; edit the script, not this page -->
<meta name="description" content="$(Esc $metaDesc)">
<link rel="canonical" href="$url">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Global Tectonic Activity">
<meta property="og:title" content="$(Esc $titlePlain)">
<meta property="og:description" content="$(Esc $metaDesc)">
<meta property="og:url" content="$url">
<meta property="og:image" content="$ogImg">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="../icons/icon-192.png">
$PAGE_HEAD_LINKS
<style>
$CSS
$EXTRA_CSS
</style>
<script type="application/ld+json">$ldJson</script>
<script type="application/ld+json">$crumbJson</script>
<script data-goatcounter="https://tectonic.goatcounter.com/count" async src="https://gc.zgo.at/count.js"></script>
</head>
<body>
<div class="wrap">
  <div class="top"><a class="site" href="../">Global Tectonic Activity</a><span class="crumbs"><a href="../">Live map</a> &rsaquo; Erupting this week</span></div>
  <h1>Volcanoes erupting now</h1>
  <div class="meta">$(if ($week) { "$(Esc $week) &middot; " })$countTxt$(if ($nNew) { " &middot; $nNew new" })</div>
  <p class="lead">$(Esc $lead)</p>$lateHtml
  <div class="go"><a class="main" href="../">Open the live map</a><a href="$(Esc $reportUrl)" rel="noopener">The full weekly report</a></div>$ashHtml
  <nav class="jump" aria-label="This week's volcanoes">$jump</nav>
  <main>
$($items -join "`n")
  </main>
  <footer>
    <p>Reports from the <a href="https://volcano.si.edu/reports_weekly.cfm">Smithsonian / USGS Weekly Volcanic Activity Report</a>, published on Thursdays; this page follows it automatically.
    For eruptions since then, ash advisories update several times a day on the <a href="../">live map</a>.</p>
    <p>More: <a href="../country/">Volcanoes by country</a> &middot; <a href="../open-data/">Open data</a> (this list as <a href="../api/erupting.json">JSON</a>)</p>
    <p><a href="../">Global Tectonic Activity</a>: a live map of volcanoes, earthquakes and volcanic ash clouds worldwide, with a 3D terrain sketch of every volcano.
    Sources: <a href="https://volcano.si.edu">Global Volcanism Program, Smithsonian Institution</a> &middot; <a href="https://earthquake.usgs.gov">USGS</a> &middot; <a href="https://registry.opendata.aws/terrain-tiles/">AWS Terrain Tiles</a>.</p>
  </footer>
</div>
</body>
</html>
"@ -replace "`r`n", "`n"

$dir = Join-Path $root 'erupting'; $path = Join-Path $dir 'index.html'
if (-not (Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path, $enc) -ne $html) {
    New-Item -ItemType Directory -Force $dir | Out-Null
    [IO.File]::WriteAllText($path, $html, $enc)
    Set-SitemapDates $url
    Write-Host "Erupting page: written ($countTxt, $nNew new)"
} else { Write-Host 'Erupting page: unchanged' }

# api/erupting.json: the same list, for open data (see open-data/)
$json = [ordered]@{
    title = 'Volcanoes erupting this week'; week = $(if ($week) { $week } else { $null }); report_url = $reportUrl; page_url = $url
    source = 'Smithsonian / USGS Weekly Volcanic Activity Report (https://volcano.si.edu/reports_weekly.cfm)'
    # reuse: as open-data/ (#reuse) explains; the reports are US Government works
    license = 'https://creativecommons.org/publicdomain/zero/1.0/'; attribution = 'Global Volcanism Program, Smithsonian Institution (https://volcano.si.edu)'
    rights = "Free to use for any purpose under CC0 1.0. Please credit the Global Volcanism Program, Smithsonian Institution, and cite each report from its report_url. See ${Site}open-data/#reuse"
    count = $list.Count; new = $nNew
    volcanoes = @(foreach ($e in $list) { $v = $e.v; $a = $e.a; [ordered]@{
        gvp_id = "$($v.id)"; slug = $v.slug; name = $e.name; country = "$($v.country)"; type = "$(Get-Kind $v)"
        lat = [double]$v.lat; lon = [double]$v.lon; status = $(if ($e.isNew) { 'new' } else { 'continuing' })
        summary = "$($a.summary)"; sources = @("$($a.source)" -split ',(?! )' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
        report_url = $(if ($a.link) { "$($a.link)" } else { $reportUrl })
        page_url = "${Site}volcano/$($v.slug)/"; map_url = "${Site}?v=$($v.slug)"; view3d_url = "${Site}?v=$($v.slug)&3d=1"
    } })
}
if (Write-IfChanged (Join-Path $root 'api/erupting.json') ((ConvertTo-Json $json -Depth 5) + "`n")) { Write-Host 'api/erupting.json: written' }
