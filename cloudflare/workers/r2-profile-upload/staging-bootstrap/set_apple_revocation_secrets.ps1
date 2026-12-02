# Sets the Worker secrets APPLE_KEY_ID and APPLE_PRIVATE_KEY from a Sign in with
# Apple key file (task 02D, H3; docs/ACCOUNT_DELETION_02D.md). OWNER-RUN ONLY.
#
#   pwsh -File staging-bootstrap/set_apple_revocation_secrets.ps1 -KeyPath <outside-repo>\AuthKey_<KEYID>.p8
#   pwsh -File staging-bootstrap/set_apple_revocation_secrets.ps1 -KeyPath <...> -Environment production -ConfirmProduction
#
# Run from cloudflare/workers/r2-profile-upload. Staging is the default.
# `wrangler secret put` immediately deploys a new version of the Worker's
# CURRENT code with the new secret, so production needs the owner's separate
# approval, -ConfirmProduction and the Worker name typed again.
#
# The key never appears on screen, on a command line, in a log, in the
# repository or in a chat: the file is checked by check_apple_key.mjs (prints
# PASS / FAIL only) and its bytes go from the file straight to wrangler's stdin.
# The key ID is public (it is in every client-secret header).
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string] $KeyPath,
  [ValidateSet('staging', 'production')][string] $Environment = 'staging',
  [switch] $ConfirmProduction
)
$ErrorActionPreference = 'Stop'

$workerDir = Split-Path -Parent $PSScriptRoot
Set-Location $workerDir
if (-not (Test-Path (Join-Path $workerDir 'wrangler.toml'))) { throw 'run from the r2-profile-upload Worker folder' }

$keyFile = (Resolve-Path -LiteralPath $KeyPath).Path
$repoRoot = (git -C $workerDir rev-parse --show-toplevel).Trim() -replace '/', '\'
if ($keyFile.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
  throw 'the key file must live OUTSIDE the repository'
}
$name = Split-Path -Leaf $keyFile
if ($name -notmatch '^AuthKey_([A-Z0-9]{10})\.p8$') { throw 'expected a file named AuthKey_<KEYID>.p8' }
$keyId = $Matches[1]

if ($Environment -eq 'production') {
  if (-not $ConfirmProduction) { throw 'production needs -ConfirmProduction (and the owner''s separate approval)' }
  $typed = Read-Host 'Type the production Worker name (r2-profile-upload) to continue'
  if ($typed -ne 'r2-profile-upload') { throw 'not confirmed' }
  $envArgs = @()
  $worker = 'r2-profile-upload'
} else {
  $envArgs = @('--env', 'staging')
  $worker = 'r2-profile-upload-staging'
}

Write-Host "1/4 Checking the key offline (prints PASS / FAIL only; wrangler pinned to 4.151.3, the version of the earlier deployments)..."
node staging-bootstrap/check_apple_key.mjs --key $keyFile
if ($LASTEXITCODE -ne 0) { throw 'the key check failed: nothing was uploaded' }

Write-Host "2/4 Setting APPLE_KEY_ID ($keyId, public) on $worker..."
$keyId | npx --yes wrangler@4.151.3 secret put APPLE_KEY_ID @envArgs
if ($LASTEXITCODE -ne 0) { throw 'APPLE_KEY_ID was not set' }

Write-Host "3/4 Setting APPLE_PRIVATE_KEY on $worker (from the file, not shown)..."
Get-Content -LiteralPath $keyFile -Raw | npx --yes wrangler@4.151.3 secret put APPLE_PRIVATE_KEY @envArgs
if ($LASTEXITCODE -ne 0) { throw 'APPLE_PRIVATE_KEY was not set' }

Write-Host "4/4 Secret NAMES now on ${worker}:"
npx --yes wrangler@4.151.3 secret list @envArgs --format json | ConvertFrom-Json | ForEach-Object { "  " + $_.name }
Write-Host 'Done. Expected among them: APPLE_KEY_ID, APPLE_PRIVATE_KEY. Keep the .p8 outside the repository (password manager or the encrypted drive).'
