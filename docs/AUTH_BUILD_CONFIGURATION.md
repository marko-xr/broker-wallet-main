# Authentication build and runtime configuration

Branch `chore/auth-build-configuration`, cut from `feature/auth-account-security` `73ac27e` (2026-12-08).

Status: **CODE only.** This task added configuration and documentation files; it changed no Dart, Gradle, Xcode or
Worker source, created or rotated no credential, and touched nothing hosted. Nothing here was built, installed, run
or device-verified by an agent. The verification statuses of Google, Apple, phone and email sign-in are unchanged and
stay as `docs/CURRENT_CHECKPOINT.md` records them.

This document owns one question: **which build settings each sign-in method needs, and what must be true outside the
repository before that method works.** Each method's design, acceptance history and release blockers stay in its own
document (`docs/GOOGLE_SIGN_IN_ANDROID.md`, `docs/GOOGLE_SIGN_IN_IOS.md`, `docs/GOOGLE_SIGN_IN_WEB.md`,
`docs/APPLE_SIGN_IN_IOS.md`, `docs/PHONE_AUTH_WHATSAPP.md`, `docs/ACCOUNT_DELETION_02D.md`).

## 1. Why the special run commands were needed

Every sign-in method except email/password is a **compile-time constant that defaults to off**
(`lib/src/config/supabase_config.dart`). An ordinary `flutter run` therefore builds an app that offers email and
password only, and the Google, Apple and phone entry points report "not available". That is deliberate: each switch
asserts that the configuration this method needs *outside* the app — an OAuth client, an Apple capability, a hosted
provider, an approved WhatsApp template — is really in place. A build cannot discover that at runtime, so the switch
is the owner's statement that it is true.

What was missing is not a flag but a place to keep the flags: the repository had no committed launch configuration, so
the settings had to be typed on the command line at every run. That is the whole root cause.

| Setting | Default | Effect when it is not set | Secret? |
|---|---|---|---|
| `GOOGLE_WEB_CLIENT_ID` | empty | Android Google sign-in reports "not available" (`google_id_token_source.dart`, `isConfigured`) | No. A public client identifier |
| `GOOGLE_SIGN_IN_IOS` | `false` | iOS Google sign-in reports "not available" | No |
| `GOOGLE_SIGN_IN_WEB` | `false` | The web Google button reports "not available" | No |
| `APPLE_SIGN_IN_IOS` | `false` | The Apple button is not drawn at all | No |
| `PHONE_AUTH_ENABLED` | `false` | The phone tabs say phone sign-in is not available yet | No |
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | the production project | — (the defaults are correct) | No. A publishable key is public by design |
| `R2_UPLOAD_WORKER_URL` | `https://media-api.brokerwallet.ae` | — (the default is production) | No |
| `WORKER_STAGING_KEY` | empty | Only the staging acceptance build needs it | **Yes.** Never on a command line, never in Git; a release build cannot carry it (`r2_config.dart` checks `dart.vm.product`) |
| `BW_PUBLIC_RELEASE` | `false` | See the warning below | No |
| `SUBSCRIPTION_BACKEND` | `false` | Subscription purchases stay off | No |

Two consequences that are easy to miss:

- **`BW_PUBLIC_RELEASE=true` currently makes the app throw at startup.** `main.dart` reads
  `SupabaseConfig.publicReleaseProblem` first and throws a `StateError` unless `SUBSCRIPTION_BACKEND=true`,
  `BW_DEPLOYMENT_ENV=production` and a production `SUPABASE_URL` all hold. The subscription migration is not applied
  to production, so this flag must stay off until that work lands. It is not an authentication problem, but it does
  block "the one true public-release build".
- **Delete Account needs the same flags as sign-in.** `DeleteAccountViewModel.providerProofAvailableHere` asks the
  Google and Apple token sources whether they are configured. In a build without `GOOGLE_WEB_CLIENT_ID` (Android) or
  without `APPLE_SIGN_IN_IOS` (iOS), a Google-only or Apple-only account cannot prove who it is and Delete Account
  reports that the method is unavailable — which looks like a server fault but is a build setting. The task 02D
  **production acceptance build must carry them**.

## 2. The three build classes

Keep these apart. They differ in what signs the binary, which backend it talks to, and what it proves.

| | A. One-click development | B. Production-configured testing | C. Store-ready signed release |
|---|---|---|---|
| Started from | VS Code `.vscode/launch.json` | `tool/build_android_production_apk.ps1` (default), or the Mac commands in §5 | `tool/build_android_production_apk.ps1 -Mode store`, Xcode/`flutter build ipa` |
| Flutter mode | debug (profile and release variants exist) | debug | release |
| Android signing | debug keystore | debug keystore, on purpose | upload/release key from `android/key.properties` |
| Backend | **production** Supabase and Worker | **production** Supabase and Worker | production |
| Install | `flutter run` from VS Code | `adb install -r --user 0` | Play / TestFlight |
| Proves | that the code runs | real production behaviour of a flow | nothing on its own: the store gates are separate |

There is no development backend. Staging and production are one Supabase project, so **every sign-in in class A or B
is a real production sign-in**: use designated disposable accounts only. The only isolated configuration is the
staging *Worker*, which has its own script and its own gate key
(`cloudflare/workers/r2-profile-upload/staging-acceptance/build_android_staging_acceptance_apk.ps1`); nothing in this
document changes it.

## 3. Commands, and A. one-click development

Every switch a build needs lives in one of four committed files under `config/dart_defines/`, read with
`--dart-define-from-file` by the VS Code configurations and by the commands below alike, so a terminal run and a
VS Code run of the same purpose get the same settings. The files hold public switches and the public Google client
identifier only; `test/app/dart_define_profiles_test.dart` keeps secrets, release gates
(`BW_PUBLIC_RELEASE`, `SUBSCRIPTION_BACKEND`), staging/backend overrides and `BW_ACCEPTANCE_ISOLATED` out of them.
Maps keys stay in their git-ignored files (`docs/GOOGLE_MAPS_KEYS.md` §4).

| File | Holds | Used by |
|---|---|---|
| `mobile_development.json` | `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_SIGN_IN_IOS`, `APPLE_SIGN_IN_IOS`, `PHONE_AUTH_ENABLED`, `BW_MAPS_ENV=development` | daily Android and iOS runs |
| `web_development.json` | `GOOGLE_SIGN_IN_WEB`, `BW_MAPS_ENV=development` | the web on `localhost:8080` |
| `ios_production.json` | `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_SIGN_IN_IOS`, `APPLE_SIGN_IN_IOS`, `BW_MAPS_ENV=production` (phone tabs off, as in Android store mode) | every `flutter build ipa` |
| `web_production.json` | `BW_MAPS_ENV=production` | `tool/build_web_production.ps1` |

**Why a plain command has neither Maps nor Google sign-in:** every switch is a compile-time constant that defaults
to off (§1), and `flutter run` / `flutter build` in a terminal do not read `.vscode/launch.json`. Without
`BW_MAPS_ENV`, Gradle and Xcode put no Maps key in the app and every map shows "Map not available"; a release
artifact or an archive without it stops at the Maps gate, and `flutter build apk --release` also stops at the signing
gate while there is no upload key. Pass the file, or use the script, for that purpose.

| Purpose | Command (repository root) |
|---|---|
| Daily run, Android or iOS (emulator, simulator, Mac-attached iPhone) | VS Code *Broker Wallet (all sign-in methods)*, or `flutter run --dart-define-from-file=config/dart_defines/mobile_development.json` |
| Daily run, web (Maps and Google sign-in together) | VS Code *Broker Wallet (web, localhost:8080)*, or `flutter run -d chrome --web-hostname=localhost --web-port=8080 --dart-define-from-file=config/dart_defines/web_development.json --dart-define-from-file=config/maps/web_keys.json` |
| Debug APK for the Samsung or a tester (production backend, Maps development, keeps data with `adb install -r`) | `pwsh -File tool/build_android_production_apk.ps1` (add `-NoPhoneAuth` for anyone but the owner) |
| Local release APK (upload key) | `pwsh -File tool/build_android_production_apk.ps1 -Mode store` |
| Play App Bundle | `pwsh -File tool/build_android_production_apk.ps1 -Mode store -AppBundle` |
| iOS archive: TestFlight / App Store, or an IPA for an iPhone (Mac) | `flutter build ipa --release --dart-define-from-file=config/dart_defines/ios_production.json` |
| Production web build (built only, never deployed) | `pwsh -File tool/build_web_production.ps1` (`-GoogleSignIn` once the production return address is registered) |

Notes on the table: the Android script keeps its own explicit defines (`test/android/release_signing_guards_test.dart`
pins them) with the same client identifier as the files, which a test checks. Every `flutter build ipa` is an Xcode
*archive*, so the Maps phase accepts only `production` there, whatever the Flutter mode (`--profile` included);
the iOS production key is restricted to the bundle ID, so it works on any signed copy. The Android development key
trusts only this PC's debug certificate: an Android build from another computer shows empty maps.

`.vscode/launch.json` is tracked (the `.gitignore` entry excludes the rest of `.vscode/`). It holds public settings
only; no secret can go in it, and `WORKER_STAGING_KEY` is deliberately absent.

| Configuration | What it turns on |
|---|---|
| Broker Wallet (email only) | Nothing. The repository default, for checking what an unconfigured build does, and the one to use on a machine without the Maps key files (a Maps selection without its key stops the native build) |
| Broker Wallet (all sign-in methods) | `config/dart_defines/mobile_development.json` (needs the development key in git-ignored `android/maps.properties`, or `ios/Flutter/MapsKeys.xcconfig` on the Mac) |
| Broker Wallet (all sign-in methods, profile) | the same, profile mode |
| Broker Wallet (all sign-in methods, release) | the same, release mode. **On Android this configuration stops at the signing gate** while no upload key exists, which is the intended fail-closed behaviour (`docs/ANDROID_RELEASE_SIGNING.md` §2); use the profile configuration to check release-like performance. On iOS it runs (a run is not an archive) |
| Broker Wallet (web, localhost:8080) | `config/dart_defines/web_development.json` and the git-ignored `config/maps/web_keys.json`, pinned to `localhost:8080`: the one origin both the Web Development Maps key and Supabase's Google return address allow (2026-12-11; port 5000 retired) |

One configuration can carry the iOS flags without affecting Android, because both token sources also check the
platform (`PluginGoogleIdTokenSource.isConfigured` switches on `TargetPlatform`;
`PluginAppleIdTokenSource.isConfigured` requires `TargetPlatform.iOS`, and `appleSignInOfferedOnThisBuild` requires it
too). `GOOGLE_SIGN_IN_WEB` is read only under `kIsWeb`. Setting `GOOGLE_SIGN_IN_IOS` and `APPLE_SIGN_IN_IOS` together
also satisfies App Store guideline 4.8, which the config comment in `supabase_config.dart` records.

Notes that decide whether a run will work:

- **Maps are off unless a build names `BW_MAPS_ENV`** (`docs/GOOGLE_MAPS_KEYS.md`). *Email only* runs with every
  map showing "Map not available" and never contacts Google; every other configuration names it through its file.
- **The web runs on `localhost:8080` only** (not `127.0.0.1`). Supabase's Redirect URLs allow exactly
  `http://localhost:8080/auth/google-callback` (added by the owner 2026-12-11; the older `localhost:5000` entry
  is no longer used by any configuration), and the Web Development Maps key allows only port 8080. On any other
  origin GoTrue silently sends the browser to the Site URL and the sign-in never completes. A debug `-d web-server`
  run waits for the Dart Debug extension, which is why this configuration uses `chrome`.
- **`flutter run` on the Samsung can wipe app data.** Flutter may uninstall before installing. For anything on the
  real test phone, build an artifact and use `adb install -r --user 0`; keep the VS Code configurations for emulators,
  simulators, the web and the Mac.
- Phone sign-in reaches only the numbers in the Edge Function's `WHATSAPP_OTP_DESTINATION_ALLOWLIST` (one owner
  number today). The flag shows the phone tab; it does not open phone sign-in to anybody else.
- Apple and iOS Google need a Mac with Xcode and a signing team; on Windows those two flags do nothing.

## 4. B. Production-configured testing builds

`pwsh -File tool/build_android_production_apk.ps1` builds a debug APK with `GOOGLE_WEB_CLIENT_ID` and
`PHONE_AUTH_ENABLED=true`, against the production project and the production Worker. Pass `-NoPhoneAuth` to leave the
phone tabs off. Google Maps: `-MapsEnvironment development` by default here (debug certificate = the Development
key), `production` by default in store mode, `none` for a build without Maps; an App Bundle requires production
(`docs/GOOGLE_MAPS_KEYS.md` §2).

Why a debug keystore is right here, not a compromise:

- it is the only Android certificate that has a Google OAuth client, so Google sign-in works;
- it matches the app already installed on the Samsung, so `adb install -r` updates in place and keeps the data;
- a release-signed APK would be refused with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`.

This is the build class that task 02D's production acceptance needs (`docs/ACCOUNT_DELETION_02D.md`, section 8e item
2): the `7e29963` APK on the phone talks to production but predates the 02D Delete Account code. **That acceptance
build must carry `GOOGLE_WEB_CLIENT_ID`** (and on an iPhone `APPLE_SIGN_IN_IOS=true`), or the Google and Apple
deletion proofs report themselves unavailable, as §1 explains. Starting the acceptance itself needs the owner's
separate approval and is not part of this task.

On the Mac, an iPhone attached to the Mac runs the VS Code *all sign-in methods* configuration (profile or release
variant; Maps development). An IPA for an iPhone is an archive, so it carries the production settings and the
production Maps key; add the phone tab only for the owner's own tests:

```
flutter build ipa --profile --dart-define-from-file=config/dart_defines/ios_production.json \
  --dart-define=PHONE_AUTH_ENABLED=true
```

(Before 2026-12-11 this command had no `BW_MAPS_ENV`; the Maps phase now refuses such an archive.)

The store-compliance hook scans the main checkout and can block `flutter build apk` on git-ignored reports; the
recipe that scopes the scan to the committed tree is in `docs/GOOGLE_SIGN_IN_ANDROID.md` ("Test build and install").

## 5. C. Store-ready signed release builds

**Android.** `pwsh -File tool/build_android_production_apk.ps1 -Mode store [-AppBundle]`. Signing itself now has its
own document, `docs/ANDROID_RELEASE_SIGNING.md`; in short, since 2026-12-09 `android/app/build.gradle` **fails** a
release build that has no usable signing configuration instead of falling back to `signingConfigs.debug` — which is
how both earlier "release APK" builds (01F.1 and the AGP 8.13.2 check) ended up debug-key signed and not uploadable.
The script refuses earlier, without `android/key.properties`, and store mode also leaves `PHONE_AUTH_ENABLED` off
unless `-PhoneAuth` is passed and verifies the finished artifact's certificate. The keystore lives outside the
repository; `key.properties`, `*.jks` and `*.keystore` are git-ignored.

Blocked on, in this order: an upload keystore; an Android OAuth client for its certificate SHA-1 and **one per Play
App Signing certificate** (hybrid signing means three, see `docs/ANDROID_RELEASE_SIGNING.md` §5–6); and
`BW_PUBLIC_RELEASE` (see §1), plus the store gates in `docs/CURRENT_CHECKPOINT.md`. Publishing the Google OAuth app
out of Testing is **not** on this list any more: the app requests only `openid`, `email` and `profile`, and Google's
documented exception for those scopes removes the test-user limit, the warning and the 7-day expiry
(`docs/ANDROID_RELEASE_SIGNING.md` §7).

**iOS.** The repository side is already complete: `ios/Flutter/GoogleSignIn.xcconfig` carries the iOS client ID and is
included by `Release.xcconfig` as well as `Debug.xcconfig` (Profile resolves through Release), `Info.plist` derives
both `GIDClientID` and the Google URL scheme from that one value, and `Runner.entitlements` carries
`com.apple.developer.applesignin`. A TestFlight or App Store archive therefore needs no repository change — only
`flutter build ipa --release --dart-define-from-file=config/dart_defines/ios_production.json` (the two sign-in
switches plus `BW_MAPS_ENV=production`, without which the *Google Maps Key* phase refuses the archive), the
git-ignored `ios/Flutter/MapsKeys.xcconfig` with the production value, distribution signing on the Mac, and the
Apple console work in §6. `aps-environment` is `development` in
the entitlements file; an App Store or TestFlight export with automatic signing re-signs it to `production`, which has
never been verified on a real archive.

## 6. Owner external-console actions

Nothing in this section was done, read back or verified by an agent in this task; it is assembled from the owner's own
records in the documents named. **Turning a Flutter flag on does not make a provider production-ready**: every row
below that says "missing" stays missing when the flag is on.

### 6.1 Google Cloud — project `broker-wallet` (number 285578142613)

| | |
|---|---|
| **Verified** | OAuth consent screen (name, support email, privacy policy, scopes `openid`/`email`/`profile`). Web client (`285578142613-qal5…`), its secret held only by Supabase. Android client for the debug SHA-1 `23:EE:CE:98:0F:47:3D:D1:72:A4:D1:E0:D7:ED:F6:3E:78:A4:EF:31`. iOS client (`285578142613-gm518…`, bundle `com.nmodigital.brokerwallet`). Authorized redirect URI `https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/callback` on the Web client |
| **Missing or unverified** | Android client for the upload/release certificate SHA-1 (no such key exists yet). Android clients for the **three** Play App Signing certificates, whose fingerprints the owner has read from Play Console (`docs/ANDROID_RELEASE_SIGNING.md` §5.1). The OAuth app is in **Testing**, which for this app's basic scopes does **not** limit sign-in to listed test users (§7 of that document) |
| **Manual work** | Create the Android clients once the keys exist (Credentials → Create credentials → OAuth client ID → Android, package `com.nmodigital.brokerwallet`, one per SHA-1). Decide separately whether to publish, which matters for a logo or display name on the consent screen |
| **When** | Now: nothing. The debug client covers classes A and B. Before Release: the upload client; before any Play install: the three Play clients |
| **Separate approval** | Yes for each: new OAuth clients are new credentials, and publishing the consent screen is an external, user-visible change |

### 6.2 Google Play Console — app `com.nmodigital.brokerwallet`

| | |
|---|---|
| **Verified** | `targetSdk`/`compileSdk` 36, which meets Play's current requirement. The app exists as a **draft** under the NMO DIGITAL organization account, and **Play App Signing is enabled** with Google-generated quantum-ready hybrid keys; the owner has read its three certificate fingerprint pairs (2026-12-09) |
| **Missing or unverified** | No upload keystore and no registered upload certificate confirmed, no App Bundle ever built, no internal-testing track, no Data Safety answers, no in-app account-deletion declaration (Play requires one and the 02D flow is the thing it would declare), no subscription products, and the UAE billing-choice question for Tap |
| **Manual work** | Create the upload keystore (outside the repository) and `android/key.properties`; confirm whether an upload certificate is already registered; give each Play App Signing SHA-1 its own Google OAuth client; upload a first AAB to an internal track; fill Data Safety and the deletion declaration. Steps and order: `docs/ANDROID_RELEASE_SIGNING.md` §11 |
| **When** | All of it before Release only. None of it is needed for class A or B |
| **Separate approval** | Yes: creating a signing key, and any upload or declaration in the console |

### 6.3 Apple Developer / App Store Connect — team `XCQ42DUUP5`

| | |
|---|---|
| **Verified** | Organization membership **active** (2026-11-30). App ID `com.nmodigital.brokerwallet` with **Sign in with Apple** enabled as a primary App ID, proven in effect by the signed Profile build and by Supabase accepting its identity tokens. Development and Production APNs keys uploaded to their Firebase slots (2026-12-04). The **Sign in with Apple key** for server-side token revocation exists (`AL36ARTQ52`); its `.p8` is a production Worker secret and never entered Git |
| **Missing or unverified** | No App Store Connect app record, no TestFlight or App Store build, no distribution provisioning verified, `aps-environment=production` never exercised on a real archive, export-compliance and privacy answers not given, and the **email sending domain is not registered for Apple's private relay**, so a recovery or email-change message to a `@privaterelay.appleid.com` address is dropped (FU-02B-RELAY-EMAIL) |
| **Manual work** | Create the App Store Connect record; archive with distribution signing; answer export compliance and the privacy questions; register the sending domain under Services → Sign in with Apple for Email Communication if "Hide My Email" is to be supported |
| **When** | Now: nothing — development signing on the Mac already works. Before TestFlight: the record, distribution signing, the compliance answers. The relay domain before any release that allows Hide My Email |
| **Separate approval** | Yes: the App Store Connect record, the first TestFlight upload and the relay-domain registration (it also needs DNS) |

### 6.4 Supabase — the shared project `rbvcnvqpdqrhywcgxkne`

Staging and production are the same project, so everything here is a production setting.

| | |
|---|---|
| **Verified** (owner-applied; mostly not read back by an agent) | Google provider on, Client IDs = Web then iOS, **"Skip nonce check" OFF**. Apple provider on, Client IDs = `com.nmodigital.brokerwallet`, no OAuth secret (native only). Phone provider on (confirmations required, 6 digits, 600 s, 60 s resend, 10 SMS/h) with the Send SMS hook pointing at `send-whatsapp-otp`. Redirect URLs: `brokerwallet://auth/callback`, `brokerwallet://auth/reset-password`, `http://localhost:5000/auth/google-callback`, and `http://localhost:8080/auth/google-callback` (owner-added 2026-12-11; the 5000 entry is no longer used and may be removed after the 8080 sign-in is confirmed). Migrations `20261201120000` (OTP ledger) and `20261202120000` (deletion) applied |
| **Missing or unverified** | The **production web return address** (for example `https://app.brokerwallet.ae/auth/google-callback`) is not in Redirect URLs, so a deployed web build's Google sign-in would silently land on the Site URL. The Site URL itself is not recorded. Model X / B1 phone migrations are **not** applied. The subscription migration is not applied, which is what keeps `BW_PUBLIC_RELEASE` unusable |
| **Manual work** | Add the production web return address when the web host is decided; leave "Skip nonce check" OFF; apply B1/Model X only as their own approved steps |
| **When** | Now: nothing for Android or iOS development. The web entry covers `localhost:8080`. Before a web release: the production address |
| **Separate approval** | Yes for every item: each is a hosted write on the production project |

### 6.5 WhatsApp OTP — Meta and the Edge Function

| | |
|---|---|
| **Verified** | Authentication template `otp` **approved** with a Copy Code button in `ar` and `en_US`. `send-whatsapp-otp` deployed with its 11 secrets, `WHATSAPP_OTP_ENABLED=true`, `WHATSAPP_OTP_META_TIMEOUT_MS=2000`, `WHATSAPP_OTP_PHONE_CHANGE` unset (= refuse). Real delivery measured (2,396 ms cold, 1,444 ms warm). Phone login owner-verified on Android (6/6) and iPhone (9/9) |
| **Missing or unverified** | `WHATSAPP_OTP_DESTINATION_ALLOWLIST` holds **one owner number**, so every other number is refused and no account is created. The Meta **display name is PENDING_REVIEW**, so the number stays LIMITED at TIER_250. No delivery webhooks, no CAPTCHA decision, B1 and Model X not applied, billing and app mode checked by hand only. New-account phone sign-up is deferred and not verified on iOS |
| **Manual work** | Follow Meta's display-name review; decide the allowlist/open question with B1; decide CAPTCHA; add status webhooks |
| **When** | Now: nothing — the flag already works for the owner's number. Before any non-owner phone account or a public build: all of it |
| **Separate approval** | Yes: the allowlist, the kill switch, webhooks and the B1/Model X migrations are hosted changes |

## 7. What stays protected

Checked against the source on this branch; no behaviour was changed, so nothing here needed re-verification.

| Guarantee | Why it is unaffected |
|---|---|
| Google's ID-token nonce | `google_id_token_source.dart` untouched. One nonce per process, hash to Google, raw value only to Supabase; Delete Account still initializes its own nonce per reauthentication. FU-02A-NONCE-PER-PROCESS stays open as the owner's security decision |
| Apple identity verification | Per-attempt nonce, the `nonce` claim check and the Worker's challenge binding are untouched; the entitlement and the flag are unchanged |
| Phone code verification | Verification happens in Supabase Auth and the Edge Function. `PHONE_AUTH_ENABLED` only draws the client tabs |
| Single Active Device | Enforced by `claim_current_app_session` for every provider; it reads no build flag |
| Account-deletion security | No change to the Worker, its secrets or the client. A release build still cannot carry `WORKER_STAGING_KEY` (`dart.vm.product`), and no staging define is passed by the new script |
| Existing successful behaviour | The flag values in `launch.json` and the script are exactly the ones the passing acceptances used; the repository defaults (everything off, production backend) are unchanged for anyone who builds without them |

## 8. Files, and what was not done

Added on this branch: `.vscode/launch.json`, `tool/build_android_production_apk.ps1`, this document, a row in
`docs/README.md`, and three `.gitignore` changes (track `launch.json` only inside `.vscode/`; ignore
`key.properties`, `*.jks`, `*.keystore`).

Added on this branch on 2026-12-09, as the Android release signing work (`docs/ANDROID_RELEASE_SIGNING.md`,
`docs/NMO_DIGITAL_SIGNING_STANDARD.md`): the fail-closed release signing gate in `android/app/build.gradle`,
`android/key.properties.example`, `android/signing_certificates.properties`, `tool/create_upload_keystore.ps1`,
`tool/verify_android_signing.ps1`, `test/android/release_signing_guards_test.dart`, the store-mode changes to the
build script above, and a widened `key.properties` ignore rule. Still no credential, no store build and no console
change.

Not done, deliberately: no `lib/` source file, Xcode file or Worker file changed; no flag default changed; no
credential created or rotated; no hosted setting read or written; no store build, install, deployment or device run.

What was run, after the owner authorized it (full results in `docs/ANDROID_RELEASE_SIGNING.md` §10): `flutter
analyze`, `flutter test test/android`, `test/auth` and the source-guard suites, the Gradle task graph under
`--dry-run` for the fail-closed scenarios, and `tool/verify_android_signing.ps1` in its default, artifact and
identity-comparison modes. One VS Code launch of "Broker Wallet (all sign-in methods)" on an emulator or device is
still the one check nobody has done.
