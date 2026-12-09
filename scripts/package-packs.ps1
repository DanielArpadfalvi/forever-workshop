# Builds dist\ForeverWorkshop-<PackName>-<version>.zip for every pack in scripts\packs.json (or the ids named).
# Each zip holds the pack's addon folders side by side, unchanged.
# Usage:  .\scripts\package-packs.ps1            (all)
#         .\scripts\package-packs.ps1 ledger     (one)
param([string[]]$Ids = @())
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$packs = (Get-Content (Join-Path $PSScriptRoot "packs.json") -Raw | ConvertFrom-Json).packs

foreach ($p in $packs) {
  if ($Ids.Count -and ($Ids -notcontains $p.id)) { continue }
  $file = "ForeverWorkshop-" + ($p.name -replace "[^A-Za-z]", "") + "-" + $p.version + ".zip"
  $zipPath = Join-Path $dist $file
  if (Test-Path $zipPath) { Remove-Item $zipPath }
  $zip = [System.IO.Compression.ZipFile]::Open($zipPath, "Create")
  try {
    foreach ($name in $p.addons) {
      $dir = Join-Path $root $name
      if (-not (Test-Path (Join-Path $dir "$name.toc"))) { throw "$name has no $name.toc" }
      Get-ChildItem $dir -File -Recurse | ForEach-Object {
        $rel = $_.FullName.Substring($dir.Length + 1) -replace '\\', '/'
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, "$name/$rel") | Out-Null
      }
    }
  } finally { $zip.Dispose() }
  Write-Host "built $zipPath ($($p.addons.Count) addons)"
}
