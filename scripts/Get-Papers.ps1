<#
.SYNOPSIS
  Finds the three most-cited academic papers about each volcano, from OpenAlex (an open index of research papers with
  citation counts), and records them in data/papers.csv.

  Only volcanoes not searched before are looked up (new volcanoes, or ones not reached yet), so existing rows are
  never changed. Volcanoes with no papers found get one row with rank 0, so they aren't searched again.

  How a paper counts as "about" a volcano: its title contains the volcano's name (or another name for it) and a
  volcanic word (volcano, eruption, caldera, lava, magma, tephra...), its main topic is in Earth & planetary or
  environmental science, and it has been cited at least once. Most-cited first. This is automatic, so for
  names shared with other places a paper can occasionally be about somewhere else.

  OpenAlex's free allowance without a key is about 100 searches a day, so the first full set takes about two weeks
  of daily runs (most recently active volcanoes first). With a free OpenAlex API key in the environment variable
  OPENALEX_API_KEY (a GitHub secret of that name for the job) it can do them all in one run.

  .\scripts\Get-Papers.ps1 [-Max 90]
#>
param([int]$Max = 0)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$key = $env:OPENALEX_API_KEY
if (-not $Max) { $Max = if ($key) { 2000 } else { 90 } }
$UA = @{ 'User-Agent' = 'GlobalTectonicActivity-paper-list/1.0 (+https://scienceandmaps.github.io/tectonic/)' }

# ---- volcanoes
$text = [IO.File]::ReadAllText((Join-Path $root 'data/volcanoes.js'))
$m = [regex]::Match($text, 'window\.VOLCANOES = (\[.*\]);', 'Singleline')
if ($PSVersionTable.PSVersion.Major -ge 7) { $volcs = $m.Groups[1].Value | ConvertFrom-Json }
else {
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $volcs = $ser.DeserializeObject($m.Groups[1].Value)
}

$csvPath = Join-Path $root 'data/papers.csv'
$rows = New-Object Collections.Generic.List[object]
if (Test-Path $csvPath) { foreach ($r in (Import-Csv $csvPath)) { $rows.Add($r) } }
$searched = @{}; foreach ($r in $rows) { $searched[$r.volcano_id] = $true }
# most recently active first, so the busiest volcanoes are done first while the allowance is limited
$todo = @($volcs | Where-Object { -not $searched["$($_.id)"] } | Sort-Object @{ e = { if ($null -eq $_.lastYear) { -99999 } else { [int]$_.lastYear } }; Descending = $true }, name)
if (-not $todo.Count) { Write-Host 'Papers: every volcano already searched.'; return }
Write-Host "Papers: $($todo.Count) volcanoes not searched yet; up to $Max this run"

# names to look for in titles: "Maule, Laguna del" -> "Laguna del Maule"; "Zaozan [Zaosan]" and "Whakaari/White Island"
# give two names; very short names are left out (too many false matches)
function Get-Names([string]$name) {
    $alts = New-Object Collections.Generic.List[string]
    $base = $name
    $bm = [regex]::Match($base, '\[([^\]]+)\]'); if ($bm.Success) { $alts.Add($bm.Groups[1].Value); $base = $base.Replace($bm.Value, '') }
    foreach ($part in ($base -split '/')) {
        $p = ($part -replace '\([^)]*\)', '').Trim()
        if ($p -match '^(.+?),\s*(.+)$') { $p = "$($Matches[2]) $($Matches[1])" }
        if ($p) { $alts.Add($p) }
    }
    @($alts | ForEach-Object { $_.Trim() } | Where-Object { $_.Length -ge 3 } | Select-Object -Unique)
}
$TERMS = '(volcano OR volcanoes OR volcanic OR eruption OR eruptions OR eruptive OR caldera OR lava OR lavas OR magma OR magmatic OR tephra OR crater OR pyroclastic OR ignimbrite OR fumarole OR fumarolic OR geothermal OR hydrothermal OR edifice OR dome)'
# places that share a volcano's name: titles containing these are skipped for that volcano
$EXCLUDE = @{ 'Fuego' = 'Tierra del Fuego'; 'Hood' = 'neighbou?rhood|under the hood'; 'Wolf' = 'Wolf[- ]Rayet|Wolf River' }

# (Windows PowerShell 5.1: turn the serializer's dictionaries into objects, so the same code reads both)
function ConvertTo-Object($d) {
    if ($d -is [Collections.IDictionary]) { $o = [ordered]@{}; foreach ($k in $d.Keys) { $o[$k] = ConvertTo-Object $d[$k] }; return [pscustomobject]$o }
    if ($d -is [Array]) { return , @($d | ForEach-Object { ConvertTo-Object $_ }) }
    $d
}
$script:creditsLeft = $null
function Find-Papers($v) {
    $names = Get-Names $v.name
    if (-not $names) { return @() }
    $q = '(' + (($names | ForEach-Object { '"' + ($_ -replace '"', '') + '"' }) -join ' OR ') + ") AND $TERMS"
    # main topic in Earth & planetary sciences (19) or environmental science (23); cited at least once
    $url = 'https://api.openalex.org/works?filter=' + [Uri]::EscapeDataString("title.search:$q") + ',primary_topic.field.id:19|23,cited_by_count:%3E0' +
        '&sort=cited_by_count:desc&per-page=8&select=id,doi,display_name,publication_year,cited_by_count,authorships,primary_location'
    if ($key) { $url += "&api_key=$key" }
    # a refusal (429) may just mean "too fast": wait and try again twice before treating it as the daily limit
    for ($try = 1; ; $try++) {
        try { $x = Invoke-WebRequest $url -UseBasicParsing -Headers $UA -TimeoutSec 60; break }
        catch {
            $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }
            if ($code -ne 429 -or $try -ge 3) { throw }
            Start-Sleep -Seconds (15 * $try)
        }
    }
    $script:creditsLeft = "$(@($x.Headers['X-RateLimit-Remaining'])[0])" -as [int]   # (a list in PowerShell 7)
    $json = [Text.Encoding]::UTF8.GetString($x.RawContentStream.ToArray())
    $r = if ($PSVersionTable.PSVersion.Major -ge 7) { $json | ConvertFrom-Json } else { [pscustomobject]@{ results = @($ser.DeserializeObject($json).results | ForEach-Object { ConvertTo-Object $_ }) } }
    $ex = $EXCLUDE[$v.name]
    @($r.results | Where-Object { -not $ex -or $_.display_name -notmatch $ex } | Select-Object -First 3)
}

$today = (Get-Date).ToString('yyyy-MM-dd'); $done = 0; $found = 0
foreach ($v in $todo) {
    if ($done -ge $Max) { break }
    try { $papers = Find-Papers $v }
    catch {
        $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }
        if ($code -eq 429) { Write-Host "OpenAlex allowance used up for now; the rest next run."; break }
        Write-Warning "$($v.name): $($_.Exception.Message)"; continue
    }
    $done++
    $base = [ordered]@{ volcano_id = "$($v.id)"; volcano = $v.name; country = $v.country }
    if (-not $papers.Count) { $rows.Add([pscustomobject]($base + [ordered]@{ rank = 0; title = ''; year = ''; authors = ''; journal = ''; cited_by = ''; doi = ''; url = ''; searched = $today })) }
    $rank = 0
    foreach ($p in $papers) {
        $rank++; $found++
        $auth = @($p.authorships | ForEach-Object { $_.author.display_name } | Where-Object { $_ })
        $authors = ($auth | Select-Object -First 3) -join '; '; if ($auth.Count -gt 3) { $authors += ' et al.' }
        $doi = if ($p.doi) { $p.doi -replace '^https?://(dx\.)?doi\.org/', '' } else { '' }
        $link = if ($p.doi) { $p.doi } elseif ($p.primary_location.landing_page_url) { $p.primary_location.landing_page_url } else { $p.id }
        $rows.Add([pscustomobject]($base + [ordered]@{ rank = $rank; title = ($p.display_name -replace '<[^>]+>', '' -replace '\s+', ' ').Trim(); year = $p.publication_year
            authors = $authors; journal = "$($p.primary_location.source.display_name)"; cited_by = $p.cited_by_count; doi = $doi; url = $link; searched = $today }))
    }
    if ($null -ne $script:creditsLeft -and $script:creditsLeft -lt 15) { Write-Host 'OpenAlex allowance nearly used up; the rest next run.'; break }
    Start-Sleep -Milliseconds 1500
}
if (-not $done) { return }
$sorted = $rows | Sort-Object country, volcano, @{ e = { [int]$_.rank } }
$csv = (($sorted | ConvertTo-Csv -NoTypeInformation) -join "`n") + "`n"
[IO.File]::WriteAllText($csvPath, $csv, (New-Object Text.UTF8Encoding $false))
$left = $todo.Count - $done
Write-Host "Papers: searched $done volcanoes ($found papers); $left still to search"
