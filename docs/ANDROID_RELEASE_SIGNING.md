# Android release signing (Broker Wallet)

Owns one topic: **what signs an Android artifact of this application, and what must be registered elsewhere for a
signed build to work.** The company-wide rules that outlive this app are in `docs/NMO_DIGITAL_SIGNING_STANDARD.md`.
Which `--dart-define` each sign-in method needs stays in `docs/AUTH_BUILD_CONFIGURATION.md`; Google sign-in design and
acceptance stay in `docs/GOOGLE_SIGN_IN_ANDROID.md`.

Application: Broker Wallet. Package: `com.nmodigital.brokerwallet`. Play Console: a **draft** app under the official
NMO DIGITAL organization developer account. Play App Signing is **enabled**, with Google-generated keys under
quantum-ready hybrid signing.

Status, 2026-12-09: **CODE + LOCAL_TESTED.** The repository side of signing is in place and validated by static checks.
No credential was created, no keystore was opened, nothing was built, uploaded, installed or changed in any console.
There is still **no upload key and no release-signed artifact**, so no store build exists.

## 1. What signs what today

| Build | Certificate | Uploadable |
|---|---|---|
| debug, profile (`flutter run`, VS Code configurations) | the workstation debug key | no, by nature |
| production-acceptance APK (`tool/build_android_production_apk.ps1`, a **debug** build against production) | the workstation debug key, deliberately | no |
| store release APK / AAB (`-Mode store`) | the upload key from `android/key.properties` | yes, once Play accepts that upload certificate |
| what users install from Play | the Google-held **Play App Signing** keys, not any key of ours | — |

The debug certificate of this workstation (`%USERPROFILE%\.android\debug.keystore`, alias `androiddebugkey`, valid
2023-10-10 to 2053-10-02, RSA 2048, SHA1withRSA):

- SHA-1 `23:EE:CE:98:0F:47:3D:D1:72:A4:D1:E0:D7:ED:F6:3E:78:A4:EF:31`
- SHA-256 `6D:CF:85:2D:E4:90:E4:90:E3:72:37:E9:D7:E3:78:85:BD:8E:5B:C4:82:A8:3D:3A:34:B9:39:28:9E:F3:9F:61`

Every APK this project has produced so far carries it, including the release APK of 2026-12-08 and the artifacts in
`%USERPROFILE%\BrokerWallet-Artifacts\`. It is the only Android certificate that has a Google OAuth client, which is
why the acceptance build class keeps it.

## 2. The fail-closed Gradle gate (changed 2026-12-09)

`android/app/build.gradle` used to fall back to `signingConfigs.debug` whenever `android/key.properties` was missing,
with only a printed warning. That is how both earlier "release APK" builds ended up debug-key signed and not
uploadable (`docs/INTEGRATION_01F_2026-11-28.md`, `docs/ANDROID_AGP_UPGRADE.md`). The fallback is gone.

How it behaves now:

1. `android/key.properties` is read if it exists. The release signing configuration is **created only when it is
   complete**: `storeFile`, `storePassword`, `keyAlias`, `keyPassword` all present and non-empty, and the file that
   `storeFile` names really exists. A half-configured signing config would fail deep inside packaging instead of at the
   gate.
2. `gradle.taskGraph.whenReady` inspects the real task graph. If it holds an `assemble|bundle|package|install`
   **Release** task of this app and the configuration is not usable, the build **fails** with a `GradleException` that
   lists the exact reasons and the steps to fix them. Nothing is signed and no artifact is produced.
3. Debug and profile builds never reach the gate: it keys on release tasks only, so `flutter run` and the
   production-acceptance build class behave exactly as before.
4. If the gate is passed, the release variant is signed with the upload key and the build says so.
5. **A debug keystore offered as the release key is refused.** The Android debug keystore's alias and password are
   published, so anyone could sign an "update" to this app with it. Pointing `key.properties` at it therefore fails
   the same way a missing configuration does. Three markers are checked: a `storeFile` whose file name is
   `debug.keystore`, a `keyAlias` of `androiddebugkey`, and the published default password `android` in either
   password field. That covers the realistic mistake before anything is signed; the authoritative check stays the
   certificate of the finished artifact, which `tool/verify_android_signing.ps1` reads and the store build script runs
   automatically.
6. **There is no override.** An earlier revision of this work had one diagnostic switch,
   `-Pbw.releaseWithDebugKey=true`, for a local compile check of the release variant. It was **removed on 2026-12-09**
   at the owner's review: a second signing path is a second way to ship a debug-signed release, and nothing needed it
   — debug and profile builds already compile and run the whole app without the upload key, and the
   production-acceptance class is a debug build by design. No property, environment variable, system property or
   `gradle.properties` entry can now select the signing key; a guard test and the verifier both fail if one is
   reintroduced. The worst case is an *unsigned* artifact, which every installer and Play reject, rather than a
   debug-signed one, which a phone accepts and which looks like a release.

Passwords are read raw (a password may end in a space); only the path and the alias are trimmed. No message ever
prints a value: it names the missing entry, so a build log can be shared.

Every point above was run against the real Gradle task graph, including the AAB path; the results are in §10.1.

## 2a. What proves an artifact is signed with the right key (added 2026-12-09)

The Gradle gate is a cheap, early refusal. It reads a configuration, so everything it can judge is a *name*: a file
called `debug.keystore`, an alias called `androiddebugkey`, the published password `android`. All three are chosen by
whoever made the keystore. **Rename the file, regenerate the key inside it with a different alias and password, and
the gate has nothing left to object to.** That is not a hole to be plugged with more name checks; it is the limit of
checking a configuration at all.

So store-readiness is decided after the fact, on the artifact, by **fingerprint equality**:

- `android/signing_certificates.properties` is **tracked in Git** and holds the approved fingerprints —
  `upload.sha256` for the NMO DIGITAL upload certificate, `play.sha256` for the Google-managed app signing
  certificates. A fingerprint is public (it is registered in Google Cloud, Play and Asset Links, and printed by anyone
  who inspects a published artifact), so tracking it costs nothing and buys a reviewable diff whenever the definition
  of "approved" changes. No password, keystore or private key belongs in that file, and the verifier fails if one
  appears.
- `tool/verify_android_signing.ps1 -Artifact <apk|aab>` reads the certificate that actually signed the artifact and
  **compares it to the approved fingerprint**. A renamed or regenerated debug keystore, or any other unapproved key,
  fails on that comparison — the name it carries is never consulted.
- **An unconfigured approved fingerprint is a FAIL, not a pass.** While `upload.sha256` is empty the verifier refuses
  to call any artifact store-ready and says what to record. `tool/build_android_production_apk.ps1 -Mode store` fails
  with it, so no artifact can be announced as uploadable on the strength of "it is at least not debug-signed", which
  is what the earlier wording did.
- **The debug certificate can never be declared approved.** Writing its fingerprint into `upload.sha256` or
  `play.sha256` is itself refused, so the one route by which a reconfigured debug keystore could have been blessed is
  closed too.
- `-PlayDistributed` compares against `play.sha256` instead, for an artifact downloaded from Google Play, which Play
  signs with its own key and never with the upload key.
- Only the **signer's own certificate** is compared, never the issuing chain. `keytool` prints the signer's
  certificate first and then the CA and timestamp certificates; counting those as signers rejects a correctly signed
  artifact. This was a real defect in the first version of the comparison, found by running it (§10.2).

The chain of trust is therefore: the gate stops the obvious mistake before a build; the fingerprint comparison decides
identity after it; and `tool/verify_android_signing.ps1 -PrintUploadFingerprints` confirms that the keystore which
*will* sign the next build holds exactly the approved certificate, before a build is even started.

## 3. `android/key.properties` and the secure signing directory

`android/key.properties.example` is the tracked template, placeholders only. Copy it to `android/key.properties` and
fill it in. Use an **absolute** path with forward slashes: a relative `storeFile` is resolved against `android/app`,
which is easy to get wrong, and the gate resolves it exactly as the signing configuration does so the two can never
disagree.

Git protection, verified by `tool/verify_android_signing.ps1`:

- `key.properties` (bare pattern, so a copy at **any** depth), `*.jks`, `*.keystore` in `.gitignore`; `*.p8`, `*.pem`,
  `*.p12`, `AuthKey_*` already were.
- A gap found and closed on 2026-12-09: the root `.gitignore` only had `android/key.properties`, and the Flutter
  template's `android/.gitignore` governs paths under `android/` only, so a `key.properties` at the repository root was
  **not** ignored. It is now.
- `android/key.properties.example` is deliberately **not** ignored, and a check fails if an over-broad rule ever hides
  it.
- Nothing matching a keystore, `key.properties` or a private key is tracked, and none was ever committed on any branch
  (`git log --all --diff-filter=A`).

The keystore itself never goes in the repository, in Downloads, on the Desktop, in a cloud-synced folder or in a
temporary folder. `tool/create_upload_keystore.ps1` refuses all of those.

## 4. The upload key

**First, settle a question this session could not answer: is an upload certificate already registered?** Play Console
shows it under *Play App Signing* → *Upload key certificate* (the Console labels this area *App integrity* or
*Protected with Play* → *Manage Play app signing*, depending on the navigation version).

- **No upload certificate registered** → create a new one (below) and register it. This is the expected case for a
  draft app that has never had an upload.
- **One is already registered** → do not create a key yet. Compare its SHA-1 with the old
  `upload-keystore.jks` of 2026-09-19 in `Downloads\Broker Wallet App Doc\important files\` (read-only:
  `keytool -list -v -keystore <path>`, which asks for its password). If they match and the password is known, that file
  **is** the upload key: move it into the secure signing directory and keep it. If they do not match, or the password
  is unknown, a new key needs an **upload key reset** request in Play Console, with the new certificate as PEM.

That old file was found, kept and never opened by an agent. Its fingerprint, password and provenance are unknown, and
it sat unprotected in Downloads, so the recommendation is a **new** dedicated key unless the comparison above shows it
is already the registered one.

Creation, when the owner decides (the owner runs it; it is the one step that makes a credential):

```powershell
pwsh -File tool/create_upload_keystore.ps1 -WhatIf
```

```powershell
pwsh -File tool/create_upload_keystore.ps1
```

The script: finds `keytool`; refuses the repository, Downloads, Desktop, OneDrive/Dropbox/Drive and temp folders;
refuses to overwrite or open an existing keystore; creates PKCS12 / RSA 4096 / SHA256withRSA, alias `upload`, 30 years
(Play requires validity past 22 October 2033 and recommends 25 years or more, and an expired upload key can only be
replaced by a reset); identity `CN=NMO DIGITAL Broker Wallet Upload, OU=Mobile Engineering, O=NMO DIGITAL, L=Dubai,
ST=Dubai, C=AE`; exports the **public** certificate as PEM for Play; prints and saves the SHA-1 and SHA-256; then
prints the backup and configuration steps.

It has **no password parameter**: `keytool` prompts on the console, so no password reaches a command line, a process
list, a shell history, a transcript or this chat. A guard test fails if `-storepass`, `-keypass` or a password variable
is ever added.

Backup, immediately after creation: the password in the company password manager with two authorized people; an
encrypted offline copy of the keystore on removable media; nothing in Git, email, chat, Downloads or a cloud folder.
Losing the upload key costs a reset request; losing a *self-managed app signing key* would cost the app, which is why
Google's generated app signing key is kept.

## 5. Certificate inventory

Five certificates matter for this application. **Three of them are Google's** and are never in our hands.

| # | Certificate | Who holds the private key | What it signs | Needed for |
|---|---|---|---|---|
| 1 | Workstation **debug** | this PC, `~/.android/debug.keystore` | debug, profile and production-acceptance builds | its own Android OAuth client (exists) |
| 2 | **Upload** | NMO DIGITAL, offline | the AAB/APK we upload, and locally installed release builds | Play upload verification; an Android OAuth client only for locally signed release builds |
| 3 | Play **classical** (Android 16 and lower) | Google | what users on Android ≤16 install | Android OAuth client; Maps; Asset Links |
| 4 | Play **hybrid classical** (Android 17+, RSA 4096) | Google | what users on Android 17+ install | Android OAuth client; Maps; Asset Links |
| 5 | Play **post-quantum** ML-DSA-65 (Android 17+) | Google | the PQC signature block on Android 17+ | registration where accepted (see the open question) |

Per Google's Play App Signing documentation, a new app auto-enrolled in quantum-ready hybrid signing gets **three
distinct keys**: a classical RSA 4096 key and an ML-DSA-65 key that together form the hybrid signature for Android 17+
(APK signature scheme v3.2), plus a separate classical key for signature blocks recognised on Android 16 and lower.
The documentation says to copy the fingerprints for all three and register each with your API providers, and to
register the Google-held app signing fingerprints, "not just your local upload key". It does not say which fingerprint
type belongs to which key, and it does not mention a "previous" certificate; whatever the Console labels, read each
certificate card on its own.

### 5.1 Fingerprints read from Play Console by the owner (2026-12-09)

Public information. **Reported by the owner; not read, verified or paired by an agent.** Recorded here as two
unordered sets, because a SHA-1 and a SHA-256 of the same certificate cannot be derived from one another, and nothing
in the values themselves says which key is the classical, the hybrid classical or the PQC one.

SHA-1:

```
11:61:B7:71:32:53:2E:38:75:3F:1C:56:A6:F6:48:5D:61:0F:04:80
88:A7:98:07:EC:BE:1B:9B:15:8D:DA:56:A5:28:71:A3:CB:45:B7:DE
A2:D0:EA:20:85:21:D1:AD:EB:EE:37:7A:85:79:98:22:A9:48:7C:9A
```

SHA-256:

```
41:53:42:22:05:7A:73:25:60:A7:0D:79:9D:0E:B4:0B:F1:60:D3:1D:AF:81:92:87:B2:31:FD:E1:78:0C:7F:85
8F:83:76:BE:45:74:D7:A6:DE:90:E9:AE:26:66:06:F6:DC:99:8B:34:B8:03:A7:22:66:D0:25:65:2F:70:3B:88
8F:ED:B4:7B:4D:D1:33:19:AF:81:F7:C6:1B:9A:CA:79:38:2E:88:BD:A5:E3:AF:15:A1:D5:7D:E7:8B:67:BC:B7
```

Checks that were possible without the Console: all three SHA-1 values are well-formed 20-octet hex, all three SHA-256
values are well-formed 32-octet hex, there are no duplicates, and **none of them is the debug certificate** of
section 1. Nothing else about them can be established from here.

**Owner action to complete this table:** in Play Console, open each app signing certificate in turn and copy its
SHA-1 **and** SHA-256 together with the label the Console gives it (classical / hybrid / post-quantum / previous, and
the Android versions it serves). Then fill in the three rows below in this document. Until that is done, treat the
pairing as unknown and never assume it.

| Play certificate, as the Console labels it | Serves | SHA-1 | SHA-256 |
|---|---|---|---|
| (to be filled by the owner) | | | |
| (to be filled by the owner) | | | |
| (to be filled by the owner) | | | |

## 6. Where each fingerprint has to be registered

### 6.1 Android OAuth clients (Google Cloud project `broker-wallet`, number 285578142613)

An Android OAuth client is `package name + SHA-1`. Google sign-in fails in a build whose signing certificate has no
client, so the certificate that signs **what the user actually installs** is the one that matters.

| Client | SHA-1 | Status | When |
|---|---|---|---|
| debug | `23:EE:…:EF:31` | exists | — |
| `Broker Wallet Android - Play Signing 01` | `11:61:B7:71:…:0F:04:80` | **created 2026-12-09, accepted by Google Cloud** | done |
| `Broker Wallet Android - Play Signing 02` | `88:A7:98:07:…:45:B7:DE` | **created 2026-12-09, accepted by Google Cloud** | done |
| `Broker Wallet Android - Play Signing 03` | `A2:D0:EA:20:…:48:7C:9A` | **created 2026-12-09, accepted by Google Cloud** | done |
| upload | from the new key | to create | with the first locally signed release build |

The production project now holds **six** OAuth clients: Web, iOS, Android debug, and these three. Google Cloud
accepted all three Android clients, which also answers the open question of section 5 in one direction: the SHA-1 of
each Play certificate, post-quantum one included, was accepted at **registration**. What is still unproven is
**runtime** authentication: only a Play-distributed build can show whether Google sign-in succeeds for the
certificate that actually signed the installed copy. Test it on an Android 16-or-lower device and an Android
17-or-higher device, because Play serves them differently signed copies.

The upload client, when its key exists: APIs & Services → Credentials → Create credentials → OAuth client ID →
Android, package `com.nmodigital.brokerwallet`, SHA-1 of the upload certificate. It is needed only for a release build
installed **locally**; installs from Play use the three above. The **Web** client (`285578142613-qal5…`, the
`serverClientId` and the audience Supabase accepts) and the **iOS** client (`285578142613-gm518…`) are untouched by
all of this and must be kept, as must Supabase's Google "Client IDs" list (Web first, then iOS).

The **Web** client (`285578142613-qal5…`, the `serverClientId` and the audience Supabase accepts) and the **iOS**
client (`285578142613-gm518…`) are unchanged by all of this and must be kept. Supabase's Google "Client IDs" list
(Web then iOS) does not change either: Android sends an ID token issued to the Web client, whatever certificate signed
the app.

### 6.2 Google Maps

`AndroidManifest.xml` carries `com.google.android.geo.API_KEY` with a **hardcoded** key, identical to the one in
`ios/Runner/AppDelegate.swift`. If that key is restricted by *Android apps* (package name + SHA-1), every certificate
above needs an entry or the map stays blank in that build — a failure that looks like a map bug, and one that appears
only after a Play install. The investigation of 2026-12-09 found more than a restriction question: the key is not in
the production project `broker-wallet`, Maps SDKs are not enabled there, and billing is closed — so another Google
Cloud project serves the maps, and **which one is unverified**; it is not assumed to be external. Full findings, the
required restrictions per certificate and the key-separation plan: **`docs/GOOGLE_MAPS_KEYS.md`**. Maps remediation is
its own future task, pending corporate billing, and must end with independent, restricted keys per platform and
environment under NMO DIGITAL ownership.

### 6.3 Firebase

**No SHA fingerprint is required for anything Firebase does in this app**, and none should be added.

Verified from source on 2026-12-09, and **true since the cleanup of the same day**: the Firebase packages are
`firebase_core` and `firebase_messaging`, and nothing else. There is **no** `firebase_auth` package and no
`FirebaseAuth` reference anywhere — Supabase remains the only authentication authority.

The first reading of this section said Firebase was *not* exclusively FCM, because `cloud_firestore` was still
imported by five files — the four Toolkit usage gates and `legacy_quota_store.dart`. That legacy quota code, the
`cloud_firestore` package, `firebase-firestore` in `android/app/build.gradle`, and the whole obsolete Firebase backend
(`firebase.json`, four rules files, `firestore.indexes.json`, `storage.rules`, `functions/`) were removed on
2026-12-09: `docs/FIRESTORE_SECURITY_FINDING.md` and `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`.
`android/app/build.gradle` now carries `firebase-bom` 34.4.0 for the messaging plugin's transitive versions, plus
`play-services-auth`, and no Firebase artifact beyond push.

A signing certificate SHA matters to Firebase only for Firebase Authentication's Google and phone providers, App Check
with Play Integrity, and Dynamic Links / App Invites. None of those is in use: `google-services.json` for
`com.nmodigital.brokerwallet` has **no** `oauth_client` entry and no `certificate_hash`, and its only `services` entry
is the default `appinvite_service`, which no code touches (there is no `firebase_dynamic_links` package). FCM and
Firebase Installations authenticate by the Firebase API key and the registration token. The Spark plan covers the
current use. Leave `google-services.json`, `GoogleService-Info.plist`, the two registered Firebase apps and the
billing plan alone.

### 6.4 Digital Asset Links (Android App Links)

Only when App Links are turned on — today the app uses the `brokerwallet://` custom scheme, and App Links are an open
store gate in `docs/CURRENT_CHECKPOINT.md`. When they are, `https://<domain>/.well-known/assetlinks.json` must list
the **SHA-256** of the certificates that sign installed copies, in the `sha256_cert_fingerprints` array of a target
with `"namespace": "android_app"` and `"package_name": "com.nmodigital.brokerwallet"`. List all three Play SHA-256
values (and the upload one while locally signed builds are tested), or links open in the browser instead of the app on
the devices whose copy was signed with a missing key.

## 7. The OAuth consent screen is not the limit it was recorded as

`docs/GOOGLE_SIGN_IN_ANDROID.md` says the Google OAuth app is in **Testing**, so "only listed test users can sign
in". That is the general rule, but Google's Audience documentation grants an exception, and this application qualifies.

Verified from source on 2026-12-09: no Google code path requests any scope. `PluginGoogleIdTokenSource` calls
`google.authenticate()` with no `scopeHint`, there is no `requestScopes` anywhere in `lib/`, and the only `scopes:`
arguments in the project belong to Sign in with Apple (`AppleIDAuthorizationScopes`, Apple's own). So Google is asked
for the default basic set only: `openid`, `userinfo.email`, `userinfo.profile`.

Google's documented exception: an app requesting only name, email address and user profile does **not** need its users
on the test-user list, shows no unverified-app warning, and its authorizations do **not** expire after seven days. "If
your app requests any other OAuth scopes, then this exception does not apply." Separately, Google verification is
required for a published external app that wants a **logo or display name** shown on the consent screen; sensitive and
restricted scopes, which this app does not use, cannot be used in production without review.

Consequences for release planning:

- The Testing status is **not** the release blocker it was taken for, as long as the scope set stays basic.
- Adding any further scope later re-imposes the test-user limit and the 7-day expiry, and may require review. Treat a
  new Google scope as a release-affecting decision.
- Decide separately whether to publish and whether the consent screen shows a logo or display name, since that is what
  pulls in brand verification.

This paragraph corrects the parenthetical in `docs/GOOGLE_SIGN_IN_ANDROID.md`; that document's design and acceptance
records are unchanged.

## 7a. External console state (owner-confirmed, 2026-12-09)

Reported by the owner from the consoles; no agent read any console. Public configuration facts only.

**Google Cloud.** Organization `nmodigital-org`, structured Organization → Products → Broker Wallet → Broker Wallet
Production, production project ID `broker-wallet` (number 285578142613). Organization and project IAM reviewed.
`nmodigital@gmail.com` holds the project Owner role. **The corporate billing account is closed**; verification
documents are with Google Support and billing is pending. Billing must not block unrelated development — it blocks
only the Maps work of `docs/GOOGLE_MAPS_KEYS.md`, which needs an enabled billing account.

**Google OAuth.** Branding saved, application logo uploaded, homepage `https://brokerwallet.ae/`, privacy policy
`https://brokerwallet.ae/en/privacy`, terms `https://brokerwallet.ae/en/terms` — both pages published but **not the
final approved versions**. Scopes: `openid`, `email`, `profile`, which is exactly what the source requests (§7).
Publishing status stays **Testing**, which for these scopes does not limit sign-in. Final brand verification is
pending; uploading a logo and a display name is what makes brand verification apply, so expect it to be required
before publishing. The iOS, Android debug and Supabase Web clients are preserved, and the three Play clients were
added (§6.1): **six OAuth clients** in the production project.

**Google Search Console.** `nmodigital.com` registered; `brokerwallet.ae` registered and ownership **verified**.
`info@nmodigital.com` is the verified owner, `nmodigital@gmail.com` a delegated owner. Domain ownership is what
Digital Asset Links (§6.4) and brand verification both rest on, so this unblocks App Links work when it starts.

**Google Play Console.** Official NMO Digital organization developer account, owner `info@nmodigital.com`, corporate
website and contact details verified. Broker Wallet app record created for `com.nmodigital.brokerwallet`.
Distribution model: free download with paid in-app subscriptions — which ties the release to the subscription backend
that is **not** applied to production, the same dependency that keeps `BW_PUBLIC_RELEASE` unusable (§1 of
`docs/AUTH_BUILD_CONFIGURATION.md`). Play App Signing enabled, quantum-ready hybrid signing displayed, all six public
fingerprints collected (§5.1). **No AAB knowingly uploaded, no internal or public release distributed, and upload key
registration remains unverified.** All Google-managed signing keys are preserved.

**Firebase** (owner-confirmed, project `broker-wallet`). The Android and iOS registrations both carry
`com.nmodigital.brokerwallet`, matching the application id this branch set. **Cloud Messaging API V1 is enabled and
the legacy Cloud Messaging API is disabled** — the right way round, and what the Edge Function's FCM v1 sender needs.
Development **and** production APNs authentication keys are registered, so iOS notifications have both environments
covered. The Firebase Admin SDK service account is enabled, and the **service account key inventory is under review
by the owner** — a key of that account can send notifications as the project and read Firestore past the client
rules, so any key file outside the company password manager is a finding of its own, tracked with §8. Spark plan.
None of this needs a signing certificate SHA (§6.3); none of it was changed.

## 8. Security findings outside the repository

`C:\Users\xr343\Downloads\Broker Wallet App Doc\important files\` holds, by file name, the old upload keystore and
several plaintext credential notes: a staging R2 API token, a staging test key, and a two-factor recovery code.
**No agent opened or read any of them**, and nothing was moved, deleted, rotated or revoked. The folder is a user
Downloads folder: not access-controlled, routinely synced or cleaned, and the first place an infostealer looks.

Remediation plan, each step the owner's own decision and none of it part of this task:

1. Move each secret into the company password manager as its own entry, then delete the plaintext file (secure delete,
   and empty the Recycle Bin).
2. Move the old keystore to the secure signing directory before deciding its fate, whatever section 4 concludes.
3. Treat the staging R2 token, the staging test key and the recovery code as **exposed**: rotation is already a planned
   step for `STAGING_TEST_KEY` in `docs/ACCOUNT_DELETION_02D.md` section 8f. Rotating a Cloudflare token or a 2FA
   recovery code is a hosted change and needs its own approval.
4. Keep `Downloads\Broker Wallet — Production Database Backup` out of scope here; the backup runbook owns it.
5. Nothing in that folder belongs in a chat with an assistant, a commit, or an email.

Also noted, harmless: `android/hs_err_pid32696.log` and `android/replay_pid32696.log` are JVM crash dumps from a past
Gradle run. They are git-ignored (`*.log`) and can be deleted whenever the owner wants.

## 9. Migrating the Samsung installation (plan only, nothing done)

The phone runs a **debug-signed** build. A Play-signed build and an upload-key-signed build each carry a different
certificate, and Android refuses to replace an app with a differently signed one
(`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). There is no re-signing trick: the only path is uninstall then install, and
uninstall deletes the app's private data. A Google cloud backup does not save it either, both because much of it is
deliberately excluded (`android/app/src/main/res/xml/data_extraction_rules.xml`, `backup_rules.xml`) and because the
Android Keystore keys that decrypt the rest are never backed up or transferred.

**So: do not uninstall the Samsung app, and do not install a Play or release build on it, until the checklist below is
done.** First Play-signed testing happens on a **different device or an emulator with Google Play**, never on this
phone. A plain AVD without the Play Store cannot install from an internal-testing track.

What the uninstall would destroy, and whether it comes back:

| Local data | Backed up? | After a reinstall and sign-in |
|---|---|---|
| Supabase session (`flutter_secure_storage`, default namespace) | file yes, its Keystore key no | **gone**: the user signs in again |
| Unsaved form drafts (`SecureFormDraftStorage`, same storage) | same | **gone, unrecoverable** |
| Encrypted offline lists (`app_flutter/offline_lists`) | excluded | refilled from the server |
| Offer media originals (`app_flutter/offer_media`) | excluded | re-downloaded from R2 **if already uploaded**; anything pending is **lost** |
| Offer media upload queue (`offer_media_uploads.hive`) | excluded | **lost**: a queued upload never happens |
| Quotation PDFs (`app_flutter/quotation_pdfs`) | excluded | re-downloaded from R2 for an authorized session |
| Toolkit output: `scanner`, `combine_pdfs`, `image_to_pdf`, `signature_pdfs` | excluded | only what reached the cloud-documents server; local-only files are **lost** |
| Media identity map and caches (`url_mapping`, `local_media`, `libCachedImageData.db`, `bwPrivateMedia.db`, `profile_media`) | excluded | rebuilt on demand |
| Offline pass and its charge journal (`bw_offline_pass*`, `files/offline_pass`) | excluded | reset |
| Android Keystore keys | never | regenerated; old ciphertext is unreadable |

Order of work, each step the owner's:

1. **Register the Play OAuth clients first** (section 6.1). A Play build whose certificate has no OAuth client cannot
   complete Google sign-in — and if the test account is Google-only, the phone cannot get back in at all.
2. Build and test the Play-signed copy on another device or a Play-enabled emulator. Confirm sign-in for each method
   in use, media, Toolkit documents and quotation PDFs.
3. Only then, on the Samsung: go online and let every pending upload finish; share or export anything that exists
   only on the phone (Toolkit documents, Offer media that never uploaded, open drafts); finish or discard open forms;
   confirm which sign-in method the account uses and that it is reachable (for a phone account, that the number is the
   allowlisted one).
4. Record what is installed before touching it (`adb shell dumpsys package com.nmodigital.brokerwallet`), and keep the
   current APK copy as the rollback — it is a rollback of the *app*, not of its data.
5. Uninstall, install from the internal-testing track, sign in, and verify the same list as step 2.
6. Expect Single Active Device to end other sessions when the phone signs in again; that is normal.

While the phone keeps the debug-signed build, the only safe install remains
`adb -s <serial> install -r --user 0 <apk>`, never `flutter install` or `flutter run`.

## 10. Verification performed (2026-12-09, no artifact built)

Two different kinds of evidence are separated below, because they are not worth the same. **Runtime** means a tool
was executed and its exit code and output are quoted. **Static** means a file was read or parsed and never run.

### 10.1 Runtime validation — the Gradle task graph

Each scenario ran the real Gradle build with `--dry-run`. Gradle configures every project and builds the full task
graph, which is exactly when `gradle.taskGraph.whenReady` fires, so the gate is reached and judged — and then nothing
executes: no compile, no packaging, no signing, no install. The temporary `android/key.properties` needed by B and C
held placeholders and the *published* Android debug password, never a real credential, and was deleted in a `finally`
block; `git status -- android/` afterwards showed no `key.properties`.

| Scenario | Task | Result | Time |
|---|---|---|---|
| A | `:app:assembleRelease`, no `android/key.properties` | **FAILED** at `build.gradle` line 173 — "release signing is not usable", reason `android/key.properties does not exist`; exit 1 | 3m 09s |
| B | `:app:assembleRelease`, `storeFile` names a keystore that does not exist | **FAILED** at the gate; exit 1 | 45s |
| C | `:app:assembleRelease`, the Android debug keystore offered as the release key | **FAILED** at the gate, listing all three refusals: the `debug.keystore` file name, the `androiddebugkey` alias, and the published debug password; exit 1 | 33s |
| E | `:app:bundleRelease` (the **AAB** path), no `android/key.properties` | **FAILED** at the gate; exit 1 | 1m 06s |
| F | `:app:installRelease` | the task **does not exist**: `task 'installRelease' not found in project ':app'. Some candidates are: 'uninstallRelease'`. With no release signing config, AGP registers no release install task at all, so there is no install route to a debug-signed release. The gate's `installRelease` pattern covers the case where signing *is* configured | 30s |
| D | `:app:assembleDebug`, no signing configuration | **SUCCEEDED**, the gate stayed silent; exit 0 | — |
| G | `:app:assembleProfile`, no signing configuration | **SUCCEEDED**, the gate stayed silent; exit 0 | 1m 01s |

A, B, C, E prove the APK and the AAB store paths both fail closed. D and G prove the daily debug and
production-acceptance workflows are untouched.

### 10.2 Runtime validation — Flutter, the verifier and Git

- **`flutter analyze`: 67 issues, every one of them `info`** — 61 `deprecated_member_use` and 6 `unnecessary_import`,
  spread over pre-existing `lib/` and `test/` files. **No error and no warning**, and not one issue in any file this
  task touched. The command's exit code is 1 only because `flutter analyze` fails on informational issues too.
- **`flutter test test/android`: 13 tests pass** (11 before §2a was added; the two new ones cover the approved-
  fingerprint rule and the certificate file). On the first run one assertion of mine failed: it required the word
  `environment` to be absent from `build.gradle`, and the build file's own comment says in prose that no environment
  variable can choose the key. The test now strips `//` and `/* */` comments before judging, which also strengthens
  it — the presence checks now prove the refusals exist in code, not in a comment.
- **Regression suites: `flutter test` on the seven source/config guard suites — 192 tests pass; `flutter test
  test/auth` — 829 tests pass.** Nothing on this branch broke authentication.
- **`tool/verify_android_signing.ps1`: 15 checks pass, 3 informational, none failed, exit 0.** It had earlier found
  the root-`.gitignore` gap of section 3, which was fixed and re-verified.
- **The identity comparison of §2a was exercised on real certificates**, by temporarily editing only the public
  fingerprints in `android/signing_certificates.properties` (backed up and restored byte-identical each time; nothing
  was built, signed or generated):

  | Run | Situation | Result |
  |---|---|---|
  | R1 | `upload.sha256` empty, the existing debug-signed `app-release.apk` | **2 FAILs**: the debug certificate, and "the approved … fingerprint is not configured, so this artifact CANNOT be reported as store-ready"; exit 1 |
  | R2 | `upload.sha256` set to a real fingerprint that did **not** sign the artifact | **FAIL**: "signed with a certificate that is NOT the approved NMO DIGITAL upload certificate", both fingerprints printed; exit 1. This is also the renamed/regenerated-keystore case — the comparison never looks at a name |
  | R3 | the **debug** certificate written into `upload.sha256` | **FAIL** at the file: "upload.sha256 names the ANDROID DEBUG certificate. The debug key is never approved for anything", the value is discarded, and the artifact then falls to the "not configured" FAIL; exit 1 |
  | R4 | `-PlayDistributed`, same artifact | **FAIL**: not one of the three Google-managed certificates, all three expected values printed; exit 1 |
  | R5 | the approved fingerprint **equal** to the real signer of an already-signed archive on this machine (a Bouncy Castle jar from the Gradle cache, used only to drive the comparison) | **PASS**: "signed with the approved … certificate and matches the approved fingerprint"; exit 0 |

  R5 is what found the chain defect of §2a: `keytool` printed five certificates for that archive — the signer plus the
  issuing CA, the timestamp authority and the root — and the first version of the comparison read all five as signers
  and failed a correctly signed file. Fixed to take the signer's own certificate only, then R5 passed.
- **Git ignore rules were executed, not read:** `git check-ignore --no-index` for five credential paths,
  `git ls-files` for tracked credentials, and `git log --all --diff-filter=A` for credentials ever added on any
  branch — all inside the verifier run above. `git diff --check` is clean.
- **`dart format --output=none --set-exit-if-changed --language-version=3.5`** on the new test: clean.

### 10.3 Static validation — files read or parsed, never run

- **Gradle parse:** `android/app/build.gradle`, `android/build.gradle`, `android/settings.gradle` parse clean
  (Groovy 3.0.25 from the project's own Gradle 8.14.5 distribution, `Phases.CONVERSION` — AST only, nothing resolved).
- **PowerShell parse:** all three `tool/*.ps1` scripts parse clean
  (`[System.Management.Automation.Language.Parser]::ParseFile`).
- **The guard tests themselves are static evidence.** They read configuration and script files, so they prove how the
  build is *configured*; the Gradle runs in 10.1 are what prove how it *behaves*.
- **`tool/create_upload_keystore.ps1` has never been executed** — not even with `-WhatIf`. Its safety rules (refusing
  a target inside the repository, in Downloads, Desktop or a sync folder, or an existing keystore) are reviewed source
  only, and will first be exercised when the owner creates the key.

### 10.4 Not done, by instruction

No store APK or AAB, no signing credential generated, no `adb`, nothing installed or uninstalled on the Samsung
device, no upload to Google Play, no change to Supabase, Google Cloud, Firebase, Cloudflare or any hosted setting,
and no commit or push.

## 11. Owner actions, in order

Done already (2026-12-09, §7a): the Google Cloud organization and project, OAuth branding and scopes, Search Console
domain verification, the Play app record with Play App Signing, the collection of all six fingerprints, and **the
three Android OAuth clients for the Play certificates**. Do not repeat those.

1. Approve committing this work on `chore/auth-build-configuration` (nothing is committed yet).
2. Move the plaintext credentials out of Downloads (§8).
3. In Play Console, settle the two readings that are still open: whether an **upload key certificate** is registered
   (§4), and each app signing certificate's label with its SHA-1 **and** SHA-256 together, to fill in the table in
   §5.1.
4. Decide the upload key: new (recommended) or the old `upload-keystore.jks` if it proves to be the registered one.
5. Create it with `tool/create_upload_keystore.ps1`, back it up, then **record its SHA-256 as `upload.sha256` in
   `android/signing_certificates.properties` and commit that one line** (until then nothing can be reported as
   store-ready, §2a), write `android/key.properties`, and run
   `pwsh -File tool/verify_android_signing.ps1 -PrintUploadFingerprints` to confirm the keystore holds exactly that
   certificate.
6. Create the Android OAuth client for the **upload** certificate's SHA-1 (§6.1). The three Play clients already
   exist.
7. Build the store artifact: `pwsh -File tool/build_android_production_apk.ps1 -Mode store -AppBundle`. It verifies
   its own artifact's certificate and refuses to call it uploadable if the debug key signed it.
8. Upload to an internal-testing track, then follow the Samsung order in §9. On that build, verify Google sign-in on
   an Android ≤16 device and an Android 17+ device: that is the only way to prove the Play certificates work at
   runtime (§6.1).

Separate task, blocked on billing: the Maps key separation of `docs/GOOGLE_MAPS_KEYS.md`. The one item in it that
touches this document is that the Android Maps key's restriction must list the three Play SHA-1 values before the
first Play install, or maps are blank in every store copy.

Still open before any public release, unchanged by this work: `BW_PUBLIC_RELEASE` and the subscription backend that
Play's "free with paid in-app subscriptions" model depends on, R8, App Links, Data Safety and the in-app
account-deletion declaration, final Google brand verification, the final privacy and terms texts, the store gates in
`docs/CURRENT_CHECKPOINT.md`, and the task 02D production acceptance.
