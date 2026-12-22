<#
.SYNOPSIS
  Notes which volcanoes the aviation ash warnings (data/ash.js, kept by the ash job) name, and the last day each was
  named, in data/ash_seen.csv: volcano_id, last_seen (yyyy-mm-dd, UTC). The Focus Pages and the erupting page use it to
  say what is erupting between weekly reports, or when the weekly report is late.

  The volcano is found as on the map (ashVolcano in index.html): nearest to the warning's position, else by name.
  Warnings about old ash blown back up by the wind ("resuspended") are left out: that isn't an eruption. Days older
  than -Keep are dropped. The file only changes when a volcano is named on a new day, so at most once a day each.

  .\scripts\Get-AshSeen.ps1
#>
param([int]$Keep = 30)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'PageCommon.ps1')

$path = Join-Path $root 'data/ash_seen.csv'
$volcs = @(Read-DataJs 'data/volcanoes.js' 'VOLCANOES' | Where-Object { $_.slug })
function Get-Fold([string]$s) { (($s.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '').ToLowerInvariant()).Trim() }
function Get-Deg([string]$h, [string]$d) {
    $x = [double]$d.Substring(0, $d.Length - 2) + [double]$d.Substring($d.Length - 2) / 60
    if ($h -match '[SW]') { -$x } else { $x }
}
function Find-Volcano($p) {
    $m = [regex]::Match("$($p.rawSigmet)", 'PSN\s+([NS])(\d{4})\s+([EW])(\d{5})')
    if ($m.Success) {
        $la = Get-Deg $m.Groups[1].Value $m.Groups[2].Value; $lo = Get-Deg $m.Groups[3].Value $m.Groups[4].Value
        $cos = [Math]::Cos($la * [Math]::PI / 180); $best = $null; $bd = 0.3   # within about 30 km
        foreach ($v in $volcs) {
            $dy = [double]$v.lat - $la; $dx = ([double]$v.lon - $lo) * $cos; $d = [Math]::Sqrt($dy * $dy + $dx * $dx)
            if ($d -lt $bd) { $bd = $d; $best = $v }
        }
        if ($best) { return $best }
    }
    $q = Get-Fold ("$($p.qualifier)" -replace '(?i)^ERUPTION\s+', '' -replace '(?i)^MT\.?\s+', '')
    if (-not $q) { return $null }
    $hit = @($volcs | Where-Object { (Get-Fold $_.name) -eq $q })
    if (-not $hit.Count) { $hit = @($volcs | Where-Object { $f = Get-Fold $_.name; $f.StartsWith("$q ") -or $f.StartsWith("$q,") }) }
    if ($hit.Count) { $hit[0] }
}

$seen = @{}
if (Test-Path -LiteralPath $path) { Import-Csv $path -Encoding UTF8 | ForEach-Object { $seen["$($_.volcano_id)"] = "$($_.last_seen)" } }
foreach ($f in @((Read-DataJs 'data/ash.js' 'ASH').features)) {
    if (-not $f) { continue }
    $p = $f.properties
    if ("$($p.rawSigmet) $($p.qualifier)" -match '(?i)RE-?\s?SUSP') { continue }
    $day = Get-IsoDay $p.validTimeFrom; $v = Find-Volcano $p
    if ($day -and $v -and "$($seen["$($v.id)"])" -lt $day) { $seen["$($v.id)"] = $day }
}
$oldest = (Get-Date).ToUniversalTime().AddDays(-$Keep).ToString('yyyy-MM-dd', $inv)
$rows = @($seen.Keys | Where-Object { $seen[$_] -ge $oldest } | Sort-Object | ForEach-Object { "$_,$($seen[$_])" })
$changed = Write-IfChanged $path ((@('volcano_id,last_seen') + $rows -join "`n") + "`n")
Write-Host "Ash warnings: $($rows.Count) volcano(es) named in the last $Keep days$(if (-not $changed) { ' (no change)' })"
