# Builds an Android build of Broker Wallet with the supported sign-in methods
# turned on, against the PRODUCTION backend. OWNER-RUN. It only builds: it never
# installs, deploys, or changes a hosted setting, and it carries no secret.
#
#   pwsh -File tool/build_android_production_apk.ps1
#       Acceptance APK: a debug build (debug keystore) that talks to the
#       production Supabase project and the production Worker
#       `https://media-api.brokerwallet.ae`. This is the build class the task 02D
#       production acceptance needs (docs/ACCOUNT_DELETION_02D.md, section 8e
#       item 2). The debug certificate is deliberate: it is the only Android
#       signing certificate that has a Google OAuth client, and it lets
#       `adb install -r` update the app on the test phone without wiping its data.
#
#   pwsh -File tool/build_android_production_apk.ps1 -Mode store
#   pwsh -File tool/build_android_production_apk.ps1 -Mode store -AppBundle
#       Store-ready build, signed with the upload/release key from
#       `android/key.properties`. The script refuses to run without that file,
#       and since 2026-12-09 `android/app/build.gradle` refuses too: a release
#       build with no usable signing configuration now fails instead of falling
#       back to the debug key (docs/ANDROID_RELEASE_SIGNING.md). Store mode also
#       leaves phone sign-in OFF unless `-PhoneAuth` is passed, and verifies the
#       signing certificate of the finished artifact before it can be uploaded.
#
# Why no `--dart-define=BW_PUBLIC_RELEASE=true`: `main.dart` throws at startup
# unless `SUBSCRIPTION_BACKEND` is also true, and the subscription migration is
# not applied to production. A public-release build is blocked on that, not on
# this script (docs/AUTH_BUILD_CONFIGURATION.md).
#
# Google Maps (docs/GOOGLE_MAPS_KEYS.md): -MapsEnvironment passes BW_MAPS_ENV,
# and android/app/build.gradle injects that environment's key from the
# git-ignored android/maps.properties. The acceptance APK uses development (the
# key restricted to the debug certificate that signs it); store mode uses
# production (the key restricted to the Play App Signing certificates, so maps
# show only in copies installed from Play). Pass -MapsEnvironment none for a
# build without Maps. Gradle stops the build when the selected key is missing.
#
# Why no staging settings: `R2_UPLOAD_WORKER_URL` and `WORKER_STAGING_KEY` are
# never passed here, so every Worker request goes to production. The staging
# acceptance build has its own script,
# cloudflare/workers/r2-profile-upload/staging-acceptance/build_android_staging_acceptance_apk.ps1.
[CmdletBinding()]
param(
  [ValidateSet('acceptance', 'store')]
  [string] $Mode = 'acceptance',
  [switch] $AppBundle,
  # Phone sign-in. In acceptance mode it is ON by default, for the owner's own
  # tests, and -NoPhoneAuth turns it off. In store mode it is OFF by default and
  # only -PhoneAuth turns it on: WhatsApp codes reach a single allowlisted
  # number, so a store artifact must not show that tab to the public.
  [switch] $NoPhoneAuth,
  [switch] $PhoneAuth,
  # Public identifier of the Google Web OAuth client (project 285578142613),
  # used as `serverClientId` on Android. Not a secret.
  [string] $GoogleWebClientId = '285578142613-qal5tpevudgjtk5ouuo4rrd7ptho6n75.apps.googleusercontent.com',
  # Which Google Maps key the build carries. Defaults to development in
  # acceptance mode and production in store mode; never implied by the mode
  # alone once passed. 'none' builds without Maps.
  [ValidateSet('development', 'production', 'none')]
  [string] $MapsEnvironment
)
$ErrorActionPreference = 'Stop'

$repo = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim()
$keyProperties = Join-Path $repo 'android/key.properties'

if ($Mode -eq 'acceptance' -and $AppBundle) {
  throw '-AppBundle needs -Mode store (an App Bundle is only useful signed with the upload key).'
}
if ($NoPhoneAuth -and $PhoneAuth) {
  throw 'Pass either -NoPhoneAuth or -PhoneAuth, not both.'
}
if ($Mode -eq 'store' -and -not (Test-Path -LiteralPath $keyProperties)) {
  throw @"
android/key.properties is missing, so there is no release signing configuration.
The Gradle gate would stop the build anyway (it no longer falls back to the debug
key), and this script stops earlier with the steps:

  1. create the upload keystore outside the repository:
       pwsh -File tool/create_upload_keystore.ps1 -WhatIf     # then without -WhatIf
  2. copy android/key.properties.example to android/key.properties (git-ignored)
     and fill in storeFile, storePassword, keyAlias and keyPassword;
  3. record the new certificate's SHA-256 as upload.sha256 in
     android/signing_certificates.properties, or no artifact can be reported as
     store-ready;
  4. check it: pwsh -File tool/verify_android_signing.ps1

A locally installed copy of a release build also needs an Android OAuth client in
Google Cloud for that certificate's SHA-1, and installs from Play need one per
Play App Signing certificate, or Google sign-in fails in that build
(docs/ANDROID_RELEASE_SIGNING.md, docs/GOOGLE_SIGN_IN_ANDROID.md).
"@
}

$defines = @("--dart-define=GOOGLE_WEB_CLIENT_ID=$GoogleWebClientId")
# Phone/WhatsApp codes reach only the numbers in the Edge Function's
# WHATSAPP_OTP_DESTINATION_ALLOWLIST (one owner number today). In an acceptance
# build that flag shows the phone tab for the owner's own tests; in a store
# build it would offer the public a sign-in method that refuses every number, so
# store mode needs an explicit -PhoneAuth.
$phoneAuthOn = if ($Mode -eq 'store') { [bool] $PhoneAuth } else { -not $NoPhoneAuth }
if ($phoneAuthOn) {
  $defines += '--dart-define=PHONE_AUTH_ENABLED=true'
}
Write-Host ("Phone sign-in: {0}" -f ($phoneAuthOn ? 'ON' : 'off'))

if (-not $MapsEnvironment) {
  $MapsEnvironment = if ($Mode -eq 'store') { 'production' } else { 'development' }
}
if ($AppBundle -and $MapsEnvironment -ne 'production') {
  throw 'An App Bundle is installed from Google Play, which signs it with the Play App Signing certificates: it needs -MapsEnvironment production.'
}
if ($MapsEnvironment -ne 'none') {
  $defines += "--dart-define=BW_MAPS_ENV=$MapsEnvironment"
}
Write-Host ("Maps:          {0}" -f $MapsEnvironment)

Push-Location $repo
try {
  if ($Mode -eq 'acceptance') {
    flutter build apk --debug --target-platform android-arm64 @defines
    $artifact = Join-Path $repo 'build/app/outputs/flutter-apk/app-debug.apk'
  } elseif ($AppBundle) {
    flutter build appbundle --release @defines
    $artifact = Join-Path $repo 'build/app/outputs/bundle/release/app-release.aab'
  } else {
    flutter build apk --release --target-platform android-arm64 @defines
    $artifact = Join-Path $repo 'build/app/outputs/flutter-apk/app-release.apk'
  }
  if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }

  Write-Host ''
  Write-Host ("Artifact: {0}" -f $artifact)
  if (Test-Path -LiteralPath $artifact) {
    Write-Host ("sha256:   {0}" -f (Get-FileHash -Algorithm SHA256 $artifact).Hash)
  }
  Write-Host 'Backend:  production Supabase project and https://media-api.brokerwallet.ae'
  Write-Host ''
  if ($Mode -eq 'acceptance') {
    Write-Host 'Install with: adb -s <serial> install -r --user 0 <apk>'
    Write-Host 'Never `flutter install` or `flutter run` on the test phone: either can'
    Write-Host 'uninstall the app first and wipe its data.'
  } else {
    # Never report a store artifact as ready without reading its certificate.
    # The verifier compares the signer against upload.sha256 in
    # android/signing_certificates.properties and exits non-zero on the debug
    # certificate, on any other unapproved certificate, and when no approved
    # fingerprint is recorded at all. This script fails with it, so an artifact
    # whose signer is wrong - or merely unproven - is never announced as
    # uploadable.
    Write-Host 'Verifying the signing certificate of the artifact:'
    # Reuse this very host, so the check cannot be skipped because `pwsh` is not
    # on PATH, and cannot pick up a different PowerShell than the one that was
    # trusted to run this script.
    $shell = if ([Environment]::ProcessPath) { [Environment]::ProcessPath } else { 'pwsh' }
    & $shell -NoProfile -File (Join-Path $PSScriptRoot 'verify_android_signing.ps1') -Artifact $artifact
    if ($LASTEXITCODE -ne 0) {
      throw 'The signing verification FAILED. Do not upload this artifact.'
    }
    Write-Host ''
    Write-Host 'Before uploading, confirm in Google Play Console that this SHA-1 is the'
    Write-Host 'registered upload certificate. Google sign-in in a locally installed copy'
    Write-Host 'of this build needs an Android OAuth client for that same SHA-1; installs'
    Write-Host 'from Play use the Play App Signing certificates instead, which have their'
    Write-Host 'own OAuth clients (docs/ANDROID_RELEASE_SIGNING.md).'
  }
} finally {
  if ((Get-Location).Path -eq $repo) { Pop-Location }
}
