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
  .\scripts\Make-VolcanoPages.ps1 -Activity        # just the volcanoes in this week's report, and those that just left it
                                                   # (the ash job, after a new weekly report: their "Latest activity")

  Each page also has the volcano's full eruption list (data/eruptions.csv, from Get-Volcanoes.ps1) and, while it is in
  the Smithsonian / USGS Weekly Volcanic Activity Report (data/activity.js), that report and the year in its title.
  Names are the everyday ones (data/common_names.csv), and "Is it erupting now?" is answered from the weekly report and
  the aviation ash warnings of the last days (data/ash_seen.csv, from Get-AshSeen.ps1).
#>
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/', [string[]]$Only = @(), [string[]]$Country = @(), [switch]$Activity)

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

# every confirmed eruption, most recent first per volcano (Get-Volcanoes.ps1)
$erups = @{}
$erupFile = Join-Path $root 'data/eruptions.csv'
if (Test-Path $erupFile) { Import-Csv $erupFile -Encoding UTF8 | ForEach-Object { $k = "$($_.volcano_number)"; if (-not $erups.ContainsKey($k)) { $erups[$k] = [Collections.ArrayList]::new() }; [void]$erups[$k].Add($_) } }

# this week's Smithsonian / USGS report (Get-Activity.ps1), by volcano number
$actById = @{}; $actWeek = ''; $actUrl = 'https://volcano.si.edu/reports_weekly.cfm'
$thisYear = (Get-Date).ToUniversalTime().Year
if (Test-Path (Join-Path $root 'data/activity.js')) {
    $act = Read-DataJs 'data/activity.js' 'ACTIVITY'
    $actWeek = "$($act.week)"; if ($act.url) { $actUrl = "$($act.url)" }
    # PowerShell 7 (GitHub Actions) reads "2026-12-17T..." as a date; Windows PowerShell 5.1 keeps it as text
    if ($act.fetched -is [datetime]) { $thisYear = $act.fetched.Year }
    elseif ("$($act.fetched)" -match '^(\d{4})-') { $thisYear = [int]$Matches[1] }
    foreach ($e in @(Get-Entries $act.volcanoes)) { $actById["$($e.Name)"] = $e.Value }
}

$weekFresh = Test-WeekFresh $actWeek   # false when the Smithsonian's feed has stopped: then nothing is "erupting now" on its word
# names that two volcanoes share (their titles need the country)
$sharedName = @{}; $volcs | Group-Object { Get-CommonName $_ } | Where-Object { $_.Count -gt 1 } | ForEach-Object { $sharedName[$_.Name] = $true }

$MONTHS = 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
# an eruption date as written in data/eruptions.csv ("2026-06-14", "1669-03", "-8740") -> "14 Jun 2026", "Mar 1669", "8,740 BCE"
function Format-ErDate([string]$d, [string]$unc, [string]$q) {
    if (-not $d) { return '' }
    $p = $d -split '(?<=\d)-'
    $y = [int]$p[0]
    $s = if ($y -lt 0) { "$(Format-Num (-$y)) BCE" } elseif ($y -lt 1000) { "$y CE" } else { "$y" }
    if ($p.Count -ge 2) { $s = "$($MONTHS[[int]$p[1] - 1]) $s" }
    if ($p.Count -ge 3) { $s = "$([int]$p[2]) $s" }
    if ($unc) { $s += " &plusmn; $(Format-Num ([double]$unc)) yr" }
    if ($q -eq '?') { $s += ' (?)' }
    $s
}
# how it was dated: "Observations: Reported" -> "Reported", "Isotopic: 14C (calibrated)" -> "Radiocarbon (calibrated)"
function Format-Evidence([string]$t) { ($t -replace '^[^:]+:\s*', '' -replace '^14C', 'Radiocarbon') }

$CSS_FOCUS = @'
section.latest { margin: 18px 0 8px; padding: 14px 18px 10px; border-left: 4px solid var(--red); background: rgba(255,255,255,.35); border-radius: 0 6px 6px 0; }
section.latest h2 { margin-top: 0; }
section.now { margin: 0 0 16px; max-width: 680px; } section.now h2 { margin: 0 0 4px; } section.now p { margin: 0; }
section.latest p { margin: 0 0 8px; }
.tag { display: inline-block; vertical-align: 3px; margin-left: 8px; padding: 1px 8px; border-radius: 10px; font: 500 11px/1.5 "Instrument Sans", sans-serif; letter-spacing: .04em; text-transform: none; background: #f7e4ce; border: 1px solid #b98a5c; }
.tag.new { background: var(--red); border-color: var(--red); color: #fff; }
table.er { width: 100%; border-collapse: collapse; font-size: 14px; margin-top: 6px; }
table.er th { text-align: left; font-weight: 600; font-size: 11.5px; text-transform: uppercase; letter-spacing: .08em; color: var(--faint); padding: 0 10px 6px 0; border-bottom: 1px solid var(--rule); }
table.er td { padding: 5px 10px 5px 0; border-bottom: 1px solid var(--rule); vertical-align: top; }
table.er td.n { white-space: nowrap; font-variant-numeric: tabular-nums; }
@media (max-width: 600px) { table.er .ev { display: none; } }
'@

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
    $name = Get-CommonName $v; $others = @(Get-OtherNames $v)
    $kind = Get-Kind $v; $kindLow = $kind.ToLowerInvariant()
    # in a sentence, "a shield volcano" / "a complex volcano" (the type alone reads oddly)
    $kindSentence = if ($kindLow -match '(shield|complex)$') { "$kindLow volcano" } else { $kindLow -replace '(row|cone|dome|vent|crater)s$', '$1' }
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
    $volcWord = if ($name -match '(?i)volcan|caldera|field|complex|seamount|ridge|\bmount\b|\bcones?\b|segment|zone|\bat \d|\(') { '' } else { ' Volcano' }

    # in this week's Smithsonian / USGS report? Erupting now, or in the last year or so: the year goes in the title
    $rep = $actById["$($v.id)"]; $isNew = $rep -and "$($rep.status)" -eq 'new'
    $hasCams = [bool]$cams[$v.id]; $hasEr = $erups.ContainsKey("$($v.id)")
    $lastY = if ($v.lastYear -ne $null -and "$($v.lastYear)" -ne '') { [int]$v.lastYear } else { $null }
    $yr = if ($rep) { $thisYear } elseif ($lastY -ne $null -and $lastY -ge $thisYear - 1) { $lastY } else { $null }

    # named in an ash warning in the last days (its day, or '')? and the latest eruption on record ("Jun 2026")
    $ashDay = Get-RecentAsh $v; $ashTxt = if ($ashDay) { Format-Day $ashDay } else { '' }
    $e0 = if ($hasEr) { $erups["$($v.id)"][0] } else { $null }
    $e0Start = if ($e0) { (Format-ErDate $e0.start '' '') -replace '^\d{1,2} ', '' } else { '' }

    # the sentence that leads the page (and its meta description)
    $s1 = "$name is $a $kindSentence $where"
    if ($hasElev -and $elev -ge 0) { $s1 += ", rising to $(Format-Num $elev) m" } elseif ($hasElev) { $s1 += ", $(Format-Num (-$elev)) m below sea level" }
    $s1 += '.'
    $weekTxt = if ($actWeek) { "in the week of $actWeek" } else { 'this week' }
    $s2 = if ($rep) { $(if ($isNew) { " A new eruption was reported $weekTxt." } else { " It was reported erupting $weekTxt." }) }
          elseif ($ashDay) { " Volcanic ash from it was reported on $ashTxt." }
          elseif ($yr -and $e0) { " Its latest recorded eruption began in $e0Start." }
          elseif ($lastPlain) { " It last erupted in $lastPlain." } else { '' }
    $akaTxt = if ($others.Count) { " It is also known as $(Join-Words $others)." } else { '' }
    $lead = "$s1$akaTxt$s2 Explore it in 3D, and see it on the live map of eruptions, earthquakes and ash clouds."
    $camWords = if ($hasCams) { ', live webcam photos' } else { '' }
    $nEr = if ($hasEr) { $erups["$($v.id)"].Count } else { 0 }
    $metaDesc = if ($yr) { "$name eruption ${yr}:$($s2 -replace '^ It ', ' it ' -replace '^ A new', ' a new' -replace '^ Its ', ' its ' -replace '^ Volcanic', ' volcanic') Latest reports, live map$camWords, 3D terrain sketch and the full eruption history. $s1" }
                elseif ($hasEr) { "$name eruption history: $(Format-Num $nEr) confirmed eruption$(if ($nEr -ne 1) { 's' })$(if ($lastPlain) { $(if ($nEr -eq 1) { ", in $lastPlain" } else { ", the last in $lastPlain" }) }). Is it erupting now? Map$camWords, 3D terrain sketch and research. $s1" }
                else { "$s1$s2 Map$camWords, 3D terrain sketch and research, on the live volcano and earthquake map." }

    # "Mount Etna Eruption 2026 - Live Map, Webcams, Photos & 3D", "Mount Fuji Eruption History - Map, Webcams, Photos & 3D"
    # (most people search for "<name> eruption"; with no confirmed eruption: "Mount Bachelor, United States - Map & 3D Sketch")
    $parts = @(if ($yr) { 'Live Map' } else { 'Map' })
    if ($hasCams) { $parts += 'Webcams', 'Photos' } elseif ($yr -and $hasEr) { $parts += 'Eruption History' }
    $parts += $(if ($hasCams) { '3D' } else { '3D Sketch' })
    $partTxt = ($parts[0..($parts.Count - 2)] -join ', ') + ' & ' + $parts[-1]
    $shared = if ($sharedName[$name]) { $placeTitle } else { '' }
    $head = if ($yr) { "$name$volcWord$shared Eruption $yr" } elseif ($hasEr) { "$name$volcWord Eruption History$shared" } else { "$name$volcWord$placeTitle" }
    $h1 = if ($yr -or $hasEr) { $head } else { "$name$volcWord" }
    $titlePlain = "$head - $partTxt | Global Tectonic Activity"
    $title = (Esc $titlePlain).Replace("$(Esc $head) - ", "$(Esc $head) &ndash; ")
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
    if ($v.nTotal) { $facts += ,@('Holocene', "<a href=""#eruptions"">$($v.nTotal) confirmed eruption$(if ([int]$v.nTotal -ne 1) { 's' })</a>") }
    if ($v.tectonic) { $facts += ,@('Setting', (Esc $v.tectonic)) }
    if ($v.rock) { $facts += ,@('Rock', (Esc $v.rock)) }
    $facts += ,@('Position', [string]::Format($inv, '{0:0.000}, {1:0.000}', [double]$v.lat, [double]$v.lon))
    $factsHtml = ($facts | ForEach-Object { "      <dt>$($_[0])</dt><dd>$($_[1])</dd>" }) -join "`n"

    $descHtml = if ($v.desc) { "    <h2>About $(Esc $name)</h2>`n    <div class=""desc"">" + ((("$($v.desc)" -split '\s{2,}') | Where-Object { $_ } | ForEach-Object { "<p>$(Esc $_.Trim())</p>" }) -join '') + "</div>`n    <p class=""src"">Description: <a href=""https://volcano.si.edu/volcano.cfm?vn=$($v.id)"">Global Volcanism Program, Smithsonian Institution</a></p>" } else { '' }

    $camHtml = ''
    if ($hasCams) {
        $camHtml = "    <h2>$(Esc $name) webcams and live photos</h2>`n    <p>Live pictures of $(Esc $name) from the cameras of the observatories that watch it (they open on the operator's site):</p>`n    <ul class=""plain"">" + (($cams[$v.id] | ForEach-Object { "<li><a href=""$(Esc $_.url)"" rel=""nofollow noopener"">$(Esc $_.label)</a> &middot; $(Esc $_.operator)</li>" }) -join '') + "</ul>"
    }

    # "Is Mount Etna erupting now?", answered from the weekly report and the last days' ash warnings, always with the date
    $reportA = "<a href=""$(Esc $actUrl)"" rel=""noopener"">weekly report</a>"
    $erNow = $ashDay -or ($rep -and $weekFresh)
    $nowTxt = if ($rep -and $weekFresh) {
        "<strong>Yes.</strong> It was reported erupting $(Esc $weekTxt) by the Smithsonian and USGS.$(if ($ashDay) { " An aviation warning also reported its volcanic ash on $ashTxt." })"
    } elseif ($ashDay) {
        "<strong>Very likely.</strong> An aviation warning reported volcanic ash from it on $ashTxt.$(if ($rep) { " It was also reported erupting $(Esc $weekTxt), in the latest Smithsonian / USGS $reportA we have." })"
    } elseif ($rep) {
        "<strong>It was $(Esc $weekTxt)</strong>, in the latest Smithsonian / USGS report we have. The $reportA page may have a newer one."
    } elseif ($yr) {
        $e0Txt = if ($e0) { " Its latest recorded eruption began in $e0Start$(if ($e0.end) { ", with activity recorded up to $((Format-ErDate $e0.end '' '') -replace '^\d{1,2} ', '')" })." } else { " It last erupted in $lastPlain." }
        "<strong>Not that we know of.</strong> It isn't in the latest Smithsonian / USGS $reportA we have, though that doesn't list every small eruption.$e0Txt"
    } elseif ($lastPlain) { "<strong>No eruption is reported there at present.</strong> Its last confirmed eruption was in $lastPlain." }
      elseif ($hasEr) { '<strong>No eruption is reported there at present.</strong>' }
      else { '<strong>No eruption is reported there at present</strong>, and none is confirmed in the last 12,000 years or so.' }
    $nowHtml = @"
  <section class="now" id="now">
    <h2>Is $(Esc $name) erupting now?</h2>
    <p>$nowTxt</p>
  </section>
"@

    # this week's report, near the top
    $repHtml = ''
    if ($rep) {
        $src = @(); if ($rep.source) { $src += "Source: $(Esc ((@("$($rep.source)" -split ',(?! )' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)) -join '; '))" }
        $src += "<a href=""$(Esc $(if ($rep.link) { $rep.link } else { $actUrl }))"" rel=""noopener"">Smithsonian / USGS Weekly Volcanic Activity Report</a>"
        $src += '<a href="../../erupting/">All volcanoes erupting this week</a>'
        $repHtml = @"
  <section class="latest" id="latest">
    <h2>Latest eruption report$(if ($isNew) { '<span class="tag new">New eruption</span>' } else { '<span class="tag">Continuing</span>' })</h2>
    <div class="meta">$(if ($actWeek) { "Week of $(Esc $actWeek)" } else { 'This week' })</div>
    <p>$(Esc $rep.summary)</p>
    <p class="src">$($src -join ' &middot; ')</p>
  </section>
"@
    }

    # every confirmed eruption, most recent first (capped; the rest are on the Smithsonian page)
    $erHtml = ''
    $eList = $erups["$($v.id)"]
    if ($eList -and $eList.Count) {
        $MAXROWS = 200; $nE = $eList.Count
        $rowsE = ($eList | Select-Object -First $MAXROWS | ForEach-Object {
            $vei = if ("$($_.vei)" -ne '') { "$($_.vei)$(if ($_.vei_q -eq '?') { ' (?)' })" } else { '' }
            "      <tr><td class=""n"">$(Format-ErDate $_.start $_.start_unc $_.start_q)</td><td class=""n"">$(Format-ErDate $_.end '' '')</td><td class=""n"">$vei</td><td>$(Esc $_.area)</td><td class=""ev"">$(Esc (Format-Evidence $_.evidence))</td></tr>"
        }) -join "`n"
        $more = if ($nE -gt $MAXROWS) { "`n    <p class=""src"">And $(Format-Num ($nE - $MAXROWS)) earlier eruptions, listed on the <a href=""https://volcano.si.edu/volcano.cfm?vn=$($v.id)&amp;vtab=Eruptions"">Smithsonian page</a>.</p>" } else { '' }
        $erHtml = @"
    <h2 id="eruptions">$(Esc $name) eruption history</h2>
    <p>$(Esc $name) has $(Format-Num $nE) confirmed eruption$(if ($nE -ne 1) { 's' }) in the Smithsonian's Volcanoes of the World database, which covers the last 12,000 years or so (the Holocene). The most recent is first. VEI is the Volcanic Explosivity Index, from 0 (gentle lava flows) to 8 (the largest known); a blank end date means none is recorded.</p>
    <table class="er">
      <thead><tr><th>Start</th><th>End</th><th>VEI</th><th>Where</th><th class="ev">Dated by</th></tr></thead>
      <tbody>
$rowsE
      </tbody>
    </table>
    <p class="src">Eruptions: <a href="https://volcano.si.edu/volcano.cfm?vn=$($v.id)&amp;vtab=Eruptions">Global Volcanism Program, Smithsonian Institution</a></p>$more
"@
    }
    $paperHtml = ''
    if ($papers[$v.id]) {
        $paperHtml = "    <h2>Most-cited research</h2>`n    <ul class=""plain"">" + (($papers[$v.id] | Sort-Object { [int]$_.rank } | ForEach-Object {
            "<li><a href=""$(Esc $_.url)"" rel=""noopener"">$(Esc $_.title)</a><br><span class=""src"">$(Esc $_.year)$(if ($_.journal) { " &middot; $(Esc $_.journal)" }) &middot; cited $(Esc $_.cited_by) times</span></li>" }) -join '') + "</ul>"
    }
    $near = Get-Nearest $i
    $nearHtml = "    <h2>Nearby volcanoes</h2>`n    <div class=""near"">" + (($near | ForEach-Object { $w = $volcs[$_.j]; "<a href=""../$($w.slug)/"">$(Esc (Get-CommonName $w)) <span>$(Format-Num $_.km) km</span></a>" }) -join '') + "</div>"

    $ld = [ordered]@{
        '@context' = 'https://schema.org'; '@type' = 'Mountain'; name = $name; url = $url; description = "$s1$s2"; image = $imgUrl
        geo = [ordered]@{ '@type' = 'GeoCoordinates'; latitude = [double]$v.lat; longitude = [double]$v.lon }
        containedInPlace = [ordered]@{ '@type' = 'Country'; name = $country }
    }
    if ($others.Count) { $ld.alternateName = $others }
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
$CSS_FOCUS
</style>
<script type="application/ld+json">$ldJson</script>
<script type="application/ld+json">$crumbJson</script>
<script data-goatcounter="https://tectonic.goatcounter.com/count" async src="https://gc.zgo.at/count.js"></script>
</head>
<body>
<div class="wrap">
  <div class="top"><a class="site" href="../../">Global Tectonic Activity</a><span class="crumbs"><a href="../../">Live map</a> &rsaquo; $placeLinks &rsaquo; $(Esc $name)</span></div>
  <h1>$(Esc $h1)</h1>
  <div class="meta">$(Esc $kind) &middot; $(Esc $place)$(if ($erNow) { " &middot; <a href=""#$(if ($rep) { 'latest' } else { 'now' })"">Erupting now</a>" } elseif ($yr) { " &middot; Last eruption $yr" })</div>
  <p class="lead">$(Esc $lead)</p>
  <div class="go"><a class="main" href="$mapUrl">Open on the live map</a><a href="$url3d">Explore in 3D</a>$(if ($erHtml) { '<a href="#eruptions">Eruption history</a>' })</div>
$nowHtml
$repHtml
  <figure><a href="$url3d"><img src="$imgUrl" width="1200" height="630" alt="3D terrain sketch of $(Esc $name), $(Esc $country), with contour lines" loading="eager"></a>
    <figcaption>3D terrain sketch of $(Esc $name), drawn from AWS Terrain Tiles elevation data. Open it in 3D to turn it, change the vertical scale and cut through the crater.</figcaption></figure>
  <main>
    <h2>Key facts</h2>
    <dl>
$factsHtml
    </dl>
$descHtml
$camHtml
$erHtml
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
    if ($n -gt 1 -and $high -and [double]$high.elev -gt 0) { $s2 += " The highest is $(Get-CommonName $high) at $(Format-Num $high.elev) m" }
    if ($latestYear -ne $null) { $s2 += "$(if ($s2) { ', and the' } else { ' The' }) most recent eruption was at $(Get-CommonName $latest) in $(Format-Year $latestYear)" }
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
        "      <tr><td><a href=""${up}volcano/$($_.slug)/"">$(Esc (Get-CommonName $_))</a>$where</td><td class=""ty"">$(Esc (Get-Kind $_))</td><td class=""n"">$e</td><td class=""n"">$(Format-Year (Get-LastYear $_))</td></tr>"
    }) -join "`n"

    $ld = [ordered]@{ '@context' = 'https://schema.org'; '@type' = 'ItemList'; name = $hub; url = $url; numberOfItems = $n
        itemListElement = @(for ($k = 0; $k -lt $n; $k++) { [ordered]@{ '@type' = 'ListItem'; position = $k + 1; name = (Get-CommonName $list[$k]); url = "${Site}volcano/$($list[$k].slug)/" } }) }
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
$dir = Join-Path $root 'volcano'; New-Item -ItemType Directory -Force $dir | Out-Null
if ($Activity) {
    # this week's volcanoes, those with ash warnings in the last month (Get-AshSeen.ps1), plus pages still showing an older
    # report (so it comes off them)
    $Only = @($volcs | Where-Object { $actById.ContainsKey("$($_.id)") -or $ASHDAY.ContainsKey("$($_.id)") } | ForEach-Object slug)
    $Only += @(Get-ChildItem -LiteralPath $dir -Directory | Where-Object {
        $f = Join-Path $_.FullName 'index.html'; (Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f, $enc).Contains('id="latest"') } | ForEach-Object Name)
    $Only = @($Only | Select-Object -Unique)
    if (-not $Only.Count) { Write-Host 'No volcanoes in the weekly report; no pages to update.'; return }
}
$partial = $Only.Count -or $Country.Count
$written = 0; $keep = @{}; $changed = @()   # (addresses of the pages rewritten, for the sitemap's dates)
for ($i = 0; $i -lt $volcs.Count; $i++) {
    $v = $volcs[$i]
    if ($partial -and $Only -notcontains $v.slug) { continue }
    $keep[$v.slug] = $true
    if (Write-IfChanged (Join-Path (Join-Path $dir $v.slug) 'index.html') (Get-Page $v $i)) { $written++; $changed += "${Site}volcano/$($v.slug)/" }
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
    if (Write-IfChanged (Join-Path (Join-Path $cdir $cs) 'index.html') (Get-CountryPage $g.Name $g.List)) { $cWritten++; $changed += "${Site}country/$cs/" }
}
if ($partial) { Set-SitemapDates $changed; Write-Host "Partial run: $written volcano page(s), $cWritten country page(s) written (no index or removals)"; return }
if (Write-IfChanged (Join-Path $cdir 'index.html') (Get-CountryIndex $groups)) { $cWritten++; $changed += "${Site}country/" }

$removed = 0
Get-ChildItem -LiteralPath $dir -Directory | Where-Object { -not $keep[$_.Name] } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse; $removed++ }
Get-ChildItem -LiteralPath $cdir -Directory | Where-Object { -not $cKeep[$_.Name] } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse; $removed++ }

# sitemap: the map, the erupting-this-week page (Make-EruptingPage.ps1), open data (Make-OpenData.ps1), the countries, then every volcano page
$urls = @($Site, "${Site}erupting/", "${Site}open-data/", "${Site}country/") + @($groups | ForEach-Object { "${Site}country/$(Get-CountrySlug $_.Name)/" }) + @($volcs | ForEach-Object { "${Site}volcano/$($_.slug)/" })
# each with the day it last changed, kept from the current sitemap unless rewritten just now
$dates = Get-SitemapDates; foreach ($u in $changed) { $dates[$u] = $TODAY.ToString('yyyy-MM-dd', $inv) }
$sm = "<?xml version=""1.0"" encoding=""UTF-8""?>`n<urlset xmlns=""http://www.sitemaps.org/schemas/sitemap/0.9"">`n" +
      (($urls | ForEach-Object { "  <url><loc>$(Esc $_)</loc>$(if ($dates[$_]) { "<lastmod>$($dates[$_])</lastmod>" })</url>" }) -join "`n") + "`n</urlset>`n"
$smPath = Join-Path $root 'sitemap.xml'
if (-not (Test-Path $smPath) -or [IO.File]::ReadAllText($smPath, $enc) -ne $sm) { [IO.File]::WriteAllText($smPath, $sm, $enc) }
Write-Host "Volcano pages: $($keep.Count) in volcano/ ($written written); country pages: $($cKeep.Count) ($cWritten written); $removed removed; sitemap.xml: $($urls.Count) addresses"
