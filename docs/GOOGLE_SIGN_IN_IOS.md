# Google sign-in and sign-up (iOS)

Task 02A.2. First written 2026-11-28 on `feature/auth-google-ios` (`b489557` code on `google_sign_in` 6.x, `1e6a350`
client configuration and nonce preflight; cut from `integration/broker-wallet-development` `2621654`). Adapted to
`google_sign_in` 7.x on 2026-11-30 on **`feature/auth-google-ios-v7`**, cut from the development baseline `834fdd7`
(which contains task 02A): merge `f8179dd` of `1e6a350`, history kept. Integrated into
`integration/broker-wallet-development` on 2026-11-30 together with the iOS UIScene change
(`docs/IOS_UISCENE_MIGRATION.md`): merge `e42e6d1` = `834fdd7` + `fix/ios-uiscene-xcode27` `a250f05`, no conflicts,
merge tree equal to `a250f05`'s, no code changed. Open items: "Open items after the integration" below. The
owner's real-iPhone acceptance is recorded in "iPhone acceptance" below (documentation branch
`docs/02a2-iphone-acceptance`, cut from `f470c70` and merged back into the development baseline).

Status (2026-11-30): **CODE + LOCAL_TESTED + DEVICE_VERIFIED for the tested scenarios only (owner, real iPhone XS
Max, an existing Google account). New-user sign-up on iOS: NOT VERIFIED. Not PRODUCTION_READY** (Release blockers
below). iOS sign-in passes the app's hashed nonce to Google with the same design as Android
(`docs/GOOGLE_SIGN_IN_ANDROID.md`, "`google_sign_in` 7.x and the nonce"), so Supabase "Skip nonce check" stays OFF.
Windows: focused auth tests (Evidence below). Xcode 27.2 simulator (owner, `f95d5ca`, with the UIScene change): build
PASS, Google sheet presentation and cancel PASS (`docs/IOS_UISCENE_MIGRATION.md`, "Simulator acceptance"). Real iPhone
XS Max on iOS 18.7.9, Profile build of the development baseline `f470c70` with Xcode 27.2 (owner, 2026-11-30): the
cases of owner action 4 PASS with an existing Google account, after the owner added the iOS client ID to Supabase
"Client IDs". The iOS path still runs only in a build with `GOOGLE_SIGN_IN_IOS=true`; the
repository leaves it unset, and turning it on for iOS builds is the owner's decision (owner action 5). Android and
every other flow are unaffected. The sections from "Owner setup" to "Recommended approach" record the 6.x state of
2026-11-28; the 7.x section below supersedes their nonce finding.

## Design on `google_sign_in` 7.x (2026-11-30)

- Lock (from task 02A, unchanged here): `google_sign_in` 7.2.0, `google_sign_in_ios` 6.4.0 (iOS 15, which the
  project targets), platform interface 3.1.0.
- Same flow as Android: `GoogleSignInFlow` → `AuthViewModel.signInWithGoogle` →
  `SupabaseAuthRepository.signInWithGoogle` → `signInWithIdToken` (ID token + raw nonce, no access token) → the same
  `claim: true` Single Active Device authorization before any identity is published. Sessions, restore, refresh and
  logout are the provider-independent Supabase paths.
- `PluginGoogleIdTokenSource` (`lib/src/services/google_id_token_source.dart`) knows the platform:
  - Android, unchanged from task 02A: on when `GOOGLE_WEB_CLIENT_ID` is set; `initialize(serverClientId: <Web client
    ID>, nonce: <hash>)`.
  - iOS: on only with `--dart-define=GOOGLE_SIGN_IN_IOS=true`; the Web client ID is neither needed nor used.
    `initialize(nonce: <hash>)` with no `clientId` and no `serverClientId`. `google_sign_in_ios` 6.4.0
    (`GoogleSignInPlugin.configure`) then keeps the GoogleSignIn SDK's own configuration, which the SDK fills from
    `Info.plist` (`GIDClientID`). The repository's `GoogleService-Info.plist` has no `CLIENT_ID` that the plugin would
    prefer, and `Info.plist` has no `GIDServerClientID`. The ID token is therefore issued to the iOS client: Supabase
    must list the iOS client ID in its Google "Client IDs" (owner action 2), otherwise it refuses the token and the
    app shows the general Google failure (fails closed, no session).
  - Web and other platforms: "not available".
- Nonce: the one `GoogleSignInNonce` of the process, exactly as on Android. `google_sign_in_ios` passes the hash to
  `GIDSignIn.signIn(withPresenting:hint:additionalScopes:nonce:)`; the adapter sends a token to Supabase only when its
  `nonce` claim equals that hash, and the raw value only with it. One `initialize` per process (7.x contract), shared
  by every source; a failed one is never repeated.
- Since `google_sign_in_ios` 6.3.7 an SDK configuration failure (for example a missing URL scheme) ends the app
  natively instead of reaching Dart, so `GIDClientID` and the URL scheme keep coming from one xcconfig value
  (`b489557`'s design); guard D6 keeps it.
- The per-process nonce limitation (**FU-02A-NONCE-PER-PROCESS**, Android document) applies to iOS too. Its
  assessment there argues from Android's Credential Manager; for iOS, where the token comes from the GoogleSignIn
  SDK's browser sign-in, it was not re-assessed. It is part of the owner's security decision before any release.

Merge record: `git merge` of `1e6a350` into the 7.x baseline conflicted only in the adapter and its test, as the
trial merge predicted. The 7.x process-wide plugin, the one `initialize` and the nonce check were kept; the iOS
platform gate (`platform`, `iosEnabled`) was taken; `b489557`'s `createPlugin` (6.x constructor arguments, which 7.x
no longer has: the plugin is a singleton) became the per-platform `serverClientId` given to `initialize`. The iOS
tests were rewritten on the 7.x fake plugin (B11, B12); `b489557`'s configuration guard became D6, since task 02A
already uses D5. The Android code path is unchanged; B3–B10 run it as before.

## Owner setup (confirmed by the owner, 2026-11-28)

- Google Cloud project `broker-wallet` (number 285578142613) has all three OAuth clients: Web, Android and **iOS**
  (bundle `com.nmodigital.brokerwallet`). No new client may be created.
- The iOS client ID, verified by the owner, is `285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp.apps.googleusercontent.com`
  (a public identifier; project number 285578142613 = `broker-wallet`; different from the Web client).
- The Supabase Google provider is enabled. Whether the **iOS client ID is in its "Client IDs" list is not
  confirmed**. **"Skip nonce check" stays OFF** (owner policy; changing it needs a separate, justified approval).
  (2026-11-30: the owner added the iOS client ID to "Client IDs" before the iPhone acceptance, with "Skip nonce
  check" still OFF; see owner action 2.)
- Repository state (verified 2026-11-28): `GOOGLE_IOS_CLIENT_ID_PREFIX = 285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp`
  in `ios/Flutter/GoogleSignIn.xcconfig`, included by `Debug.xcconfig` and `Release.xcconfig`. Expanding the Runner
  target's build settings the way Xcode does (a read-only script; Xcode itself was not run) gives, for **Debug,
  Release and Profile** alike: bundle ID `com.nmodigital.brokerwallet`; `GIDClientID` = the iOS client ID above; one
  Google URL scheme, `com.googleusercontent.apps.285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp`, which equals the
  reversed client ID the Google SDK requires. No project setting overrides the prefix, and `GoogleService-Info.plist`
  has no `CLIENT_ID` that the plugin would prefer.
- **iOS Google sign-in stays disabled**: the `GOOGLE_SIGN_IN_IOS` build flag must stay unset until checkpoint 2 below
  adds the app nonce. Built with the flag anyway, the locked SDK's tokens are expected to be rejected by Supabase
  (fails closed, no session). (2026-11-30: checkpoint 2 is done and the nonce is passed on 7.x; the flag now stays
  unset until the iPhone acceptance, see Owner actions.)

## What b489557 changed

- Same flow as Android: `GoogleSignInFlow` → `AuthViewModel.signInWithGoogle` →
  `SupabaseAuthRepository.signInWithGoogle` → `signInWithIdToken` → the same `claim: true` Single Active Device
  authorization before any identity is published.
- `PluginGoogleIdTokenSource` knows the platform. Android: unchanged. iOS: on only with
  `--dart-define=GOOGLE_SIGN_IN_IOS=true`, plugin created without a client ID; `Info.plist` supplies the client ID and
  its URL scheme from one xcconfig value, so they cannot disagree (with `google_sign_in_ios` 5.9.0 a missing scheme
  raises an exception the plugin re-raises, which ends the app).
- A hard-coded Google URL scheme of an unrelated Google Cloud project (`460721646511-…`) was removed from `Info.plist`.

## Security finding: the locked SDK cannot pass Supabase nonce validation on iOS

Resolved on 2026-11-30 by `google_sign_in` 7.x (task 02A) and its iOS adaptation (the 7.x section above). Kept as the
6.x record.

- Locked: `google_sign_in` 6.3.0, `google_sign_in_ios` 5.9.0 (GoogleSignIn iOS SDK ~> 8.0), `google_sign_in_android`
  6.2.1 (legacy Google Sign-In for Android).
- `google_sign_in_ios` 5.9.0 has no nonce parameter; nonce support starts in 6.1.0 ("Adds support for the `nonce`
  parameter", GoogleSignIn 9.0). The iOS SDK puts its own nonce in the ID token, which the app can neither set nor read.
- Supabase: "Supabase Auth rejects the sign-in when the ID token has a nonce and `signInWithIdToken` doesn't pass one,
  unless the `Skip nonce check` option is enabled." With the owner's setting, every iOS sign-in from b489557 is
  expected to be rejected (not run). It fails closed: no session, no account change.
- Android works today only because legacy Android tokens carry no nonce, and Supabase accepts a token without a nonce
  when none is passed. Android therefore has no nonce replay protection now.
- "Skip nonce check" is one setting for the whole Google provider of the shared staging/production project: turning it
  on would stop nonce comparison for Android, iOS and web together. It is rejected.

## Options compared (official documentation, read 2026-11-28)

| Option | Nonce with "Skip nonce check" OFF | Android impact | Hosted changes | Verdict |
|---|---|---|---|---|
| A. Upgrade to `google_sign_in` 7.2.x (`google_sign_in_ios` 6.4.0, `google_sign_in_android` 7.2.x) | Yes: `initialize({clientId, serverClientId, nonce, hostedDomain})`; "nonce will be passed as part of any authentication requests". Supabase hashes the raw nonce (SHA-256, lowercase hex) and compares it with the token | Moves Android from the deprecated legacy API to Credential Manager; may also give Android nonce protection (the Android changelog does not mention nonce: verify in the plugin source). Needs the AGP upgrade (below) and a full Android re-acceptance | Only adding the iOS client ID to "Client IDs" | **Recommended** |
| B. Supabase browser OAuth (`signInWithOAuth`, redirect `brokerwallet://auth/callback`) | Not applicable (code exchange by Supabase) | None if used on iOS only, but two different Google flows | Google client secret stored in Supabase, Supabase callback URL on the Web client | Fallback only: browser UX showing the Supabase domain, completion and cancel detection through a deep link, a secret to manage |
| C. Own OAuth/PKCE client (e.g. AppAuth plugin) with an app nonce | Yes | New native dependency; its Android side requires build changes even if unused | iOS client ID in "Client IDs" | Not recommended: a hand-built OAuth client to own and review |
| D. Turn "Skip nonce check" on | Bypassed | Weakens Android too | Provider-wide security change | Rejected by the owner |

Version and platform facts for A (pub.dev changelogs): `google_sign_in_ios` 6.4.0 needs iOS 15 (the app targets 15.0)
and Flutter 3.47 / Dart 3.13 (installed: 3.47.2 / 3.13.2); `google_sign_in_android` 7.2.18 needs Flutter 3.41;
`google_sign_in_android` 7.0.4 moved its own build to AGP 8.12.1 and 7.2.6 to 8.13.1 (the minimum AGP for apps is not
stated; this project already found that AndroidX dependencies of that generation need AGP ≥ 8.12.1, which is why
`connectivity_plus` is pinned). The app is on AGP 8.11.1 with Gradle 8.14.5, which already supports AGP 8.12/8.13.

## Recommended approach (one production-grade path)

Two separately approved checkpoints; Supabase "Skip nonce check" stays OFF throughout.

Done: checkpoint 1 is the AGP 8.13.2 task (`docs/ANDROID_AGP_UPGRADE.md`, merge `0e67110`); checkpoint 2 is task 02A
for Android (merge `199b8dc`) and this branch for iOS. One deviation from the plan below: a token without this
process's nonce is refused, not sent without one (the Android plugin does pass the nonce).

1. **Android build-tool upgrade (own checkpoint):** `android/settings.gradle` AGP 8.11.1 → 8.13.x (Gradle 8.14.5 and
   Kotlin 2.3.10 stay). The R8 8.13.25 classpath pin, a workaround for AGP 8.11's R8, can then be reviewed. Owner runs
   the full Android build and a Samsung regression. Risk: other plugins (maps, Firebase, billing) and build warnings;
   that is why it is isolated.
2. **Google SDK migration (own checkpoint):** `google_sign_in` ^7.2.0. Rewrite only `PluginGoogleIdTokenSource`:
   `GoogleSignIn.instance.initialize(serverClientId: <web id> on Android, nonce: <hashed>)` once per process, then
   `authenticate()`; the access token through `authorizationClient` if Supabase still needs it. Nonce rule: a raw nonce
   from `Random.secure()` (32 bytes) per process, SHA-256 lowercase hex sent to Google, the raw value sent to
   `signInWithIdToken(nonce:)` only when the ID token's `nonce` claim equals that hash (a token without our nonce is
   sent without one, so an Android plugin that ignores the nonce does not break sign-in; a different nonce is
   refused). iOS keeps `GIDClientID` and the URL scheme from `Info.plist` (b489557's design). Tests and the D4 guard
   are updated; Android and iPhone device acceptance are repeated. Risk: `initialize` may be called only once, so the
   nonce is per process, not per attempt (the raw nonce never leaves the device except to Supabase over TLS).

## Owner actions (public identifiers only; no secret in Git or chat)

1. Done 2026-11-28: the existing iOS client ID was provided and configured in `ios/Flutter/GoogleSignIn.xcconfig`.
2. Confirm, or add with an approved hosted step, the iOS client ID in Supabase → Authentication → Providers → Google →
   Client IDs, after the Web client ID. Leave "Skip nonce check" OFF. Without it every iOS sign-in is refused by
   Supabase (fails closed). **Done 2026-11-30 (owner, before the iPhone acceptance):** the iOS client ID was added,
   "Skip nonce check" stayed OFF. Reported by the owner; no agent read the setting back.
3. Done: checkpoint 1 (AGP 8.13.2) and checkpoint 2 (`google_sign_in` 7.x, task 02A and this branch).
4. **Done 2026-11-30 on a real iPhone XS Max (owner): the cases below PASS with an existing Google account; a new
   Google user was NOT VERIFIED** ("iPhone acceptance" below). For the iPhone acceptance: a Mac with Xcode and a
   signing team, and the iPhone's Google account as an OAuth test user while the OAuth app is in Testing. Build once
   with `--dart-define=GOOGLE_SIGN_IN_IOS=true` for that test only (`google_sign_in_ios` 6.4.0 requires the
   GoogleSignIn SDK ≥ 9.0 and < 11.0 through CocoaPods or Swift Package Manager, iOS 15 minimum; the repository has no `ios/Podfile` or `Podfile.lock`, so nothing older is pinned). Cases: a returning
   Google test account, cancel, Sign-up screen button, logout, restart with the session kept, a second device (Single
   Active Device), Arabic and English, email/password regression. A new Google user creates a production account
   and needs its own approval and a read-only integrity check afterwards (not yet verified on iOS; part of
   FU-02A2-IPHONE-ACCEPTANCE).
5. Open now that the acceptance has passed: decide whether iOS builds turn `GOOGLE_SIGN_IN_IOS` on, together with the
   security decision on FU-02A-NONCE-PER-PROCESS.

## Release blockers on iOS

- The iPhone acceptance ran on one real iPhone (XS Max, iOS 18.7.9, Profile build of `f470c70`, Xcode 27.2; owner,
  2026-11-30) with an existing Google account and passed. New-user sign-up on iOS is NOT VERIFIED. Turning
  `GOOGLE_SIGN_IN_IOS` on for iOS builds is the owner's open decision (owner action 5).
- One nonce per app process (FU-02A-NONCE-PER-PROCESS) needs the owner's security decision.
- Google-only accounts cannot delete themselves (Android document, Known gaps).
- App Store guideline 4.8: an app that offers Google sign-in must also offer Sign in with Apple or an equivalent
  (task 02B).

## Open items after the integration (recorded 2026-11-30)

None of these blocked the merge into the development baseline (merge `e42e6d1`). The iPhone acceptance below
closed the existing-account Google part of FU-02A2-IPHONE-ACCEPTANCE, and task 02 closed the recovery bug; nothing
else here was worked on.

- **BUG-IOS-RECOVERY-COLDSTART-EXPIRED (bug): CLOSED** (task 02, 2026-11-30). A cold start from an expired
  password-recovery link failed on the Xcode 27.2 simulator (`f95d5ca`). The cause was a Dart startup-order loss,
  not UIScene and not Google sign-in. The fix `d2baa7b` passed the owner's cold-start checks on the simulator and a
  real iPhone XS Max, and the owner's complete real Gmail recovery flow; it is merged into the development
  baseline. Two older recovery issues are deferred follow-ups (FU-02-RECOVERY-NAVIGATION,
  FU-02-RECOVERY-REPEATED-LINK). Details: `docs/IOS_UISCENE_MIGRATION.md`, "Bug: BUG-IOS-RECOVERY-COLDSTART-EXPIRED".
- **FU-02A2-IPHONE-ACCEPTANCE (device tests).** Existing-account part **done** (2026-11-30): the owner added the iOS
  client ID to Supabase "Client IDs" (owner action 2) and the Google sign-in cases of owner action 4 passed with an
  existing Google account on a real iPhone XS Max ("iPhone acceptance" below). Still open on a real iPhone:
  - **New-user sign-up (NOT VERIFIED).** It creates a production account (staging and production share one Supabase
    project), so it needs the owner's approval, then a read-only integrity check (one user, profile and Google
    identity, no duplicates or linking, as after the Android test), which also needs approval.
  - The UIScene device checks of `docs/IOS_UISCENE_MIGRATION.md` other than Google.
  - APNs. The Apple Developer organization membership is now active (owner, 2026-11-30), so APNs is no longer
    blocked on it; no APNs key is recorded yet (`docs/NOTIFICATIONS_PRODUCTION_PLAN.md`, "iOS / APNs checklist").
- **FU-02A-NONCE-PER-PROCESS (security review).** One nonce per app process, as on Android
  (`docs/GOOGLE_SIGN_IN_ANDROID.md`, "Open follow-ups of task 02A"). The assessment there argues from Android's
  Credential Manager; for iOS, where the token comes from the GoogleSignIn SDK's browser sign-in, it was not
  re-assessed. The owner's explicit security decision (accept, or a different design) is needed before any release.

## iPhone acceptance (owner, real iPhone XS Max; recorded 2026-11-30, corrected the same day)

The owner ran the Google cases of owner action 4 on a real iPhone XS Max with an **existing** Google account and
reported them as PASS. New-user sign-up was **not** verified. This is the owner's report; no agent saw the device, a
log or a hosted row. DEVICE_VERIFIED covers the PASS rows below only.

| Case | Result |
|---|---|
| New Google user (would create a production account) | **NOT VERIFIED** |
| Returning Google test account | PASS |
| Cancel | PASS |
| Sign-up screen button | PASS |
| Logout | PASS |
| Restart with the session kept | PASS |
| Second device (Single Active Device) | PASS |
| Arabic and English | PASS |
| Email/password regression | PASS |

- **Supabase (owner action 2):** before the test the owner added the iOS client ID to the Google provider's "Client
  IDs"; "Skip nonce check" stayed OFF. With the nonce check on, Supabase accepts an iOS token only when the raw nonce
  the app sends hashes to the token's `nonce` claim, so these sign-ins exercised the 7.x nonce design on the device.
- **Build and device:** a **Profile** build of the development baseline **`f470c70`** with **Xcode 27.2**, on a real
  iPhone XS Max running **iOS 18.7.9**. The iOS path runs only in a build with `GOOGLE_SIGN_IN_IOS=true` (B12); the
  repository still leaves it unset. The second device's model was not recorded.
- **Apple Developer:** the owner confirmed on 2026-11-30 that the D-U-N-S number was obtained and the Apple Developer
  account is open under the company name, with its setup complete: the organization membership is active. Earlier
  documents that call it pending (D-U-N-S) are out of date.
- **Production accounts:** two old accounts were deleted about two days before this record (around 2026-11-28). The
  owner explicitly confirmed in chat on 2026-11-30 that the owner deleted them. Which accounts, and how they were
  deleted, were not recorded. That deletion is not part of this acceptance, and this acceptance created no account
  (existing Google account only).
- **Not run:** new-user sign-up and its read-only integrity check (FU-02A2-IPHONE-ACCEPTANCE); the UIScene device
  checks other than Google (`docs/IOS_UISCENE_MIGRATION.md`); APNs; an Android re-run (the Android code path is
  unchanged).

## Evidence

- 2026-11-28 (b489557, Windows, agent-run): `test/auth/google_sign_in_test.dart` 29/29; with `auth_boundary_invariants`
  and `auth_repository_contract` 41/41; `flutter analyze` on the changed Dart files clean; `Info.plist` parses as XML.
- 2026-11-28 preflight: configuration read from the repository; SDK and Supabase facts from the pub.dev changelogs and
  API pages for `google_sign_in`, `google_sign_in_ios`, `google_sign_in_android` and
  `google_sign_in_platform_interface`, the Supabase Google guide and `signInWithIdToken` / `signInWithOAuth`
  references, and Android's Credential Manager implementation guide. No build, no test run, no hosted call.
- 2026-11-28 client configuration: build-setting expansion of `Info.plist` for Debug, Release and Profile (above);
  guard test D5 passes (D6 since the 7.x adaptation).
- Not run: iOS build, CocoaPods/SPM resolution, iPhone, any hosted step.

7.x adaptation (2026-11-30, `feature/auth-google-ios-v7`, Windows, Flutter 3.47.2 / Dart 3.13.2, agent-run, one run
as the task allowed):

- `flutter analyze` on `google_id_token_source.dart`, `supabase_config.dart`, `supabase_auth_repository.dart` and
  `test/auth/google_sign_in_test.dart`: no issues.
- `test/auth/google_sign_in_test.dart` (33 tests) with the nine related auth files of the Android document's evidence:
  **211/211 pass** (task 02A: 208 with 30 Google tests). New: iOS initializes with no client from Dart and the same
  hashed nonce, token and raw nonce come back, plugin cleared (B11); iOS off without its flag never touches the
  plugin, cancel is null, a token without this nonce and a plugin configuration error fail closed (B12); the iOS
  client ID and URL scheme from one xcconfig value (D6). Android: B3 now also checks that no `clientId` is passed.
- `dart format` clean on the changed Dart files except `supabase_config.dart`, which already deviated before this
  branch and was not formatted. `git diff --check` clean.
- Plugin facts read in the locked `google_sign_in_ios` 6.4.0 sources (`GoogleSignInPlugin.swift`, podspec):
  `configure` keeps the SDK's `Info.plist` configuration when Dart passes no client ID, `signIn` passes the nonce to
  the SDK, GoogleSignIn ≥ 9.0 and < 11.0.
- Not run: mutation checks, full suite, Xcode build (**NOT TESTED**), CocoaPods/SPM resolution, iPhone (**NOT
  TESTED**), Android APK rebuild or device (the Android code path is unchanged), any hosted step.
