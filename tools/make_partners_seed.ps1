# Reads the agreements of every country from the previous directorate app (read only)
# and writes lib\data\partners_seed.dart. The previous app's files are never modified.
param([string]$Prefs = 'D:\MOI_International_Cooperation\UserData\shared_preferences.json')
$root = Split-Path $PSScriptRoot -Parent
$p = Get-Content $Prefs -Raw -Encoding UTF8 | ConvertFrom-Json
$out = @()
foreach ($pr in ($p.PSObject.Properties | Where-Object Name -match '^flutter\.co_(\d+)_agreements$')) {
  $id = [int]($pr.Name -replace '\D', '')
  # Skip organisations (1-9, 31-38, 200+).
  if ($id -ge 200 -or $id -le 9 -or ($id -ge 31 -and $id -le 38)) { continue }
  $items = @($pr.Value | ConvertFrom-Json | Where-Object { $_ -and $_.title })
  if ($items.Count -eq 0) { continue }
  $out += [pscustomobject]@{ id = $id; agreements = @($items | ForEach-Object {
        [pscustomobject]@{ title = $_.title; date = $_.date; status = $_.status } }) }
}
$json = ($out | Sort-Object id) | ConvertTo-Json -Depth 5
if ($json.Contains("'''")) { throw 'unexpected triple quote in data' }
$dart = "// Generated from the previous directorate app (UserData\shared_preferences.json, co_<id>_agreements).`n" +
  "// Keys are the previous app's country ids (countries.legacy_id). Regenerate with tools\make_partners_seed.ps1.`n" +
  "const partnersJson = r'''`n$json`n''';`n"
[IO.File]::WriteAllText((Join-Path $root 'lib\data\partners_seed.dart'), $dart, (New-Object Text.UTF8Encoding $false))
"countries with agreements: $($out.Count)"
