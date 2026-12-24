# Build widget_gallery_web, serve dist/ on http://127.0.0.1:<Port> and open it in the default browser.
# Press Ctrl+C to stop the server.
#
#   ./serve.ps1                  build, serve on port 8765 and open the Menus page (the radial menus)
#   ./serve.ps1 -Page flex-grid  open another page: a side-panel name, case and punctuation ignored, or its number
#   ./serve.ps1 -Page ""         open the first page
#   ./serve.ps1 -NoBuild         serve the dist/ built last time (it still builds when there is none)
#   ./serve.ps1 -NoBrowser       only serve; open the printed address yourself
#   ./serve.ps1 -Port 9000       another port
param(
	[int]$Port = 8765,
	[string]$Page = "menus",
	[switch]$NoBuild,
	[switch]$NoBrowser
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not $NoBuild -or -not (Test-Path dist/app.wasm)) {
	& ./build.ps1
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

# The first python that really runs (`python3` may be the Microsoft Store stub on Windows).
$py = $null
foreach ($candidate in @("python", "python3", "py")) {
	if (Get-Command $candidate -ErrorAction SilentlyContinue) {
		& $candidate -c "import http.server" 2>$null
		if ($LASTEXITCODE -eq 0) { $py = $candidate; break }
	}
}
if (-not $py) { Write-Error "python 3 not found on PATH (needed to serve dist/)"; exit 1 }

$url = "http://127.0.0.1:$Port/"
if ($Page) { $url += "#$Page" }

$server = Start-Process $py -ArgumentList @("-m", "http.server", "$Port", "--bind", "127.0.0.1", "--directory", "dist") -NoNewWindow -PassThru
try {
	# Wait (up to 10 s) until the server accepts connections, then open the page.
	$ready = $false
	for ($i = 0; $i -lt 50 -and -not $ready; $i++) {
		if ($server.HasExited) { Write-Error "the server stopped (is port $Port in use? try -Port)"; exit 1 }
		try {
			$client = New-Object System.Net.Sockets.TcpClient
			$client.Connect("127.0.0.1", $Port)
			$client.Close()
			$ready = $true
		} catch {
			Start-Sleep -Milliseconds 200
		}
	}
	Write-Host "Serving the widget gallery at $url  (Ctrl+C to stop)"
	if (-not $NoBrowser) { Start-Process $url }
	Wait-Process -Id $server.Id
} finally {
	if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force }
}
