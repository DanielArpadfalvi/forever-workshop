# Daily refresh of the CurseForge download counts on the website.
# 1. snapshot the public CurseForge numbers, 2. map them to site addons,
# 3. rebuild the site in both repos, 4. deploy, 5. commit and push the numbers.
# Run by the Windows scheduled task "ForeverWorkshop download counts"; log in stats/out/daily.log.
# Native tools (npx, git) write notices to stderr; failures are checked explicitly below.
$ErrorActionPreference = "Continue"
$gh  = "C:\Wow-addons\github\forever-workshop"
$src = "C:\Wow-addons\forever-addons"
$log = Join-Path $gh "stats\out\daily.log"
function Write-Log($m) { "$(Get-Date -Format s) $m" | Out-File -FilePath $log -Append -Encoding utf8 }

try {
  Set-Location $gh
  Write-Log ("snapshot " + (node stats/cf-snapshot.mjs | Out-String).Trim())
  if ($LASTEXITCODE -ne 0) { throw "cf-snapshot failed" }
  Write-Log ("counts " + (node scripts/update-downloads.mjs | Out-String).Trim())
  if ($LASTEXITCODE -ne 0) { throw "update-downloads failed" }
  Copy-Item -Force scripts\cf-downloads.json (Join-Path $src "scripts\cf-downloads.json")

  node scripts/build-site.js | Out-Null
  Set-Location $src
  node scripts/build-site.js | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "build-site failed" }
  $dep = (npx wrangler pages deploy site --project-name forever-workshop --branch main 2>&1 | Out-String)
  if ($dep -notmatch "Deployment complete") { throw "deploy failed: $dep" }
  Write-Log "deployed"

  Set-Location $gh
  git add scripts/cf-downloads.json stats site 2>$null
  git diff --cached --quiet
  if ($LASTEXITCODE -ne 0) {
    git commit -q -m "Daily CurseForge download counts`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
    git push -q
    Write-Log "committed"
  }
} catch {
  Write-Log "ERROR $_"
  exit 1
}
