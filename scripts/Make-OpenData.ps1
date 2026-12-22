<#
.SYNOPSIS
  The site's machine-readable side, for AI assistants, developers and dataset search engines:

    api/volcanoes.geojson  every Holocene volcano, as GeoJSON points with clean, documented properties
    api/catalog.jsonld     a DCAT catalogue of the site's datasets (W3C Data Catalog Vocabulary, JSON-LD)
    open-data/             the human page describing the data, with schema.org Dataset markup (Google Dataset Search)
    llms.txt               a plain-text guide to the site for AI assistants (llmstxt.org)

  (api/erupting.json and api/ash.geojson are written by Make-EruptingPage.ps1, in the ash job.)
  Run by the weekly volcano job; files are only rewritten when they change.

  .\scripts\Make-OpenData.ps1
#>
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/')

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'PageCommon.ps1')

$volcs = @(Read-DataJs 'data/volcanoes.js' 'VOLCANOES' | Where-Object { $_.slug })
if ($volcs.Count -lt 1000) { throw "Only $($volcs.Count) volcanoes in data/volcanoes.js; not writing the data files." }
$n = Format-Num $volcs.Count
$written = @()
function Save([string]$rel, [string]$text) { if (Write-IfChanged (Join-Path $root $rel) $text) { $script:written += $rel } }
function Get-Value($x) { if ($x -eq $null -or "$x" -eq '') { $null } else { $x } }
function Get-Num($x) { if ($x -eq $null -or "$x" -eq '') { $null } else { [double]$x } }
function Get-Int($x) { if ($x -eq $null -or "$x" -eq '') { $null } else { [int]$x } }

$GVP_CITE = 'Global Volcanism Program, Smithsonian Institution: Volcanoes of the World database (https://volcano.si.edu)'
# Reuse: CC0, like the sources (GVP content is CC0; the weekly reports, USGS and AWC data are US Government works), passing on
# GVP's request for credit. Checked against volcano.si.edu/gvp_termsofuse.cfm (updated 4 Dec 2026). The 3D sketch images are not covered.
$LICENSE = 'https://creativecommons.org/publicdomain/zero/1.0/'
$CREDIT = 'Global Volcanism Program, Smithsonian Institution (https://volcano.si.edu)'
$RIGHTS = 'Free to use for any purpose, including commercial use, under CC0 1.0 (https://creativecommons.org/publicdomain/zero/1.0/), matching the sources: the volcano data is from the Smithsonian Global Volcanism Program (CC0), and the weekly activity reports, USGS earthquakes and Aviation Weather Center ash advisories are US Government works. No attribution is required, but please credit "Global Volcanism Program, Smithsonian Institution" (https://volcano.si.edu), as GVP requests, and Global Tectonic Activity where you can. For a formal citation use the Volcanoes of the World citation at https://volcano.si.edu/gvp_cite.cfm, with the version current when you downloaded the data; weekly reports can be cited from their own report pages. The 3D terrain sketch images are not covered by this statement.'
$PUBLISHER = [ordered]@{ '@type' = 'Organization'; name = 'Science and Maps'; url = 'https://github.com/ScienceAndMaps' }

# ---- api/volcanoes.geojson ----
$features = foreach ($v in $volcs) {
    $slug = $v.slug
    [ordered]@{
        type = 'Feature'
        geometry = [ordered]@{ type = 'Point'; coordinates = @([double]$v.lon, [double]$v.lat) }
        properties = [ordered]@{
            gvp_id = "$($v.id)"; slug = $slug; name = (Get-DisplayName $v); gvp_name = "$($v.name)"
            country = "$($v.country)"; region = (Get-Value $v.region); type = (Get-Value $v.type)
            elevation_m = (Get-Num $v.elev); tectonic_setting = (Get-Value $v.tectonic); rock = (Get-Value $v.rock)
            last_eruption_year = (Get-Int $v.lastYear); last_eruption_start = (Get-Value $v.lastStart); last_eruption_end = (Get-Value $v.lastEnd)
            last_eruption_vei = (Get-Int $v.lastVei); eruptions_since_1960 = (Get-Int $v.nSince); max_vei_since_1960 = (Get-Int $v.maxVeiSince)
            holocene_eruptions = (Get-Int $v.nTotal); description = (Get-Value $v.desc)
            page_url = "${Site}volcano/$slug/"; map_url = "${Site}?v=$slug"; view3d_url = "${Site}?v=$slug&3d=1"
            image_3d_url = $(if (Test-Path -LiteralPath (Join-Path $root "previews/3d/$slug.jpg")) { "${Site}previews/3d/$slug.jpg" } else { $null })
            gvp_url = "https://volcano.si.edu/volcano.cfm?vn=$($v.id)"
        }
    }
}
$fc = [ordered]@{
    type = 'FeatureCollection'; name = 'Holocene volcanoes'
    description = "Every volcano active in the last 12,000 years (the Holocene), $n in all, from the Smithsonian Global Volcanism Program, as shown on Global Tectonic Activity ($Site). Updated weekly. Elevations in metres; VEI = Volcanic Explosivity Index; dates are YYYY, YYYY-MM or YYYY-MM-DD, years before 1 CE negative."
    source = $GVP_CITE; license = $LICENSE; attribution = $CREDIT; rights = $RIGHTS; documentation = "${Site}open-data/"
    features = @($features)
}
Save 'api/volcanoes.geojson' ((ConvertTo-Json $fc -Depth 6 -Compress) + "`n")

# ---- the datasets, described once for the DCAT catalogue and the schema.org markup ----
$DATASETS = @(
    [ordered]@{ id = 'volcanoes'; title = 'Holocene volcanoes of the world'; freq = 'weekly'; page = "${Site}open-data/#volcanoes"
        desc = "Every volcano active in the last 12,000 years ($n volcanoes): position, elevation, type, country, region, tectonic setting, rock type, last eruption and its Volcanic Explosivity Index (VEI), eruption counts and the Smithsonian description, with links to each volcano's page, live map view and 3D terrain sketch. From the Smithsonian Global Volcanism Program, refreshed weekly."
        keywords = @('volcanoes', 'volcano map', 'Holocene', 'eruptions', 'VEI', 'GeoJSON')
        files = @(@{ url = "${Site}api/volcanoes.geojson"; type = 'application/geo+json'; fmt = 'GeoJSON' }) },
    [ordered]@{ id = 'erupting'; title = 'Volcanoes erupting this week'; freq = 'weekly'; page = "${Site}erupting/"
        desc = 'The volcanoes in the current Smithsonian / USGS Weekly Volcanic Activity Report (published on Wednesdays): each with its status (new or continuing activity), the report text, its sources, position, and links to its page, the live map and the 3D view.'
        keywords = @('erupting volcanoes', 'live eruptions', 'volcanic activity report', 'JSON')
        files = @(@{ url = "${Site}api/erupting.json"; type = 'application/json'; fmt = 'JSON' }) },
    [ordered]@{ id = 'ash'; title = 'Volcanic ash advisories now'; freq = 'continuous'; page = "${Site}open-data/#ash"
        desc = 'The current international SIGMETs for volcanic ash (aviation warnings of ash clouds: area, base and top height, drift direction and speed), copied from the US Aviation Weather Center about every 30 minutes, as GeoJSON polygons.'
        keywords = @('volcanic ash', 'ash cloud', 'SIGMET', 'aviation', 'GeoJSON')
        files = @(@{ url = "${Site}api/ash.geojson"; type = 'application/geo+json'; fmt = 'GeoJSON' }) }
)
$FREQ = @{ weekly = 'http://purl.org/cld/freq/weekly'; continuous = 'http://purl.org/cld/freq/continuous' }

# ---- api/catalog.jsonld (DCAT) ----
$catalog = [ordered]@{
    '@context' = [ordered]@{ dcat = 'http://www.w3.org/ns/dcat#'; dct = 'http://purl.org/dc/terms/'; foaf = 'http://xmlns.com/foaf/0.1/' }
    '@id' = "${Site}api/catalog.jsonld"; '@type' = 'dcat:Catalog'
    'dct:title' = 'Global Tectonic Activity open data'
    'dct:description' = 'Machine-readable data behind Global Tectonic Activity, a live map of volcanoes, earthquakes and volcanic ash clouds with a 3D terrain sketch of every volcano.'
    'dct:language' = 'en'; 'foaf:homepage' = @{ '@id' = $Site }
    'dct:publisher' = [ordered]@{ '@type' = 'foaf:Agent'; 'foaf:name' = $PUBLISHER.name; 'foaf:homepage' = @{ '@id' = $PUBLISHER.url } }
    'dct:rights' = $RIGHTS; 'dct:license' = @{ '@id' = $LICENSE }
    'dcat:dataset' = @(foreach ($d in $DATASETS) { [ordered]@{
        '@id' = "${Site}api/catalog.jsonld#$($d.id)"; '@type' = 'dcat:Dataset'; 'dct:identifier' = $d.id
        'dct:title' = $d.title; 'dct:description' = $d.desc; 'dcat:keyword' = $d.keywords
        'dct:spatial' = @{ '@id' = 'http://sws.geonames.org/6295630/' }   # the whole Earth
        'dct:accrualPeriodicity' = @{ '@id' = $FREQ[$d.freq] }; 'dcat:landingPage' = @{ '@id' = $d.page }
        'dct:source' = 'https://volcano.si.edu'; 'dct:rights' = $RIGHTS; 'dct:license' = @{ '@id' = $LICENSE }
        'dcat:distribution' = @(foreach ($f in $d.files) { [ordered]@{ '@type' = 'dcat:Distribution'; 'dct:license' = @{ '@id' = $LICENSE }; 'dcat:downloadURL' = @{ '@id' = $f.url }; 'dcat:mediaType' = $f.type; 'dct:format' = $f.fmt } })
    } })
}
Save 'api/catalog.jsonld' ((ConvertTo-Json $catalog -Depth 8) + "`n")

# ---- open-data/ (page, with schema.org Dataset markup) ----
$ldCatalog = [ordered]@{
    '@context' = 'https://schema.org'; '@type' = 'DataCatalog'; name = 'Global Tectonic Activity open data'; url = "${Site}open-data/"
    description = 'Machine-readable data behind Global Tectonic Activity: volcanoes, this week''s eruptions and volcanic ash advisories, as GeoJSON and JSON.'
    publisher = $PUBLISHER
    dataset = @(foreach ($d in $DATASETS) { [ordered]@{
        '@type' = 'Dataset'; name = $d.title; description = $d.desc; url = $d.page; keywords = $d.keywords
        isAccessibleForFree = $true; license = $LICENSE; creditText = $CREDIT; creator = $PUBLISHER; isBasedOn = 'https://volcano.si.edu'; citation = $GVP_CITE
        spatialCoverage = [ordered]@{ '@type' = 'Place'; name = 'Worldwide' }
        distribution = @(foreach ($f in $d.files) { [ordered]@{ '@type' = 'DataDownload'; encodingFormat = $f.type; contentUrl = $f.url } })
    } })
}
$FIELDS = @(
    @('gvp_id', 'Smithsonian Global Volcanism Program volcano number'), @('slug', 'short name used in this site''s links'),
    @('name / gvp_name', 'name, read the usual way round / as GVP files it ("Ojos del Salado, Nevados")'),
    @('country, region', 'GVP country (border volcanoes as "Chile-Argentina") and volcanic region'),
    @('type', 'volcano type (stratovolcano, caldera, shield...)'), @('elevation_m', 'summit elevation in metres; negative below sea level'),
    @('tectonic_setting, rock', 'tectonic setting and dominant rock type'),
    @('last_eruption_year / _start / _end', 'last eruption: year (negative = BCE), and dates as YYYY, YYYY-MM or YYYY-MM-DD'),
    @('last_eruption_vei', 'Volcanic Explosivity Index of the last eruption (0-8)'),
    @('eruptions_since_1960, max_vei_since_1960, holocene_eruptions', 'eruption counts and the largest VEI since 1960'),
    @('description', 'the Smithsonian''s description of the volcano'),
    @('page_url, map_url, view3d_url, image_3d_url, gvp_url', 'this site''s page, live map and 3D view of the volcano, its 3D sketch image, and its Smithsonian record')
)
$fieldRows = ($FIELDS | ForEach-Object { "      <tr><td><code>$(Esc $_[0])</code></td><td>$(Esc $_[1])</td></tr>" }) -join "`n"
$up = '../'
$EXTRA = @'
code { font: 13px ui-monospace, "SFMono-Regular", Consolas, monospace; background: rgba(255,255,255,.5); padding: 1px 4px; border-radius: 3px; }
pre { font: 13px/1.5 ui-monospace, Consolas, monospace; background: rgba(255,255,255,.5); border: 1px solid var(--rule); border-radius: 6px; padding: 10px 12px; overflow-x: auto; }
section { margin-top: 10px; } h3 { font: 650 22px "Bricolage Grotesque", "Instrument Sans", sans-serif; margin: 26px 0 6px; scroll-margin-top: 12px; }
table.f { border-collapse: collapse; font-size: 13.5px; width: 100%; } table.f td { padding: 5px 10px 5px 0; border-bottom: 1px solid var(--rule); vertical-align: top; }
'@
$title = 'Open Data &ndash; Volcanoes, Eruptions &amp; Ash Clouds as GeoJSON | Global Tectonic Activity'
$titlePlain = 'Open Data - Volcanoes, Eruptions & Ash Clouds as GeoJSON | Global Tectonic Activity'
$desc = "Free GeoJSON and JSON of the world's $n Holocene volcanoes, this week's eruptions and the current volcanic ash advisories, updated automatically, with a DCAT catalogue and llms.txt."
$page = (Get-PageHead $title $titlePlain $desc "${Site}open-data/" "${Site}og_preview.jpg" $up @((ConvertTo-Ld $ldCatalog)) $EXTRA) + @"
<body>
<div class="wrap">
  <div class="top"><a class="site" href="$up">Global Tectonic Activity</a><span class="crumbs"><a href="$up">Live map</a> &rsaquo; Open data</span></div>
  <h1>Open data</h1>
  <div class="meta">GeoJSON &middot; JSON &middot; DCAT &middot; llms.txt &middot; CC0</div>
  <p class="lead">The data behind the map, free to use for any purpose (<a href="#reuse">CC0</a>) in your own maps, apps, research and AI tools: the world's $n Holocene volcanoes, this week's eruptions and the current volcanic ash advisories. Files update automatically and can be read from any website (CORS is open).</p>
  <div class="go"><a class="main" href="${up}api/volcanoes.geojson">volcanoes.geojson</a><a href="${up}api/erupting.json">erupting.json</a><a href="${up}api/ash.geojson">ash.geojson</a></div>
  <main>
    <section id="volcanoes">
    <h3>Volcanoes</h3>
    <p><a href="${up}api/volcanoes.geojson"><code>api/volcanoes.geojson</code></a> &middot; GeoJSON points (longitude, latitude), one per volcano &middot; updated weekly from the Smithsonian Global Volcanism Program.</p>
    <table class="f">
$fieldRows
    </table>
    </section>
    <section id="erupting">
    <h3>Erupting this week</h3>
    <p><a href="${up}api/erupting.json"><code>api/erupting.json</code></a> &middot; the volcanoes in the current Smithsonian / USGS Weekly Volcanic Activity Report (out on Wednesdays): <code>week</code>, <code>report_url</code>, and per volcano <code>gvp_id</code>, <code>slug</code>, <code>name</code>, <code>country</code>, <code>lat</code>, <code>lon</code>, <code>status</code> (<code>new</code> or <code>continuing</code>), <code>summary</code>, <code>sources</code>, <code>report_url</code> and the site's links. Also as a page: <a href="${up}erupting/">Volcanoes erupting this week</a>.</p>
    </section>
    <section id="ash">
    <h3>Volcanic ash advisories</h3>
    <p><a href="${up}api/ash.geojson"><code>api/ash.geojson</code></a> &middot; the current international SIGMETs for volcanic ash from the <a href="https://aviationweather.gov">US Aviation Weather Center</a>, copied about every 30 minutes: GeoJSON polygons with <code>qualifier</code> (the volcano, e.g. "ERUPTION MT SANGAY"), <code>base</code> and <code>top</code> (feet), <code>dir</code> and <code>spd</code> (drift, knots), <code>validTimeFrom</code> / <code>validTimeTo</code> and the raw advisory text.</p>
    </section>
    <section id="earthquakes">
    <h3>Earthquakes</h3>
    <p>The map reads earthquakes live from the <a href="https://earthquake.usgs.gov/earthquakes/feed/v1.0/geojson.php">USGS real-time GeoJSON feeds</a> (for example <code>https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/2.5_week.geojson</code>); use those directly.</p>
    </section>
    <section id="pages">
    <h3>Pages and links</h3>
    <p>Every volcano has a page at <code>volcano/&lt;slug&gt;/</code> (e.g. <a href="${up}volcano/semeru/">volcano/semeru/</a>), with schema.org markup; countries at <a href="${up}country/"><code>country/&lt;country&gt;/</code></a>. The live map opens on a volcano with <code>?v=&lt;slug&gt;</code>, and in 3D with <code>?v=&lt;slug&gt;&amp;3d=1</code>. All pages are listed in <a href="${up}sitemap.xml">sitemap.xml</a>.</p>
    </section>
    <section id="machines">
    <h3>For AI assistants and data catalogues</h3>
    <p><a href="${up}llms.txt"><code>llms.txt</code></a>: a plain-text guide to the site and its data for AI assistants. <a href="${up}api/catalog.jsonld"><code>api/catalog.jsonld</code></a>: the datasets as a <a href="https://www.w3.org/TR/vocab-dcat-3/">DCAT</a> catalogue (JSON-LD).</p>
    <pre>fetch('${Site}api/volcanoes.geojson')
  .then(r =&gt; r.json())
  .then(d =&gt; console.log(d.features.length, 'volcanoes'));</pre>
    </section>
    <section id="reuse">
    <h3>Reuse and credit</h3>
    <p>These data files are free to use for any purpose, including commercial use, under <a href="$LICENSE">CC0 1.0</a>, matching their sources: the volcano data is from the Smithsonian Global Volcanism Program, whose content is <a href="https://volcano.si.edu/gvp_termsofuse.cfm">CC0</a>, and the weekly activity reports, USGS earthquakes and Aviation Weather Center ash advisories are US Government works.</p>
    <p>No attribution is required, but please credit <a href="https://volcano.si.edu">Global Volcanism Program, Smithsonian Institution</a>, as GVP requests, and Global Tectonic Activity where you can. For a formal citation, use the Volcanoes of the World citation on <a href="https://volcano.si.edu/gvp_cite.cfm">GVP's How to cite page</a>, with the version current when you downloaded the data; each weekly report can be cited from its own report page (its <code>report_url</code>).</p>
    <p class="src">The 3D terrain sketch images are not covered by this statement. Photos on the Smithsonian's site have their own licences and are not included here.</p>
    </section>
  </main>
$(Get-Footer $up)
</div>
</body>
</html>
"@
Save 'open-data/index.html' $page
if ($written -contains 'open-data/index.html') { Set-SitemapDates "${Site}open-data/" }

# ---- llms.txt ----
$llms = @"
# Global Tectonic Activity

> A free live map of erupting volcanoes, the latest earthquakes and volcanic ash clouds worldwide, with a 3D terrain sketch of every volcano ($n Holocene volcanoes). Data updates automatically from the Smithsonian Global Volcanism Program, the Smithsonian / USGS Weekly Volcanic Activity Report, USGS earthquake feeds and US Aviation Weather Center ash advisories.

The live map ($Site) is a JavaScript app; the pages and data files below are plain HTML, GeoJSON and JSON, and are the best way to read the site's content. To point someone at a volcano on the map use ${Site}?v=<slug> (add &3d=1 for its 3D view); slugs are in volcanoes.geojson and in the volcano page addresses.

## Pages

- [Live map]($Site): volcanoes (erupting this week, recent and older), earthquakes (M2.5+, past day to month), ash clouds and plate boundaries, with a 3D terrain sketch of every volcano
- [Volcanoes erupting this week](${Site}erupting/): every volcano in the current weekly report, with its report text, new or continuing
- [Volcanoes by country](${Site}country/): one page per country (e.g. [Volcanoes of Japan](${Site}country/japan/)), each listing its volcanoes, most recently active first
- [Volcano pages](${Site}volcano/semeru/): one per volcano at ${Site}volcano/<slug>/ with key facts, the latest weekly eruption report (while it is erupting), the Smithsonian description, webcams, the full list of confirmed eruptions (dates, VEI, vent), most-cited research and nearby volcanoes
- [Open data](${Site}open-data/): the data files and their fields

## Data

- [volcanoes.geojson](${Site}api/volcanoes.geojson): all $n Holocene volcanoes as GeoJSON points: name, country, type, elevation, tectonic setting, last eruption and VEI, eruption counts, description, and links (updated weekly)
- [erupting.json](${Site}api/erupting.json): the volcanoes in this week's Smithsonian / USGS Weekly Volcanic Activity Report, with status and report text (updated weekly, Wednesdays)
- [ash.geojson](${Site}api/ash.geojson): current volcanic ash advisories (SIGMETs) as GeoJSON polygons (updated about every 30 minutes)
- [catalog.jsonld](${Site}api/catalog.jsonld): DCAT catalogue of these datasets

## Reuse

- The data files are free to use for any purpose under [CC0 1.0]($LICENSE), like their sources (Smithsonian Global Volcanism Program content is CC0; the weekly reports, USGS and Aviation Weather Center data are US Government works)
- No attribution is required, but please credit "Global Volcanism Program, Smithsonian Institution" (https://volcano.si.edu), as GVP requests, and Global Tectonic Activity where you can; formal citation: https://volcano.si.edu/gvp_cite.cfm
- The 3D terrain sketch images are not covered

## Optional

- [Sitemap](${Site}sitemap.xml): every page
- [Smithsonian Global Volcanism Program](https://volcano.si.edu): the source of the volcano data; please credit it
- [USGS earthquake feeds](https://earthquake.usgs.gov/earthquakes/feed/v1.0/geojson.php): the source of the earthquakes, read live by the map
"@
Save 'llms.txt' ($llms + "`n")

Write-Host "Open data: $($written.Count) file(s) written$(if ($written.Count) { ': ' + ($written -join ', ') })"
