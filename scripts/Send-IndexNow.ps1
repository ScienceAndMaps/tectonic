<#
.SYNOPSIS
  Tells search engines that use IndexNow (Bing, and through it DuckDuckGo, Yahoo, Ecosia, Copilot; also Yandex,
  Seznam, Naver) which pages changed in the last commit, so they re-read them soon instead of on their next crawl.
  Google doesn't use IndexNow (it reads sitemap.xml).

  Run by the update jobs after they push (see .github/workflows): the pages among the commit's changed files
  (index.html files: the map, volcano/, country/, erupting/, open-data/) are sent, removed pages included.
  The key is public by design: <key>.txt at the site's top level proves the site is ours. Never fails a job.

  .\scripts\Send-IndexNow.ps1                       # pages changed in the last commit
  .\scripts\Send-IndexNow.ps1 -Range HEAD~3..HEAD   # in the last three
  .\scripts\Send-IndexNow.ps1 -Url https://scienceandmaps.github.io/tectonic/erupting/ -WhatIf
#>
param([string]$Site = 'https://scienceandmaps.github.io/tectonic/', [string]$Range = 'HEAD~1..HEAD', [string[]]$Url = @(), [switch]$WhatIf)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$KEY = 'b8de6b46416440baf2ff85a3bd667fce'   # also the name and content of the key file, <key>.txt

try {
    $urls = @($Url)
    if (-not $urls.Count) {
        Push-Location $root
        try { $files = @(git diff --name-only $Range 2>$null) } finally { Pop-Location }
        $urls = @($files | Where-Object { $_ -match '(^|/)index\.html$' } | ForEach-Object {
            $dir = $_ -replace '(^|/)index\.html$', ''; if ($dir) { "$Site$dir/" } else { $Site } } | Select-Object -Unique)
    }
    if (-not $urls.Count) { Write-Host 'IndexNow: no pages changed'; return }

    $u = [Uri]$Site
    $body = [ordered]@{ host = $u.Host; key = $KEY; keyLocation = "$Site$KEY.txt"; urlList = @($urls | Select-Object -First 10000) } | ConvertTo-Json -Depth 3
    if ($WhatIf) { Write-Host "IndexNow (not sent): $($urls.Count) page(s)"; $urls | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }; return }
    $r = Invoke-WebRequest 'https://api.indexnow.org/indexnow' -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json; charset=utf-8' -UseBasicParsing
    Write-Host "IndexNow: $($urls.Count) page(s) sent, HTTP $($r.StatusCode)"   # 200 or 202 = accepted
} catch {
    Write-Host "IndexNow: not sent ($($_.Exception.Message))"
}
