# Builds dist\<Addon>-<version>.zip for every addon (or the ones named).
# Usage:  .\scripts\package.ps1            (all)
#         .\scripts\package.ps1 Postcards  (one)
param([string[]]$Addons = @("EscortCheck", "GoodCompany", "Hearthglow", "Postcards", "Wanderlust", "Epitaph", "ClownSuit", "RollCall", "Accents", "RealLifeBuffs", "Voicebox", "Podium", "RecipePocket", "Mailroom", "Haul", "TalkKeys", "Muster", "WatchersLedger", "Slotwatch", "Pacekeeper", "Doorcheck", "Trainwise", "SecondWind", "DingDiary", "Questscribe", "Questmates", "Vendorwise", "Lootlore", "Rarelore", "Townlore", "Repwise", "Craftlore", "Grindwise", "Dustbag", "Supplywise", "Pathwise", "Pugbook", "Rollbook", "Packwise", "Breather", "Catchbook", "Roomwise", "Logkeeper", "Selfcheck", "Edgewise", "Cooldowner", "Backlog", "Hearthbook", "Goldflow", "Flightbook", "Restock", "Wearwise", "Petwise", "Altwise", "Coatwise", "Stashbook", "Mailclock", "Runlog", "Skillcap", "Rewardwise", "Boonwise", "Pointwise", "Rankwise", "Friendwise", "Spotwise", "Savewise", "Openwise", "Zonewise", "Ilvlwise", "Shardwise", "Duelwise", "Stonewise", "Tradebook", "Guildwise", "Honorwise", "Alarmwise", "Campwise", "Gearwise", "Rezwise", "Halftier", "Keyward", "Cratewise", "Fairroll", "Weekwise", "Reservewise", "Prepwise", "Attendwise", "Cuewise", "Assignwise", "Fieldbook", "Lfgwise", "Recapwise", "Stancewise", "Aurawise", "Heelwise", "Ravenbook", "Prayerwise", "Ankhwise", "Sheepwise", "Pactbook", "Formwise", "Patchbook", "Lootward", "Gapwise", "Rewindbook", "Claimward", "Tunebook", "Levelward", "Respecwise", "Coinward", "Setward", "Benchwise", "Mogward", "Stackwise", "Batchwise", "Deedbook", "Passwise", "Tallywise", "Queuewise", "Oddsbook", "Resistwise", "Realwise", "Hailwise", "Stowwise", "Trainward", "Pitchwise", "Rulewise", "Scrollwise", "Oomwise", "Relicwise", "Craftward", "Markward", "Pagewise", "Depthwise", "Grantwise", "Skinwise", "Creditward", "Carrybook", "Loadward", "Closewise", "Everwise", "Heraldwise", "Fixbook", "Aimward", "Snagwise", "Pullwise", "Fitwise"))
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

foreach ($name in $Addons) {
  $dir = Join-Path $root $name
  $toc = Get-Content (Join-Path $dir "$name.toc")
  $version = ($toc | Where-Object { $_ -match '^## Version:\s*(.+)$' } | ForEach-Object { $Matches[1].Trim() })
  if (-not $version) { throw "$name.toc has no ## Version line" }
  $zipPath = Join-Path $dist "$name-$version.zip"
  if (Test-Path $zipPath) { Remove-Item $zipPath }
  $zip = [System.IO.Compression.ZipFile]::Open($zipPath, "Create")
  try {
    Get-ChildItem $dir -File -Recurse | ForEach-Object {
      $rel = $_.FullName.Substring($dir.Length + 1) -replace '\\', '/'
      [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, "$name/$rel") | Out-Null
    }
  } finally { $zip.Dispose() }
  Write-Host "built $zipPath"
}
