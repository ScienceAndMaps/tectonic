<#
.SYNOPSIS
  Downloads the Smithsonian Global Volcanism Program (GVP) "Volcanoes of the World"
  database and builds a CSV of recently active volcanoes.

.DESCRIPTION
  Source: GVP GeoServer WFS (https://webservices.volcano.si.edu/geoserver/GVP-VOTW/ows)
    - Smithsonian_VOTW_Holocene_Volcanoes : one row per volcano (location, elevation,
      country, type, last eruption year, geological summary, photo ...)
    - Smithsonian_VOTW_Holocene_Eruptions : one row per eruption (dates, VEI ...)

  Outputs (in ..\data):
    raw\gvp_holocene_volcanoes.csv   full untouched download (~1,300 volcanoes)
    raw\gvp_holocene_eruptions.csv   full untouched download (~11,000 eruptions)
    volcanoes_all.csv                all Holocene volcanoes, tidied + eruption stats
    volcanoes_active.csv             subset with an eruption since -SinceYear

  Citation: Global Volcanism Program, Smithsonian Institution. Volcanoes of the World.

.EXAMPLE
  .\Get-Volcanoes.ps1                 # eruptions since 1960 (default)
  .\Get-Volcanoes.ps1 -SinceYear 1900
#>
param(
    [int]$SinceYear = 1960,
    [switch]$SkipDownload   # reuse existing raw files
)

$ErrorActionPreference = 'Stop'
$root   = Split-Path $PSScriptRoot -Parent
$data   = Join-Path $root 'data'
$raw    = Join-Path $data 'raw'
New-Item -ItemType Directory -Force $raw | Out-Null

$wfs = 'https://webservices.volcano.si.edu/geoserver/GVP-VOTW/ows?service=WFS&version=2.0.0&request=GetFeature&outputFormat=csv&typeName=GVP-VOTW:'
$volcFile = Join-Path $raw 'gvp_holocene_volcanoes.csv'
$erupFile = Join-Path $raw 'gvp_holocene_eruptions.csv'

if (-not $SkipDownload) {
    # download to temporary files and only replace the old copies once both succeed
    $tmpV = "$volcFile.part"; $tmpE = "$erupFile.part"
    Write-Host 'Downloading volcanoes...'
    Invoke-WebRequest ($wfs + 'Smithsonian_VOTW_Holocene_Volcanoes') -OutFile $tmpV -UseBasicParsing -TimeoutSec 600
    Write-Host 'Downloading eruptions...'
    Invoke-WebRequest ($wfs + 'Smithsonian_VOTW_Holocene_Eruptions') -OutFile $tmpE -UseBasicParsing -TimeoutSec 600
    if ((Get-Item $tmpV).Length -lt 100KB -or (Get-Item $tmpE).Length -lt 100KB) { throw 'Download looks truncated; keeping the previous data.' }
    Move-Item $tmpV $volcFile -Force
    Move-Item $tmpE $erupFile -Force
}

$volcanoes = Import-Csv $volcFile -Encoding UTF8
$eruptions = Import-Csv $erupFile -Encoding UTF8 | Where-Object Activity_Type -eq 'Confirmed Eruption'
Write-Host ("Loaded {0} volcanoes, {1} confirmed eruptions" -f $volcanoes.Count, $eruptions.Count)

function ConvertTo-Int($v) { $n = 0; if ([int]::TryParse("$v", [ref]$n)) { $n } else { $null } }

function Format-GvpDate($y, $m, $d) {
    $y = ConvertTo-Int $y; $m = ConvertTo-Int $m; $d = ConvertTo-Int $d
    if ($null -eq $y) { return '' }
    if ($y -lt 1 -or -not $m) { return "$y" }
    if (-not $d) { return ('{0:0000}-{1:00}' -f $y, $m) }
    return ('{0:0000}-{1:00}-{2:00}' -f $y, $m, $d)
}

# Group eruptions by volcano for quick lookup
$byVolcano = @{}
foreach ($e in $eruptions) {
    $k = $e.Volcano_Number
    if (-not $byVolcano.ContainsKey($k)) { $byVolcano[$k] = New-Object System.Collections.ArrayList }
    [void]$byVolcano[$k].Add($e)
}

$out = foreach ($v in $volcanoes) {
    $list = @($byVolcano[$v.Volcano_Number])
    $latest = $null; $recent = @()
    if ($list.Count -gt 0 -and $list[0]) {
        $latest = $list | Sort-Object @{e={ConvertTo-Int $_.StartDateYear}}, @{e={ConvertTo-Int $_.StartDateMonth}}, @{e={ConvertTo-Int $_.StartDateDay}} | Select-Object -Last 1
        $recent = @($list | Where-Object { (ConvertTo-Int $_.StartDateYear) -ge $SinceYear -or (ConvertTo-Int $_.EndDateYear) -ge $SinceYear })
    }
    $veiRecent = $recent | ForEach-Object { ConvertTo-Int $_.ExplosivityIndexMax } | Where-Object { $null -ne $_ } | Measure-Object -Maximum

    [pscustomobject][ordered]@{
        volcano_number        = $v.Volcano_Number
        name                  = $v.Volcano_Name
        country               = $v.Country
        region                = $v.Region
        subregion             = $v.Subregion
        latitude              = $v.Latitude
        longitude             = $v.Longitude
        elevation_m           = $v.Elevation
        primary_type          = $v.Primary_Volcano_Type
        landform              = $v.Volcanic_Landform
        tectonic_setting      = $v.Tectonic_Setting
        major_rock_type       = $v.Major_Rock_Type
        evidence_category     = $v.Evidence_Category
        last_eruption_year    = $v.Last_Eruption_Year
        last_eruption_start   = if ($latest) { Format-GvpDate $latest.StartDateYear $latest.StartDateMonth $latest.StartDateDay } else { '' }
        last_eruption_end     = if ($latest) { Format-GvpDate $latest.EndDateYear $latest.EndDateMonth $latest.EndDateDay } else { '' }
        last_eruption_vei     = if ($latest) { $latest.ExplosivityIndexMax } else { '' }
        eruptions_since       = $recent.Count
        max_vei_since         = $veiRecent.Maximum
        total_eruptions       = if ($list[0]) { $list.Count } else { 0 }
        description           = $v.Geological_Summary
        photo_url             = $v.Primary_Photo_Link
        photo_credit          = $v.Primary_Photo_Credit
        gvp_url               = "https://volcano.si.edu/volcano.cfm?vn=$($v.Volcano_Number)"
    }
}

$out = $out | Sort-Object country, name

# data/eruptions.csv: every confirmed eruption, one row each, most recent first per volcano, for the eruption history
# tables on the Focus Pages (Make-VolcanoPages.ps1). Dates as yyyy, yyyy-mm or yyyy-mm-dd (negative years are BCE).
$erupRows = foreach ($e in $eruptions) {
    $sy = ConvertTo-Int $e.StartDateYear
    [pscustomobject][ordered]@{
        volcano_number = $e.Volcano_Number
        start          = Format-GvpDate $e.StartDateYear $e.StartDateMonth $e.StartDateDay
        start_unc      = $e.StartDateYearUncertainty          # +/- years, for dated (e.g. radiocarbon) eruptions
        start_q        = "$($e.StartDateYearModifier)".Trim()  # '?', '>' or '<' when the year is uncertain
        end            = Format-GvpDate $e.EndDateYear $e.EndDateMonth $e.EndDateDay
        vei            = $e.ExplosivityIndexMax
        vei_q          = "$($e.ExplosivityIndexModifier)".Trim()
        area           = "$($e.ActivityArea)".Trim()
        evidence       = "$($e.StartEvidenceMethod)".Trim()
        _y = $(if ($null -eq $sy) { -999999 } else { $sy }); _m = [int](ConvertTo-Int $e.StartDateMonth); _d = [int](ConvertTo-Int $e.StartDateDay)
    }
}
$erupRows | Sort-Object @{ e = { [int]$_.volcano_number } }, @{ e = '_y'; Descending = $true }, @{ e = '_m'; Descending = $true }, @{ e = '_d'; Descending = $true } |
    Select-Object volcano_number, start, start_unc, start_q, end, vei, vei_q, area, evidence |
    Export-Csv (Join-Path $data 'eruptions.csv') -NoTypeInformation -Encoding UTF8

$allFile    = Join-Path $data 'volcanoes_all.csv'
$activeFile = Join-Path $data 'volcanoes_active.csv'
$out | Export-Csv $allFile -NoTypeInformation -Encoding UTF8
$active = @($out | Where-Object { (ConvertTo-Int $_.last_eruption_year) -ge $SinceYear })
$active | Export-Csv $activeFile -NoTypeInformation -Encoding UTF8

# URL names ("slugs") used in links (?v=villarrica): villarrica, kilauea, whakaari-white-island…
# Unique: duplicates get the country added, then the volcano number.
function Get-Slug([string]$s) {
    $n = $s.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($ch in $n.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
    }
    # (non-ASCII characters written by code: Windows PowerShell 5.1 misreads them in a BOM-less script)
    ($sb.ToString().ToLowerInvariant() -replace "['$([char]0x2019)]", '' -replace '[^a-z0-9]+', '-').Trim('-')
}
$slugOf = @{}
$first = $out | ForEach-Object { [pscustomobject]@{ id = $_.volcano_number; s = (Get-Slug $_.name); c = (Get-Slug $_.country) } }
$dupName = @{}; $first | Group-Object s | Where-Object Count -gt 1 | ForEach-Object { $dupName[$_.Name] = $true }
$second = $first | ForEach-Object { $_ | Add-Member -PassThru s2 $(if ($dupName[$_.s]) { "$($_.s)-$($_.c)" } else { $_.s }) }
$dup2 = @{}; $second | Group-Object s2 | Where-Object Count -gt 1 | ForEach-Object { $dup2[$_.Name] = $true }
foreach ($e in $second) {
    $s = if ($dup2[$e.s2]) { "$($e.s2)-$($e.id)" } else { $e.s2 }
    if (-not $s) { $s = "volcano-$($e.id)" }
    $slugOf[$e.id] = $s
}

# JS data file for the map (loads from file:// without a web server)
function ConvertTo-Num($v) { $n = 0.0; if ([double]::TryParse("$v", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $n } else { $null } }
$js = $out | ForEach-Object {
    [pscustomobject][ordered]@{
        id = $_.volcano_number; slug = $slugOf[$_.volcano_number]; name = $_.name; country = $_.country; region = $_.subregion
        lat = ConvertTo-Num $_.latitude; lon = ConvertTo-Num $_.longitude; elev = ConvertTo-Num $_.elevation_m
        type = $_.primary_type; tectonic = $_.tectonic_setting; rock = $_.major_rock_type
        lastYear = ConvertTo-Int $_.last_eruption_year; lastStart = $_.last_eruption_start; lastEnd = $_.last_eruption_end
        lastVei = ConvertTo-Int $_.last_eruption_vei; nSince = $_.eruptions_since; maxVeiSince = $_.max_vei_since
        nTotal = $_.total_eruptions; desc = $_.description; photo = $_.photo_url; photoCredit = $_.photo_credit
    }
}
$jsFile = Join-Path $data 'volcanoes.js'
$json = $js | ConvertTo-Json -Compress
$header = "// Generated by Get-Volcanoes.ps1 on $(Get-Date -Format 'yyyy-MM-dd'). Source: Smithsonian GVP.`n"
$dataDate = (Get-Item $volcFile).LastWriteTime.ToString('yyyy-MM-dd')   # when the records were fetched
[IO.File]::WriteAllText("$jsFile.part", $header + "window.VOLCANO_SINCE_YEAR = $SinceYear;`nwindow.VOLCANO_DATE = '$dataDate';`nwindow.VOLCANOES = $json;`n", (New-Object Text.UTF8Encoding $false))
Move-Item "$jsFile.part" $jsFile -Force   # swap in whole, so the server never serves a half-written file

Write-Host ("Wrote {0} volcanoes to {1}" -f $out.Count, $allFile)
Write-Host "Wrote map data to $jsFile"
Write-Host ("Wrote {0} volcanoes with eruptions since {1} to {2}" -f $active.Count, $SinceYear, $activeFile)

# one small page per volcano for shared links (v/<name>, v/3d/<name>), so link previews show its name
& (Join-Path $PSScriptRoot 'Make-SharePages.ps1')

# the current volcanic ash advisories, refreshed at the same time (a failure here leaves the volcano data in place)
try { & (Join-Path $PSScriptRoot 'Get-Ash.ps1') } catch { Write-Warning "Ash advisories not updated: $($_.Exception.Message)" }
