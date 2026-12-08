# Validates the Android release signing configuration of this checkout.
# READ-ONLY: it builds nothing, installs nothing, contacts no service, opens no
# keystore unless asked, and prints no password or private key. Safe to run at
# any time, and the check to run before a store build.
#
#   pwsh -File tool/verify_android_signing.ps1
#   pwsh -File tool/verify_android_signing.ps1 -Artifact build/app/outputs/bundle/release/app-release.aab
#   pwsh -File tool/verify_android_signing.ps1 -Artifact downloaded-from-play.apk -PlayDistributed
#   pwsh -File tool/verify_android_signing.ps1 -PrintUploadFingerprints
#
# Exit code 0 = every check passed. 1 = at least one FAIL.
#
# -Artifact reads the certificate that actually signed an APK or AAB and
# compares it against the approved fingerprint in
# android/signing_certificates.properties. Rejecting the standard debug
# certificate is only the cheapest of those checks: identity is decided by
# equality with the approved fingerprint, so a renamed or regenerated debug
# keystore - any unapproved key at all - fails just the same. When the approved
# fingerprint is not configured yet, the artifact is NOT reported as store-ready.
# -PlayDistributed compares against the Google-managed app signing certificates
# instead, for an artifact downloaded from Google Play.
# -PrintUploadFingerprints reads the keystore that android/key.properties names;
# keytool asks for its password on the console (never a parameter here).
#
# docs/ANDROID_RELEASE_SIGNING.md, docs/NMO_DIGITAL_SIGNING_STANDARD.md
[CmdletBinding()]
param(
  [string] $Artifact,
  [switch] $PlayDistributed,
  [switch] $PrintUploadFingerprints
)
$ErrorActionPreference = 'Stop'

# The Android debug certificate of this workstation. Public information, and the
# thing a store artifact must never carry.
$debugCertificateSha256 = '6dcf852de490e490e37237e9d7e37885bd8e5bc482a83d3a34b939289ef39f61'

$certificatesFile = 'android/signing_certificates.properties'

$script:failures = 0
function Write-Result {
  param([string] $State, [string] $Message)
  $color = switch ($State) { 'PASS' { 'Green' } 'FAIL' { 'Red' } default { 'Yellow' } }
  if ($State -eq 'FAIL') { $script:failures++ }
  Write-Host ("{0,-4}  {1}" -f $State, $Message) -ForegroundColor $color
}

# A SHA-256 fingerprint as 64 lowercase hex characters, or $null if the text is
# not one. Accepts colons, spaces and any case, so a value pasted straight from
# keytool, apksigner or Play Console is understood.
function Get-NormalizedFingerprint {
  param([string] $Text)
  if (-not $Text) { return $null }
  $hex = ($Text -replace '[^0-9a-fA-F]', '').ToLowerInvariant()
  if ($hex.Length -eq 64) { return $hex }
  return $null
}

# The fingerprint sets declared in android/signing_certificates.properties.
# Values may be comma-separated, continued with a trailing backslash, or given
# on several lines with the same key; all of them are unioned into one set.
function Read-ApprovedFingerprints {
  param([string] $Path)
  $result = @{}
  if (-not (Test-Path -LiteralPath $Path)) { return $result }
  $joined = New-Object System.Collections.Generic.List[string]
  $pending = ''
  foreach ($line in Get-Content -LiteralPath $Path) {
    $text = $line -replace '^\s*[#!].*$', ''
    if ($pending) { $text = $pending + $text; $pending = '' }
    if ($text -match '\\\s*$') { $pending = ($text -replace '\\\s*$', ''); continue }
    if ($text.Trim()) { $joined.Add($text) }
  }
  if ($pending.Trim()) { $joined.Add($pending) }
  foreach ($line in $joined) {
    if ($line -notmatch '^\s*([A-Za-z][\w.]*)\s*=\s*(.*)$') { continue }
    $key = $Matches[1]
    if (-not $result.ContainsKey($key)) { $result[$key] = New-Object System.Collections.Generic.List[string] }
    foreach ($piece in ($Matches[2] -split ',')) {
      if ($piece.Trim()) { $result[$key].Add($piece.Trim()) }
    }
  }
  return $result
}

$repository = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim()
if (-not $repository) { throw 'Not inside a Git repository.' }
Push-Location $repository
try {
  Write-Host ''
  Write-Host "Repository: $repository" -ForegroundColor Cyan
  Write-Host ("Branch:     " + (git rev-parse --abbrev-ref HEAD) + " @ " + (git rev-parse --short HEAD))
  Write-Host ''
  Write-Host 'Gradle configuration' -ForegroundColor Cyan

  # --- 1. The Gradle gate is in place ----------------------------------------

  $gradlePath = 'android/app/build.gradle'
  $gradle = Get-Content -LiteralPath $gradlePath -Raw
  if ($gradle -match 'releaseSigningProblems' -and $gradle -match 'GradleException') {
    Write-Result 'PASS' 'build.gradle stops a release build when signing is not configured'
  } else {
    Write-Result 'FAIL' "$gradlePath has no fail-closed release signing gate"
  }
  if ($gradle -match 'signingConfig\s+(hasReleaseKeystore|keystoreProperties)') {
    Write-Result 'FAIL' 'build.gradle still chooses the signing config from a bare keystore test (the old silent debug-key fallback)'
  } else {
    Write-Result 'PASS' 'no silent debug-key fallback for the release build type'
  }
  # No second signing path at all: no property, environment variable or system
  # property may put the debug key on a release build.
  $switches = @('releaseWithDebugKey', 'project\.hasProperty', 'startParameter',
    'System\.getenv', 'System\.getProperty')
  $found = $switches | Where-Object { $gradle -match $_ }
  if ($found) {
    Write-Result 'FAIL' ("build.gradle can choose the signing key from outside the file: " + ($found -join ', '))
  } else {
    Write-Result 'PASS' 'no property, variable or switch can select the signing key'
  }
  if ($gradle -match 'debug\.keystore' -and $gradle -match 'androiddebugkey' -and
      $gradle -match 'storePassword"\) == "android"') {
    Write-Result 'PASS' 'a debug keystore offered as the release key is refused'
  } else {
    Write-Result 'FAIL' 'build.gradle does not refuse a debug keystore configured as the release key'
  }
  # A quoted literal right after the property name, with or without "=", is a
  # hard-coded path or password. `storePassword keystoreRaw("storePassword")`
  # and the list of required property names are not: no quote follows directly,
  # and no whitespace precedes the closing one.
  # A quoted literal with a path separator ending in .keystore or .jks is a
  # hard-coded keystore location; the bare name "debug.keystore" that the
  # refusal above compares against is not.
  foreach ($secret in @('\.jks', '[''"][^''"]*[/\\][^''"]*\.keystore',
      'storePassword\s*[=:]\s*[''"]', 'storePassword\s+[''"]',
      'keyPassword\s*[=:]\s*[''"]', 'keyPassword\s+[''"]',
      'storeFile\s*[=:]\s*[''"]')) {
    if ($gradle -match $secret) {
      Write-Result 'FAIL' "$gradlePath contains a literal matching /$secret/ - keystore paths and passwords belong in android/key.properties"
    }
  }
  Write-Result 'INFO' 'build.gradle holds no keystore path and no password literal'

  # --- 2. Git protection -----------------------------------------------------

  Write-Host ''
  Write-Host 'Git protection' -ForegroundColor Cyan
  foreach ($path in @('android/key.properties', 'android/app/upload-keystore.jks',
      'brokerwallet-upload.jks', 'anything.keystore', 'key.properties')) {
    git check-ignore -q --no-index $path
    if ($LASTEXITCODE -eq 0) {
      Write-Result 'PASS' "ignored by Git: $path"
    } else {
      Write-Result 'FAIL' "NOT ignored by Git: $path"
    }
  }
  $tracked = git ls-files -- '*.jks' '*.keystore' '*key.properties' '*.p12' '*.pfx' '*.p8' '*.pem'
  if ($tracked) {
    Write-Result 'FAIL' ("tracked credential files: " + ($tracked -join ', '))
  } else {
    Write-Result 'PASS' 'no keystore, key.properties or private key is tracked'
  }
  $everAdded = git log --all --diff-filter=A --name-only --pretty=format: -- '*.jks' '*.keystore' '*key.properties' '*.p12' '*.p8' |
    Where-Object { $_ } | Sort-Object -Unique
  if ($everAdded) {
    Write-Result 'FAIL' ("a credential file exists in Git history: " + ($everAdded -join ', '))
  } else {
    Write-Result 'PASS' 'no credential file was ever committed on any branch'
  }
  if (Test-Path -LiteralPath 'android/key.properties.example') {
    $example = Get-Content -LiteralPath 'android/key.properties.example' -Raw
    if ($example -match 'REPLACE_WITH') {
      Write-Result 'PASS' 'android/key.properties.example holds placeholders only'
    } else {
      Write-Result 'FAIL' 'android/key.properties.example may hold a real value'
    }
    # The template must stay trackable: an over-broad ignore rule would hide it.
    git check-ignore -q --no-index 'android/key.properties.example'
    if ($LASTEXITCODE -eq 0) {
      Write-Result 'FAIL' 'android/key.properties.example is ignored by Git, so the template cannot be shared'
    } else {
      Write-Result 'PASS' 'android/key.properties.example is not ignored'
    }
  } else {
    Write-Result 'FAIL' 'android/key.properties.example is missing'
  }

  # --- 2b. The approved certificate fingerprints ------------------------------

  Write-Host ''
  Write-Host 'Approved certificates' -ForegroundColor Cyan
  $approved = Read-ApprovedFingerprints $certificatesFile
  $uploadApproved = @()
  $playApproved = @()
  if (-not (Test-Path -LiteralPath $certificatesFile)) {
    Write-Result 'FAIL' "$certificatesFile is missing, so no artifact can be checked against an approved certificate"
  } else {
    # It holds public fingerprints only. An over-broad ignore rule would take it
    # out of review, which is the whole point of tracking it.
    git check-ignore -q --no-index $certificatesFile
    if ($LASTEXITCODE -eq 0) {
      Write-Result 'FAIL' "$certificatesFile is ignored by Git; a change to which certificate is approved must be reviewable"
    } else {
      Write-Result 'PASS' "$certificatesFile is tracked, so an approved certificate cannot be changed unseen"
    }
    # Only the values matter: the file's own comments explain that no password
    # belongs here, and that sentence must not read as a password.
    $certificatesValues = (Get-Content -LiteralPath $certificatesFile |
      Where-Object { $_ -notmatch '^\s*[#!]' }) -join "`n"
    if ($certificatesValues -match '(?i)password|storePass|keyPass|PRIVATE KEY') {
      Write-Result 'FAIL' "$certificatesFile looks like it holds a secret; it may hold public fingerprints only"
    }
    foreach ($entry in @(@{ Key = 'upload.sha256'; Label = 'upload certificate' },
        @{ Key = 'play.sha256'; Label = 'Play app signing certificate' })) {
      $values = if ($approved.ContainsKey($entry.Key)) { @($approved[$entry.Key]) } else { @() }
      $normalized = @()
      foreach ($value in $values) {
        $fingerprint = Get-NormalizedFingerprint $value
        if (-not $fingerprint) {
          Write-Result 'FAIL' "$($entry.Key) holds a value that is not a SHA-256 fingerprint: '$value'"
        } elseif ($fingerprint -eq $debugCertificateSha256) {
          Write-Result 'FAIL' "$($entry.Key) names the ANDROID DEBUG certificate. The debug key is never approved for anything"
        } else {
          $normalized += $fingerprint
        }
      }
      $normalized = @($normalized | Sort-Object -Unique)
      if ($entry.Key -eq 'upload.sha256') { $uploadApproved = $normalized } else { $playApproved = $normalized }
      if ($normalized.Count -eq 0) {
        Write-Result 'INFO' "no $($entry.Label) fingerprint is configured in $($entry.Key); an artifact checked against it cannot be called store-ready until it is"
      } else {
        Write-Result 'PASS' "$($normalized.Count) $($entry.Label) fingerprint(s) declared in $($entry.Key)"
      }
    }
  }

  # --- 3. The local signing configuration ------------------------------------

  Write-Host ''
  Write-Host 'Local signing configuration' -ForegroundColor Cyan
  $keystorePath = $null
  if (-not (Test-Path -LiteralPath 'android/key.properties')) {
    Write-Result 'INFO' 'android/key.properties is absent: debug, profile and production-acceptance builds work; a store release build stops at the gate. This is the expected state until the upload key exists'
  } else {
    $properties = @{}
    foreach ($line in Get-Content -LiteralPath 'android/key.properties') {
      if ($line -match '^\s*([A-Za-z]\w*)\s*=\s*(.*)$') { $properties[$Matches[1]] = $Matches[2] }
    }
    $missing = @('storeFile', 'storePassword', 'keyAlias', 'keyPassword') |
      Where-Object { -not $properties.ContainsKey($_) -or -not $properties[$_].Trim() }
    if ($missing) {
      Write-Result 'FAIL' ("android/key.properties has no " + ($missing -join ', '))
    } else {
      Write-Result 'PASS' 'android/key.properties names storeFile, storePassword, keyAlias and keyPassword'
    }
    if ($properties['storePassword'] -match 'REPLACE_WITH' -or $properties['keyPassword'] -match 'REPLACE_WITH') {
      Write-Result 'FAIL' 'android/key.properties still holds a template placeholder'
    }
    if ($properties['keyAlias'] -and $properties['keyAlias'].Trim() -ne 'upload') {
      Write-Result 'INFO' "keyAlias is '$($properties['keyAlias'].Trim())'; the NMO DIGITAL standard alias is 'upload'"
    }
    $storeFile = $properties['storeFile']
    if ($storeFile) {
      $storeFile = $storeFile.Trim()
      # Gradle resolves a relative storeFile against android/app.
      $resolved = if ([IO.Path]::IsPathRooted($storeFile)) { $storeFile } else { Join-Path (Join-Path $repository 'android/app') $storeFile }
      if (Test-Path -LiteralPath $resolved) {
        $keystorePath = (Resolve-Path -LiteralPath $resolved).Path
        Write-Result 'PASS' "the keystore exists: $keystorePath"
        if ($keystorePath.StartsWith($repository, [StringComparison]::OrdinalIgnoreCase)) {
          Write-Result 'FAIL' 'the keystore is inside the repository; move it to the secure signing directory'
        } else {
          Write-Result 'PASS' 'the keystore is outside the repository'
        }
        foreach ($fragment in @('\Downloads', '\Desktop', '\OneDrive', '\Dropbox', '\AppData\Local\Temp')) {
          if ($keystorePath -like "*$fragment*") {
            Write-Result 'FAIL' "the keystore sits in '$fragment'; move it to a company-controlled signing directory"
          }
        }
      } else {
        Write-Result 'FAIL' "storeFile names a file that does not exist: $resolved"
      }
    }
  }

  # --- 4. The artifact that was actually produced -----------------------------

  if ($Artifact) {
    Write-Host ''
    Write-Host 'Artifact certificate' -ForegroundColor Cyan
    if (-not (Test-Path -LiteralPath $Artifact)) { throw "No such artifact: $Artifact" }
    $artifactPath = (Resolve-Path -LiteralPath $Artifact).Path
    $printed = $null
    $usedApksigner = $artifactPath -match '\.apk$'
    if ($usedApksigner) {
      $sdk = $env:ANDROID_SDK_ROOT
      if (-not $sdk) { $sdk = $env:ANDROID_HOME }
      if (-not $sdk -and (Test-Path -LiteralPath 'android/local.properties')) {
        $line = Select-String -LiteralPath 'android/local.properties' -Pattern '^\s*sdk\.dir\s*=\s*(.+)$' | Select-Object -First 1
        if ($line) { $sdk = $line.Matches[0].Groups[1].Value.Trim() -replace '\\\\', '\' -replace '\\:', ':' }
      }
      if (-not $sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android\sdk' }
      $apksigner = Get-ChildItem -Path (Join-Path $sdk 'build-tools') -Filter 'apksigner.bat' -Recurse -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1
      if (-not $apksigner) { throw "apksigner was not found under $sdk. Install Android SDK build-tools, or verify the AAB instead." }
      $printed = & $apksigner.FullName verify --print-certs $artifactPath
      # apksigner exits non-zero when the APK does not verify. That is a real
      # result (unsigned or broken signature), not a tool failure, and the two
      # must not be reported as the same thing.
      if ($LASTEXITCODE -ne 0) {
        if (($printed -join "`n") -match 'DOES NOT VERIFY|no signature') {
          Write-Result 'FAIL' 'the artifact has no valid signature (apksigner: does not verify)'
        } else {
          Write-Result 'FAIL' "apksigner could not inspect the artifact (exit $LASTEXITCODE); the certificate is UNKNOWN, do not upload"
        }
      }
    } else {
      $keytool = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\keytool.exe' } else { 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe' }
      if (-not (Test-Path -LiteralPath $keytool)) { throw 'keytool was not found; set JAVA_HOME.' }
      $printed = & $keytool -printcert -jarfile $artifactPath
    }
    $printed | Where-Object { $_ -match 'DN:|Owner:|SHA-?1|SHA-?256|Signature algorithm' } | ForEach-Object { Write-Host "      $_" }
    $flat = ($printed -join "`n")

    # The certificate that actually signed the artifact, per signer - and only
    # that one. apksigner prints one "Signer #N certificate SHA-256 digest:"
    # line per signer and no chain. keytool prints the signer's own certificate
    # FIRST inside each "Signer #N:" block and then the whole chain (issuing CA,
    # timestamp authority, root), so taking every SHA256 it prints would read CA
    # certificates as signers and reject a correctly signed artifact.
    $signerFingerprints = New-Object System.Collections.Generic.List[string]
    function Add-Fingerprint {
      param([string] $Value)
      $fingerprint = Get-NormalizedFingerprint $Value
      if ($fingerprint -and -not $signerFingerprints.Contains($fingerprint)) { $signerFingerprints.Add($fingerprint) }
    }
    if ($usedApksigner) {
      foreach ($match in [regex]::Matches($flat, 'Signer #\d+ certificate SHA-256 digest:\s*([0-9a-fA-F]{64})')) {
        Add-Fingerprint $match.Groups[1].Value
      }
    } else {
      foreach ($block in ([regex]::Split($flat, '(?m)^Signer #\d+:') | Select-Object -Skip 1)) {
        $leaf = [regex]::Match($block, 'SHA-?256:\s*([0-9a-fA-F:]{95})')
        if ($leaf.Success) { Add-Fingerprint $leaf.Groups[1].Value }
      }
      # A JAR or AAB signed the old way prints no "Signer #" header at all.
      if ($signerFingerprints.Count -eq 0) {
        $leaf = [regex]::Match($flat, 'SHA-?256:\s*([0-9a-fA-F:]{95})')
        if ($leaf.Success) { Add-Fingerprint $leaf.Groups[1].Value }
      }
    }

    # 1. The cheap, certain refusals first.
    $isDebugSigned = $flat -match 'CN=Android Debug' -or $signerFingerprints.Contains($debugCertificateSha256)
    if ($isDebugSigned) {
      Write-Result 'FAIL' 'this artifact is signed with the ANDROID DEBUG certificate. It must never be uploaded to Google Play or handed out as a release'
    }
    if (-not $flat) {
      Write-Result 'FAIL' 'the artifact carries no signature'
    } elseif ($signerFingerprints.Count -eq 0) {
      Write-Result 'FAIL' 'the signing certificate could not be read from this artifact; its signer is UNKNOWN, do not upload it'
    }

    # 2. Identity. A name, a file name or a distinguished name proves nothing -
    # all three are chosen by whoever made the keystore - so store-readiness is
    # decided by the fingerprint matching the approved one, and by nothing else.
    if ($signerFingerprints.Count -gt 0) {
      $expectedKey = if ($PlayDistributed) { 'play.sha256' } else { 'upload.sha256' }
      $expected = if ($PlayDistributed) { $playApproved } else { $uploadApproved }
      $label = if ($PlayDistributed) { 'Google-managed Play app signing' } else { 'approved NMO DIGITAL upload' }
      Write-Host ("      signer SHA-256: " + ($signerFingerprints -join ', '))
      if ($expected.Count -eq 0) {
        Write-Result 'FAIL' ("the $label certificate fingerprint is not configured ($expectedKey in $certificatesFile), " +
          'so this artifact CANNOT be reported as store-ready. Record the approved fingerprint first, then verify again')
      } else {
        $unexpected = @($signerFingerprints | Where-Object { $expected -notcontains $_ })
        if ($unexpected.Count -gt 0) {
          Write-Result 'FAIL' ("this artifact is signed with a certificate that is NOT the $label certificate: " +
            ($unexpected -join ', ') + ". Expected one of: " + ($expected -join ', '))
        } else {
          Write-Result 'PASS' "the artifact is signed with the $label certificate and matches the approved fingerprint"
        }
      }
    }
  }

  # --- 5. The upload certificate, on request ----------------------------------

  if ($PrintUploadFingerprints) {
    Write-Host ''
    Write-Host 'Upload certificate' -ForegroundColor Cyan
    if (-not $keystorePath) {
      Write-Result 'INFO' 'no usable keystore from android/key.properties, so nothing to read'
    } else {
      $keytool = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\keytool.exe' } else { 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe' }
      if (-not (Test-Path -LiteralPath $keytool)) { throw 'keytool was not found; set JAVA_HOME.' }
      Write-Host 'keytool will ask for the keystore password. It is not stored or printed.' -ForegroundColor Yellow
      $listed = & $keytool -list -v -keystore $keystorePath
      $exit = $LASTEXITCODE
      $listed |
        Where-Object { $_ -match 'Alias name|Owner:|Valid from:|SHA1:|SHA256:|Signature algorithm|Subject Public Key' } |
        ForEach-Object { Write-Host "      $_" }
      if ($exit -ne 0) {
        Write-Result 'FAIL' 'keytool could not read the keystore'
      } else {
        # Does the key that will sign the next build match what is approved?
        # One fingerprint per alias, and the alias's own certificate only:
        # keytool prints "Certificate[1]" first and then the issuing chain.
        $keystoreFingerprints = @()
        $listedText = ($listed -join "`n")
        $aliasBlocks = [regex]::Split($listedText, '(?m)^Alias name:') | Select-Object -Skip 1
        if (-not $aliasBlocks) { $aliasBlocks = @($listedText) }
        foreach ($block in $aliasBlocks) {
          $leaf = [regex]::Match($block, 'SHA-?256:\s*([0-9a-fA-F:]{95})')
          if ($leaf.Success) {
            $fingerprint = Get-NormalizedFingerprint $leaf.Groups[1].Value
            if ($fingerprint) { $keystoreFingerprints += $fingerprint }
          }
        }
        $keystoreFingerprints = @($keystoreFingerprints | Sort-Object -Unique)
        if ($keystoreFingerprints -contains $debugCertificateSha256) {
          Write-Result 'FAIL' 'this keystore holds the ANDROID DEBUG certificate. It is never the upload key'
        } elseif ($uploadApproved.Count -eq 0) {
          Write-Result 'INFO' ("no approved upload fingerprint is recorded yet. If the certificate above is the one Play " +
            "accepted, copy its SHA-256 into upload.sha256 in $certificatesFile and commit that change")
        } elseif (@($keystoreFingerprints | Where-Object { $uploadApproved -notcontains $_ }).Count -gt 0) {
          Write-Result 'FAIL' ("this keystore does not hold the approved upload certificate. Expected: " + ($uploadApproved -join ', '))
        } else {
          Write-Result 'PASS' 'this keystore holds the approved upload certificate'
        }
      }
    }
  }

  Write-Host ''
  if ($script:failures -eq 0) {
    Write-Host 'All checks passed.' -ForegroundColor Green
  } else {
    Write-Host "$script:failures check(s) FAILED." -ForegroundColor Red
  }
  Write-Host ''
} finally {
  Pop-Location
}
if ($script:failures -eq 0) { exit 0 } else { exit 1 }
