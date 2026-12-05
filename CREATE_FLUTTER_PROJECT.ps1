$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $here 'softcreation_partner_flutter'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'Flutter SDK not found. Install Flutter, add flutter/bin to PATH, then try again.' }
if (Test-Path $dest) { throw "Target folder already exists: $dest . Move or rename it before running to avoid overwriting your changes." }
flutter create --project-name softcreation_partner --org lk.softcreation --platforms android $dest
if ($LASTEXITCODE -ne 0) { throw 'flutter create failed' }
Copy-Item (Join-Path $here 'pubspec.yaml') (Join-Path $dest 'pubspec.yaml') -Force
Copy-Item (Join-Path $here 'analysis_options.yaml') (Join-Path $dest 'analysis_options.yaml') -Force
Copy-Item (Join-Path $here 'lib\*') (Join-Path $dest 'lib') -Recurse -Force
if (Test-Path (Join-Path $here 'test')) { Copy-Item (Join-Path $here 'test\*') (Join-Path $dest 'test') -Recurse -Force }
Push-Location $dest
try {
 flutter pub get
 if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
 Write-Host "Generated Flutter project at $dest"
 Write-Host 'Use --dart-define=SPGS_MOBILE_API=... --dart-define=SPGS_PUBLISHABLE_KEY=... when running/building.'
} finally { Pop-Location }
