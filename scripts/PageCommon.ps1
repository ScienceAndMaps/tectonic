# Shared by the scripts that write the plain HTML pages for search engines (Make-VolcanoPages.ps1, Make-EruptingPage.ps1):
# reading the volcano list, names and wording, and the pages' style. Dot-source it: . (Join-Path $PSScriptRoot 'PageCommon.ps1')

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$enc = New-Object Text.UTF8Encoding $false
$inv = [Globalization.CultureInfo]::InvariantCulture
function Esc([string]$s) { [Net.WebUtility]::HtmlEncode($s) }
function Format-Num($x) { ([double]$x).ToString('#,0', $inv) }

# window.X = <json>; from a data/*.js file (PowerShell 7 on GitHub; Windows PowerShell 5.1 locally)
function Read-DataJs([string]$file, [string]$var) {
    $text = [IO.File]::ReadAllText((Join-Path $root $file), $enc)
    $m = [regex]::Match($text, "window\.$var = ([\[{].*[\]}]);", 'Singleline')
    if (-not $m.Success) { throw "No window.$var found in $file" }
    # (a list comes out one item at a time: collect it with @(...))
    if ($PSVersionTable.PSVersion.Major -ge 7) { return $m.Groups[1].Value | ConvertFrom-Json }
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $ser.DeserializeObject($m.Groups[1].Value)
}
# the name/value pairs of a JSON object, whichever reader made it
function Get-Entries($o) {
    if ($o -is [Collections.IDictionary]) { foreach ($k in $o.Keys) { [pscustomobject]@{ Name = $k; Value = $o[$k] } } }
    elseif ($o) { $o.PSObject.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Value = $_.Value } } }
}

# GVP files some names back to front ("Ojos del Salado, Nevados", "Chillan, Nevados de"): read them the right way
function Get-DisplayName($v) { $name = "$($v.name)"; if ($name -match '^(.+?), (.+)$') { $name = "$($Matches[2]) $($Matches[1])" }; $name }
function Get-Kind($v) {
    $k = (("$($v.type)" -replace '\((es|s)\)$', '').Trim()); if (-not $k) { $k = 'Volcano' }
    if ($v.elev -ne $null -and [double]$v.elev -lt 0) { $k = "Underwater $($k.ToLowerInvariant())" }
    $k
}
# GVP files sea-floor volcanoes far from any country under "Undersea Features"
function Get-Place($v) { if ("$($v.country)" -eq 'Undersea Features') { 'Ocean floor' } else { "$($v.country)" } }

$PAGE_HEAD_LINKS = @'
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,600..700&family=Instrument+Sans:wght@400;500;600&display=swap" rel="stylesheet">
'@
$CSS = @'
:root { --paper: #f3eee2; --ink: #16140f; --ink-2: #2e2a24; --faint: #5c554b; --rule: rgba(22,20,15,.16); --red: #b23a29; }
* { box-sizing: border-box; }
html { background: var(--paper); color: var(--ink); font: 15px/1.55 "Instrument Sans", system-ui, -apple-system, "Segoe UI", sans-serif; -webkit-font-smoothing: antialiased; }
body { margin: 0; }
a { color: var(--ink); }
.wrap { max-width: 860px; margin: 0 auto; padding: 18px 22px 40px; }
.top { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; flex-wrap: wrap; font-size: 13px; color: var(--faint); }
.top a.site { font: 650 17px "Bricolage Grotesque", "Instrument Sans", sans-serif; color: var(--ink); text-decoration: none; letter-spacing: -.3px; }
.crumbs a { color: var(--faint); }
h1 { font: 650 44px/1.02 "Bricolage Grotesque", "Instrument Sans", sans-serif; letter-spacing: -1.2px; margin: 26px 0 6px; }
.meta { text-transform: uppercase; letter-spacing: .09em; font-size: 12.5px; font-weight: 500; color: var(--ink-2); }
.lead { font-size: 17px; margin: 14px 0 18px; color: var(--ink-2); max-width: 680px; }
.go { display: flex; gap: 10px; flex-wrap: wrap; margin: 0 0 22px; }
.go a { display: inline-block; padding: 8px 16px; border-radius: 18px; text-decoration: none; font-weight: 600; font-size: 14px; border: 1px solid #b98a5c; background: #f7e4ce; }
.go a.main { background: var(--red); border-color: var(--red); color: #fff; }
.go a:hover { filter: brightness(.95); }
figure { margin: 0 0 24px; }
figure img { display: block; width: 100%; height: auto; border-radius: 6px; border: 1px solid var(--rule); }
figcaption { font-size: 12.5px; color: var(--faint); margin-top: 6px; }
h2 { font: 600 12px "Instrument Sans", sans-serif; text-transform: uppercase; letter-spacing: .1em; color: var(--faint); margin: 30px 0 10px; }
dl { display: grid; grid-template-columns: max-content 1fr; gap: 4px 22px; margin: 0; }
dt { color: var(--faint); } dd { margin: 0; font-weight: 500; }
.desc { max-width: 720px; }
.src { font-size: 12.5px; color: var(--faint); }
ul.plain { list-style: none; padding: 0; margin: 0; } ul.plain li { margin: 0 0 8px; }
.near { display: flex; flex-wrap: wrap; gap: 6px; } .near a { padding: 4px 10px; border: 1px solid #d6cbb6; border-radius: 6px; text-decoration: none; font-size: 13.5px; background: rgba(255,255,255,.35); }
.near a span { color: var(--faint); font-size: 12px; }
footer { margin-top: 40px; padding-top: 14px; border-top: 1px solid var(--rule); font-size: 12.5px; color: var(--faint); }
footer a { color: var(--faint); }
@media (max-width: 600px) { .wrap { padding: 14px 16px 32px; } h1 { font-size: 34px; margin-top: 20px; } .lead { font-size: 15.5px; } dl { gap: 3px 14px; } }
'@
