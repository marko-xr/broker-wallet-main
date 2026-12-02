# Builds the Android DEBUG acceptance APK for task 02D (docs/ACCOUNT_DELETION_02D.md
# section 8b): every Worker request of the app goes to the STAGING Worker, with the
# staging gate key compiled into this debug build only. OWNER-RUN.
#
#   pwsh -File cloudflare/workers/r2-profile-upload/staging-acceptance/build_android_staging_acceptance_apk.ps1
#
# The gate key is typed into a hidden prompt and reaches Flutter only through a
# temporary --dart-define-from-file JSON outside the repository, deleted when the
# build ends; it is never on a command line, in Git or in a log. A release build
# ignores it by construction (R2Config). Supabase is the SHARED project: install
# this APK only on the test phone and sign in only with designated disposable
# accounts. Afterwards: uninstall the APK, delete build/ (`flutter clean`), and
# rotate STAGING_TEST_KEY (a staging secret update, with approval).
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$stagingWorker = 'https://r2-profile-upload-staging.mohammed-developer-code.workers.dev'
$googleWebClient = '285578142613-qal5tpevudgjtk5ouuo4rrd7ptho6n75.apps.googleusercontent.com'
$repo = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim()

$secure = Read-Host -AsSecureString 'Staging gate key (STAGING_TEST_KEY, hidden)'
$plain = [System.Net.NetworkCredential]::new('', $secure).Password
if ([string]::IsNullOrWhiteSpace($plain)) { throw 'no key entered' }

$defines = Join-Path ([System.IO.Path]::GetTempPath()) ("bw-staging-defines-{0}.json" -f [guid]::NewGuid())
try {
  # Owner-only file: created empty, inheritance removed, then written.
  New-Item -ItemType File -Path $defines | Out-Null
  icacls $defines /inheritance:r /grant:r "${env:USERNAME}:(R,W,D)" | Out-Null
  [System.IO.File]::WriteAllText($defines, (@{ WORKER_STAGING_KEY = $plain } | ConvertTo-Json -Compress),
    [System.Text.UTF8Encoding]::new($false))
  $plain = $null

  Push-Location $repo
  flutter build apk --debug --target-platform android-arm64 `
    "--dart-define=R2_UPLOAD_WORKER_URL=$stagingWorker" `
    "--dart-define=GOOGLE_WEB_CLIENT_ID=$googleWebClient" `
    '--dart-define=PHONE_AUTH_ENABLED=true' `
    "--dart-define-from-file=$defines"
  if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }
  $apk = Join-Path $repo 'build/app/outputs/flutter-apk/app-debug.apk'
  Write-Host ("APK: {0} (sha256 {1})" -f $apk, (Get-FileHash -Algorithm SHA256 $apk).Hash.Substring(0, 16))
  Write-Host 'Install with `adb install -r` on the TEST phone only (never `flutter install`, which can uninstall first).'
} finally {
  if (Test-Path -LiteralPath $defines) { Remove-Item -LiteralPath $defines -Force }
  if ((Get-Location).Path -eq $repo) { Pop-Location }
  $secure.Dispose()
}
