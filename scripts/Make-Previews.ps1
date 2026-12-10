<#
.SYNOPSIS
  Renders each volcano's link-preview images (1200 x 630 JPEG) with headless Chrome:

  previews/<slug>.jpg     the site itself, opened at that volcano    (for shared map links, v/<slug>)
  previews/3d/<slug>.jpg  its 3D terrain sketch, with its name        (for shared 3D links, v/3d/<slug>)

  Only missing images are rendered, so it can stop part-way (-Minutes) and carry on next time. The site must be
  served locally first (scripts/Serve.ps1, port 8080). Run Make-SharePages.ps1 afterwards so the share pages point
  at the new images. The GitHub job .github/workflows/previews.yml does all of this.

  Chrome is driven through its DevTools connection (no Node or other installs). Graphics are software-rendered
  (SwiftShader), as on GitHub's machines, so local results match.

  .\scripts\Make-Previews.ps1                       # everything missing
  .\scripts\Make-Previews.ps1 -Only villarrica,mayon -Force   # just these, redone
  .\scripts\Make-Previews.ps1 -Only villarrica -Force -Only3D # just their 3D sketches
#>
param(
    [double]$Minutes = 300,                  # stop starting new volcanoes after this long
    [string]$Base = 'http://localhost:8080/',
    [string[]]$Only,                         # slugs to render (default: all)
    [switch]$Force,                          # redo images that already exist (with -Only)
    [switch]$Only3D,                         # just the 3D sketches (e.g. after a change to the 3D view)
    [string]$Chrome,
    [int]$Port = 9223,
    [int]$Shard = 0, [int]$Shards = 1        # this copy takes every Shards-th volcano (the GitHub job splits the list
)                                            # across several machines; on one machine, side by side is no faster)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$started = Get-Date
if ($Only.Count -eq 1 -and $Only[0] -match ',') { $Only = $Only[0] -split ',' }   # "a,b" from another shell
# ---- the volcano list (as in Make-SharePages.ps1)
$text = [IO.File]::ReadAllText((Join-Path $root 'data/volcanoes.js'))
$m = [regex]::Match($text, 'window\.VOLCANOES = (\[.*\]);', 'Singleline')
if ($PSVersionTable.PSVersion.Major -ge 7) { $volcs = $m.Groups[1].Value | ConvertFrom-Json }
else {
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $volcs = $ser.DeserializeObject($m.Groups[1].Value)
}
$outMap = Join-Path $root 'previews'; $out3d = Join-Path $outMap '3d'
New-Item -ItemType Directory -Force $outMap, $out3d | Out-Null
# images of volcanoes no longer in the data are removed
$known = @{}; foreach ($v in $volcs) { if ($v.slug) { $known[$v.slug] = $true } }
foreach ($dir in $outMap, $out3d) {
    Get-ChildItem -LiteralPath $dir -Filter *.jpg -File | Where-Object { -not $known[$_.BaseName] } |
        ForEach-Object { Write-Host "  removing $($_.Name) (no longer in the data)"; Remove-Item -LiteralPath $_.FullName }
}

$n = -1
$todo = foreach ($v in $volcs) {
    if (-not $v.slug -or ($Only -and $Only -notcontains $v.slug)) { continue }
    $n++; if ($n % $Shards -ne $Shard) { continue }
    $map = Join-Path $outMap "$($v.slug).jpg"; $d3 = Join-Path $out3d "$($v.slug).jpg"
    $needMap = -not $Only3D -and ($Force -or -not (Test-Path -LiteralPath $map)); $need3d = $Force -or -not (Test-Path -LiteralPath $d3)
    if ($needMap -or $need3d) { [pscustomobject]@{ v = $v; map = $map; d3 = $d3; needMap = $needMap; need3d = $need3d } }
}
$todo = @($todo)
if (-not $todo.Count) { Write-Host 'Previews: nothing to render.'; return }
Write-Host "Previews: $($todo.Count) volcanoes to render"

# ---- headless Chrome
if (-not $Chrome) {
    $Chrome = @('/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser',
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if (-not $Chrome) { throw 'Chrome not found; pass -Chrome <path>.' }
$profileDir = Join-Path ([IO.Path]::GetTempPath()) "volcano-previews-$PID"
$chromeArgs = @('--headless=new', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--hide-scrollbars', '--mute-audio',
    '--no-first-run', '--no-default-browser-check', '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
    "--remote-debugging-port=$Port", "--user-data-dir=$profileDir", '--window-size=1200,630', 'about:blank')

$script:ws = $null; $script:proc = $null; $script:msgId = 0
function Start-Browser {
    $script:proc = Start-Process -FilePath $Chrome -ArgumentList $chromeArgs -PassThru
    Connect-Chrome
    Invoke-Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1200; height = 630; deviceScaleFactor = 1; mobile = $false } | Out-Null
}
function Stop-Browser {
    if ($script:ws) { try { $script:ws.Dispose() } catch {}; $script:ws = $null }
    if ($script:proc) { try { Stop-Process -Id $script:proc.Id -Force -ErrorAction Stop } catch {}; $script:proc = $null }
    Start-Sleep -Milliseconds 800
    Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue
}
function Connect-Chrome {
    for ($i = 0; $i -lt 60; $i++) {
        try { $targets = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 2; break } catch { Start-Sleep -Milliseconds 500 }
    }
    $page = @($targets | Where-Object type -eq 'page')[0]
    if (-not $page) { throw 'No Chrome page to drive.' }
    $script:ws = New-Object Net.WebSockets.ClientWebSocket
    $script:ws.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20)
    $script:ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult() | Out-Null
}
# one DevTools command; waits for its reply (events in between are ignored)
function Invoke-Cdp([string]$method, $params = @{}, [int]$timeoutSec = 90) {
    $id = ++$script:msgId
    $json = @{ id = $id; method = $method; params = $params } | ConvertTo-Json -Depth 6 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $script:ws.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).GetAwaiter().GetResult() | Out-Null
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    $buf = New-Object byte[] 1048576
    while ($true) {
        $ms = New-Object IO.MemoryStream
        do {
            $cts = New-Object Threading.CancellationTokenSource ([TimeSpan]::FromSeconds([Math]::Max(1, ($deadline - (Get-Date)).TotalSeconds)))
            $r = $script:ws.ReceiveAsync([ArraySegment[byte]]$buf, $cts.Token).GetAwaiter().GetResult()
            $ms.Write($buf, 0, $r.Count)
        } until ($r.EndOfMessage)
        $reply = [Text.Encoding]::UTF8.GetString($ms.ToArray())
        if ($reply -notmatch "^\{`"id`":$id,") { continue }   # an event, or a late reply to something else
        if ($PSVersionTable.PSVersion.Major -ge 7) { $o = $reply | ConvertFrom-Json } else { $o = $ser.DeserializeObject($reply) }
        if ($o.error) { throw "$method failed: $($o.error.message)" }
        return $o.result
    }
}
function Invoke-Js([string]$expr, [switch]$Await, [int]$timeoutSec = 90) {
    $r = Invoke-Cdp 'Runtime.evaluate' @{ expression = $expr; returnByValue = $true; awaitPromise = [bool]$Await } $timeoutSec
    if ($r.exceptionDetails) { throw "Page script failed: $($r.exceptionDetails.text) $($r.exceptionDetails.exception.description)" }
    $r.result.value
}
function Wait-Js([string]$expr, [int]$timeoutSec) {
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    while ((Get-Date) -lt $deadline) { if ((Invoke-Js $expr) -eq $true) { return $true }; Start-Sleep -Milliseconds 400 }
    $false
}
function Open-Page([string]$url) {
    Invoke-Cdp 'Page.navigate' @{ url = 'about:blank' } | Out-Null
    Start-Sleep -Milliseconds 150
    Invoke-Cdp 'Page.navigate' @{ url = $url } | Out-Null
    Start-Sleep -Milliseconds 300
}
function Save-DataUrl([string]$b64, [string]$path) {
    [IO.File]::WriteAllBytes("$path.part", [Convert]::FromBase64String(($b64 -replace '^data:image/[a-z]+;base64,', '')))
    Move-Item -LiteralPath "$path.part" -Destination $path -Force
}

$done = 0; $failed = @()
try {
    Start-Browser
    foreach ($t in $todo) {
        if (((Get-Date) - $started).TotalMinutes -ge $Minutes) { Write-Host "Time's up; the rest next run."; break }
        $slug = $t.v.slug; $name = $t.v.name | ConvertTo-Json -Compress
        try {
            $t0 = Get-Date
            if ($t.need3d) {
                # the 3D sketch, framed on its block, with the name in the corner
                Open-Page "${Base}volcano3d.html?v=$slug&shot=1"
                if (-not (Wait-Js "document.body.dataset.ready === '1'" 120)) { throw '3D sketch did not finish' }
                Save-DataUrl (Invoke-Js '__capturePreview({ cut: false })' -Await) $t.d3
                if ($env:PREVIEW_TIMING) { Write-Host ("  $slug 3D: {0:N1} s" -f ((Get-Date) - $t0).TotalSeconds) }
            }
            if ($t.needMap) {
                # the site opened at this volcano: its panel and small sketch drawn, map tiles and earthquakes in
                Open-Page "${Base}?v=$slug"
                $ready = "(() => { const h = document.querySelector('.v-head h2'); if (!h || h.textContent !== $name) return false;
                  const f = document.querySelector('#detail iframe'); let drawn = false;
                  try { drawn = f && f.contentDocument.body.dataset.drawn === '1'; } catch (e) {}
                  return drawn && document.readyState === 'complete' && !document.querySelector('.leaflet-tile-loading')
                    && !/loading/i.test(document.getElementById('qStatus').textContent); })()"
                if (-not (Wait-Js $ready 120)) { throw 'map page did not finish' }
                Start-Sleep -Milliseconds 900   # let the last tiles fade in
                Save-DataUrl (Invoke-Cdp 'Page.captureScreenshot' @{ format = 'jpeg'; quality = 84 }).data $t.map
                if ($env:PREVIEW_TIMING) { Write-Host ("  $slug total: {0:N1} s" -f ((Get-Date) - $t0).TotalSeconds) }
            }
            $done++
            if ($done % 25 -eq 0) { Write-Host ("  {0} done, {1:N0} min" -f $done, ((Get-Date) - $started).TotalMinutes) }
        } catch {
            $failed += $slug; Write-Warning "${slug}: $($_.Exception.Message)"
            # a command that timed out leaves the connection unusable: start Chrome afresh for the next volcano
            if (-not $script:ws -or $script:ws.State -ne 'Open') { Write-Host '  restarting Chrome'; Stop-Browser; Start-Browser }
        }
    }
} finally { Stop-Browser }
$left = $todo.Count - $done
Write-Host ("Previews: {0} rendered in {1:N0} min, {2} failed, {3} still to do" -f $done, ((Get-Date) - $started).TotalMinutes, $failed.Count, $left)
if ($failed.Count) { Write-Host "Failed (retried next run): $($failed -join ', ')" }
