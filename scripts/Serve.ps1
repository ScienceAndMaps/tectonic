<#
.SYNOPSIS
  Minimal static web server for the volcano map (no Python/Node needed).
  Usage: .\scripts\Serve.ps1 [-Port 8080]   then open http://localhost:8080/

  Volcano data is refreshed by hand: run .\scripts\Get-Volcanoes.ps1 (see README).
#>
param([int]$Port = 8080)

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$types = @{ '.html'='text/html; charset=utf-8'; '.js'='text/javascript; charset=utf-8'; '.css'='text/css; charset=utf-8';
            '.json'='application/json'; '.geojson'='application/json'; '.csv'='text/csv; charset=utf-8';
            '.png'='image/png'; '.jpg'='image/jpeg'; '.gif'='image/gif'; '.svg'='image/svg+xml'; '.ico'='image/x-icon';
            '.webmanifest'='application/manifest+json' }

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "Serving $root at http://localhost:$Port/  (Ctrl+C to stop)"
try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $res = $ctx.Response
        try {
            $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath).TrimStart('/')
            if ($rel -eq '') { $rel = 'index.html' }
            $path = [IO.Path]::GetFullPath((Join-Path $root $rel))
            # like GitHub Pages, /v/villarrica serves v/villarrica.html
            if (-not (Test-Path -LiteralPath $path -PathType Leaf) -and (Test-Path -LiteralPath "$path.html" -PathType Leaf)) { $path = "$path.html" }
            if ($path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $path -PathType Leaf)) {
                $bytes = [IO.File]::ReadAllBytes($path)
                $ext = [IO.Path]::GetExtension($path).ToLower()
                $res.ContentType = if ($types[$ext]) { $types[$ext] } else { 'application/octet-stream' }
                $res.Headers['Cache-Control'] = 'no-cache'
                if ($ctx.Request.HttpMethod -ne 'HEAD') { $res.OutputStream.Write($bytes, 0, $bytes.Length) }
            } else {
                $res.StatusCode = 404
            }
        } catch {
            Write-Warning "$($ctx.Request.Url): $($_.Exception.Message)"
        } finally {
            try { $res.Close() } catch {}
        }
    }
} finally { $listener.Stop() }
