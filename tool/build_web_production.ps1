# Builds the production web app of Broker Wallet (app.brokerwallet.ae) into a
# folder. OWNER-RUN. It only builds: it never deploys, uploads, or changes a
# hosted setting, and it never prints a key.
#
#   pwsh -File tool/build_web_production.ps1
#   pwsh -File tool/build_web_production.ps1 -GoogleSignIn
#   pwsh -File tool/build_web_production.ps1 -Output <folder>
#
# Settings: config/dart_defines/web_production.json (BW_MAPS_ENV=production)
# plus the git-ignored config/maps/web_keys.json, which holds both web Maps
# keys. The Dart compiler folds in only the selected (production) one; this
# script checks that on the finished files. The production key is restricted to
# app.brokerwallet.ae, so this build shows maps only when served from there:
# for local checks use the development launch on localhost:8080 instead
# (docs/GOOGLE_MAPS_KEYS.md).
#
# Google sign-in is OFF unless -GoogleSignIn is passed, because it needs two
# things outside this repository first (docs/GOOGLE_SIGN_IN_WEB.md): the exact
# return address https://app.brokerwallet.ae/auth/google-callback in Supabase's
# Redirect URLs, and hosting that serves index.html for /auth/google-callback.
# Without them a Google sign-in on the deployed site would land on the Site URL.
#
# A web build cannot stop on a missing define the way Android and iOS builds do,
# so this script makes the same checks before building: the production web key
# is present, shaped like a Google API key, not a retired key, and not the
# development key.
[CmdletBinding()]
param(
  [switch] $GoogleSignIn,
  # Where the built site goes. Default build/web (git-ignored).
  [string] $Output = 'build/web'
)
$ErrorActionPreference = 'Stop'

$repo = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim()
$profilePath = Join-Path $repo 'config/dart_defines/web_production.json'
$keysPath = Join-Path $repo 'config/maps/web_keys.json'
$retiredPath = Join-Path $repo 'config/maps/retired_maps_keys.sha256'

if (-not (Test-Path -LiteralPath $keysPath)) {
  throw @"
config/maps/web_keys.json is missing. Copy config/maps/web_keys.example.json to
config/maps/web_keys.json (git-ignored) and enter BW_MAPS_WEB_API_KEY_PRODUCTION
from Google Cloud (project broker-wallet). See docs/GOOGLE_MAPS_KEYS.md section 4.
"@
}
$keys = Get-Content -Raw -LiteralPath $keysPath | ConvertFrom-Json
$production = [string] $keys.BW_MAPS_WEB_API_KEY_PRODUCTION
$development = [string] $keys.BW_MAPS_WEB_API_KEY_DEVELOPMENT

if ($production -cnotmatch '^AIza[0-9A-Za-z_-]{35}$') {
  throw 'BW_MAPS_WEB_API_KEY_PRODUCTION in config/maps/web_keys.json is empty or not a Google API key (39 characters starting with AIza). Nothing was built.'
}
if ($production -ceq $development) {
  throw 'BW_MAPS_WEB_API_KEY_PRODUCTION is the same as the development key. Nothing was built.'
}
$sha = [System.Security.Cryptography.SHA256]::Create()
$hash = ([System.BitConverter]::ToString(
    $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($production)))).Replace('-', '').ToLowerInvariant()
$retired = Get-Content -LiteralPath $retiredPath |
  Where-Object { $_ -and -not $_.TrimStart().StartsWith('#') } |
  ForEach-Object { $_.Trim().ToLowerInvariant() }
if ($retired -contains $hash) {
  throw 'BW_MAPS_WEB_API_KEY_PRODUCTION is a retired key (config/maps/retired_maps_keys.sha256). Nothing was built.'
}
Write-Host 'Production web Maps key: present, well formed, not retired (value not shown).'

$defines = @(
  "--dart-define-from-file=$profilePath",
  "--dart-define-from-file=$keysPath"
)
if ($GoogleSignIn) {
  $defines += '--dart-define=GOOGLE_SIGN_IN_WEB=true'
}
Write-Host ("Google sign-in: {0}" -f ($GoogleSignIn ? 'ON' : 'off'))
Write-Host 'Maps:           production'

Push-Location $repo
try {
  flutter build web --release @defines --output $Output
  if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }

  # Only the production key may be in the finished site.
  $outDir = (Resolve-Path -LiteralPath $Output).Path
  $withProduction = 0
  $withDevelopment = 0
  foreach ($file in Get-ChildItem -LiteralPath $outDir -Recurse -File) {
    $text = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::Latin1)
    if ($text.Contains($production)) { $withProduction++ }
    if ($development -and $text.Contains($development)) { $withDevelopment++ }
  }
  if ($withDevelopment -gt 0) {
    throw "The development web key is in $withDevelopment built file(s); do not deploy this build."
  }
  if ($withProduction -eq 0) {
    throw 'The production web key is in no built file; maps would be unavailable. Do not deploy this build.'
  }

  Write-Host ''
  Write-Host ("Built:  {0}" -f $outDir)
  Write-Host ("Checks: production key in {0} file(s), development key in none." -f $withProduction)
  Write-Host 'Not deployed. Deploying app.brokerwallet.ae is a separate, owner-approved step.'
  if ($GoogleSignIn) {
    Write-Host 'Before deploying with Google sign-in: Supabase Redirect URLs must list'
    Write-Host 'https://app.brokerwallet.ae/auth/google-callback, and the hosting must serve'
    Write-Host 'index.html for /auth/google-callback (docs/GOOGLE_SIGN_IN_WEB.md).'
  }
}
finally {
  Pop-Location
}
