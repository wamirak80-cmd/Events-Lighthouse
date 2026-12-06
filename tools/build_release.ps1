# Builds the portable folder dist\Events_Lighthouse.
# Existing data in dist\Events_Lighthouse\storage is never touched.
$root = Split-Path $PSScriptRoot -Parent
$env:Path = "D:\Dev\flutter\bin;C:\Program Files\Git\cmd;" + $env:Path
Set-Location $root

# Native tools write progress to stderr; only the exit code decides success.
flutter build windows --release 2>&1 | ForEach-Object { $_.ToString() } | Where-Object { $_ -notmatch 'MSB8029' }
if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }
$ErrorActionPreference = 'Stop'

$src = Join-Path $root 'build\windows\x64\runner\Release'
$out = Join-Path $root 'dist\Events_Lighthouse'
New-Item -ItemType Directory -Force $out | Out-Null

# Copy the build, leaving storage\ (user data) alone.
robocopy $src $out /E /XD storage /XF events_lighthouse.exe /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
# The build target keeps the package name; the delivered exe gets the product name.
Copy-Item (Join-Path $src 'events_lighthouse.exe') (Join-Path $out 'Events_Lighthouse.exe') -Force

# Visual C++ runtime next to the exe, so no VC_redist install is needed.
$redist = Get-ChildItem 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC' -Directory |
  Sort-Object Name -Descending |
  ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
  Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $redist) { throw 'VC runtime folder not found' }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $redist $dll) $out -Force
}

# World map shapes, when prepared (tools\make_map.dart). Without it the map page says so.
$map = Join-Path $root 'map\world.geojson'
if (Test-Path $map) {
  New-Item -ItemType Directory -Force (Join-Path $out 'data\map') | Out-Null
  Copy-Item $map (Join-Path $out 'data\map\world.geojson') -Force
} else {
  Write-Output 'NOTE: map\world.geojson not found - the map page will show that the file is missing.'
}

# Helper files for the user.
Copy-Item (Join-Path $root 'tools\package\*') $out -Force

Write-Output "Portable folder ready: $out"
Get-ChildItem $out | Select-Object Name, Length | Format-Table -AutoSize | Out-String
exit 0
