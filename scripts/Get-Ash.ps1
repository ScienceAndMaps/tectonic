<#
.SYNOPSIS
  Downloads the current volcanic ash advisories (international SIGMETs for volcanic ash) from the US Aviation
  Weather Center into data/ash.js, for testing the map locally.

  On the published site this is done about every 30 minutes by .github/workflows/ash.yml.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$data = Join-Path $root 'data'                 # (no backslashes in paths: this also runs on GitHub's Linux machines)
$out = Join-Path $data 'ash.js'
$r = Invoke-WebRequest 'https://aviationweather.gov/api/data/isigmet?format=geojson&hazard=va' -UseBasicParsing -TimeoutSec 60
$j = $r.Content | ConvertFrom-Json
if ($j.type -ne 'FeatureCollection') { throw 'Unexpected reply; keeping the previous copy.' }
$fetched = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
# keep the features exactly as sent; only wrap them with the fetch time, as a script (window.ASH = ...)
$body = $r.Content.Trim()
$features = $body.Substring($body.IndexOf('"features"'))
$js = "window.ASH = {`"type`":`"FeatureCollection`",`"fetched`":`"$fetched`"," + $features + ";`n"
[IO.File]::WriteAllText("$out.part", $js, (New-Object Text.UTF8Encoding $false))
Move-Item "$out.part" $out -Force
$old = Join-Path $data 'ash.json'
if (Test-Path $old) { Remove-Item $old }   # earlier format
Write-Host ("Wrote {0} advisories to {1}" -f $j.features.Count, $out)
