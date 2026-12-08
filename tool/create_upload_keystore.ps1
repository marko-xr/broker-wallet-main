# Creates the NMO DIGITAL upload keystore for an Android application.
# OWNER-RUN. Nobody else, and no agent, runs this script: it creates a
# credential, and the passwords that protect it must be typed by the person who
# keeps them.
#
#   pwsh -File tool/create_upload_keystore.ps1 -WhatIf      # show, create nothing
#   pwsh -File tool/create_upload_keystore.ps1
#
# What it does, in order:
#   1. finds keytool from the JDK,
#   2. refuses every unsafe location (inside this repository, Downloads,
#      Desktop, a cloud-synced folder, a temporary folder),
#   3. refuses to overwrite an existing keystore,
#   4. runs `keytool -genkeypair` with the NMO DIGITAL standard parameters:
#      PKCS12, RSA 4096, SHA256withRSA, alias `upload`, 30 years,
#   5. exports the PUBLIC certificate as PEM (what Google Play needs for an
#      upload key reset),
#   6. prints the SHA-1 and SHA-256 fingerprints of that certificate and saves
#      them beside it, and
#   7. prints the backup and configuration steps that follow.
#
# Passwords: keytool asks for them and reads them from the console. This script
# has no password parameter on purpose, so no password can reach a command line,
# a script file, a process list, a shell history or a transcript. Never type a
# password into a chat with an assistant either.
#
# It never touches the repository, never builds, never uploads and never reads
# or changes any existing keystore.
#
# Standard and context: docs/NMO_DIGITAL_SIGNING_STANDARD.md,
# docs/ANDROID_RELEASE_SIGNING.md.
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
  # The secure signing directory, outside this repository. One folder per
  # application under a company-controlled root.
  [string] $SigningDirectory = 'C:\NMO-DIGITAL\signing\broker-wallet',
  [string] $KeystoreName = 'brokerwallet-upload.jks',
  # The NMO DIGITAL standard alias. Keep it: android/key.properties,
  # docs and the verification script all expect `upload`.
  [string] $Alias = 'upload',
  # 30 years. Google Play requires a key that stays valid past 22 October 2033
  # and recommends at least 25 years; an expired upload key cannot sign an
  # update, and the only remedy is an upload key reset.
  [int] $ValidityDays = 10950,
  [int] $KeySize = 4096,
  [string] $Organization = 'NMO DIGITAL',
  [string] $OrganizationalUnit = 'Mobile Engineering',
  [string] $CommonName = 'NMO DIGITAL Broker Wallet Upload',
  [string] $Locality = 'Dubai',
  [string] $State = 'Dubai',
  [string] $Country = 'AE'
)
$ErrorActionPreference = 'Stop'

function Find-Keytool {
  $candidates = @()
  if ($env:JAVA_HOME) { $candidates += (Join-Path $env:JAVA_HOME 'bin\keytool.exe') }
  $candidates += 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe'
  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath $candidate) { return $candidate }
  }
  $onPath = Get-Command keytool -ErrorAction SilentlyContinue
  if ($onPath) { return $onPath.Source }
  throw 'keytool was not found. Install a JDK, or set JAVA_HOME to one (Android Studio ships a JDK at C:\Program Files\Android\Android Studio\jbr).'
}

# --- 1. Where the key may live -----------------------------------------------

$repository = $null
try { $repository = (git -C $PSScriptRoot rev-parse --show-toplevel 2>$null) } catch { }
if ($repository) { $repository = (Resolve-Path -LiteralPath $repository.Trim()).Path }

$parent = Split-Path -Path $SigningDirectory -Parent
if (-not (Test-Path -LiteralPath $parent)) {
  throw "The parent folder does not exist: $parent. Create the company signing root first, on a drive you back up."
}
$resolvedParent = (Resolve-Path -LiteralPath $parent).Path
$targetDirectory = Join-Path $resolvedParent (Split-Path -Path $SigningDirectory -Leaf)
$keystorePath = Join-Path $targetDirectory $KeystoreName

if ($repository -and $targetDirectory.StartsWith($repository, [StringComparison]::OrdinalIgnoreCase)) {
  throw "Refusing: $targetDirectory is inside the Git repository $repository. A keystore never lives in source control, not even git-ignored."
}
$unsafe = @('\Downloads', '\Desktop', '\OneDrive', '\Dropbox', '\Google Drive', '\iCloudDrive', '\AppData\Local\Temp', '\Temp\')
foreach ($fragment in $unsafe) {
  if ($targetDirectory -like "*$fragment*") {
    throw "Refusing: $targetDirectory contains '$fragment'. The upload key must not sit in a downloads, desktop, cloud-synced or temporary folder. Use a company-controlled signing directory such as C:\NMO-DIGITAL\signing\<app>."
  }
}
if (Test-Path -LiteralPath $keystorePath) {
  throw "Refusing: $keystorePath already exists. This script never overwrites or opens an existing keystore. Choose another -KeystoreName, or verify the existing one with tool/verify_android_signing.ps1 -PrintUploadFingerprints."
}

$keytool = Find-Keytool
$dname = "CN=$CommonName, OU=$OrganizationalUnit, O=$Organization, L=$Locality, ST=$State, C=$Country"
$certificatePath = Join-Path $targetDirectory ([IO.Path]::GetFileNameWithoutExtension($KeystoreName) + '-certificate.pem')
$fingerprintPath = Join-Path $targetDirectory ([IO.Path]::GetFileNameWithoutExtension($KeystoreName) + '-fingerprints.txt')

Write-Host ''
Write-Host 'NMO DIGITAL upload key' -ForegroundColor Cyan
Write-Host "  keytool      $keytool"
Write-Host "  keystore     $keystorePath"
Write-Host "  format       PKCS12 (one password protects the store and the key)"
Write-Host "  key          RSA $KeySize, SHA256withRSA, alias '$Alias'"
Write-Host "  validity     $ValidityDays days (about $([math]::Round($ValidityDays / 365.25)) years)"
Write-Host "  identity     $dname"
Write-Host "  certificate  $certificatePath"
Write-Host ''
Write-Host 'keytool will ask for a new keystore password. Use a password generated by' -ForegroundColor Yellow
Write-Host 'the company password manager, store it there first, and type it here. It is' -ForegroundColor Yellow
Write-Host 'never printed, never saved by this script and never recoverable if lost.' -ForegroundColor Yellow
Write-Host ''

if (-not $PSCmdlet.ShouldProcess($keystorePath, 'Create a new upload keystore and private key')) {
  Write-Host 'Nothing was created.' -ForegroundColor Yellow
  Write-Host 'Commands this run would have used:'
  Write-Host "  & `"$keytool`" -genkeypair -v -storetype PKCS12 -keystore `"$keystorePath`" -alias $Alias -keyalg RSA -keysize $KeySize -sigalg SHA256withRSA -validity $ValidityDays -dname `"$dname`""
  Write-Host "  & `"$keytool`" -exportcert -rfc -alias $Alias -keystore `"$keystorePath`" -file `"$certificatePath`""
  Write-Host "  & `"$keytool`" -printcert -file `"$certificatePath`""
  return
}

# --- 2. Create ----------------------------------------------------------------

if (-not (Test-Path -LiteralPath $targetDirectory)) {
  New-Item -ItemType Directory -Path $targetDirectory | Out-Null
  Write-Host "Created $targetDirectory"
}

& $keytool -genkeypair -v -storetype PKCS12 -keystore $keystorePath -alias $Alias `
  -keyalg RSA -keysize $KeySize -sigalg SHA256withRSA -validity $ValidityDays -dname $dname
if ($LASTEXITCODE -ne 0) {
  # Never delete a keystore automatically: if keytool did create one before
  # failing, it may already hold a private key, and removing it would destroy a
  # credential. Report it and let the owner decide.
  $leftover = if (Test-Path -LiteralPath $keystorePath) {
    " A file was left at $keystorePath. Inspect it with `keytool -list -v` before removing it by hand; this script will not overwrite it."
  } else { ' No file was created.' }
  throw "keytool -genkeypair failed with exit code $LASTEXITCODE.$leftover"
}
if (-not (Test-Path -LiteralPath $keystorePath)) { throw 'keytool reported success but the keystore does not exist.' }

# --- 3. Export the public certificate and read its fingerprints ---------------

Write-Host ''
Write-Host 'Exporting the PUBLIC certificate (keytool asks for the same password).' -ForegroundColor Cyan
& $keytool -exportcert -rfc -alias $Alias -keystore $keystorePath -file $certificatePath
if ($LASTEXITCODE -ne 0) { throw "keytool -exportcert failed with exit code $LASTEXITCODE. The keystore exists; export the certificate later with the command printed by -WhatIf." }

# -printcert reads the exported file, so it needs no password.
$printed = & $keytool -printcert -file $certificatePath
if ($LASTEXITCODE -ne 0) { throw "keytool -printcert failed with exit code $LASTEXITCODE." }

$lines = @("NMO DIGITAL upload certificate (public information)",
  "application    Broker Wallet",
  "package        com.nmodigital.brokerwallet",
  "keystore       $KeystoreName",
  "alias          $Alias",
  "created        $(Get-Date -Format 'yyyy-MM-dd HH:mm K')",
  '') + $printed
Set-Content -LiteralPath $fingerprintPath -Value $lines -Encoding utf8

Write-Host ''
$printed | Where-Object { $_ -match 'Owner:|Valid from:|SHA1:|SHA256:|Signature algorithm' } | ForEach-Object { Write-Host $_ }

# --- 4. What the owner does next ---------------------------------------------

Write-Host ''
Write-Host 'Created. Do these now, in this order:' -ForegroundColor Green
Write-Host "  1. Back up $KeystoreName and its password:"
Write-Host '     - the password in the company password manager (two authorized people),'
Write-Host '     - an encrypted offline copy of the keystore on removable media,'
Write-Host '     - never in Git, email, chat, Downloads or a cloud-synced folder.'
Write-Host '  2. Record the SHA-1 and SHA-256 above in docs/ANDROID_RELEASE_SIGNING.md.'
Write-Host '  3. Put the SHA-256 above into android/signing_certificates.properties as'
Write-Host '     upload.sha256=<the SHA-256 above>   and commit that one-line change.'
Write-Host '     Until it is there, tool/verify_android_signing.ps1 refuses to call any'
Write-Host '     artifact store-ready, and the store build script refuses to finish.'
Write-Host '  4. Copy android/key.properties.example to android/key.properties and fill it in'
Write-Host "     (storeFile=$($keystorePath -replace '\\','/'), keyAlias=$Alias)."
Write-Host '  5. Run: pwsh -File tool/verify_android_signing.ps1 -PrintUploadFingerprints'
Write-Host '     It confirms the keystore holds exactly the approved certificate.'
Write-Host '  6. In Google Play Console, register this certificate as the upload key only if'
Write-Host '     no upload certificate is registered yet; otherwise request an upload key'
Write-Host '     reset and attach:'
Write-Host "     $certificatePath"
Write-Host '  7. Create an Android OAuth client for this SHA-1 in Google Cloud, for locally'
Write-Host '     signed release builds (Play-distributed builds use the Play signing keys).'
Write-Host ''
