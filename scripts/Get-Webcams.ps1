<#
.SYNOPSIS
  Builds the list of official webcam / live-feed links for the map's volcanoes:
    data/webcams.csv  the record (one row per link; "status" is empty, or "broken since <date>")
    data/webcams.js   the same for the site (window.WEBCAMS = { "<GVP number>": [ { by, label, url }, ... ] })

  Sources:
    - USGS AshCam (US: Alaska, Cascades, Hawaii, Yellowstone...): read automatically. A volcano is listed when one of
      its cameras has sent an image in the last 60 days; the link is its USGS / AVO page.
    - Japan Meteorological Agency camera list: read automatically (Japanese volcano names matched below).
    - MAGMA Indonesia camera pages: read automatically.
    - Everything else: links checked by hand (the $CURATED table below). Add or fix entries there.

  Only links are recorded; no images are copied. The files are only rewritten when something changed.
  If a source can't be read, its links from the previous run are kept.

  .\scripts\Get-Webcams.ps1 [-CheckLinks]
#>
param([switch]$CheckLinks)   # -CheckLinks: also open every link; broken ones are marked and hidden from the site (never a failure)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$UA = @{ 'User-Agent' = 'Mozilla/5.0 (compatible; GlobalTectonicActivity-webcam-list)' }

# ---- the volcano list
$text = [IO.File]::ReadAllText((Join-Path $root 'data/volcanoes.js'))
$m = [regex]::Match($text, 'window\.VOLCANOES = (\[.*\]);', 'Singleline')
if ($PSVersionTable.PSVersion.Major -ge 7) { $volcs = $m.Groups[1].Value | ConvertFrom-Json }
else {
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $volcs = $ser.DeserializeObject($m.Groups[1].Value)
}
$byId = @{}; $byName = @{}
foreach ($v in $volcs) { $byId["$($v.id)"] = $v; $byName["$($v.name)"] = $v }

# ---- links checked by hand: GVP number, who runs it, label, address
$CURATED = @(
    # New Zealand: GeoNet (images every 10 minutes)
    @('241040', 'GeoNet', 'Whakatāne camera', 'https://www.geonet.org.nz/volcano/cameras/whakatane'),
    @('241040', 'GeoNet', 'Te Kaha camera', 'https://www.geonet.org.nz/volcano/cameras/tekaha'),
    @('241080', 'GeoNet', 'Tongariro camera', 'https://www.geonet.org.nz/volcano/cameras/tongariro'),
    @('241080', 'GeoNet', 'Te Maari crater camera', 'https://www.geonet.org.nz/volcano/cameras/tongarirotemaaricrater'),
    @('241080', 'GeoNet', 'Ngauruhoe camera', 'https://www.geonet.org.nz/volcano/cameras/ngauruhoe'),
    @('241100', 'GeoNet', 'Ruapehu north camera', 'https://www.geonet.org.nz/volcano/cameras/ruapehunorth'),
    @('241100', 'GeoNet', 'Ruapehu south camera', 'https://www.geonet.org.nz/volcano/cameras/ruapehusouth'),
    @('241100', 'GeoNet', 'Ruapehu east camera', 'https://www.geonet.org.nz/volcano/cameras/ruapehueast'),
    @('241030', 'GeoNet', 'Taranaki camera', 'https://www.geonet.org.nz/volcano/cameras/taranaki'),
    @('242030', 'GeoNet', 'Raoul Island camera', 'https://www.geonet.org.nz/volcano/cameras/raoulisland'),
    # Italy: INGV
    @('211060', 'INGV Osservatorio Etneo', 'Etna live stream', 'https://www.ct.ingv.it/sezioniesterne/StreamingEtna.php'),
    @('211040', 'INGV Osservatorio Etneo', 'Aeolian Islands live stream', 'https://www.ct.ingv.it/sezioniesterne/StreamingEolie.php'),
    @('211050', 'INGV Osservatorio Etneo', 'Aeolian Islands live stream', 'https://www.ct.ingv.it/sezioniesterne/StreamingEolie.php'),
    @('211020', 'INGV Osservatorio Vesuviano', 'Webcams', 'https://www.ov.ingv.it/index.php/monitoraggio-e-infrastrutture/segnali-in-tempo-reale/video-sorveglianza'),
    @('211010', 'INGV Osservatorio Vesuviano', 'Webcams', 'https://www.ov.ingv.it/index.php/monitoraggio-e-infrastrutture/segnali-in-tempo-reale/video-sorveglianza'),
    # Costa Rica: OVSICORI-UNA (one page for all its volcano cameras since its Dec 2026 redesign)
    @('345020', 'OVSICORI-UNA', 'Volcano cameras', 'https://www.ovsicori.una.ac.cr/sistemas/camaras-volcanes/'),
    @('345070', 'OVSICORI-UNA', 'Volcano cameras', 'https://www.ovsicori.una.ac.cr/sistemas/camaras-volcanes/'),
    @('345040', 'OVSICORI-UNA', 'Volcano cameras', 'https://www.ovsicori.una.ac.cr/sistemas/camaras-volcanes/'),
    @('345060', 'OVSICORI-UNA', 'Volcano cameras', 'https://www.ovsicori.una.ac.cr/sistemas/camaras-volcanes/'),
    # Kamchatka: KVERT
    @('300100', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Avachinsky'),
    @('300250', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Bezymianny'),
    @('300230', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Kizimen'),
    @('300260', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Klyuchevskoy'),
    @('300090', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Koryaksky'),
    @('300240', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Plosky%20Tolbachik'),
    @('300270', 'KVERT', 'Webcams', 'http://kvert.febras.net/webcams.php?name=Sheveluch'),
    # Caribbean, Indian Ocean, Central and South America
    # (Montserrat Volcano Observatory: its 'Live Remote Camera' page, mvo.ms/?page_id=179, was missing in Nov 2026)
    @('233020', 'OVPF-IPGP', 'Webcams', 'https://www.ipgp.fr/volcanoweb/reunion/html_static_webcam/cameras-ovpf.html'),
    @('342090', 'INSIVUMEH', 'Volcano cameras', 'https://insivumeh.gob.gt/camaras-de-vigilancia-volcanica/'),
    @('342030', 'INSIVUMEH', 'Volcano cameras', 'https://insivumeh.gob.gt/camaras-de-vigilancia-volcanica/'),
    @('352050', 'IG-EPN', 'Cameras', 'https://www.igepn.edu.ec/cotopaxi-camaras'),
    @('352080', 'IG-EPN', 'Cameras', 'https://www.igepn.edu.ec/tungurahua-camaras'),
    @('352010', 'IG-EPN', 'Cameras', 'https://www.igepn.edu.ec/reventador-camaras'),
    @('352090', 'IG-EPN', 'Cameras', 'https://www.igepn.edu.ec/sangay-camaras'),
    # Colombia: Servicio Geológico Colombiano "Imágenes en línea" pages
    @('351020', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanNevadoRuiz/Paginas/Imagenes-en-linea.aspx'),
    @('351050', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanNevadoHuila/Paginas/Imagenes-en-linea.aspx'),
    @('351090', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanAzufral/Paginas/imagenes-en-linea.aspx'),
    @('351100', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanCumbal/Paginas/imagenes-en-linea.aspx'),
    @('351080', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanGaleras/Paginas/imagenes-en-linea.aspx'),
    @('351060', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanPurace/Paginas/imagenes-en-linea.aspx'),
    @('351040', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanCerroMachin/Paginas/imagenes-en-linea.aspx'),
    @('351061', 'Servicio Geológico Colombiano', 'Live images', 'https://www2.sgc.gov.co/sgc/volcanes/VolcanSotara/Paginas/imagenes-en-linea.aspx'),
    # Argentina: SEGEMAR-OAVV volcano pages with a "Cámaras de monitoreo" section
    @('357090', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/copahue/'),
    @('357122', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/lanin/'),
    @('357061', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/laguna-del-maule/'),
    @('357040', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/planchon-peteroa/'),
    @('357021', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/maipo/'),
    @('357072', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/tromen/'),
    @('390030', 'SEGEMAR-OAVV', 'Monitoring cameras', 'https://oavv.segemar.gob.ar/monitoreo-volcanico/isla-decepcion/')
)
# Chile: SERNAGEOMIN RNVV volcanoes whose page shows a live camera (checked by hand), with their GVP numbers
$CHILE = [ordered]@{
    'carran-los-venados' = '357140'; 'antillanca' = '357153'; 'laguna-del-maule' = '357061'; 'mocho-choshuenco' = '357130'
    'nevados-de-chillan' = '357070'; 'planchon-peteroa' = '357040'; 'puyehue-cordon-caulle' = '357150'; 'quetrupillan' = '357121'
    'calbuco' = '358020'; 'callaqui' = '357091'; 'chaiten' = '358041'; 'copahue' = '357090'; 'tatara-san-pedro' = '357062'
    'descabezados' = '357050'; 'guallatiri' = '355020'; 'irruputuncu' = '355040'; 'isluga' = '355030'; 'lanin' = '357122'
    'llaima' = '357110'; 'lascar' = '355100'; 'nevado-de-longavi' = '357063'; 'osorno' = '358010'; 'parinacota' = '355012'
    'villarrica' = '357120'
}
foreach ($k in $CHILE.Keys) { $CURATED += , @($CHILE[$k], 'SERNAGEOMIN (RNVV)', 'Cameras and data', "https://rnvv.sernageomin.cl/datos?volcan=$k") }

# Japan: JMA volcano names to GVP names (the Smithsonian files some under their caldera: Usu under Toya,
# Tarumae under Shikotsu, Sakurajima under Aira)
$JMA_NAMES = @{
    'アトサヌプリ' = 'Kussharo'; '雌阿寒岳' = 'Akan'; '大雪山' = 'Taisetsuzan'; '十勝岳' = 'Tokachidake'; '樽前山' = 'Shikotsu'
    '倶多楽' = 'Kuttara'; '有珠山' = 'Toya'; '北海道駒ヶ岳' = 'Hokkaido-Komagatake'; '恵山' = 'Esan'; '岩木山' = 'Iwakisan'
    '八甲田山' = 'Hakkodasan'; '十和田' = 'Towada'; '秋田焼山' = 'Akita-Yakeyama'; '岩手山' = 'Iwatesan'; '鳥海山' = 'Chokaisan'
    '栗駒山' = 'Kurikomayama'; '蔵王山' = 'Zaozan [Zaosan]'; '吾妻山' = 'Azumayama'; '安達太良山' = 'Adatarayama'; '磐梯山' = 'Bandaisan'
    '那須岳' = 'Nasudake'; '日光白根山' = 'Nikko-Shiranesan'; '草津白根山' = 'Kusatsu-Shiranesan'; '浅間山' = 'Asamayama'
    '新潟焼山' = 'Niigata-Yakeyama'; '弥陀ヶ原' = 'Midagahara'; '焼岳' = 'Yakedake'; '乗鞍岳' = 'Norikuradake'; '御嶽山' = 'Ontakesan'
    '白山' = 'Hakusan'; '富士山' = 'Fujisan'; '箱根山' = 'Hakoneyama'; '伊豆東部火山群' = 'Izu-Tobu'; '伊豆大島' = 'Izu-Oshima'
    '新島' = 'Niijima'; '神津島' = 'Kozushima'; '三宅島' = 'Miyakejima'; '八丈島' = 'Hachijojima'; '青ヶ島' = 'Aogashima'
    '鶴見岳・伽藍岳' = 'Yufu-Tsurumi'; '九重山' = 'Kujusan'; '阿蘇山' = 'Asosan'; '雲仙岳' = 'Unzendake'; '霧島山' = 'Kirishimayama'
    '桜島' = 'Aira'; '薩摩硫黄島' = 'Kikai'; '口永良部島' = 'Kuchinoerabujima'; '中之島' = 'Nakanoshima'; '諏訪之瀬島' = 'Suwanosejima'
}

$rows = New-Object Collections.Generic.List[object]
function Add-Link([string]$id, [string]$by, [string]$label, [string]$url, [string]$source) {
    $v = $byId[$id]; if (-not $v) { return }
    if ($rows | Where-Object { $_.volcano_id -eq $id -and $_.url -eq $url }) { return }
    $rows.Add([pscustomobject][ordered]@{ volcano_id = $id; volcano = $v.name; country = $v.country; operator = $by; label = $label; url = $url; source = $source })
}
# previous links, kept for any source that can't be read this time
$csvPath = Join-Path $root 'data/webcams.csv'
$previous = if (Test-Path $csvPath) { @(Import-Csv $csvPath -Encoding UTF8) } else { @() }
function Restore-Source([string]$source) {
    $old = @($previous | Where-Object source -eq $source)
    Write-Warning "$source could not be read; keeping its $($old.Count) previous links"
    foreach ($r in $old) { Add-Link $r.volcano_id $r.operator $r.label $r.url $r.source }
}

# ---- USGS AshCam
try {
    $cams = @((Invoke-RestMethod 'https://volcview.wr.usgs.gov/ashcam-api/webcamApi/webcams' -Headers $UA -TimeoutSec 60).webcams)
    $pages = @{}; foreach ($p in (Invoke-RestMethod 'https://volcanoes.usgs.gov/vsc/api/volcanoApi/volcanoesGVP' -Headers $UA -TimeoutSec 60)) { $pages["$($p.vnum)"] = $p }
    if ($cams.Count -lt 100) { throw "only $($cams.Count) cameras listed" }
    $since = [DateTimeOffset]::UtcNow.AddDays(-60).ToUnixTimeSeconds()
    $active = $cams | Where-Object { $_.vnum -and [long]$_.lastImageTimestamp -gt $since } | Group-Object vnum
    foreach ($g in $active) {
        $id = "$($g.Name)"; if (-not $byId[$id]) { continue }
        $n = $g.Count; $label = if ($n -eq 1) { '1 webcam' } else { "$n webcams" }
        $p = $pages[$id]
        if ($p -and $p.webpage -match 'usgs\.gov/volcanoes/') { Add-Link $id 'USGS' $label ($p.webpage.TrimEnd('/') + '/webcams') 'usgs' }
        elseif ($p -and $p.obsAbbr -eq 'AVO') {
            $slug = ($byId[$id].name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
            Add-Link $id 'Alaska Volcano Observatory' $label "https://avo.alaska.edu/volcano/$slug" 'usgs'
        }
        else { Add-Link $id 'USGS' $label 'https://avo.alaska.edu/ashcam-gui/' 'usgs' }
    }
} catch { Write-Warning "USGS AshCam: $($_.Exception.Message)"; Restore-Source 'usgs' }

# ---- JMA cameras
try {
    $x = Invoke-WebRequest 'https://www.data.jma.go.jp/vois/data/obs/volcam/volcam.php' -UseBasicParsing -Headers $UA -TimeoutSec 60
    $html = [Text.Encoding]::UTF8.GetString($x.RawContentStream.ToArray())
    $found = [regex]::Matches($html, "VC=(\d{5})'>([^<]+)<")
    if ($found.Count -lt 30) { throw "only $($found.Count) cameras listed" }
    $jmaCount = @{}
    foreach ($f in $found) {
        $jp = $f.Groups[2].Value; $vol = ($jp -split ' ')[0]; $place = ($jp -split ' ', 2)[1]
        $gvp = $JMA_NAMES[$vol]
        if (-not $gvp) { Write-Warning "JMA volcano not matched: $vol (add it to `$JMA_NAMES)"; continue }
        $v = $byName[$gvp]; if (-not $v) { continue }
        $jmaCount["$($v.id)"] = 1 + [int]$jmaCount["$($v.id)"]   # numbered per volcano; the place (in Japanese) in brackets
        Add-Link "$($v.id)" 'Japan Meteorological Agency' "Camera $($jmaCount["$($v.id)"]) ($place)" "https://www.data.jma.go.jp/vois/data/obs/volcam/volcam.php?VC=$($f.Groups[1].Value)" 'jma'
    }
} catch { Write-Warning "JMA: $($_.Exception.Message)"; Restore-Source 'jma' }

# ---- MAGMA Indonesia (PVMBG) camera pages, one per volcano
$MAGMA_NAMES = @{ 'Bromo' = 'Tengger Caldera'; 'Anak Krakatau' = 'Krakatau'; 'Dieng' = 'Dieng Volcanic Complex'; 'Lewotobi Laki-laki' = 'Lewotobi' }   # others match the Smithsonian name
try {
    $x = Invoke-WebRequest 'https://magma.esdm.go.id/v1/gunung-api/cctv' -UseBasicParsing -Headers $UA -TimeoutSec 60
    $found = [regex]::Matches($x.Content, 'cctv/([A-Z]{3})"[^>]*>\s*([^<(]+?)\s*\((\d+)\)')
    if ($found.Count -lt 3) { throw "only $($found.Count) volcanoes listed" }
    $seen = @{}
    foreach ($f in $found) {
        $code = $f.Groups[1].Value; if ($seen[$code]) { continue }; $seen[$code] = $true
        $nm = $f.Groups[2].Value.Trim(); $n = [int]$f.Groups[3].Value
        $gvp = if ($MAGMA_NAMES[$nm]) { $MAGMA_NAMES[$nm] } else { $nm }
        $v = $volcs | Where-Object { $_.name -eq $gvp -and $_.country -match 'Indonesia' } | Select-Object -First 1
        if (-not $v) { Write-Warning "MAGMA volcano not matched: $nm (add it to `$MAGMA_NAMES)"; continue }
        Add-Link "$($v.id)" 'MAGMA Indonesia (PVMBG)' $(if ($n -eq 1) { '1 camera' } else { "$n cameras" }) "https://magma.esdm.go.id/v1/gunung-api/cctv/$code" 'magma'
    }
} catch { Write-Warning "MAGMA: $($_.Exception.Message)"; Restore-Source 'magma' }

# ---- hand-checked links
foreach ($c in $CURATED) { Add-Link $c[0] $c[1] $c[2] $c[3] 'curated' }

# ---- link status: each link's "status" column is empty when working, or "broken since <date>". It's carried over
# from the last run; -CheckLinks (the monthly job) opens every link again: broken ones are marked (and hidden from
# the site), and a broken one that works again is restored. A broken link never makes the run fail.
$today = (Get-Date).ToString('yyyy-MM-dd')
$was = @{}; foreach ($r in $previous) { if ($r.PSObject.Properties['status'] -and $r.status) { $was[$r.url] = $r.status } }
$status = @{}; foreach ($r in $rows) { $status[$r.url] = $was[$r.url] }
if ($CheckLinks) {
    foreach ($u in ($rows | Select-Object -ExpandProperty url -Unique)) {
        $ok = $false
        foreach ($try in 1, 2) {
            try { $r = Invoke-WebRequest $u -UseBasicParsing -Headers $UA -TimeoutSec 40 -MaximumRedirection 5; if ([int]$r.StatusCode -lt 400) { $ok = $true; break } }
            catch { $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }; if ($code -in 401, 403, 429) { $ok = $true; break } }   # refusing robots, not gone
            Start-Sleep -Seconds 5
        }
        $status[$u] = if ($ok) { '' } elseif ($was[$u]) { $was[$u] } else { "broken since $today" }
    }
}
foreach ($r in $rows) { $r | Add-Member -NotePropertyName status -NotePropertyValue ([string]$status[$r.url]) -Force }

# ---- write (only when changed); the site's list leaves out broken links
$sorted = @($rows | Sort-Object country, volcano, operator, label)
$csvText = ($sorted | ConvertTo-Csv -NoTypeInformation) -join "`n"
$map = [ordered]@{}
foreach ($r in ($sorted | Where-Object { -not $_.status })) { if (-not $map.Contains($r.volcano_id)) { $map[$r.volcano_id] = @() }; $map[$r.volcano_id] += [ordered]@{ by = $r.operator; label = $r.label; url = $r.url } }
$jsText = "// Generated by scripts/Get-Webcams.ps1 (official webcam and live-feed links). Source list: data/webcams.csv`nwindow.WEBCAMS = " + ($map | ConvertTo-Json -Depth 5 -Compress) + ";`n"
$enc = New-Object Text.UTF8Encoding $false
$changed = 0
foreach ($pair in @(@($csvPath, "$csvText`n"), @((Join-Path $root 'data/webcams.js'), $jsText))) {
    if (-not (Test-Path $pair[0]) -or [IO.File]::ReadAllText($pair[0]) -ne $pair[1]) { [IO.File]::WriteAllText($pair[0], $pair[1], $enc); $changed++ }
}
$broken = @($sorted | Where-Object { $_.status })
$nv = @($sorted | Where-Object { -not $_.status } | Select-Object -ExpandProperty volcano_id -Unique).Count
Write-Host ("Webcams: {0} working links for {1} volcanoes, {2} broken ({3})" -f ($sorted.Count - $broken.Count), $nv, $broken.Count, $(if ($changed) { 'updated' } else { 'no change' }))

# report broken links (in the log, and on the run's summary page on GitHub)
$lines = @($broken | ForEach-Object { "- $($_.volcano) ($($_.operator)), $($_.status): $($_.url)" })
if ($lines.Count) { Write-Host "Broken links, hidden from the site until they work again (fix or replace them in `$CURATED):"; $lines | ForEach-Object { Write-Host "  $_" } }
if ($env:GITHUB_STEP_SUMMARY) {
    $md = if ($lines.Count) { @("### Webcam links: $($lines.Count) broken", '', 'Hidden from the site until they work again. To fix one, update or remove it in `$CURATED` in `scripts/Get-Webcams.ps1`.', '') + $lines }
          else { @('### Webcam links: all working', '', "$($sorted.Count) links for $nv volcanoes.") }
    Add-Content -Path $env:GITHUB_STEP_SUMMARY -Value ($md -join "`n") -Encoding utf8
}